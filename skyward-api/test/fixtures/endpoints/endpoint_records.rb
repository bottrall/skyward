# frozen_string_literal: true

module EndpointRecords
  def keyword(name, source, type)
    Skyward::API::Routing::Router::Keyword.new(name:, source:, type:, field: nil)
  end

  def query(name, spec, **)
    field = Skyward::Core::Types::Fields.build(name, spec, description: 'A field.', **)
    Skyward::API::Routing::Router::Keyword.new(name:, source: :query, type: field.type, field:)
  end

  def endpoint(
    to,
    api:,
    verb: 'GET',
    path: ['', ''],
    keywords: [],
    providers: [],
    hooks: [],
    returns: [],
    summary: nil,
    description: nil
  )
    written = path.map { |part| part.is_a?(Symbol) ? ":#{part}" : part }.join('/')
    Skyward::API::Routing::Router::Endpoint.new(
      verb:,
      pattern: path,
      api:,
      to:,
      label: "#{api.class}##{to} (#{verb} #{written})",
      summary:,
      description:,
      keywords:,
      providers:,
      hooks:,
      returns:,
      inputs: Skyward::API::Inputs.new(keywords, request: false, providers:, hooks:, max_body_size: 10),
      serializer: Skyward::API::Serializer.new(returns, label: '')
    )
  end
end
