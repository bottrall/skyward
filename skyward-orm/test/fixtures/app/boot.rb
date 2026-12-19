# frozen_string_literal: true

require 'skyward/orm'
require 'zeitwerk'

loader = Zeitwerk::Loader.new
loader.push_dir(File.join(__dir__, 'app'))
loader.setup

Skyward.connect(ENV.fetch('DATABASE_URL'))
