# frozen_string_literal: true

RSpec.describe RubyLLM::AiSdk::Request do
  def user(text)
    { 'role' => 'user', 'parts' => [{ 'type' => 'text', 'text' => text }] }
  end

  it 'parses a JSON body' do
    request = described_class.parse({ id: 'chat_1', messages: [user('Hi')] }.to_json)

    expect(request.id).to eq('chat_1')
    expect(request.text).to eq('Hi')
  end

  it 'joins the text parts of the last user message' do
    parts = [{ 'type' => 'text', 'text' => 'One' }, { 'type' => 'file', 'url' => 'x' },
             { 'type' => 'text', 'text' => 'Two' }]
    request = described_class.new('messages' => [user('Old'), { 'role' => 'user', 'parts' => parts }])

    expect(request.text).to eq("One\nTwo")
  end

  it 'has no text when the last message is not from the user' do
    request = described_class.new('messages' => [user('Hi'), { 'role' => 'assistant', 'parts' => [] }])

    expect(request.text).to be_nil
    expect(request.approvals).to be_empty
  end

  it 'reads approval decisions from the last assistant message' do
    parts = [
      { 'type' => 'tool-refund', 'toolCallId' => 'call_1', 'state' => 'approval-responded',
        'approval' => { 'id' => 'call_1', 'approved' => true } },
      { 'type' => 'tool-refund', 'toolCallId' => 'call_2', 'state' => 'approval-responded',
        'approval' => { 'id' => 'call_2', 'approved' => false } },
      { 'type' => 'tool-lookup', 'toolCallId' => 'call_3', 'state' => 'output-available' }
    ]
    request = described_class.new('messages' => [user('Refund'), { 'role' => 'assistant', 'parts' => parts }])

    expect(request.approvals.map(&:tool_call_id)).to eq(%w[call_1 call_2])
    expect(request.approvals.map(&:approved?)).to eq([true, false])
  end

  it 'tolerates an empty body' do
    request = described_class.new({})

    expect(request.text).to be_nil
    expect(request.approvals).to be_empty
  end
end
