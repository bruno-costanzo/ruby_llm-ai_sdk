# frozen_string_literal: true

module RubyLLM
  module AiSdk
    # The body +useChat+ posts on every turn: the chat id and the full list
    # of UI messages. A Request reads what the server acts on: the last
    # user message, the approval decisions on the last assistant message,
    # and the answers to the questions tools ask.
    #
    #   request = RubyLLM::AiSdk::Request.parse(request.raw_post)
    #   request.text      # => "Refund order 42"
    #   request.approvals # => []
    #
    class Request
      DATA_URL = /\Adata:[^,]*;base64,(?<data>.*)\z/m # :nodoc:

      # One decision on a tool call that required approval, with the
      # +reason+ the person gave, if any.
      Approval = Struct.new(:tool_call_id, :approved, :reason, keyword_init: true) do
        # Returns whether the person approved the tool call.
        def approved?
          approved == true
        end
      end

      # One answer to a question a tool asked: its +value+, or a decline
      # with an optional +note+.
      Answer = Struct.new(:question_id, :value, :declined, :note, keyword_init: true) do
        # Returns whether the person declined to answer.
        def declined?
          declined == true
        end
      end

      # The chat id +useChat+ was created with.
      attr_reader :id

      # The UI messages as posted, an array of Hashes.
      attr_reader :messages

      # Returns the Answer objects the client sent in the body's +answers+,
      # an empty array when there are none.
      #
      #   sendMessage(undefined, { body: { answers: [{ id: question.id, value: "window" }] } })
      #
      attr_reader :answers

      # Returns a Request for +body+, as a JSON String or a parsed Hash.
      def self.parse(body)
        new(body.is_a?(String) ? JSON.parse(body) : body)
      end

      def initialize(body)
        @id = body['id']
        @messages = body.fetch('messages', [])
        @answers = body.fetch('answers', []).map do |answer|
          Answer.new(question_id: answer['id'], value: answer['value'], declined: answer['declined'],
                     note: answer['note'])
        end
      end

      # Returns the id of the last message, or +nil+ when there is none.
      def message_id
        last_message['id']
      end

      # Returns whether the last message comes from the user.
      def user_message?
        last_message['role'] == 'user'
      end

      # Returns the text of the last message when it comes from the user,
      # with its text parts joined by newlines, or +nil+ otherwise.
      def text
        parts('type' => 'text').map { |part| part['text'] }.join("\n") if user_message?
      end

      # Returns the files attached to the last user message as sources
      # Chat#ask accepts with +with:+. Hosted files come through as their
      # URL; data URLs are decoded into an Attachment with the file's name
      # and type. Raises ArgumentError for any other URL, which RubyLLM
      # would read as a path on the server.
      def files
        user_message? ? parts('type' => 'file').map { |part| file_source(part) } : []
      end

      # Returns the Approval decisions recorded on the last assistant
      # message, an empty array when there are none.
      def approvals
        return [] unless last_message['role'] == 'assistant'

        parts('state' => 'approval-responded').map do |part|
          Approval.new(tool_call_id: part['toolCallId'], approved: part.dig('approval', 'approved'),
                       reason: part.dig('approval', 'reason'))
        end
      end

      private

      def file_source(part)
        url = part['url'].to_s
        return url if url.match?(Parts::WEB_URL)

        match = DATA_URL.match(url)
        raise ArgumentError, 'A file needs an http, https or base64 data URL.' unless match

        content = StringIO.new(match[:data].unpack1('m'))
        Attachment.new(content, filename: part['filename'], mime_type: part['mediaType'])
      end

      def last_message
        messages.last || {}
      end

      def parts(attributes)
        last_message.fetch('parts', []).select { |part| part >= attributes }
      end
    end
  end
end
