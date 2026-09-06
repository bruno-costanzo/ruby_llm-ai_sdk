# frozen_string_literal: true

module RubyLLM
  module AiSdk
    # Writes one assistant turn of a Chat to an IO as AI SDK UI message
    # stream events. Text and reasoning stream as they arrive, tool calls
    # and their results follow each step, and tool calls parked on an
    # approval end the turn with an approval request.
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

      def initialize(chat, io)
        @chat = chat
        @io = io
        @denied = []
        @step = false
        @active = false
        chat.after_message { |message| append(message) if @active }
      end

      # Handles one +useChat+ request end to end. Records the approval
      # decisions when the request carries them and continues the parked
      # turn, otherwise asks the last user message with its files attached.
      # Returns the final Message.
      def serve(request)
        request = Request.parse(request) if request.is_a?(String)
        request = Request.new(request) if request.is_a?(Hash)
        return ask(request.text, with: request.files) if request.approvals.empty?

        request.approvals.each { |approval| decide(approval) }
        complete(message_id: request.message_id)
      end

      # Asks +text+ and streams the response. Accepts the same keyword
      # arguments as Chat#ask. Returns the final Message.
      def ask(text, **options)
        turn { chat.ask(text, **options, &method(:receive)) }
      end

      # Continues a turn the chat already staged, such as one parked on an
      # approval, and streams the response. Pass the id of the assistant
      # message the client is showing as +message_id+ so it continues that
      # message instead of starting a new one. Returns the final Message.
      def complete(message_id: nil)
        turn(message_id) { chat.complete(&method(:receive)) }
      end

      private

      def turn(message_id = nil)
        @active = true
        emit type: 'start', messageId: message_id || "msg_#{SecureRandom.hex(12)}"
        response = yield
        request_approvals
        emit type: 'finish'
        response
      rescue StandardError => e
        emit type: 'error', errorText: e.message
        raise
      ensure
        io.write "data: [DONE]\n\n"
        @active = false
      end

      def append(message)
        message.tool_result? ? tool_output(message) : finish_step(message)
      end

      def receive(chunk)
        start_step unless @step
        reasoning(thinking_text(chunk)) if thinking_text(chunk)
        text(chunk.content.to_s) unless chunk.content.to_s.empty?
      end

      def start_step
        @step = true
        emit type: 'start-step'
      end

      def finish_step(message)
        start_step unless @step
        close_text
        close_reasoning
        message.tool_calls&.each_value do |tool_call|
          emit type: 'tool-input-available', toolCallId: tool_call.id, toolName: tool_call.name,
               input: tool_call.arguments
        end
        emit type: 'finish-step'
        @step = false
      end

      def text(delta)
        close_reasoning
        @text_id ||= open_part('text')
        emit type: 'text-delta', id: @text_id, delta: delta
      end

      def reasoning(delta)
        close_text
        @reasoning_id ||= open_part('reasoning')
        emit type: 'reasoning-delta', id: @reasoning_id, delta: delta
      end

      def open_part(kind)
        id = "#{kind}_#{SecureRandom.hex(8)}"
        emit type: "#{kind}-start", id: id
        id
      end

      def close_text
        emit type: 'text-end', id: @text_id if @text_id
        @text_id = nil
      end

      def close_reasoning
        emit type: 'reasoning-end', id: @reasoning_id if @reasoning_id
        @reasoning_id = nil
      end

      def tool_output(message)
        if @denied.include?(message.tool_call_id)
          emit type: 'tool-output-denied', toolCallId: message.tool_call_id
        else
          emit type: 'tool-output-available', toolCallId: message.tool_call_id, output: output_of(message)
        end
      end

      def output_of(message)
        JSON.parse(message.content.to_s)
      rescue JSON::ParserError
        message.content.to_s
      end

      def request_approvals
        return unless chat.respond_to?(:pending_approvals)

        chat.pending_approvals.each do |tool_call|
          id = tool_call_id(tool_call)
          emit type: 'tool-approval-request', toolCallId: id, approvalId: id
        end
      end

      def decide(approval)
        if approval.approved?
          chat.approve(approval.tool_call_id)
        else
          chat.deny(approval.tool_call_id)
          @denied << approval.tool_call_id
        end
      end

      def tool_call_id(tool_call)
        tool_call.respond_to?(:tool_call_id) ? tool_call.tool_call_id : tool_call.id
      end

      def thinking_text(chunk)
        thinking = chunk.thinking
        text = thinking.respond_to?(:text) ? thinking.text : thinking
        text.to_s.empty? ? nil : text.to_s
      end

      def emit(event)
        io.write "data: #{JSON.generate(event)}\n\n"
      end
    end
  end
end
