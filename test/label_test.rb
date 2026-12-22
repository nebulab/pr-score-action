# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "open3"
require "tmpdir"

class LabelTest < Minitest::Test
  LABELS = "repos/{owner}/{repo}/issues/42/labels"
  COMMENTS = "repos/{owner}/{repo}/issues/42/comments"
  ADD = "api #{LABELS} -f labels[]=easy review\n"
  REMOVE = "api -X DELETE #{LABELS}/easy%20review\n"

  def test_adds_the_label_to_an_easy_pr
    assert_equal ADD, run_action(lines: 10)[:writes]
    assert_match(/complexity=3\.46\neasy=true/, @result[:output])
  end

  def test_keeps_the_label_when_it_is_already_there
    assert_empty run_action(lines: 10, labels: "bug\neasy review")[:writes]
  end

  def test_removes_the_label_when_the_pr_is_no_longer_easy
    assert_equal REMOVE, run_action(lines: 100, labels: "easy review")[:writes]
    assert_match(/easy=false/, @result[:output])
  end

  # GitHub treats "Easy Review" and "easy review" as the same label.
  def test_label_names_ignore_case
    assert_equal REMOVE, run_action(lines: 100, labels: "Easy Review")[:writes]
  end

  def test_leaves_a_hard_pr_and_other_labels_alone
    assert_empty run_action(lines: 100, labels: "bug\nvery easy review")[:writes]
  end

  # 63 lines score exactly 6.
  def test_the_threshold_itself_is_not_easy
    assert_empty run_action(lines: 63)[:writes]
    assert_equal ADD, run_action(lines: 63, "THRESHOLD" => "6.1")[:writes]
  end

  def test_a_pr_too_large_for_github_is_not_easy
    run_action(labels: "easy review", "FAKE_ERROR" => "could not find pull request diff: HTTP 406: Sorry, the diff exceeded the maximum number of files (300).")

    assert_equal [REMOVE, true], @result.values_at(:writes, :success)
  end

  def test_a_pr_without_commits_is_not_easy
    assert_equal ["", true], run_action(lines: 0).values_at(:writes, :success)
  end

  def test_other_errors_fail_and_change_nothing
    run_action(labels: "easy review", "FAKE_ERROR" => "HTTP 502: Bad Gateway")

    assert_equal ["", false], @result.values_at(:writes, :success)
    assert_match(/::error::.*502/, @result[:log])
  end

  def test_wrong_settings_fail
    refute run_action(lines: 1, "THRESHOLD" => "easy")[:success]
    refute run_action(lines: 1, "PR_NUMBER" => "")[:success]
    assert_match(/pull_request event/, @result[:log])
  end

  def test_posts_a_comment_the_first_time
    run_action(lines: 10)

    assert_equal ["POST", COMMENTS], @result[:comment].values_at("method", "path")
    assert_match(/\A<!-- pr-score -->\n### PR Score: Very easy \(3\.46\)$/, comment_body)
    assert_includes comment_body, "| aaaaaaaaaa | Very easy (3.46) | 100% | 10 of 10 | Add the rates |"
    assert_includes comment_body, "complexity 3.46 = log2("
  end

  def test_updates_its_own_comment
    run_action(comments: [comment(1, "Nice!"), comment(2, "<!-- pr-score -->\nold")])

    assert_equal ["PATCH", "repos/{owner}/{repo}/issues/comments/2"], @result[:comment].values_at("method", "path")
  end

  # Anyone can copy the marker, and the token can edit the comments of others.
  def test_never_touches_the_comment_of_someone_else
    run_action(comments: [comment(1, "<!-- pr-score -->\nmine", own: false), comment(2, "> <!-- pr-score -->")])

    assert_equal "POST", @result[:comment]["method"]
  end

  def test_comment_lists_the_suggestions
    run_action(lines: 600)

    assert_includes comment_body, "- aaaaaaaaaa looks heavy to review"
  end

  # Commit subjects come from anyone who can open a pull request.
  def test_comment_does_not_render_the_text_of_the_commits
    run_action(subject: "Ping @nebulab #1 <img src=x> [a](b) | ``` $c$")

    assert_includes comment_body, "| Ping @\u200Bnebulab #\u200B1 \\<img src=x\\> \\[a\\](b) \\| \\`\\`\\` <span>$</span>c<span>$</span> |"
    assert_match(/^````text$.*^````$/m, comment_body)
  end

  def test_comment_fits_the_limit_of_github
    run_action(commits: 250)
    assert_operator comment_body.size, :<=, 65_536
    assert_includes comment_body, "| Add the rates |"
    refute_includes comment_body, "<details>"

    run_action(commits: 250, subject: "Add #{"the rates " * 50}")
    assert_operator comment_body.size, :<=, 65_536
    assert_match(/PR Score: Moderate \(6/, comment_body)
  end

  def test_comment_says_when_there_is_no_score
    run_action(lines: 0, comments: [comment(2, "<!-- pr-score -->\nold")])

    assert_equal "PATCH", @result[:comment]["method"]
    assert_match(/no score/, comment_body)
  end

  def test_the_comment_can_be_turned_off
    assert_nil run_action("COMMENT" => "false")[:comment]
    assert_equal ADD, @result[:writes]
  end

  private

  def comment(id, body, own: true)
    { url: "https://github.com/o/r/pull/42#issuecomment-#{id}", body:, viewerDidAuthor: own }
  end

  def comment_body = @result[:comment]["body"]

  def run_action(lines: 1, labels: "", comments: [], commits: 1, subject: "Add the rates", **env)
    Dir.mktmpdir do |dir|
      path = ->(name) { File.join(dir, name).tap { FileUtils.touch(_1) } }
      File.write(path.("patch"), lines.zero? ? "" : patch(lines, subject) * commits)
      File.write(path.("comments"), JSON.generate(comments:))
      env = { "PATH" => "#{__dir__}:#{ENV["PATH"]}", "PR_NUMBER" => "42", "LABEL" => "easy review", "THRESHOLD" => "6", "COMMENT" => "true",
              "FAKE_COMMENTS" => path.("comments"), "FAKE_POSTED" => path.("posted"),
              "FAKE_PATCH" => path.("patch"), "FAKE_LOG" => path.("writes"), "FAKE_LABELS" => labels,
              "GITHUB_OUTPUT" => path.("output"), "GITHUB_STEP_SUMMARY" => path.("summary"), **env }
      log, status = Open3.capture2e(env, "ruby", File.expand_path("../lib/label.rb", __dir__))
      @result = { log:, success: status.success?, writes: File.read(path.("writes")), output: File.read(path.("output")),
                  comment: (JSON.parse(File.read(path.("posted"))) unless File.empty?(path.("posted"))) }
    end
  end

  def patch(lines, subject)
    <<~PATCH
      From #{"a" * 40} Mon Sep 17 00:00:00 2001
      From: T <t@example.com>
      Subject: [PATCH] #{subject}

      Because.
      ---
       a.rb | #{lines} +

      diff --git a/a.rb b/a.rb
      --- /dev/null
      +++ b/a.rb
      @@ -0,0 +1,#{lines} @@
      #{(1..lines).map { "+rate_#{_1} = #{_1 * 7}" }.join("\n")}
    PATCH
  end
end
