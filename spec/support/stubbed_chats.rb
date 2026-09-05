# frozen_string_literal: true

module StubbedChats
  def chunk(content = nil, thinking: nil)
    RubyLLM::Chunk.new(role: :assistant, content: content, thinking: thinking)
  end

  def assistant(content = '', tool_calls: {})
    calls = tool_calls.to_h { |id, (name, arguments)| [id, RubyLLM::ToolCall.new(id: id, name: name, arguments: arguments)] }
    RubyLLM::Message.new(role: :assistant, content: content, tool_calls: calls)
  end

  def turn(*chunks, message)
    ->(*, **, &block) { chunks.each { |chunk| block&.call(chunk) } && message }
  end

  def stubbed_chat(*turns, tools: [])
    chat = RubyLLM.chat(model: 'gpt-4.1-mini').with_tools(*tools)
    allow(chat.instance_variable_get(:@provider)).to receive(:complete).and_invoke(*turns)
    chat
  end
end
