Rails.application.routes.draw do
  resources :chats, only: %i[create show] do
    resources :messages, only: :create
  end
end
