class ChatsController < ApplicationController
  def create
    render json: { id: SupportAgent.create!.id }
  end
end
