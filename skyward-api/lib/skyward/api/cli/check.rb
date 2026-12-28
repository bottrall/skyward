# frozen_string_literal: true

module Skyward::API::CLI::Check
  extend self

  # @rbs! type capture = Skyward::Core::CLI::Executable::capture

  Outcome = Data.define(
    :passed, #: bool
    :detail #: String
  )

  PASSED = Outcome.new(passed: true, detail: '') #: Outcome

  GENERATED = Skyward::Core::Signatures::GENERATED #: String

  STEEPFILE = 'Steepfile' #: String

  INSTALL_STEEP = "Steep isn't installed. Add `gem \"steep\", require: false` to the Gemfile " \
                  "and run `bundle install`.\n" #: String

  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs capture: capture
  # @rbs boot: Skyward::Core::CLI::Boot
  # @rbs rbs_inline: String?
  # @rbs steep: String?
  # @rbs return: Integer
  def run(directory, output:, capture:, boot:, rbs_inline:, steep:)
    checks = {
      'Signatures' => -> { signatures(directory, capture:, boot:, rbs_inline:) },
      'Steep' => -> { type_check(directory, capture:, steep:) }
    }
    passed = checks.map do |name, check|
      outcome = check.call
      output.write("#{name}: #{outcome.passed ? 'passed' : 'failed'}\n", outcome.detail)
      outcome.passed
    end
    passed.all? ? 0 : 1
  end

  # @rbs directory: String
  # @rbs capture: capture
  # @rbs boot: Skyward::Core::CLI::Boot
  # @rbs rbs_inline: String?
  # @rbs return: Outcome
  def signatures(directory, capture:, boot:, rbs_inline:)
    return failed(Skyward::Core::CLI::Sign::INSTALL) unless rbs_inline

    inline = Skyward::Core::Signatures::Inline.run(directory, rbs_inline:, capture:)
    app = boot.without_database { Skyward::API::CLI::AppFile.load(directory) }
    return failed("#{app}\n") if app.is_a?(String)

    expected = Skyward::Core::Signatures.complete(directory, inline)
    problems = [
      stale(differences(Skyward::Core::Signatures::Files.read(File.join(directory, GENERATED)), expected)),
      *untyped(app.endpoints)
    ].compact
    problems.empty? ? PASSED : failed(problems.join)
  rescue Skyward::Core::BootError => e
    failed("#{e.message}\n")
  end

  # @rbs directory: String
  # @rbs capture: capture
  # @rbs steep: String?
  # @rbs return: Outcome
  def type_check(directory, capture:, steep:)
    return failed(INSTALL_STEEP) unless steep
    unless File.file?(File.join(directory, STEEPFILE))
      return failed(
        "There's no #{STEEPFILE} in #{directory}. Add one that checks the app's Ruby: " \
        "`bundle exec steep init` writes one to start from.\n"
      )
    end

    # Steep otherwise checks through the editor's language server, which doesn't read the files open there from disk:
    # https://github.com/soutaro/steep/pull/2273
    output, ok = capture.call({}, [Gem.ruby, steep, 'check', '--no-daemon'], directory)
    Outcome.new(passed: ok, detail: output)
  end

  private

  # @rbs detail: String
  # @rbs return: Outcome
  def failed(detail) = Outcome.new(passed: false, detail:)

  # @rbs differences: Array[String]
  # @rbs return: String?
  def stale(differences)
    return if differences.empty?

    [
      "#{GENERATED} doesn't match the app's Ruby:\n",
      *differences.map { |line| "  #{line}\n" },
      "Run `bundle exec skyward signatures` and commit the result.\n"
    ].join
  end

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs return: Array[String]
  def untyped(endpoints)
    endpoints.flat_map(&:providers).uniq.filter_map do |provider|
      next if provider.value

      "The :#{provider.name} provider's `call` has no return type, so `#{provider.name}:` is untyped. " \
        "Annotate it with `# @rbs return:`.\n"
    end
  end

  # @rbs current: Hash[String, String]
  # @rbs expected: Hash[String, String]
  # @rbs return: Array[String]
  def differences(current, expected)
    (current.keys | expected.keys).sort.filter_map do |file|
      path = "#{GENERATED}/#{file}"
      if !current.key?(file)
        "#{path} is missing"
      elsif !expected.key?(file)
        "#{path} is no longer generated"
      elsif current[file] != expected[file]
        "#{path} is out of date"
      end
    end
  end
end
