# frozen_string_literal: true

require 'skyward/core'

Skyward::Core::CLI.register('signatures', 'Write the RBS signatures of your tables, APIs and data classes') do |_args|
  Skyward::Core::CLI::Sign.run(
    Dir.pwd,
    output: $stdout,
    kernel: Kernel,
    boot: Skyward::Core::CLI::BOOT,
    rbs_inline: Skyward::Core::CLI::Executable.find('rbs-inline', feature: 'rbs/inline'),
    capture: Skyward::Core::CLI::Executable::CAPTURE
  )
end
