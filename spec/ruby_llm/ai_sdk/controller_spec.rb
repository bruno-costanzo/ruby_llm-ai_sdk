# frozen_string_literal: true

require 'action_controller'
require 'ruby_llm/ai_sdk/controller'

RSpec.describe RubyLLM::AiSdk::Controller do
  let(:controller_class) do
    Class.new(ActionController::Base) do
      include RubyLLM::AiSdk::Controller
    end
  end

  it 'streams the chat with the AI SDK headers' do
    chat = stubbed_chat(turn(chunk('Hi!'), assistant('Hi!')))
    body = { messages: [{ role: 'user', parts: [{ type: 'text', text: 'Hello' }] }] }.to_json
    controller = controller_class.new
    controller.set_request!(ActionDispatch::TestRequest.create('RAW_POST_DATA' => body))
    controller.set_response!(ActionDispatch::Response.new)

    controller.stream_chat(chat)

    expect(controller.response.headers['x-vercel-ai-ui-message-stream']).to eq('v1')
    expect(controller.response.headers['content-type']).to eq('text/event-stream')
    expect(controller.response.body).to include('"type":"text-delta","id":', 'data: [DONE]')
    expect(controller.response.stream).to be_closed
  end
end
