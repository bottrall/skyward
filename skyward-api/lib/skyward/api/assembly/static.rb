# frozen_string_literal: true

require 'time'

class Skyward::API::Assembly::Static
  TYPES = {
    '.avif' => 'image/avif',
    '.css' => 'text/css',
    '.csv' => 'text/csv',
    '.gif' => 'image/gif',
    '.htm' => 'text/html',
    '.html' => 'text/html',
    '.ico' => 'image/vnd.microsoft.icon',
    '.jpeg' => 'image/jpeg',
    '.jpg' => 'image/jpeg',
    '.js' => 'text/javascript',
    '.json' => 'application/json',
    '.map' => 'application/json',
    '.mjs' => 'text/javascript',
    '.pdf' => 'application/pdf',
    '.png' => 'image/png',
    '.svg' => 'image/svg+xml',
    '.txt' => 'text/plain',
    '.wasm' => 'application/wasm',
    '.webmanifest' => 'application/manifest+json',
    '.webp' => 'image/webp',
    '.woff' => 'font/woff',
    '.woff2' => 'font/woff2',
    '.xml' => 'application/xml'
  }.freeze #: Hash[String, String]

  # @rbs @statics: Array[Skyward::API::Assembly::Builder::Static]

  # @rbs statics: Array[Skyward::API::Assembly::Builder::Static]
  # @rbs return: void
  def initialize(statics)
    @statics = statics.map do |static|
      static.with(
        prefix: static.prefix.delete_suffix('/'),
        fallback_except: static.fallback_except&.map { |prefix| prefix.delete_suffix('/') }
      )
    end
  end

  # @rbs env: Hash[String, untyped]
  # @rbs return: Skyward::API::Assembly::Dispatcher::response?
  def call(env)
    return unless %w[GET HEAD].include?(env['REQUEST_METHOD'])

    path = env['PATH_INFO']
    match = match(path) || fallback(path)
    return unless match

    static, file = match
    serve(file, static.immutable ? 'public, max-age=31536000, immutable' : 'no-cache', env)
  end

  # @rbs path: String
  # @rbs return: String?
  def file(path) = match(path)&.last

  private

  # @rbs path: String
  # @rbs return: [Skyward::API::Assembly::Builder::Static, String]?
  def match(path)
    @statics.lazy.filter_map do |static|
      file = find(static, path)
      next unless file

      [static, file] #: [Skyward::API::Assembly::Builder::Static, String]
    end.first
  end

  # @rbs static: Skyward::API::Assembly::Builder::Static
  # @rbs path: String
  # @rbs return: String?
  def find(static, path)
    return unless under?(path, static.prefix)

    rest = path.delete_prefix(static.prefix)
    rest = "#{rest}index.html" if rest.empty? || rest.end_with?('/')
    names = rest.split('/').map { |segment| Skyward::API::Routing::PercentEncoding.decode(segment) }
    return if names.any? { |name| name == '..' || name.include?('/') || name.include?("\0") }

    file = File.join(static.from, *names)
    file if File.file?(file)
  end

  # @rbs path: String
  # @rbs return: [Skyward::API::Assembly::Builder::Static, String]?
  def fallback(path)
    static = @statics.find { |candidate| falls_back?(candidate, path) }
    [static.with(immutable: false), File.join(static.from, 'index.html')] if static
  end

  # @rbs static: Skyward::API::Assembly::Builder::Static
  # @rbs path: String
  # @rbs return: bool
  def falls_back?(static, path)
    except = static.fallback_except
    return false unless except && under?(path, static.prefix)

    except.none? { |prefix| under?(path, prefix) }
  end

  # @rbs path: String
  # @rbs prefix: String
  # @rbs return: bool
  def under?(path, prefix) = path == prefix || path.start_with?("#{prefix}/")

  # @rbs file: String
  # @rbs cache_control: String
  # @rbs env: Hash[String, untyped]
  # @rbs return: Skyward::API::Assembly::Dispatcher::response
  def serve(file, cache_control, env)
    stat = File.stat(file)
    etag = etag(stat)
    validators = { 'last-modified' => stat.mtime.httpdate, 'etag' => etag, 'cache-control' => cache_control }
    return [304, validators, []] if fresh?(env, etag, stat.mtime)

    type = TYPES.fetch(File.extname(file).downcase(:ascii), 'application/octet-stream')
    headers = { 'content-type' => type, 'content-length' => stat.size.to_s, **validators }
    [200, headers, [File.binread(file)]]
  end

  # @rbs stat: File::Stat
  # @rbs return: String
  def etag(stat)
    nanoseconds = (stat.mtime.to_i * 1_000_000_000) + stat.mtime.nsec
    %("#{nanoseconds.to_s(16)}-#{stat.size.to_s(16)}")
  end

  # @rbs env: Hash[String, untyped]
  # @rbs etag: String
  # @rbs modified: Time
  # @rbs return: bool
  def fresh?(env, etag, modified)
    tags = env['HTTP_IF_NONE_MATCH']
    return tags.b.split(',').any? { |tag| ['*', etag].include?(tag.strip.delete_prefix('W/')) } if tags

    since = http_date(env['HTTP_IF_MODIFIED_SINCE'])
    since ? since.to_i >= modified.to_i : false
  end

  # @rbs value: String?
  # @rbs return: Time?
  def http_date(value)
    Time.httpdate(value) if value
  rescue ArgumentError
    nil
  end
end
