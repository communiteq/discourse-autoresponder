# frozen_string_literal: true

module DiscourseAutoresponder
  class RuleEngine
    CACHE_KEY = "discourse_autoresponder_rules"
    CACHE_TTL  = 10.minutes

    # Evaluate a post against all rules and fire a reply if one matches.
    def self.process(post)
      rules = cached_rules
      return if rules.empty?

      content = post.raw
      rule = rules.find { |r| matches?(r, content) }
      return unless rule

      reply_as = resolve_user(rule[:username])
      create_reply(post, rule[:reply_raw], reply_as)
    end

    # Invalidate the rule cache (called when the rule topic changes).
    def self.invalidate_cache
      Discourse.cache.delete(CACHE_KEY)
    end

    # ---------------------------------------------------------------------------
    private
    # ---------------------------------------------------------------------------

    def self.cached_rules
      Discourse.cache.fetch(CACHE_KEY, expires_in: CACHE_TTL) do
        topic_id = SiteSetting.autoresponder_topic_id.to_i
        return [] if topic_id == 0

        RuleParser.parse_topic(topic_id)
      end
    end

    def self.matches?(rule, content)
      return false unless rule[:include].match?(content)
      return false if rule[:exclude]&.match?(content)
      true
    end

    def self.resolve_user(username)
      return Discourse.system_user if username.blank?
      User.find_by(username_lower: username.downcase) || Discourse.system_user
    end

    def self.create_reply(post, raw, user)
      PostCreator.create!(
        user,
        topic_id:             post.topic_id,
        raw:                  raw,
        reply_to_post_number: post.post_number,
        skip_validations:     true,
      )
    rescue => e
      Rails.logger.error("[DiscourseAutoresponder] Failed to create reply: #{e.message}")
    end
  end
end
