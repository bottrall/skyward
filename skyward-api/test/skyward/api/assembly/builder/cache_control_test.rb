# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Assembly::Builder::CacheControl do
  let(:cache_control) { Skyward::API::Assembly::Builder::CacheControl }

  describe '.header' do
    it 'leaves out a false directive' do
      assert_equal 'public', cache_control.header({ public: true, immutable: false })
    end

    it 'writes each directive by its HTTP name, in the order given, with its seconds' do
      directives = { public: true, max_age: 31_536_000, s_maxage: 0, stale_while_revalidate: 60, immutable: true }

      assert_equal 'public, max-age=31536000, s-maxage=0, stale-while-revalidate=60, immutable',
                   cache_control.header(directives)
    end
  end

  describe '.problem' do
    it "refuses a flag that isn't true or false" do
      assert_equal 'public: takes true or false, not "yes".', cache_control.problem({ public: 'yes' })
    end

    it "refuses seconds that aren't a whole number, 0 or more" do
      expected = ['1.5', '-1', 'true'].map { |value| "max_age: takes a whole number of seconds, not #{value}." }

      assert_equal(expected, [1.5, -1, true].map { |value| cache_control.problem({ max_age: value }) })
    end

    it 'refuses an unknown directive, listing the ones it takes' do
      expected = ":forever isn't a directive it takes, which are public, private, no_cache, no_store, no_transform, " \
                 'must_revalidate, proxy_revalidate, immutable, max_age, s_maxage, stale_while_revalidate, ' \
                 'stale_if_error.'

      assert_equal expected, cache_control.problem({ forever: true })
    end

    it 'suggests the directive an unknown one is closest to' do
      assert_equal 'Did you mean max_age:?', cache_control.problem({ 'max-age': 60 }).lines.last.strip
    end

    it 'refuses no directives, or only false ones' do
      expected = 'it has no directives. Leave cache_control: out for no-cache.'

      assert_equal([expected] * 2, [{}, { public: false }].map { |directives| cache_control.problem(directives) })
    end

    {
      private: { public: true, s_maxage: 60 },
      no_store: {
        public: true, immutable: true, max_age: 60, s_maxage: 60, stale_while_revalidate: 60, stale_if_error: 60
      },
      no_cache: { immutable: true, max_age: 60, s_maxage: 60, stale_while_revalidate: 60, stale_if_error: 60 },
      must_revalidate: { stale_while_revalidate: 60, stale_if_error: 60 }
    }.each do |name, contradicted|
      it "refuses #{name} with a directive that contradicts it" do
        expected = contradicted.keys.map { |other| "#{name}: contradicts #{other}:. Keep only one of them." }
        problems = contradicted.map { |other, value| cache_control.problem({ other => value, name => true }) }

        assert_equal expected, problems
      end
    end

    it 'finds no contradiction with a directive that is false or 0' do
      assert_nil cache_control.problem({ no_store: true, no_cache: true, public: false, max_age: 0 })
    end

    it 'finds nothing wrong with directives that agree' do
      assert_nil cache_control.problem({ public: true, max_age: 31_536_000, immutable: true })
    end
  end
end
