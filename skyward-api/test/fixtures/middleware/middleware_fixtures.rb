# frozen_string_literal: true

module MiddlewareFixtures
  class RateLimit
    def initialize(app, limit:)
      @app = app
      @limit = limit
    end

    def call(env) = @app.call({ **env, 'rate_limit' => @limit })
  end

  class Tag
    def initialize(app, name, &value)
      @app = app
      @name = name
      @value = value
    end

    def call(env) = @app.call({ **env, @name => @value&.call })
  end

  module Uses
    def typed_keywords(builder) = builder.use(RateLimit, limit: 10)

    def built_by_a_block(builder) = builder.use { |next_app| RateLimit.new(next_app, limit: 10) }

    def typed_block(builder) = builder.use(Tag, 'region') { 'eu' }
  end
end
