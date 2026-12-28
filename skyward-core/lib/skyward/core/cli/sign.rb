# frozen_string_literal: true

module Skyward::Core::CLI::Sign
  extend self

  FILES = %w[app.rb boot.rb].freeze #: Array[String]

  INSTALL = "rbs-inline isn't installed. Add `gem \"rbs-inline\", require: false` to the Gemfile " \
            "and run `bundle install`.\n" #: String

  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs boot: Skyward::Core::CLI::Boot
  # @rbs rbs_inline: String?
  # @rbs capture: Skyward::Core::CLI::Executable::capture
  # @rbs return: void
  def run(directory, output:, kernel:, boot:, rbs_inline:, capture:)
    return kernel.abort("skyward: #{INSTALL}") unless rbs_inline

    path = FILES.map { |file| File.join(directory, file) }.find { |file| File.file?(file) }
    unless path
      return kernel.abort("skyward: no #{FILES.join(' or ')} in #{directory}. Run skyward where your app's is.")
    end

    boot.without_database do
      Skyward::Core::Signatures.refresh(directory, rbs_inline:, capture:) { require path }
    end
    output.write("Wrote #{Skyward::Core::Signatures::GENERATED}\n")
  rescue Skyward::Core::BootError => e
    kernel.abort(e.message)
  end
end
