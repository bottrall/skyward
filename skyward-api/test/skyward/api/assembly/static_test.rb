# frozen_string_literal: true

require 'test_helper'
require 'tmpdir'

describe Skyward::API::Assembly::Static do
  let(:root) { Dir.mktmpdir }
  let(:public_dir) { File.join(root, 'public') }
  let(:other_dir) { File.join(root, 'other') }
  let(:static) { files(['/assets', public_dir]) }
  let(:index) { File.join(public_dir, 'index.html') }
  let(:app_routes) { files(['/', public_dir, index]) }
  let(:html) { accept('text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8') }
  let(:modified) { Time.at(1_700_000_000, 123_456_789, :nsec) }
  let(:modified_nanoseconds_in_hex) { '17979cfe3d85cd15' }
  let(:last_modified) { 'Tue, 14 Nov 2023 22:13:20 GMT' }

  before do
    write 'public/style.css', 'body {}'
    write 'public/index.html', '<h1>Home</h1>'
    write 'public/docs/index.html', '<h1>Docs</h1>'
    write 'secret.txt', 'hunter2'
  end

  after { FileUtils.remove_entry(root) }

  def files(*statics, cache_control: 'no-cache')
    Skyward::API::Assembly::Static.new(
      statics.map do |prefix, from, fallback|
        Skyward::API::Assembly::Builder::Static.new(prefix:, from:, cache_control:, fallback:)
      end
    )
  end

  def write(path, content)
    file = File.join(root, path)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, content)
    File.utime(modified, modified, file)
  end

  def accept(range) = { 'HTTP_ACCEPT' => range }

  def request(path, headers = {}, method: 'GET', server: static)
    server.call({ 'REQUEST_METHOD' => method, 'PATH_INFO' => path, **headers })
  end

  def body(path, headers: {}, server: static)
    request(path, headers, server:)&.last&.first
  end

  def status(path, headers = {})
    request(path, headers)&.first
  end

  def etag(size = 7) = %("#{modified_nanoseconds_in_hex}-#{size.to_s(16)}")

  def validators(size)
    { 'last-modified' => last_modified, 'etag' => etag(size), 'cache-control' => 'no-cache' }
  end

  def served(type, content)
    size = content.bytesize
    [200, { 'content-type' => type, 'content-length' => size.to_s, **validators(size) }, [content]]
  end

  describe '.new' do
    it 'drops a trailing slash from the prefix' do
      assert_equal 'body {}', body('/assets/style.css', server: files(['/assets/', public_dir]))
    end

    it 'serves every path from a static at /' do
      assert_equal 'body {}', body('/style.css', server: files(['/', public_dir]))
    end
  end

  describe '#call' do
    it 'answers nothing to a method other than GET or HEAD' do
      assert_nil request('/assets/style.css', method: 'POST')
    end

    it 'serves a file under the prefix with its type, size, modification time, ETag and no-cache' do
      assert_equal served('text/css', 'body {}'), request('/assets/style.css')
    end

    it 'answers HEAD like GET, leaving the app to drop the body' do
      assert_equal served('text/css', 'body {}'), request('/assets/style.css', method: 'HEAD')
    end

    it 'tries each static in order, and the first that has the file answers' do
      write 'other/style.css', 'p {}'
      server = files(['/assets', other_dir], ['/assets', public_dir])

      assert_equal 'p {}', body('/assets/style.css', server:)
    end

    it "falls through to the next static when one doesn't have the file" do
      server = files(['/assets', other_dir], ['/assets', public_dir])

      assert_equal 'body {}', body('/assets/style.css', server:)
    end

    it 'answers nothing outside the prefix' do
      assert_nil request('/style.css')
    end

    it 'answers nothing for a path that only starts with the prefix' do
      write 'public/-old/style.css', 'p {}'

      assert_nil request('/assets-old/style.css')
    end

    it 'serves index.html for the prefix itself' do
      assert_equal '<h1>Home</h1>', body('/assets')
    end

    it "serves a directory's index.html for a path ending in /" do
      assert_equal '<h1>Docs</h1>', body('/assets/docs/')
    end

    it 'percent-decodes the path' do
      write 'public/hello world.txt', 'Hello'

      assert_equal 'Hello', body('/assets/hello%20world.txt')
    end

    it 'answers nothing for a .. segment' do
      assert_nil request('/assets/../secret.txt')
    end

    it 'answers nothing for an escaped .. segment, in either case' do
      responses = ['/assets/%2e%2e/secret.txt', '/assets/%2E%2E/secret.txt'].map { |path| request(path) }

      assert_equal [nil, nil], responses
    end

    it 'answers nothing for an escaped slash, which joining the decoded names would make a separator' do
      assert_nil request('/assets/..%2fsecret.txt')
    end

    it 'answers nothing for an escaped NUL, which File raises on' do
      assert_nil request('/assets/style.css%00')
    end

    it 'serves a file through a symlink under from:, which only whoever deployed the app can put there' do
      File.symlink(File.join(root, 'secret.txt'), File.join(public_dir, 'linked.txt'))

      assert_equal 'hunter2', body('/assets/linked.txt')
    end

    it 'answers nothing for a missing file' do
      assert_nil request('/assets/missing.css')
    end

    it 'answers nothing for a directory without a trailing slash' do
      assert_nil request('/assets/docs')
    end

    it "answers nothing for a missing file to a request that doesn't explicitly accept text/html" do
      ranges = [
        '*/*',
        'text/*',
        'image/avif,image/webp,*/*;q=0.8',
        'application/xhtml+xml',
        'x-text/html',
        'text/html-fragment',
        'text/html;q=0',
        'text/html ; level=1 ; Q=0.000 , */*'
      ]
      responses = [{}, *ranges.map { |range| accept(range) }].map do |headers|
        request('/spending', headers, server: app_routes)
      end

      assert_equal [nil] * 9, responses
    end

    it 'answers nothing for a missing file outside the prefix of a static that falls back' do
      assert_nil request('/spending', html, server: files(['/app', public_dir, index]))
    end

    it 'falls back for a missing file, served as the file is, to a request that explicitly accepts text/html' do
      assert_equal served('text/html', '<h1>Home</h1>'), request('/spending/2026', html, server: app_routes)
    end

    it 'finds text/html anywhere in Accept, in any case, with any parameters but a weight of 0' do
      ranges = ['application/json, Text/HTML', 'text/html;level=1;q=0.01,*/*;q=0', 'text/html;q=0, text/html ;q=1.0']
      bodies = ranges.map { |range| body('/spending', headers: accept(range), server: app_routes) }

      assert_equal ['<h1>Home</h1>'] * 3, bodies
    end

    it 'reads Accept by its bytes, whatever its encoding' do
      assert_equal '<h1>Home</h1>', body('/spending', headers: accept("\xFF, text/html"), server: app_routes)
    end

    it 'tries every static for the file before falling back' do
      write 'other/logo.svg', '<svg/>'
      server = files(['/', public_dir, index], ['/', other_dir])

      assert_equal '<svg/>', body('/logo.svg', headers: html, server:)
    end

    it 'falls back to the first static under the path that has a file to fall back to' do
      write 'other/index.html', '<h1>Other</h1>'
      server = files(
        ['/', root],
        ['/app', public_dir, index],
        ['/', other_dir, File.join(other_dir, 'index.html')],
        ['/', public_dir, index]
      )

      assert_equal '<h1>Other</h1>', body('/other/page', headers: html, server:)
    end

    it "falls back with no-cache, whatever the static's cache-control" do
      server = files(['/', public_dir, index], cache_control: 'public, max-age=60')

      assert_equal served('text/html', '<h1>Home</h1>'), request('/spending', html, server:)
    end

    it 'answers 304 with the validators and no body when If-None-Match has the ETag' do
      assert_equal [304, validators(7), []], request('/assets/style.css', { 'HTTP_IF_NONE_MATCH' => etag })
    end

    it "sends a file with its static's cache-control, on a 200 and a 304" do
      server = files(['/assets', public_dir], cache_control: 'public, max-age=60')
      responses = [{}, { 'HTTP_IF_NONE_MATCH' => etag }].map do |headers|
        request('/assets/style.css', headers, server:)
      end

      assert_equal(
        [[200, 'public, max-age=60'], [304, 'public, max-age=60']],
        responses.map { |status, headers, _| [status, headers.fetch('cache-control')] }
      )
    end

    it 'types a file by its extension, in any case' do
      write 'public/LOGO.PNG', 'png'

      assert_equal served('image/png', 'png'), request('/assets/LOGO.PNG')
    end

    it 'types a file with an unknown extension as application/octet-stream' do
      write 'public/data.bin', 'bin'

      assert_equal served('application/octet-stream', 'bin'), request('/assets/data.bin')
    end

    it 'matches a weak ETag in If-None-Match' do
      assert_equal 304, status('/assets/style.css', { 'HTTP_IF_NONE_MATCH' => "W/#{etag}" })
    end

    it 'matches an ETag in a list in If-None-Match' do
      assert_equal 304, status('/assets/style.css', { 'HTTP_IF_NONE_MATCH' => %("other", #{etag}) })
    end

    it 'matches * in If-None-Match' do
      assert_equal 304, status('/assets/style.css', { 'HTTP_IF_NONE_MATCH' => '*' })
    end

    it 'matches If-None-Match by its bytes, whatever its encoding' do
      tags = "\xFF, #{etag}".force_encoding(Encoding::UTF_8)

      assert_equal 304, status('/assets/style.css', { 'HTTP_IF_NONE_MATCH' => tags })
    end

    it 'serves the file when If-None-Match has only other ETags' do
      assert_equal 200, status('/assets/style.css', { 'HTTP_IF_NONE_MATCH' => %("other") })
    end

    it 'ignores If-Modified-Since when If-None-Match is sent, as RFC 9110 says' do
      headers = { 'HTTP_IF_NONE_MATCH' => %("other"), 'HTTP_IF_MODIFIED_SINCE' => last_modified }

      assert_equal 200, status('/assets/style.css', headers)
    end

    it 'answers 304 when If-Modified-Since is the modification time, to the second, the precision of last-modified' do
      assert_equal 304, status('/assets/style.css', { 'HTTP_IF_MODIFIED_SINCE' => last_modified })
    end

    it 'serves the file when If-Modified-Since is earlier' do
      assert_equal 200, status('/assets/style.css', { 'HTTP_IF_MODIFIED_SINCE' => 'Tue, 14 Nov 2023 22:13:19 GMT' })
    end

    it "serves the file when If-Modified-Since isn't an HTTP date" do
      assert_equal 200, status('/assets/style.css', { 'HTTP_IF_MODIFIED_SINCE' => 'yesterday' })
    end
  end

  describe '#file' do
    it 'finds the file a path would serve, from the first static that has it' do
      assert_equal File.join(public_dir, 'docs/index.html'), files(['/', root], ['/', public_dir]).file('/docs/')
    end

    it 'finds nothing for a path no static has a file at' do
      assert_nil static.file('/assets/missing.css')
    end

    it 'finds nothing for a path that would only fall back' do
      assert_nil app_routes.file('/docs')
    end
  end
end
