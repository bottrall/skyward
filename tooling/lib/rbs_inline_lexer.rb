# frozen_string_literal: true

require 'rouge'

# Rouge's Ruby lexer reads an rbs-inline annotation as one comment token, so
# the docs site would show a guide's types as flat comment text. This one lexes
# the RBS in `#:`, `# @rbs` and `# @dynamic` comments and leaves every other
# comment as Ruby's lexer has it.
#
# It has no tag: a tag would register it with Rouge in place of Ruby's own
# lexer, for every caller. The docs build hands it to bearings for ruby blocks.
class RbsInlineLexer < Rouge::Lexers::Ruby # rubocop:disable Bottrall/NoInheritance -- Rouge extends a lexer only by subclassing it
  BASE_TYPES = %w[bool boolish bot class instance nil self singleton top untyped void].freeze

  prepend :whitespace do
    rule(/#:(?=[ \t])/, Comment::Single, :rbs_type)
    # `# @rbs!` opens a block of declarations, which stays a comment.
    rule(/(#[ \t]*)(@rbs)(?![!\w])/) do
      groups Comment::Single, Comment::Special
      push :rbs_annotation
    end
    rule(/(#[ \t]*)(@dynamic)\b/) do
      groups Comment::Single, Comment::Special
      push :rbs_names
    end
  end

  # What follows `@rbs`: a parameter, `return`, an instance variable or `use`,
  # then a type; or, in the whole-method form, the method type alone.
  state :rbs_annotation do
    rule(/[ \t]+/, Text)
    rule(/$/) { pop! }
    rule(/(return)(:)/) do
      groups Comment::Special, Punctuation
      goto :rbs_type
    end
    rule(/use\b/, Comment::Special, :rbs_type)
    rule(/(@[a-z_]\w*)(:)/) do
      groups Name::Variable::Instance, Punctuation
      goto :rbs_type
    end
    rule(/(\*{0,2}[a-z_]\w*)(:)/) do
      groups Name, Punctuation
      goto :rbs_type
    end
    rule(/(?=\S)/) { goto :rbs_type }
  end

  state :rbs_type do
    rule(/$/) { pop! }
    rule(/[ \t]+/, Text)
    # rbs-inline's trailing description: `# @rbs id: Integer -- the todo's id`.
    rule(/--.*$/, Comment::Single)
    rule(/->|::|\*\*|[|&?*^]/, Operator)
    rule(/:[a-zA-Z_]\w*[?!=]?/, Str::Symbol)
    rule(/"(?:\\.|[^"\\])*"/, Str::Double)
    rule(/'(?:\\.|[^'\\])*'/, Str::Single)
    rule(/-?\d+/, Num::Integer)
    rule(/(?:true|false)\b/, Keyword::Constant)
    rule(/(?:#{BASE_TYPES.join('|')})\b/, Keyword::Type)
    rule(/_?[A-Z]\w*/, Name::Constant)
    rule(/@[a-z_]\w*/, Name::Variable::Instance)
    rule(/[a-z_]\w*/, Name)
    rule(/[()\[\]{},:=<>.]/, Punctuation)
    rule(/\S/, Text)
  end

  state :rbs_names do
    rule(/$/) { pop! }
    rule(/[ \t]+/, Text)
    rule(/[a-z_]\w*[?!]?/, Name)
    rule(/,/, Punctuation)
    rule(/\S/, Text)
  end
end
