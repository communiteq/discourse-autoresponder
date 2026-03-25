# frozen_string_literal: true

RSpec.describe "Autoresponder integration" do
  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }
  fab!(:regular_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:staff_user) { Fabricate(:moderator, refresh_auto_groups: true) }
  fab!(:rule_topic) { Fabricate(:topic, user: admin) }

  before do
    SiteSetting.autoresponder_topic_id = rule_topic.id
    DiscourseAutoresponder::RuleEngine.invalidate_cache
    Jobs.run_immediately!
  end

  def post_to_rule_topic(raw)
    post = PostCreator.create!(
      admin,
      topic_id: rule_topic.id,
      raw: raw,
      skip_validations: true,
    )
    DiscourseAutoresponder::RuleEngine.invalidate_cache
    post
  end

  def post_as(user, raw)
    topic = Fabricate(:topic)
    PostCreator.create!(
      user,
      topic_id: topic.id,
      raw: raw,
      skip_validations: true,
    )
  end

  context "when a regular user posts matching content" do
    before do
      post_to_rule_topic("/include_re: discount\n---\nThanks for mentioning our discount!")
    end

    it "automatically replies" do
      post = post_as(regular_user, "Check out this great discount today!")
      replies = Post.where(topic_id: post.topic_id).where.not(id: post.id)
      expect(replies.count).to eq(1)
      expect(replies.first.raw).to eq("Thanks for mentioning our discount!")
    end
  end

  context "when a staff user posts matching content" do
    before { post_to_rule_topic("/include_re: discount\n---\nStaff discount reply.") }

    it "does not reply" do
      post = post_as(staff_user, "Check out this great discount today!")
      replies = Post.where(topic_id: post.topic_id).where.not(id: post.id)
      expect(replies.count).to eq(0)
    end
  end

  context "when the system user posts matching content" do
    before { post_to_rule_topic("/include_re: discount\n---\nSystem user reply.") }

    it "does not reply" do
      topic = Fabricate(:topic)
      post = PostCreator.create!(
        Discourse.system_user,
        topic_id: topic.id,
        raw: "Check out this great discount today!",
        skip_validations: true,
      )
      replies = Post.where(topic_id: post.topic_id).where.not(id: post.id)
      expect(replies.count).to eq(0)
    end
  end

  context "when a post is made inside the rule topic itself" do
    it "does not trigger a reply" do
      initial_count = Post.count
      PostCreator.create!(
        regular_user,
        topic_id: rule_topic.id,
        raw: "discount mentioned inside the rule topic",
        skip_validations: true,
      )
      expect(Post.count).to eq(initial_count + 1)
    end
  end

  context "when autoresponder_topic_id is 0" do
    before { SiteSetting.autoresponder_topic_id = 0 }

    it "does nothing even if a rule topic was previously configured" do
      post = post_as(regular_user, "discount for everyone!")
      replies = Post.where(topic_id: post.topic_id).where.not(id: post.id)
      expect(replies.count).to eq(0)
    end
  end

  context "with word-list include and exclude" do
    before { post_to_rule_topic("/include: apple\n/exclude: juice\n---\nNice apple!") }

    it "replies when include matches and exclude does not" do
      post = post_as(regular_user, "I really like apple pie")
      replies = Post.where(topic_id: post.topic_id).where.not(id: post.id)
      expect(replies.count).to eq(1)
    end

    it "does not reply when the exclude word is present" do
      post = post_as(regular_user, "apple juice is tasty")
      replies = Post.where(topic_id: post.topic_id).where.not(id: post.id)
      expect(replies.count).to eq(0)
    end
  end

  context "when a rule has an invalid include regex" do
    before { post_to_rule_topic("/include_re: [invalid(\n---\nThis rule should be skipped.") }

    it "does not crash and does not reply" do
      expect { post_as(regular_user, "anything here") }.not_to raise_error
      post = post_as(regular_user, "anything here again")
      replies = Post.where(topic_id: post.topic_id).where.not(id: post.id)
      expect(replies.count).to eq(0)
    end
  end

  context "when editing a rule post busts the cache" do
    it "picks up the new rule after editing" do
      rule_post = post_to_rule_topic("/include_re: oldkeyword\n---\nOld reply.")

      post = post_as(regular_user, "oldkeyword mention")
      expect(Post.where(topic_id: post.topic_id).where.not(id: post.id).count).to eq(1)

      PostRevisor.new(rule_post, rule_post.topic).revise!(
        admin,
        raw: "/include_re: newkeyword\n---\nNew reply.\n",
      )
      DiscourseAutoresponder::RuleEngine.invalidate_cache

      post2 = post_as(regular_user, "oldkeyword mention again")
      expect(Post.where(topic_id: post2.topic_id).where.not(id: post2.id).count).to eq(0)

      post3 = post_as(regular_user, "newkeyword here")
      expect(Post.where(topic_id: post3.topic_id).where.not(id: post3.id).count).to eq(1)
    end
  end
end
