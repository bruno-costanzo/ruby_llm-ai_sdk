# frozen_string_literal: true

module RubyLLM
  module AiSdk
    # Builds UI message stream events from RubyLLM objects.
    module Parts # :nodoc:
      WEB_URL = %r{\Ahttps?://}i

      FINISH_REASONS = {
        stop: 'stop',
        halted: 'stop',
        max_tokens: 'length',
        content_filter: 'content-filter'
      }.freeze

      module_function

      # What follows the text of an assistant message.
      def step(message)
        message.tool_calls.map { |call| tool_call(call) } + server_tools(message) + files(message) + sources(message)
      end

      def tool_call(call)
        { type: 'tool-input-available', toolCallId: call.id, toolName: call.name, input: call.arguments,
          providerExecuted: call.remote? || nil }.compact
      end

      def tool_result(message)
        error = message.tool_error_message
        return { type: 'tool-output-error', toolCallId: message.tool_call_id, errorText: error.to_s } if error

        { type: 'tool-output-available', toolCallId: message.tool_call_id, output: parsed(message.content.to_s) }
      end

      # The tools the provider ran. Some providers report a call and its
      # result as two entries with the same id, others as one entry.
      # Compaction entries are bookkeeping, not tools.
      def server_tools(message)
        calls = message.server_tool_calls.reject { |call| call.type == 'compaction' }
        calls.group_by { |call| call.id || "server_#{SecureRandom.hex(8)}" }
             .flat_map { |id, entries| server_tool(id, entries) }
      end

      def server_tool(id, entries)
        name = entries.filter_map(&:name).first || entries.first.type
        call = { toolCallId: id, providerExecuted: true }
        [{ type: 'tool-input-available', toolName: name, input: parsed(entries.filter_map(&:input).first), **call },
         { type: 'tool-output-available', output: server_tool_output(entries), **call }]
      end

      # A generated image already travels as a file.
      def server_tool_output(entries)
        entries.reject { |call| call.type == 'image_generation_call' }.filter_map(&:result).last
      end

      # Files a provider stores have no content to send.
      def files(message)
        message.attachments.reject { |file| file.source.is_a?(UploadedFile) }.map do |file|
          { type: 'file', url: file_url(file), mediaType: file.mime_type, filename: file.filename }.compact
        end
      end

      def file_url(file)
        return file.source.to_s if file.source.is_a?(URI)

        "data:#{file.mime_type};base64,#{[file.content].pack('m0')}"
      end

      # The pages and documents behind an answer: what it cites first, then
      # what a hosted search found, each page once.
      def sources(message)
        pages, documents = message.citations.partition(&:url)
        pages = (pages + message.web_sources).uniq(&:url).select { |page| page.url.match?(WEB_URL) }
        pages.map { |page| page_source(page) } + documents.map { |citation| document_source(citation) }
      end

      def page_source(page)
        { type: 'source-url', sourceId: source_id, url: page.url, title: page.title }.compact
      end

      def document_source(citation)
        { type: 'source-document', sourceId: source_id,
          mediaType: citation.start_page ? 'application/pdf' : 'text/plain',
          title: citation.title || citation.source_id || 'Document',
          providerMetadata: { rubyllm: citation.to_h } }
      end

      def source_id
        "source_#{SecureRandom.hex(8)}"
      end

      def question(question)
        call_id = question.tool_call.id
        return { type: 'tool-approval-request', toolCallId: call_id, approvalId: call_id } if question.approval?

        data 'question', question.id, toolCallId: call_id, message: question.message, url: question.url,
                                      fields: question.fields.map { |field| field(field) }
      end

      def field(field)
        choices = field.choice_titles&.map { |value, title| { value: value, title: title } }
        { name: field.name, type: field.type, title: field.title, description: field.description,
          required: field.required?, choices: choices, default: field.default }.compact
      end

      def task(task)
        data 'task', task.tool_call.id, status: task.status, message: task.status_message,
                                        pollInterval: task.poll_interval
      end

      def progress(call, progress)
        data 'tool-progress', call.id, value: progress.value, total: progress.total, message: progress.message
      end

      def queued_message(message)
        data 'queued-message', SecureRandom.uuid, text: message.content
      end

      def finish(message, metadata)
        { type: 'finish', finishReason: finish_reason(message), messageMetadata: metadata }.compact
      end

      def finish_reason(message)
        return unless message&.finish_reason
        return 'tool-calls' if message.tool_call_stop?

        FINISH_REASONS.fetch(message.finish_reason, 'other')
      end

      def data(name, id, **fields)
        { type: "data-#{name}", id: id, data: { id: id, **fields }.compact }
      end

      def parsed(value)
        value.is_a?(String) ? JSON.parse(value) : value
      rescue JSON::ParserError
        value
      end
    end
  end
end
