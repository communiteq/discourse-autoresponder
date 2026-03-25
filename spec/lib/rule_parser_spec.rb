# frozen_string_literal: true

RSpec.describe DiscourseAutoresponder::RuleParser do
  describe ".parse_post" do
    subject(:rule) { described_class.parse_post(raw) }

    context "with a valid /include_re rule" do
      let(:raw) do
        <<~RAW
          /include_re: hello world
          /user: somebot
          ---
          This is the reply.
        RAW
      end

      it "returns a rule hash" do
        expect(rule).to be_a(Hash)
      end

      it "compiles the include regex" do
        expect(rule[:include]).to be_a(Regexp)
        expect(rule[:include].match?("say hello world here")).to be true
        expect(rule[:include].match?("something else")).to be false
      end

      it "sets no exclude regex" do
        expect(rule[:exclude]).to be_nil
      end

      it "captures the username" do
        expect(rule[:username]).to eq("somebot")
      end

      it "captures the reply content" do
        expect(rule[:reply_raw]).to eq("This is the reply.")
      end
    end

    context "with blank lines before the --- separator" do
      let(:raw) do
        <<~RAW
          /include_re: hello

          /user: somebot


          ---
          Reply after blanks.
        RAW
      end

      it "ignores blank lines before --- and still parses correctly" do
        expect(rule).not_to be_nil
        expect(rule[:username]).to eq("somebot")
        expect(rule[:reply_raw]).to eq("Reply after blanks.")
      end
    end

    context "with a valid /include word list" do
      let(:raw) do
        <<~RAW
          /include: apple,pear
          ---
          Fruit reply.
        RAW
      end

      it "matches whole words" do
        expect(rule[:include].match?("I have an apple here")).to be true
        expect(rule[:include].match?("I like pear")).to be true
      end

      it "does not match partial words" do
        expect(rule[:include].match?("applejuice is great")).to be false
        expect(rule[:include].match?("pineapple-style")).to be false
      end
    end

    context "with quoted words in /include" do
      let(:raw) do
        <<~RAW
          /include: "strawberry jam",apple
          ---
          Jam reply.
        RAW
      end

      it "matches the quoted multi-word phrase as a whole" do
        expect(rule[:include].match?("I love strawberry jam")).to be true
      end

      it "matches the unquoted word" do
        expect(rule[:include].match?("an apple a day")).to be true
      end

      it "does not match partial phrase" do
        expect(rule[:include].match?("strawberry")).to be false
      end
    end

    context "with both /include_re and /include" do
      let(:raw) do
        <<~RAW
          /include_re: discount
          /include: apple
          ---
          Both must match.
        RAW
      end

      it "requires both the regex and the word to match" do
        expect(rule[:include].match?("big discount on apple today")).to be true
        expect(rule[:include].match?("discount on oranges")).to be false
        expect(rule[:include].match?("apple without the keyword")).to be false
      end
    end

    context "with /exclude_re" do
      let(:raw) do
        <<~RAW
          /include_re: hello
          /exclude_re: goodbye
          ---
          Hello reply.
        RAW
      end

      it "sets the exclude regex" do
        expect(rule[:exclude]).to be_a(Regexp)
        expect(rule[:exclude].match?("say goodbye")).to be true
        expect(rule[:exclude].match?("nothing matching")).to be false
      end
    end

    context "with /exclude word list" do
      let(:raw) do
        <<~RAW
          /include: apple
          /exclude: orange,banana
          ---
          No citrus.
        RAW
      end

      it "matches excluded words as whole words" do
        expect(rule[:exclude].match?("I have an orange")).to be true
        expect(rule[:exclude].match?("banana split")).to be true
      end

      it "does not match excluded words inside other words" do
        expect(rule[:exclude].match?("orangeade drink")).to be false
      end
    end

    context "with both /exclude_re and /exclude" do
      let(:raw) do
        <<~RAW
          /include: apple
          /exclude_re: discount
          /exclude: orange
          ---
          Either exclude blocks.
        RAW
      end

      it "matches exclude if the regex matches" do
        expect(rule[:exclude].match?("big discount here")).to be true
      end

      it "matches exclude if the word matches" do
        expect(rule[:exclude].match?("eating an orange")).to be true
      end

      it "does not match exclude if neither matches" do
        expect(rule[:exclude].match?("nothing suspicious")).to be false
      end
    end

    context "with no /user directive" do
      let(:raw) do
        <<~RAW
          /include_re: test
          ---
          Reply here.
        RAW
      end

      it "sets username to nil" do
        expect(rule[:username]).to be_nil
      end
    end

    context "with multiline reply content" do
      let(:raw) do
        <<~RAW
          /include_re: test
          ---
          Line one.
          Line two.
          Line three.
        RAW
      end

      it "captures all reply lines" do
        expect(rule[:reply_raw]).to eq("Line one.\nLine two.\nLine three.")
      end
    end

    context "with directives in mixed case" do
      let(:raw) do
        <<~RAW
          /INCLUDE_RE: hello
          /User: mybot
          ---
          Reply.
        RAW
      end

      it "parses case-insensitively" do
        expect(rule[:include]).to be_a(Regexp)
        expect(rule[:username]).to eq("mybot")
      end
    end

    context "with missing include directive" do
      let(:raw) do
        <<~RAW
          /user: somebot
          ---
          A reply without include.
        RAW
      end

      it "returns nil" do
        expect(rule).to be_nil
      end
    end

    context "with missing --- separator (no reply content)" do
      let(:raw) do
        <<~RAW
          /include_re: test
        RAW
      end

      it "returns nil" do
        expect(rule).to be_nil
      end
    end

    context "with an invalid /include_re regex" do
      let(:raw) do
        <<~RAW
          /include_re: [invalid(
          /user: bot
          ---
          Reply.
        RAW
      end

      it "returns nil" do
        expect(rule).to be_nil
      end
    end

    context "with an invalid /exclude_re regex" do
      let(:raw) do
        <<~RAW
          /include_re: hello
          /exclude_re: [bad(
          ---
          Reply.
        RAW
      end

      it "still returns a rule, but with no exclude" do
        expect(rule).not_to be_nil
        expect(rule[:exclude]).to be_nil
      end
    end

    context "with an empty raw string" do
      let(:raw) { "" }

      it "returns nil" do
        expect(rule).to be_nil
      end
    end
  end

  describe ".safe_compile" do
    it "compiles a valid regex" do
      result = described_class.safe_compile("hello.*world")
      expect(result).to be_a(Regexp)
    end

    it "returns nil for an invalid regex" do
      result = described_class.safe_compile("[invalid(")
      expect(result).to be_nil
    end

    it "compiles case-insensitively" do
      result = described_class.safe_compile("hello")
      expect(result.match?("HELLO")).to be true
    end
  end

  describe ".words_to_regex_source" do
    subject(:source) { described_class.words_to_regex_source(input) }

    context "with simple unquoted words" do
      let(:input) { "apple,pear,mango" }

      it "returns a non-nil source" do
        expect(source).not_to be_nil
      end

      it "matches any of the words" do
        re = Regexp.new(source, Regexp::IGNORECASE)
        expect(re.match?("I like apple")).to be true
        expect(re.match?("eating a pear")).to be true
        expect(re.match?("fresh mango")).to be true
      end

      it "does not match partial words" do
        re = Regexp.new(source, Regexp::IGNORECASE)
        expect(re.match?("applejuice")).to be false
        expect(re.match?("pineapple")).to be false
      end
    end

    context "with a quoted multi-word token" do
      let(:input) { '"strawberry jam",apple' }

      it "matches the quoted phrase" do
        re = Regexp.new(source, Regexp::IGNORECASE)
        expect(re.match?("I love strawberry jam")).to be true
      end

      it "does not match either word alone" do
        re = Regexp.new(source, Regexp::IGNORECASE)
        expect(re.match?("just strawberry")).to be false
      end

      it "still matches the unquoted word" do
        re = Regexp.new(source, Regexp::IGNORECASE)
        expect(re.match?("an apple a day")).to be true
      end
    end

    context "with an empty string" do
      let(:input) { "" }

      it "returns nil" do
        expect(source).to be_nil
      end
    end

    context "with hyphenated words" do
      let(:input) { "well-known" }

      it "matches the hyphenated word" do
        re = Regexp.new(source, Regexp::IGNORECASE)
        expect(re.match?("this is well-known")).to be true
      end

      it "does not match a substring" do
        re = Regexp.new(source, Regexp::IGNORECASE)
        expect(re.match?("well-knownfact")).to be false
      end
    end
  end

  describe ".normalize_quotes" do
    subject(:result) { described_class.normalize_quotes(input) }

    it "converts left/right double quotes to straight double quotes" do
      expect(described_class.normalize_quotes("\u201Chello\u201D")).to eq('"hello"')
    end

    it "converts left/right single quotes to straight single quotes" do
      expect(described_class.normalize_quotes("\u2018hello\u2019")).to eq("'hello'")
    end

    it "converts double-prime characters to straight double quotes" do
      expect(described_class.normalize_quotes("\u2033test\u2036")).to eq('"test"')
    end

    it "leaves plain ASCII quotes unchanged" do
      expect(described_class.normalize_quotes('"plain"')).to eq('"plain"')
    end

    context "when fancy quotes appear inside a /include: word list" do
      let(:raw) do
        "/include: apple,\u201Csweet berries\u201D,lemon\n---\nHello!"
      end

      it "parses the quoted phrase as a whole-word token" do
        rule = described_class.parse_post(raw)
        expect(rule).not_to be_nil
        expect(rule[:include].match?("I love sweet berries today")).to be true
        expect(rule[:include].match?("I love sweetberries today")).to be false
      end
    end
  end
end
