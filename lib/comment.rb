# frozen_string_literal: true

require "pr_score"
require "pr_score/explainer"
require "stringio"

# The text of the comment: the score, the commits, the suggestions, and how the score is calculated.
#
# NOTE: subjects and code come from anyone who can open a pull request. Pass them through
# `plain` or `code_block`, so they can't add formatting or images, or notify people.
class Comment
  MARKER = "<!-- pr-score -->"
  MAX_SIZE = 65_536 # GitHub refuses longer comments
  NO_SCORE = "### PR Score: no score\n\nThere are no commits, or the pull request is too large for GitHub to give its patch."

  def initialize(report)
    @report = report
  end

  # The longest version that GitHub accepts.
  def to_s
    return "#{MARKER}\n#{NO_SCORE}" unless @report

    parts = [header, commits, suggestions, calculation, footer]
    versions = [parts, parts - [calculation], [header, footer]]
    versions.map { [MARKER, *_1.compact].join("\n") }.find { _1.size <= MAX_SIZE }
  end

  private

  def header
    <<~MARKDOWN
      ### PR Score: #{@report.rating}

      Lower is better: below 6 is good, 6 to 9 is acceptable, 9 or more could be worth splitting.
    MARKDOWN
  end

  def commits
    rows = @report.commit_scores.map do |score|
      lines = "#{score.effective_size.round} of #{score.analysis.raw_lines}"
      "| #{score.commit.short_sha} | #{score.rating} | #{PrScore.percent(score.clarity)} | #{lines} | #{plain(score.commit.subject)} |"
    end
    <<~MARKDOWN
      | Commit | Complexity | Message clarity | Effective lines | Subject |
      |---|---|--:|--:|---|
      #{rows.join("\n")}
    MARKDOWN
  end

  def suggestions
    return if @report.suggestions.empty?

    "**Suggestions**\n\n#{@report.suggestions.map { "- #{plain(_1)}\n" }.join}"
  end

  def calculation
    @calculation ||= <<~MARKDOWN
      <details>
      <summary>How the score is calculated</summary>

      #{code_block(explanation)}

      </details>
    MARKDOWN
  end

  def footer
    "<sub>Complexity is the effort to review, lower is better. " \
      "Message clarity is how well a commit message explains the change, higher is better. " \
      "These are estimates from the shape of the commits, by [pr_score](https://github.com/nebulab/pr_score).</sub>"
  end

  def explanation
    io = StringIO.new
    explainer = PrScore::Explainer.new(io, level: 2)
    @report.commit_scores.each { explainer.commit(_1) }
    explainer.report(@report)
    io.string.chomp
  end

  # A backslash doesn't stop mentions, references to issues and $math$: the first two need an
  # invisible space, the last one a tag.
  def plain(text)
    text.to_s.gsub(/[\\`*_~\[\]<>|&]/) { "\\#{_1}" }
        .gsub(/[@#]/) { "#{_1}\u200B" }
        .gsub("$", "<span>$</span>")
  end

  def code_block(text)
    fence = "`" * [3, *text.scan(/`+/).map { _1.size + 1 }].max
    "#{fence}text\n#{text}\n#{fence}"
  end
end
