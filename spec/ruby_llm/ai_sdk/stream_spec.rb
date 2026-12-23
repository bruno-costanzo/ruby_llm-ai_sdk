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

  let(:seat) do
    Class.new(RubyLLM::Tool) do
      define_method(:name) { 'seat' }
      define_method(:execute) { "Booked #{ask('Window or aisle?', choices: { w: 'Window', a: 'Aisle' }).inspect}" }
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
    id = chat.messages[1].tool_calls.first.id
    expect(event(io, 'tool-input-available')).to include('toolCallId' => id, 'toolName' => 'weather',
                                                         'input' => { 'city' => 'Paris' })
    expect(event(io, 'tool-output-available')).to include('toolCallId' => id,
                                                          'output' => { 'city' => 'Paris', 'celsius' => 21 })
  end

  it 'streams the input of a tool call as the model writes it' do
    call = assistant(tool_calls: { 'call_1' => ['weather', { 'city' => 'Paris' }] })
    fragments = [tool_chunk(0, id: 'call_1', name: 'weather'), tool_chunk(0, arguments: '{"city":'),
                 tool_chunk(0, arguments: '"Paris"}')]
    chat = stubbed_chat(turn(chunk('Let me see'), *fragments, call), turn(assistant('21°C')), tools: [weather])

    described_class.new(chat, io).ask('Weather in Paris?')

    expect(types(io)[4..9]).to eq(%w[text-end tool-input-start tool-input-delta tool-input-delta
                                     tool-input-available finish-step])
    expect(events(io).filter_map { |e| e['inputTextDelta'] if e.is_a?(Hash) }.join).to eq('{"city":"Paris"}')
    expect(events(io)[5..8].map { |e| e['toolCallId'] }.uniq.size).to eq(1)
  end

  it 'keeps the inputs of parallel tool calls apart' do
    fragments = [tool_chunk(0, id: 'call_1', name: 'weather'), tool_chunk(1, id: 'call_2', name: 'weather'),
                 tool_chunk(0, arguments: '{"a":1}'), tool_chunk(1, arguments: '{"b":2}')]
    chat = stubbed_chat(turn(*fragments, assistant('Done')))

    described_class.new(chat, io).ask('Hi')

    starts, deltas = %w[tool-input-start tool-input-delta].map do |type|
      events(io).select { |e| e['type'] == type }.map { |e| e['toolCallId'] }
    end
    expect(starts.uniq.size).to eq(2)
    expect(deltas).to eq(starts)
  end

  it 'reports a failed tool as an error' do
    failing = Class.new(RubyLLM::Tool) do
      define_method(:name) { 'failing' }
      define_method(:execute) { { error: 'No such city' } }
    end
    call = assistant(tool_calls: { 'call_1' => ['failing', {}] })
    chat = stubbed_chat(turn(call), turn(assistant('Sorry')), tools: [failing])

    described_class.new(chat, io).ask('Hi')

    expect(event(io, 'tool-output-error')['errorText']).to eq('No such city')
  end

  it 'streams the progress a tool reports and the files it returns' do
    chart = Class.new(RubyLLM::Tool) do
      define_method(:name) { 'chart' }
      define_method(:execute) do
        progress('Drawing', value: 1, total: 2)
        ['Done', RubyLLM::Attachment.new(StringIO.new('png'), filename: 'chart.png', mime_type: 'image/png')]
      end
    end
    call = assistant(tool_calls: { 'call_1' => ['chart', {}] })
    chat = stubbed_chat(turn(call), turn(assistant('Here')), tools: [chart])

    described_class.new(chat, io).ask('Draw')

    expect(event(io, 'data-tool-progress')['data']).to include('value' => 1, 'total' => 2, 'message' => 'Drawing')
    expect(event(io, 'file')).to include('url' => "data:image/png;base64,#{Base64.strict_encode64('png')}",
                                         'mediaType' => 'image/png', 'filename' => 'chart.png')
  end

  it 'ends a parked turn with an approval request' do
    chat = stubbed_chat(turn(refund_call), tools: [refund])

    described_class.new(chat, io).ask('Refund order 42')

    expect(types(io)).to eq(%w[start start-step tool-input-available finish-step tool-approval-request
                               finish] + ['[DONE]'])
    id = chat.pending_questions.first.id
    expect(event(io, 'tool-approval-request')).to include('toolCallId' => id, 'approvalId' => id)
  end

  it 'executes an approved tool call and continues' do
    chat = stubbed_chat(turn(refund_call), turn(chunk('Done'), assistant('Done')), tools: [refund])
    chat.ask('Refund order 42')
    id = chat.pending_questions.first.id

    described_class.new(chat, io).serve('messages' => [approval_message(id, true)])

    expect(types(io)).to eq(%w[start tool-output-available start-step text-start text-delta text-end finish-step
                               finish] + ['[DONE]'])
    expect(event(io, 'tool-output-available')).to include('toolCallId' => id, 'output' => 'refunded 42')
    expect(event(io, 'start')['messageId']).to eq('msg_shown')
  end

  it 'reports a denied tool call, tells the model why and continues' do
    chat = stubbed_chat(turn(refund_call), turn(chunk('Ok'), assistant('Ok')), tools: [refund])
    chat.ask('Refund order 42')
    id = chat.pending_questions.first.id

    described_class.new(chat, io).serve('messages' => [approval_message(id, false, reason: 'Already shipped')])

    expect(types(io)[1]).to eq('tool-output-denied')
    expect(event(io, 'tool-output-denied')).to include('toolCallId' => id)
    expect(chat.messages[2].content).to include('Already shipped')
  end

  it 'keeps the first decision when an approval arrives twice' do
    chat = stubbed_chat(turn(refund_call), turn(assistant('Done')), tools: [refund])
    chat.ask('Refund order 42')
    question = chat.pending_questions.first
    question.approve

    described_class.new(chat, io).serve('messages' => [approval_message(question.id, false)])

    expect(event(io, 'tool-output-available')['output']).to eq('refunded 42')
  end

  it 'ends a turn that waits for an answer with the question' do
    chat = stubbed_chat(turn(seat_call), tools: [seat])

    described_class.new(chat, io).ask('Book a seat')

    question = chat.pending_questions.first
    expect(event(io, 'data-question')).to include('id' => question.id)
    expect(event(io, 'data-question')['data']).to include('message' => 'Window or aisle?',
                                                          'toolCallId' => question.tool_call.id)
    expect(event(io, 'data-question').dig('data', 'fields', 0, 'choices'))
      .to eq([{ 'value' => 'w', 'title' => 'Window' }, { 'value' => 'a', 'title' => 'Aisle' }])
  end

  it 'continues with the answer to a question' do
    chat = stubbed_chat(turn(seat_call), turn(assistant('Booked')), tools: [seat])
    chat.ask('Book a seat')

    described_class.new(chat, io).serve('messages' => [{ 'id' => 'msg_shown', 'role' => 'assistant' }],
                                        'answers' => [{ 'id' => chat.pending_questions.first.id, 'value' => 'w' }])

    expect(event(io, 'tool-output-available')['output']).to eq('Booked "w"')
  end

  it 'continues with a declined question' do
    chat = stubbed_chat(turn(seat_call), turn(assistant('Booked')), tools: [seat])
    chat.ask('Book a seat')

    described_class.new(chat, io).serve('messages' => [{ 'role' => 'assistant' }],
                                        'answers' => [{ 'id' => chat.pending_questions.first.id, 'declined' => true,
                                                        'note' => 'No idea' }])

    expect(event(io, 'tool-output-available')['output']).to include('Booked nil', 'No idea')
  end

  it 'reports an answer the question does not take as an error' do
    chat = stubbed_chat(turn(seat_call), tools: [seat])
    chat.ask('Book a seat')
    body = { 'messages' => [{ 'role' => 'assistant' }],
             'answers' => [{ 'id' => chat.pending_questions.first.id, 'value' => 'roof' }] }

    expect { described_class.new(chat, io).serve(body) }.to raise_error(ArgumentError)
    expect(event(io, 'error')['errorText']).to include('"roof" is not one of the choices')
  end

  it 'reports the tasks a turn waits on' do
    signature = Class.new(RubyLLM::Tool) do
      define_method(:name) { 'signature' }
      define_method(:execute) { RubyLLM::Task.new(status_message: 'Sent', poll_interval: 5) }
    end
    chat = stubbed_chat(turn(assistant(tool_calls: { 'call_1' => ['signature', {}] })), tools: [signature])

    described_class.new(chat, io).ask('Sign it')

    expect(event(io, 'data-task')['data']).to include('status' => 'working', 'message' => 'Sent', 'pollInterval' => 5)
  end

  it 'sends the pages and documents behind an answer once' do
    citations = [RubyLLM::Citation.new(url: 'https://ruby-lang.org', title: 'Ruby'),
                 RubyLLM::Citation.new(url: 'https://ruby-lang.org', title: 'Ruby'),
                 RubyLLM::Citation.new(url: 'javascript:alert(1)'),
                 RubyLLM::Citation.new(title: 'facts.pdf', cited_text: 'Matz', start_page: 2)]
    chat = stubbed_chat(turn(assistant('Matz', citations: citations)))

    described_class.new(chat, io).ask('Who made Ruby?')

    expect(types(io)).to eq(%w[start start-step source-url source-document finish-step finish] + ['[DONE]'])
    expect(event(io, 'source-url')).to include('url' => 'https://ruby-lang.org', 'title' => 'Ruby')
    expect(event(io, 'source-document')).to include('title' => 'facts.pdf', 'mediaType' => 'application/pdf')
    expect(event(io, 'source-document').dig('providerMetadata', 'rubyllm', 'cited_text')).to eq('Matz')
  end

  it 'joins the call and the result of a tool the provider ran' do
    calls = [RubyLLM::ServerToolCall.new(type: 'server_tool_use', id: 'srv_1', name: 'web_search',
                                         input: { 'query' => 'ruby' }, raw: {}),
             RubyLLM::ServerToolCall.new(type: 'web_search_tool_result', id: 'srv_1', result: ['page'], raw: {}),
             RubyLLM::ServerToolCall.new(type: 'compaction', id: 'cmp_1', result: 'opaque', raw: {})]
    chat = stubbed_chat(turn(assistant('Found', server_tool_calls: calls)))

    described_class.new(chat, io).ask('Search')

    expect(types(io)[2..3]).to eq(%w[tool-input-available tool-output-available])
    expect(event(io, 'tool-input-available')).to include('toolCallId' => 'srv_1', 'toolName' => 'web_search',
                                                         'input' => { 'query' => 'ruby' }, 'providerExecuted' => true)
    expect(event(io, 'tool-output-available')).to include('toolCallId' => 'srv_1', 'output' => ['page'])
  end

  it 'reports a queued message that joins the turn' do
    call = assistant(tool_calls: { 'call_1' => ['weather', { 'city' => 'Paris' }] })
    chat = stubbed_chat(turn(-> { chat.queue('In Fahrenheit') }, call), turn(assistant('70°F')), tools: [weather])

    described_class.new(chat, io).ask('Weather in Paris?')

    expect(types(io)).to eq(%w[start start-step tool-input-available finish-step tool-output-available
                               data-queued-message start-step finish-step finish] + ['[DONE]'])
    expect(event(io, 'data-queued-message').dig('data', 'text')).to eq('In Fahrenheit')
  end

  it 'ends a cancelled turn with an abort' do
    chat = stubbed_chat(turn(chunk('Hel'), -> { chat.cancel }, chunk('lo'), assistant('Hello')))

    expect(described_class.new(chat, io).ask('Hi')).to be_nil
    expect(types(io)).to eq(%w[start start-step text-start text-delta text-end finish-step abort] + ['[DONE]'])
  end

  it 'finishes with the reason and the metadata of the answer' do
    chat = stubbed_chat(turn(assistant('Hel', finish_reason: :max_tokens, output_tokens: 3)))

    described_class.new(chat, io, metadata: ->(message) { { tokens: message.tokens.output } }).ask('Hi')

    expect(event(io, 'finish')).to include('finishReason' => 'length', 'messageMetadata' => { 'tokens' => 3 })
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

  it 'reports a file it refuses as an error' do
    chat = stubbed_chat(turn(assistant('Read.')))
    file = { 'type' => 'file', 'url' => '/etc/passwd' }

    expect { described_class.new(chat, io).serve('messages' => [{ 'role' => 'user', 'parts' => [file] }]) }
      .to raise_error(ArgumentError)
    expect(types(io)).to eq(%w[start error] + ['[DONE]'])
    expect(chat.messages).to be_empty
  end

  it 'emits an error event, terminates the stream and re-raises' do
    chat = stubbed_chat(->(*, **) { raise RubyLLM::Error, 'boom' })

    expect { described_class.new(chat, io).ask('Hi') }.to raise_error(RubyLLM::Error, 'boom')
    expect(types(io)).to eq(%w[start error] + ['[DONE]'])
  end

  def refund_call
    assistant(tool_calls: { 'call_1' => ['refund', { 'order_id' => '42' }] })
  end

  def seat_call
    assistant(tool_calls: { 'call_1' => ['seat', {}] })
  end

  def approval_message(tool_call_id, approved, reason: nil)
    part = { 'type' => 'tool-refund', 'toolCallId' => tool_call_id, 'state' => 'approval-responded',
             'approval' => { 'id' => tool_call_id, 'approved' => approved, 'reason' => reason } }
    { 'id' => 'msg_shown', 'role' => 'assistant', 'parts' => [part] }
  end
end
