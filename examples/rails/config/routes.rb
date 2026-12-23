Rails.application.routes.draw do
  resources :chats, only: :create do
    resources :messages, only: :create
  end
end
