# frozen_string_literal: true

require 'test_helper'
require 'rbs_inline_lexer'

describe RbsInlineLexer do
  def tokens(source)
    RbsInlineLexer.new.lex(source).reject { |_, text| text.strip.empty? }.map { |token, text| [token.shortname, text] }
  end

  it 'has no tag, so Rouge keeps its own ruby lexer' do
    assert_nil RbsInlineLexer.tag
  end

  describe 'a #: comment' do
    it 'leaves a comment with no space after #: as one comment' do
      assert_equal [%w[c1 #:nodoc:]], tokens("#:nodoc:\n")
    end

    it 'lexes its type' do
      assert_equal [%w[c1 #:], %w[no Integer]], tokens("#: Integer\n")
    end

    it 'ends at the end of its line' do
      assert_equal %w[k end], tokens("#: Integer\nend\n").last
    end
  end

  describe 'a # @rbs comment' do
    it 'leaves a # @rbs! block as one comment' do
      assert_equal [['c1', '# @rbs!']], tokens("# @rbs!\n")
    end

    it 'leaves an annotation with nothing after it as the annotation alone' do
      assert_equal [['c1', '# '], %w[cs @rbs]], tokens("# @rbs\n")
    end

    it 'lexes return as part of the annotation' do
      assert_equal [['c1', '# '], %w[cs @rbs], %w[cs return], %w[p :], %w[kt void]], tokens("# @rbs return: void\n")
    end

    it 'lexes use and the namespace it names' do
      expected = [['c1', '# '], %w[cs @rbs], %w[cs use], %w[no Skyward], %w[o ::], %w[no API], %w[o ::*]]

      assert_equal expected, tokens("# @rbs use Skyward::API::*\n")
    end

    it 'lexes an instance variable and its type' do
      assert_equal [['c1', '# '], %w[cs @rbs], %w[vi @todos], %w[p :], %w[no Todo]], tokens("# @rbs @todos: Todo\n")
    end

    it 'lexes a parameter and its type' do
      assert_equal [['c1', '# '], %w[cs @rbs], %w[n id], %w[p :], %w[no Integer]], tokens("# @rbs id: Integer\n")
    end

    it 'lexes a splat parameter and its type' do
      assert_equal [['c1', '# '], %w[cs @rbs], %w[n **opts], %w[p :], %w[kt untyped]],
                   tokens("# @rbs **opts: untyped\n")
    end

    it 'lexes a whole method type' do
      expected = [['c1', '# '], %w[cs @rbs], %w[p (], %w[no String], %w[n _prompt], %w[p )], %w[o ->], %w[kt void]]

      assert_equal expected, tokens("# @rbs (String _prompt) -> void\n")
    end
  end

  describe 'a type' do
    it 'leaves a trailing description as a comment' do
      assert_equal ['c1', '-- the id'], tokens("# @rbs id: Integer -- the id\n").last
    end

    it 'lexes a union of symbols' do
      expected = [%w[c1 #:], %w[ss :low], %w[o |], %w[ss :high]]

      assert_equal expected, tokens("#: :low | :high\n")
    end

    it 'lexes a record with a string literal' do
      expected = [%w[c1 #:], %w[p {], %w[n status], %w[p :], ['s2', '"ok"'], %w[p }]]

      assert_equal expected, tokens(%(#: { status: "ok" }\n))
    end

    it 'lexes a single-quoted string literal' do
      assert_equal [%w[c1 #:], ['s1', "'ok'"]], tokens("#: 'ok'\n")
    end

    it 'lexes an integer literal' do
      assert_equal [%w[c1 #:], %w[mi 200]], tokens("#: 200\n")
    end

    it 'lexes true and false as constants' do
      assert_equal [%w[c1 #:], %w[kc true]], tokens("#: true\n")
    end

    it 'lexes a generic, optional type' do
      expected = [%w[c1 #:], %w[no Array], %w[p \[], %w[no Todo], %w[p \]], %w[o ?]]

      assert_equal expected, tokens("#: Array[Todo]?\n")
    end

    it 'lexes an interface as a constant' do
      assert_equal [%w[c1 #:], %w[no _RackApp]], tokens("#: _RackApp\n")
    end

    it 'lexes a type alias as a name' do
      assert_equal [%w[c1 #:], %w[n rack]], tokens("#: rack\n")
    end
  end

  describe 'a # @dynamic comment' do
    it 'lexes the names it lists' do
      expected = [['c1', '# '], %w[cs @dynamic], %w[n id], %w[p ,], %w[n done]]

      assert_equal expected, tokens("# @dynamic id, done\n")
    end

    it 'ends at the end of its line' do
      assert_equal %w[k end], tokens("# @dynamic id\nend\n").last
    end
  end

  it 'leaves any other comment as one comment' do
    assert_equal [['c1', '# a comment']], tokens("# a comment\n")
  end
end
