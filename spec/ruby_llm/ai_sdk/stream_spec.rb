# frozen_string_literal: true

RSpec.describe RubyLLM::AiSdk::Stream do
  let(:io) { StringIO.new }

  let(:weather) do
    Class.new(RubyLLM::Tool) do
      define_method(:name) { 'weather' }
      define_method(:execute) { |city:| { city: city, celsius: 21 } }
    end
  end

  let(:refund) do
    Class.new(RubyLLM::Tool) do
      requires_approval
      define_method(:name) { 'refund' }
      define_method(:execute) { |order_id:| "refunded #{order_id}" }
    end
  end

  it 'streams a text answer as one step' do
    chat = stubbed_chat(turn(chunk('Hel'), chunk('lo'), assistant('Hello')))

    described_class.new(chat, io).ask('Hi')

    expect(types(io)).to eq(%w[start start-step text-start text-delta text-delta text-end finish-step
                               finish] + ['[DONE]'])
    expect(events(io).select { |e| e['type'] == 'text-delta' }.map { |e| e['delta'] }).to eq(%w[Hel lo])
    expect(event(io, 'start')['messageId']).to start_with('msg_')
  end

  it 'streams reasoning before text' do
    chat = stubbed_chat(turn(chunk(thinking: 'think'), chunk('Sure'), assistant('Sure')))

    described_class.new(chat, io).ask('Hi')

    expect(types(io)[1..6]).to eq(%w[start-step reasoning-start reasoning-delta reasoning-end text-start text-delta])
    expect(event(io, 'reasoning-delta')['delta']).to eq('think')
  end

  it 'streams tool calls and their results across steps' do
    call = assistant(tool_calls: { 'call_1' => ['weather', { 'city' => 'Paris' }] })
    chat = stubbed_chat(turn(call), turn(chunk('21°C'), assistant('21°C')), tools: [weather])

    described_class.new(chat, io).ask('Weather in Paris?')

    expect(types(io)).to eq(
      %w[start start-step tool-input-available finish-step tool-output-available
         start-step text-start text-delta text-end finish-step finish] + ['[DONE]']
    )
    expect(event(io,
                 'tool-input-available')).to include('toolCallId' => 'call_1', 'toolName' => 'weather',
                                                     'input' => { 'city' => 'Paris' })
    expect(event(io,
                 'tool-output-available')).to include('toolCallId' => 'call_1',
                                                      'output' => {
                                                        'city' => 'Paris', 'celsius' => 21
                                                      })
  end

  it 'ends a parked turn with an approval request' do
    call = assistant(tool_calls: { 'call_1' => ['refund', { 'order_id' => '42' }] })
    chat = stubbed_chat(turn(call), tools: [refund])

    described_class.new(chat, io).ask('Refund order 42')

    expect(types(io)).to eq(%w[start start-step tool-input-available finish-step tool-approval-request
                               finish] + ['[DONE]'])
    expect(event(io, 'tool-approval-request')).to include('toolCallId' => 'call_1', 'approvalId' => 'call_1')
    expect(chat).to be_awaiting_approval
  end

  it 'executes an approved tool call and continues' do
    call = assistant(tool_calls: { 'call_1' => ['refund', { 'order_id' => '42' }] })
    chat = stubbed_chat(turn(call), turn(chunk('Done'), assistant('Done')), tools: [refund])
    chat.ask('Refund order 42')

    described_class.new(chat, io).serve('messages' => [approval_message('call_1', true)])

    expect(types(io)).to eq(%w[start tool-output-available start-step text-start text-delta text-end finish-step
                               finish] + ['[DONE]'])
    expect(event(io, 'tool-output-available')).to include('toolCallId' => 'call_1', 'output' => 'refunded 42')
    expect(event(io, 'start')['messageId']).to eq('msg_shown')
  end

  it 'reports a denied tool call and continues' do
    call = assistant(tool_calls: { 'call_1' => ['refund', { 'order_id' => '42' }] })
    chat = stubbed_chat(turn(call), turn(chunk('Ok'), assistant('Ok')), tools: [refund])
    chat.ask('Refund order 42')

    described_class.new(chat, io).serve('messages' => [approval_message('call_1', false)])

    expect(types(io)[1]).to eq('tool-output-denied')
    expect(event(io, 'tool-output-denied')).to include('toolCallId' => 'call_1')
  end

  it 'serves a user message from a useChat body' do
    chat = stubbed_chat(turn(chunk('Hi!'), assistant('Hi!')))
    body = { messages: [{ role: 'user', parts: [{ type: 'text', text: 'Hello' }] }] }.to_json

    response = described_class.new(chat, io).serve(body)

    expect(response.content).to eq('Hi!')
    expect(chat.messages.first.content).to eq('Hello')
  end

  it 'attaches the files of a useChat message' do
    chat = stubbed_chat(turn(chunk('Read.'), assistant('Read.')))
    file = { type: 'file', mediaType: 'text/plain', filename: 'note.txt',
             url: "data:text/plain;base64,#{Base64.strict_encode64('hi')}" }
    body = { messages: [{ role: 'user', parts: [{ type: 'text', text: 'Read this' }, file] }] }.to_json

    described_class.new(chat, io).serve(body)

    expect(chat.messages.first.attachments.map(&:filename)).to eq(['note.txt'])
  end

  it 'emits an error event, terminates the stream and re-raises' do
    chat = stubbed_chat(->(*, **) { raise RubyLLM::Error, 'boom' })

    expect { described_class.new(chat, io).ask('Hi') }.to raise_error(RubyLLM::Error, 'boom')
    expect(types(io)).to eq(%w[start error] + ['[DONE]'])
  end

  def approval_message(tool_call_id, approved)
    part = { 'type' => 'tool-refund', 'toolCallId' => tool_call_id, 'state' => 'approval-responded',
             'approval' => { 'id' => tool_call_id, 'approved' => approved } }
    { 'id' => 'msg_shown', 'role' => 'assistant', 'parts' => [part] }
  end
end
