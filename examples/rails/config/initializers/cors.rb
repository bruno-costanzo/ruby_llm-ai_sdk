Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins %r{\Ahttp://localhost:\d+\z}
    resource "*", headers: :any, methods: %i[get post options], expose: %w[x-vercel-ai-ui-message-stream]
  end
end
