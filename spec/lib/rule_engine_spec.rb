# frozen_string_literal: true

RSpec.describe DiscourseAutoresponder::RuleEngine do
  fab!(:regular_user, :user)
  fab!(:staff_user) { Fabricate(:user, moderator: true) }
  fab!(:bot_user) { Fabricate(:user, username: "mybot") }
  fab!(:rule_topic) { Fabricate(:topic) }

  before do
    SiteSetting.autoresponder_topic_id = rule_topic.id
    described_class.invalidate_cache
    Jobs.run_immediately!
  end

  def make_rule_post(raw)
    Fabricate(:post, topic: rule_topic, user: Fabricate(:admin), raw: raw)
  end

  def make_user_post(raw, user: regular_user)
    topic = Fabricate(:topic)
    Fabricate(:post, topic: topic, user: user, raw: raw)
  end

  describe ".process" do
    context "when a post matches a /include_re rule" do
      before do
        make_rule_post("/include_re: buy.*now\n---\nThanks for your interest in buying!")
        described_class.invalidate_cache
      end

      it "creates a reply in the same topic" do
        post = make_user_post("I want to buy it now please")
        expect { described_class.process(post) }.to change { Post.count }.by(1)

        reply = Post.last
        expect(reply.topic_id).to eq(post.topic_id)
        expect(reply.reply_to_post_number).to eq(post.post_number)
        expect(reply.raw).to eq("Thanks for your interest in buying!")
      end
    end

    context "when a post matches a /include word-list rule" do
      before do
        make_rule_post("/include: apple,pear\n---\nGreat fruit choice!")
        described_class.invalidate_cache
      end

      it "replies when a whole word matches" do
        post = make_user_post("I love apple pie")
        expect { described_class.process(post) }.to change { Post.count }.by(1)
      end

      it "does not reply when only a partial word matches" do
        post = make_user_post("applejuice is my favourite")
        expect { described_class.process(post) }.not_to change { Post.count }
      end
    end

    context "when the post does not match any rule" do
      before do
        make_rule_post("/include_re: buy.*now\n---\nReply.")
        described_class.invalidate_cache
      end

      it "does not create a reply" do
        post = make_user_post("Just a normal message")
        expect { described_class.process(post) }.not_to change { Post.count }
      end
    end

    context "when an exclude rule prevents a match" do
      before do
        make_rule_post("/include_re: apple\n/exclude_re: juice\n---\nApple reply.")
        described_class.invalidate_cache
      end

      it "replies when include matches and exclude does not" do
        post = make_user_post("I like a fresh apple")
        expect { described_class.process(post) }.to change { Post.count }.by(1)
      end

      it "does not reply when exclude also matches" do
        post = make_user_post("I like apple juice")
        expect { described_class.process(post) }.not_to change { Post.count }
      end
    end

    context "when an /exclude word list prevents a match" do
      before do
        make_rule_post("/include: apple\n/exclude: orange\n---\nApple but not orange.")
        described_class.invalidate_cache
      end

      it "does not reply when the exclude word is present" do
        post = make_user_post("apple and orange together")
        expect { described_class.process(post) }.not_to change { Post.count }
      end

      it "does not block on a partial exclude word" do
        post = make_user_post("apple and orangeade")
        expect { described_class.process(post) }.to change { Post.count }.by(1)
      end
    end

    context "with /user directive pointing to an existing user" do
      before do
        make_rule_post("/include_re: hello\n/user: #{bot_user.username}\n---\nHello from the bot!")
        described_class.invalidate_cache
      end

      it "creates the reply as the specified user" do
        post = make_user_post("hello there")
        described_class.process(post)
        expect(Post.last.user_id).to eq(bot_user.id)
      end
    end

    context "with /user directive pointing to a non-existent user" do
      before do
        make_rule_post("/include_re: hello\n/user: ghostuser_does_not_exist\n---\nFallback reply.")
        described_class.invalidate_cache
      end

      it "falls back to the system user" do
        post = make_user_post("hello there")
        described_class.process(post)
        expect(Post.last.user_id).to eq(Discourse::SYSTEM_USER_ID)
      end
    end

    context "with no /user directive" do
      before do
        make_rule_post("/include_re: hello\n---\nSystem reply.")
        described_class.invalidate_cache
      end

      it "creates the reply as the system user" do
        post = make_user_post("hello world")
        described_class.process(post)
        expect(Post.last.user_id).to eq(Discourse::SYSTEM_USER_ID)
      end
    end

    context "when only the first matching rule fires" do
      before do
        make_rule_post("/include_re: hello\n---\nFirst rule reply.")
        make_rule_post("/include_re: hello\n---\nSecond rule reply.")
        described_class.invalidate_cache
      end

      it "creates only one reply using the first matching rule" do
        post = make_user_post("hello!")
        expect { described_class.process(post) }.to change { Post.count }.by(1)
        expect(Post.last.raw).to eq("First rule reply.")
      end
    end

    context "when the rule topic has no valid rules" do
      it "does not create any reply" do
        post = make_user_post("anything at all")
        expect { described_class.process(post) }.not_to change { Post.count }
      end
    end

    context "when autoresponder_topic_id is 0" do
      before { SiteSetting.autoresponder_topic_id = 0 }

      it "does nothing" do
        post = make_user_post("hello")
        expect { described_class.process(post) }.not_to change { Post.count }
      end
    end
  end

  describe ".invalidate_cache" do
    it "does not raise" do
      expect { described_class.invalidate_cache }.not_to raise_error
    end
  end
end
