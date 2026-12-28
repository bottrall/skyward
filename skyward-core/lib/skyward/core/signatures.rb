# frozen_string_literal: true

require 'rbs'

module Skyward::Core::Signatures
  extend self

  Declaration = Data.define(
    :klass, #: Class
    :body #: Array[String]
  )

  GENERATED = 'sig/generated' #: String

  FILE = 'skyward.rbs' #: String

  LOADER = Loader.new #: Loader

  DECLARERS = Declarers.new #: Declarers

  # @rbs path: String
  # @rbs return: void
  def register(path) = LOADER.register(path)

  # @rbs &declarer: () -> Array[Declaration]
  # @rbs return: void
  def declare(&declarer) = DECLARERS.add(declarer)

  # @rbs [T] (String, ?rbs_inline: String?, ?capture: Skyward::Core::CLI::Executable::capture) { () -> T } -> T
  def refresh(
    directory,
    rbs_inline: Skyward::Core::CLI::Executable.find('rbs-inline', feature: 'rbs/inline'),
    capture: Skyward::Core::CLI::Executable::CAPTURE
  )
    return yield unless rbs_inline

    generated = File.join(directory, GENERATED)
    inline = Inline.run(directory, rbs_inline:, capture:)
    last = Files.read(generated).slice(FILE).select { |_, text| parseable(text) }
    Files.write(generated, joined(directory, inline, last))
    loaded = yield
    Files.write(generated, complete(directory, inline))
    loaded
  end

  # @rbs directory: String
  # @rbs inline: Hash[String, String]
  # @rbs loader: singleton(Zeitwerk::Loader)
  # @rbs declarers: Declarers
  # @rbs return: Hash[String, String]
  def complete(directory, inline, loader: Zeitwerk::Loader, declarers: DECLARERS)
    loader.eager_load_all
    joined(directory, inline, { FILE => Declared.text(declarers.declarations, directory) })
  end

  # @rbs text: String
  # @rbs return: String?
  def parseable(text)
    RBS::Parser.parse_signature(text)
    text
  rescue RBS::ParsingError
    nil
  end

  private

  # @rbs directory: String
  # @rbs inline: Hash[String, String]
  # @rbs declared: Hash[String, String]
  # @rbs return: Hash[String, String]
  def joined(directory, inline, declared)
    own = inline.values + handwritten(directory)
    kept = declared.transform_values { |text| Undeclared.unaliased(text, own) }
    { **Undeclared.files(inline, kept.values, own), **kept }
  end

  # @rbs directory: String
  # @rbs return: Array[String]
  def handwritten(directory)
    signatures, generated = File.split(GENERATED)
    files = Files.read(File.join(directory, signatures)).reject { |file, _| file.start_with?("#{generated}/") }
    files.values.filter_map { |text| parseable(text) }
  end
end
