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

  it 'decodes data URL files and passes hosted files through' do
    encoded = Base64.strict_encode64('hello')
    parts = [{ 'type' => 'text', 'text' => 'Read this' },
             { 'type' => 'file', 'mediaType' => 'text/plain', 'filename' => 'note.txt',
               'url' => "data:text/plain;base64,#{encoded}" },
             { 'type' => 'file', 'mediaType' => 'image/png', 'url' => 'https://example.com/a.png' }]
    request = described_class.new('messages' => [{ 'role' => 'user', 'parts' => parts }])

    decoded, hosted = request.files
    expect(decoded).to be_a(RubyLLM::Attachment)
    expect(decoded.filename).to eq('note.txt')
    expect(decoded.source.read).to eq('hello')
    expect(hosted).to eq('https://example.com/a.png')
  end

  it 'refuses file URLs RubyLLM would read from the server' do
    ['/etc/passwd', 'file:///etc/passwd', nil].each do |url|
      parts = [{ 'type' => 'file', 'url' => url }]
      request = described_class.new('messages' => [{ 'role' => 'user', 'parts' => parts }])

      expect { request.files }.to raise_error(ArgumentError, /http, https or base64/)
    end
  end

  it 'reads the answers to questions' do
    request = described_class.new('answers' => [{ 'id' => 'q1', 'value' => 'window' },
                                                { 'id' => 'q2', 'declined' => true, 'note' => 'No idea' }])

    expect(request.answers.map(&:question_id)).to eq(%w[q1 q2])
    expect(request.answers.map(&:declined?)).to eq([false, true])
    expect(request.answers.last.note).to eq('No idea')
  end

  it 'has no files when the last message is not from the user' do
    request = described_class.new('messages' => [{ 'role' => 'assistant',
                                                   'parts' => [{ 'type' => 'file', 'url' => 'x' }] }])

    expect(request.files).to be_empty
  end

  it 'tolerates an empty body' do
    request = described_class.new({})

    expect(request.text).to be_nil
    expect(request.approvals).to be_empty
  end
end
