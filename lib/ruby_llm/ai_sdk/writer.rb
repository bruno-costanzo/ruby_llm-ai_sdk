# frozen_string_literal: true

module RubyLLM
  module AiSdk
    # Writes UI message stream events to an IO and keeps track of the step
    # and the text or reasoning part that are open, so every part is closed
    # before the next one starts.
    class Writer # :nodoc:
      def initialize(io)
        @io = io
        @mutex = Mutex.new
        @step = false
        @tool_inputs = {}
      end

      def emit(event)
        write JSON.generate(event)
      end

      def done
        write '[DONE]'
      end

      # Ends the step with +events+, and opens it first when nothing streamed.
      def finish_step(events)
        start_step
        close_part
        events.each { |event| emit event }
        emit type: 'finish-step'
        @step = false
        @tool_inputs.clear
      end

      # Appends +text+ to the open part when it is of the same +kind+,
      # <tt>"text"</tt> or <tt>"reasoning"</tt>, or to a new one.
      def delta(kind, text)
        return if text.to_s.empty?

        open_part(kind) unless @kind == kind
        emit type: "#{kind}-delta", id: @part_id, delta: text
      end

      # Streams a fragment of a tool call's input. Only the first fragment
      # carries the call id; the next ones share its stream +key+, or have
      # none when they continue the latest call.
      def tool_input(key, tool_call)
        id = tool_call.id || (key ? @tool_inputs[key] : @tool_inputs.values.last)
        return unless id

        start_tool_input(key, id, tool_call.name) unless @tool_inputs.value?(id)
        fragment = tool_call.arguments
        return if !fragment.is_a?(String) || fragment.empty?

        emit type: 'tool-input-delta', toolCallId: id, inputTextDelta: fragment
      end

      def close_part
        emit type: "#{@kind}-end", id: @part_id if @kind
        @kind = nil
      end

      private

      def start_step
        return if @step

        @step = true
        emit type: 'start-step'
      end

      def open_part(kind)
        start_step
        close_part
        @kind = kind
        @part_id = "#{kind}_#{SecureRandom.hex(8)}"
        emit type: "#{kind}-start", id: @part_id
      end

      def start_tool_input(key, id, name)
        start_step
        close_part
        @tool_inputs[key] = id
        emit type: 'tool-input-start', toolCallId: id, toolName: name
      end

      # Tools that run concurrently report progress from their own threads.
      def write(data)
        @mutex.synchronize { @io.write "data: #{data}\n\n" }
      end
    end
  end
end
