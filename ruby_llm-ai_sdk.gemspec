# frozen_string_literal: true

require_relative 'lib/ruby_llm/ai_sdk/version'

Gem::Specification.new do |spec|
  spec.name = 'ruby_llm-ai_sdk'
  spec.version = RubyLLM::AiSdk::VERSION
  spec.authors = ['Bruno Costanzo']
  spec.email = ['dev.bcostanzo@gmail.com']

  spec.summary = 'Stream RubyLLM chats to the AI SDK useChat hook.'
  spec.description = 'Emits the AI SDK UI message stream protocol from RubyLLM chats, so React front ends ' \
                     'built with useChat talk to a Ruby backend: text, reasoning, tool calls, approvals, ' \
                     'questions, sources and files.'
  spec.homepage = 'https://github.com/bruno-costanzo/ruby_llm-ai_sdk'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.2'

  spec.metadata = {
    'homepage_uri' => spec.homepage,
    'source_code_uri' => spec.homepage,
    'changelog_uri' => "#{spec.homepage}/blob/main/CHANGELOG.md",
    'rubygems_mfa_required' => 'true'
  }

  spec.files = Dir['lib/**/*.rb', 'LICENSE', 'README.md', 'CHANGELOG.md']
  spec.require_paths = ['lib']

  spec.add_dependency 'ruby_llm', '~> 2.2'
end
