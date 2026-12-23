# frozen_string_literal: true

module RubyLLM
  module AiSdk
    # Writes one assistant turn of a Chat to an IO as AI SDK UI message
    # stream events. Text, reasoning and tool inputs stream as they arrive,
    # tool results, files and sources follow, and a turn that waits on a
    # person ends with what it waits for: approvals and questions.
    #
    #   stream = RubyLLM::AiSdk::Stream.new(chat, response.stream)
    #   stream.ask "Refund order 42"
    #
    # A Stream only writes during its own turn, so several streams can be
    # built on the same chat over its lifetime, one per request.
    class Stream
      # The Chat this stream writes.
      attr_reader :chat

      # The IO the events go to. Anything that responds to +write+.
      attr_reader :io

      # +metadata+ is called with the final Message of the turn. The Hash it
      # returns reaches the client as the message's +metadata+.
      #
      #   Stream.new(chat, io, metadata: ->(message) { { tokens: message.tokens.output } })
      #
      def initialize(chat, io, metadata: nil)
        @chat = chat
        @io = io
        @metadata = metadata
        @writer = Writer.new(io)
        @denied = []
        @active = false
        chat.after_message { |message| append(message) if @active }
        chat.after_tool_progress { |call, progress| @writer.emit Parts.progress(call, progress) if @active }
      end

      # Handles one +useChat+ request end to end. Asks the last message when
      # it comes from the user, with its files attached. Otherwise records
      # the approval decisions and answers the request carries and continues
      # the turn. Returns the final Message.
      def serve(request)
        request = Request.parse(request) unless request.is_a?(Request)
        return turn(request.message_id) { resume(request) } unless request.user_message?

        turn { chat.ask(request.text, with: request.files, &method(:receive)) }
      end

      # Asks +text+ and streams the response. Accepts the same keyword
      # arguments as Chat#ask. Returns the final Message, or +nil+ when the
      # chat was cancelled.
      def ask(text, **options)
        turn { chat.ask(text, **options, &method(:receive)) }
      end

      # Continues a turn the chat already staged, such as one parked on an
      # approval, and streams the response. Pass the id of the assistant
      # message the client is showing as +message_id+ so it continues that
      # message instead of starting a new one. Returns the final Message, or
      # +nil+ when the chat was cancelled.
      def complete(message_id: nil)
        turn(message_id) { chat.complete(&method(:receive)) }
      end

      private

      def turn(message_id = nil)
        @active = true
        @writer.emit type: 'start', messageId: message_id || "msg_#{SecureRandom.hex(12)}"
        response = yield
        finish(response)
        response
      rescue CancelledError
        @writer.close_part
        @writer.emit type: 'abort'
        nil
      rescue StandardError => e
        @writer.emit type: 'error', errorText: e.message
        raise
      ensure
        @writer.done
        @active = false
      end

      def finish(response)
        chat.pending_questions.each { |question| @writer.emit Parts.question(question) }
        chat.pending_tasks.each { |task| @writer.emit Parts.task(task) }
        @writer.emit Parts.finish(response, response && @metadata&.call(response))
      end

      def receive(chunk)
        @writer.delta('reasoning', chunk.thinking&.text)
        @writer.delta('text', chunk.content)
        chunk.tool_calls.to_h.each { |key, call| @writer.tool_input(key, call) }
      end

      def append(message)
        case message.role
        when :assistant then finish_step(message)
        when :tool then tool_result(message)
        when :user then @writer.emit Parts.queued_message(message)
        end
      end

      def finish_step(message)
        @writer.start_step
        @writer.close_part
        message.tool_calls.each { |call| @writer.emit Parts.tool_call(call) }
        [*Parts.server_tools(message), *Parts.files(message), *Parts.sources(message)].each do |part|
          @writer.emit part
        end
        @writer.finish_step
      end

      def tool_result(message)
        if @denied.include?(message.tool_call_id)
          @writer.emit type: 'tool-output-denied', toolCallId: message.tool_call_id
        else
          @writer.emit Parts.tool_result(message)
        end
        Parts.files(message).each { |file| @writer.emit file }
      end

      def resume(request)
        request.approvals.each { |approval| decide(approval) }
        request.answers.each { |answer| record(answer) }
        chat.complete(&method(:receive))
      end

      # Only a pending approval takes a decision, so one posted twice, or
      # after someone else decided, changes nothing.
      def decide(approval)
        question = chat.pending_questions.find { |pending| pending.id == approval.tool_call_id }
        return unless question
        return question.approve if approval.approved?

        question.decline(approval.reason)
        @denied << approval.tool_call_id
      end

      def record(answer)
        if answer.declined?
          chat.decline(answer.question_id, answer.note)
        else
          chat.answer(answer.question_id, answer.value)
        end
      end
    end
  end
end
