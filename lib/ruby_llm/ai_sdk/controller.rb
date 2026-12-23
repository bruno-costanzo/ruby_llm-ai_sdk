# frozen_string_literal: true

require 'active_support/concern'
require 'action_controller'

module RubyLLM
  module AiSdk
    # Streams a chat turn from a Rails controller action in the format
    # +useChat+ expects. Including it also includes ActionController::Live.
    #
    #   class MessagesController < ApplicationController
    #     include RubyLLM::AiSdk::Controller
    #
    #     def create
    #       stream_chat SupportAgent.find(params[:chat_id])
    #     end
    #   end
    #
    module Controller
      extend ActiveSupport::Concern

      included { include ActionController::Live }

      # Streams one turn of +chat+ driven by +body+, the JSON +useChat+
      # posted, and closes the response stream when the turn ends. Pass
      # +metadata:+ to attach metadata to the message, as Stream.new does.
      def stream_chat(chat, body = request.raw_post, metadata: nil)
        HEADERS.each { |name, value| response.headers[name] = value }
        Stream.new(chat, response.stream, metadata: metadata).serve(body)
      ensure
        response.stream.close
      end
    end
  end
end
