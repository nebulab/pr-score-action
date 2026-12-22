# frozen_string_literal: true

require "minitest/autorun"
require "open3"
require "tmpdir"

class LabelTest < Minitest::Test
  LABELS = "repos/{owner}/{repo}/issues/42/labels"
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

  private

  def run_action(lines: 1, labels: "", **env)
    Dir.mktmpdir do |dir|
      path = ->(name) { File.join(dir, name).tap { FileUtils.touch(_1) } }
      File.write(path.("patch"), lines.zero? ? "" : patch(lines))
      env = { "PATH" => "#{__dir__}:#{ENV["PATH"]}", "PR_NUMBER" => "42", "LABEL" => "easy review", "THRESHOLD" => "6",
              "FAKE_PATCH" => path.("patch"), "FAKE_LOG" => path.("writes"), "FAKE_LABELS" => labels,
              "GITHUB_OUTPUT" => path.("output"), "GITHUB_STEP_SUMMARY" => path.("summary"), **env }
      log, status = Open3.capture2e(env, "ruby", File.expand_path("../lib/label.rb", __dir__))
      @result = { log:, success: status.success?, writes: File.read(path.("writes")), output: File.read(path.("output")) }
    end
  end

  def patch(lines)
    <<~PATCH
      From #{"a" * 40} Mon Sep 17 00:00:00 2001
      From: T <t@example.com>
      Subject: [PATCH] Add the rates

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
