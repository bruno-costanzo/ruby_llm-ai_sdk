# frozen_string_literal: true

module RubyLLM
  module AiSdk
    # The body +useChat+ posts on every turn: the chat id and the full list
    # of UI messages. A Request reads the two things the server acts on,
    # the last user message and the approval decisions on the last
    # assistant message.
    #
    #   request = RubyLLM::AiSdk::Request.parse(request.raw_post)
    #   request.text      # => "Refund order 42"
    #   request.approvals # => []
    #
    class Request
      WEB_URL = %r{\Ahttps?://}i # :nodoc:
      DATA_URL = /\Adata:[^,]*;base64,(?<data>.*)\z/m # :nodoc:

      # One decision on a tool call that required approval.
      Approval = Struct.new(:tool_call_id, :approved, keyword_init: true) do
        # Returns whether the person approved the tool call.
        def approved?
          approved == true
        end
      end

      # The chat id +useChat+ was created with.
      attr_reader :id

      # The UI messages as posted, an array of Hashes.
      attr_reader :messages

      # Returns a Request parsed from a JSON +body+.
      def self.parse(body)
        new(JSON.parse(body))
      end

      def initialize(body)
        @id = body['id']
        @messages = body.fetch('messages', [])
      end

      # Returns the id of the last message, or +nil+ when there is none.
      def message_id
        last_message&.fetch('id', nil)
      end

      # Returns the text of the last message when it comes from the user,
      # with its text parts joined by newlines, or +nil+ otherwise.
      def text
        return unless last_message&.fetch('role', nil) == 'user'

        parts_of_type('text').map { |part| part['text'] }.join("\n")
      end

      # Returns the files attached to the last user message as sources
      # Chat#ask accepts with +with:+. Hosted files come through as their
      # URL; data URLs are decoded into an Attachment with the file's name.
      # Raises ArgumentError for any other URL, which RubyLLM would read as
      # a path on the server.
      def files
        return [] unless last_message&.fetch('role', nil) == 'user'

        parts_of_type('file').map { |part| file_source(part) }
      end

      # Returns the Approval decisions recorded on the last assistant
      # message, an empty array when there are none.
      def approvals
        return [] unless last_message&.fetch('role', nil) == 'assistant'

        parts_where('state' => 'approval-responded').map do |part|
          Approval.new(tool_call_id: part['toolCallId'], approved: part.dig('approval', 'approved'))
        end
      end

      private

      def file_source(part)
        url = part['url'].to_s
        return url if url.match?(WEB_URL)

        match = DATA_URL.match(url)
        raise ArgumentError, 'A file needs an http, https or base64 data URL.' unless match

        RubyLLM::Attachment.new(StringIO.new(Base64.decode64(match[:data])), filename: part['filename'])
      end

      def last_message
        messages.last
      end

      def parts_of_type(type)
        parts_where('type' => type)
      end

      def parts_where(attributes)
        last_message.fetch('parts', []).select { |part| attributes.all? { |key, value| part[key] == value } }
      end
    end
  end
end
