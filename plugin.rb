# frozen_string_literal: true

# name: discourse-autoresponder
# about: Automatically replies to posts based on regex rules defined in a topic.
# version: 2026.1
# authors: Communiteq
# url: https://github.com/communiteq/discourse-autoresponder

enabled_site_setting :autoresponder_enabled

require_relative "lib/rule_parser"
require_relative "lib/rule_engine"

after_initialize do
  # ---------------------------------------------------------------------------
  # Evaluate every new post against the configured rules.
  # ---------------------------------------------------------------------------
  on(:post_created) do |post|
    next if post.blank?

    # Ignore staff, system user, and whispers
    next if post.user&.staff?
    next if post.user_id == Discourse::SYSTEM_USER_ID
    next if post.post_type == Post.types[:whisper]

    # Ignore posts inside the rule topic itself
    rule_topic_id = SiteSetting.autoresponder_topic_id.to_i
    next if rule_topic_id == 0
    next if post.topic_id == rule_topic_id
    DiscourseAutoresponder::RuleEngine.process(post)
  end

  # ---------------------------------------------------------------------------
  # Cache invalidation — bust the rule cache whenever the rule topic changes.
  # ---------------------------------------------------------------------------
  on(:post_created) do |post|
    rule_topic_id = SiteSetting.autoresponder_topic_id.to_i
    if rule_topic_id != 0 && post.topic_id == rule_topic_id
      DiscourseAutoresponder::RuleEngine.invalidate_cache
    end
  end

  on(:post_edited) do |post|
    rule_topic_id = SiteSetting.autoresponder_topic_id.to_i
    if rule_topic_id != 0 && post.topic_id == rule_topic_id
      DiscourseAutoresponder::RuleEngine.invalidate_cache
    end
  end

  on(:post_destroyed) do |post|
    rule_topic_id = SiteSetting.autoresponder_topic_id.to_i
    if rule_topic_id != 0 && post.topic_id == rule_topic_id
      DiscourseAutoresponder::RuleEngine.invalidate_cache
    end
  end
end
