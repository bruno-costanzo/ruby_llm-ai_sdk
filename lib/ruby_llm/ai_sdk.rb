# frozen_string_literal: true

require 'json'
require 'securerandom'
require 'stringio'
require 'ruby_llm'
require_relative 'ai_sdk/version'
require_relative 'ai_sdk/parts'
require_relative 'ai_sdk/request'
require_relative 'ai_sdk/writer'
require_relative 'ai_sdk/stream'

module RubyLLM
  # Streams RubyLLM chats in the AI SDK UI message stream protocol, so a
  # front end built on the AI SDK's +useChat+ hook can talk to a Ruby
  # backend: text, reasoning, tool calls, approvals, questions, sources, and
  # files.
  #
  #   RubyLLM::AiSdk::Stream.new(chat, io).ask "What is the weather in Paris?"
  #
  module AiSdk
    autoload :Controller, 'ruby_llm/ai_sdk/controller'

    # The response headers the AI SDK expects on a UI message stream.
    HEADERS = {
      'content-type' => 'text/event-stream',
      'cache-control' => 'no-cache',
      'connection' => 'keep-alive',
      'x-vercel-ai-ui-message-stream' => 'v1',
      'x-accel-buffering' => 'no'
    }.freeze
  end
end
