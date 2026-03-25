# frozen_string_literal: true

module DiscourseAutoresponder
  class RuleParser
    INCLUDE_RE_DIR = /^\/include_re:\s*(.+)$/i
    EXCLUDE_RE_DIR = /^\/exclude_re:\s*(.+)$/i
    INCLUDE_DIR    = /^\/include:\s*(.+)$/i
    EXCLUDE_DIR    = /^\/exclude:\s*(.+)$/i
    USER_RE        = /^\/user:\s*(\S+)$/i

    # Parse all posts from the rule topic into an array of rule hashes.
    # Returns an empty array if the topic is not found or has no valid rules.
    def self.parse_topic(topic_id)
      topic = Topic.find_by(id: topic_id)
      return [] unless topic

      topic
        .posts
        .where(post_type: Post.types[:regular])
        .where.not(user_id: Discourse::SYSTEM_USER_ID)
        .order(:post_number)
        .map { |post| parse_post(post.raw) }
        .compact
    end

    # Normalise Unicode "fancy" quote characters that Discourse (and many
    # browsers / rich-text editors) substitute for plain ASCII quotes.
    # Called once at the top of parse_post so every directive and reply body
    # is already clean before any further processing.
    def self.normalize_quotes(str)
      str
        .gsub(/[\u2018\u2019\u201A\u201B\u2032\u2035]/, "'") # ' ' ‚ ‛ ′ ‵ → '
        .gsub(/[\u201C\u201D\u201E\u201F\u2033\u2036]/, '"') # " " „ ‟ ″ ‶ → "
    end

    # Parse a single post's raw content into a rule hash, or nil if invalid.
    def self.parse_post(raw)
      lines = normalize_quotes(raw).lines.map(&:chomp)

      include_pattern = nil
      exclude_pattern = nil
      include_words   = nil
      exclude_words   = nil
      username        = nil
      reply_lines     = []
      in_reply        = false

      lines.each do |line|
        if in_reply
          reply_lines << line
        elsif line.strip == "---"
          # Explicit separator between directives and reply content
          in_reply = true
        elsif (m = line.match(INCLUDE_RE_DIR))
          include_pattern = m[1].strip
        elsif (m = line.match(EXCLUDE_RE_DIR))
          exclude_pattern = m[1].strip
        elsif (m = line.match(INCLUDE_DIR))
          include_words = m[1].strip
        elsif (m = line.match(EXCLUDE_DIR))
          exclude_words = m[1].strip
        elsif (m = line.match(USER_RE))
          username = m[1].strip
        end
      end

      return nil if include_pattern.blank? && include_words.blank?

      include_regex = build_include_regex(include_pattern, include_words)
      return nil if include_regex.nil?

      exclude_regex = build_exclude_regex(exclude_pattern, exclude_words)

      reply_raw = reply_lines.join("\n").strip
      return nil if reply_raw.blank?

      {
        include: include_regex,
        exclude: exclude_regex,
        username: username,
        reply_raw: reply_raw,
      }
    end

    # Build the include regex from an optional raw pattern and/or a word list.
    def self.build_include_regex(pattern, words)
      parts = []
      if pattern.present?
        r = safe_compile(pattern)
        return nil if r.nil? # invalid include_re → skip rule
        parts << r.source
      end
      if words.present?
        word_part = words_to_regex_source(words)
        parts << word_part if word_part
      end
      return nil if parts.empty?
      # All parts must match (AND semantics within include)
      combined = parts.map { |p| "(?=.*(?:#{p}))" }.join
      safe_compile("\\A#{combined}")
    end

    # Build the exclude regex from an optional raw pattern and/or a word list.
    # Returns nil if neither is present or both are invalid.
    def self.build_exclude_regex(pattern, words)
      parts = []
      if pattern.present?
        r = safe_compile(pattern)
        parts << r.source if r
      end
      if words.present?
        word_part = words_to_regex_source(words)
        parts << word_part if word_part
      end
      return nil if parts.empty?
      # Any part matching triggers exclusion (OR semantics for exclude)
      combined = parts.join("|")
      safe_compile(combined)
    end

    # Parse a CSV word list (quoted or unquoted) and return a regex source
    # string that matches any of those words as whole words.
    # e.g. '"strawberry jam",apple,pear' → '\b(?:strawberry\ jam|apple|pear)\b'
    def self.words_to_regex_source(words_str)
      tokens = []
      remaining = words_str.strip
      until remaining.empty?
        if remaining.start_with?('"')
          # Quoted token
          close = remaining.index('"', 1)
          break unless close
          tokens << remaining[1...close]
          remaining = remaining[(close + 1)..].lstrip.delete_prefix(",").lstrip
        else
          # Unquoted token — read until next comma
          comma = remaining.index(",")
          if comma
            tokens << remaining[0...comma].strip
            remaining = remaining[(comma + 1)..].lstrip
          else
            tokens << remaining.strip
            remaining = ""
          end
        end
      end
      return nil if tokens.empty?
      escaped = tokens.map { |t| Regexp.escape(t) }.join("|")
      "(?<![\\w-])(?:#{escaped})(?![\\w-])"
    end

    # Compile a regex safely, returning nil on error.
    def self.safe_compile(pattern)
      Regexp.new(pattern, Regexp::IGNORECASE)
    rescue RegexpError => e
      Rails.logger.warn("[DiscourseAutoresponder] Invalid regex '#{pattern}': #{e.message}")
      nil
    end
  end
end
