# frozen_string_literal: true

D = Steep::Diagnostic #: singleton(Steep::Diagnostic)

GEMS = {
  core: { dir: 'skyward-core', depends_on: [] },
  api: { dir: 'skyward-api', depends_on: %i[core] },
  orm: { dir: 'skyward-orm', depends_on: %i[core] },
  skyward: { dir: 'skyward', depends_on: %i[core api orm] }
}.freeze

GEMS.each do |name, gem|
  target name do
    unreferenced!

    signature "#{gem.fetch(:dir)}/sig/generated", "#{gem.fetch(:dir)}/sig/manual", "#{gem.fetch(:dir)}/sig/_private"
    library(*gem.fetch(:depends_on).map { |part| GEMS.fetch(part).fetch(:dir) })

    check "#{gem.fetch(:dir)}/lib"

    collection_config 'rbs_collection.yaml'

    configure_code_diagnostics(D::Ruby.all_error)
  end
end

{ todos: 'examples/todos', todos_postgres: 'examples/todos_postgres', benchmarks: 'benchmarks' }.each do |name, dir|
  target name do
    unreferenced!

    signature "#{dir}/sig/generated", "#{dir}/sig/manual", "#{dir}/sig/_private"

    check "#{dir}/*.rb", "#{dir}/lib", "#{dir}/modules"

    library 'skyward-core', 'skyward-api', 'skyward-orm'
    collection_config 'rbs_collection.yaml'

    configure_code_diagnostics(D::Ruby.all_error)
  end
end

{ orm_writes: %w[skyward-orm writes], api_middleware: %w[skyward-api middleware] }.each do |name, (gem, fixtures)|
  target name do
    unreferenced!

    signature "#{gem}/test/fixtures/#{fixtures}/sig"

    check "#{gem}/test/fixtures/#{fixtures}"

    library 'skyward-core', gem
    collection_config 'rbs_collection.yaml'

    configure_code_diagnostics(D::Ruby.all_error)
  end
end
