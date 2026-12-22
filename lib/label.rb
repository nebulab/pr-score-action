# frozen_string_literal: true

# Keeps one label in sync with the complexity of a pull request.
#
# NOTE: the patch is only read as text. Never check out or run the code of the pull request
# here: with pull_request_target this runs with a token that can write.

require "erb"
require "open3"
require "pr_score"

GhError = Class.new(StandardError)

def gh(*args)
  out, err, status = Open3.capture3("gh", *args)
  raise GhError, "gh #{args.first(2).join(" ")} failed: #{err.strip}" unless status.success?

  out
end

# nil when there is nothing to score, or when GitHub refuses the patch because it is too large.
def report_for(number)
  commits = PrScore::Patches.parse(gh("pr", "diff", number, "--patch"))
  PrScore::Report.new(commits) if commits.any?
rescue GhError => e
  raise unless e.message.match?(/HTTP 406|too_large/)
end

def append(variable, text) = ENV[variable] && File.write(ENV[variable], "#{text}\n", mode: "a")

begin
  number = Integer(ENV.fetch("PR_NUMBER"), exception: false)&.to_s or
    raise ArgumentError, "no pull request here: run this action on the pull_request event"
  threshold = Float(ENV.fetch("THRESHOLD"))
  label = ENV.fetch("LABEL")
  labels = "repos/{owner}/{repo}/issues/#{number}/labels"

  report = report_for(number)
  easy = !report.nil? && report.complexity < threshold
  labeled = gh("api", "--paginate", labels, "--jq", ".[].name").lines(chomp: true).any? { _1.casecmp?(label) }

  gh("api", labels, "-f", "labels[]=#{label}") if easy && !labeled
  gh("api", "-X", "DELETE", "#{labels}/#{ERB::Util.url_encode(label)}") if labeled && !easy

  result = report ? "Complexity #{report.complexity}, easy is below #{threshold}" : "No score: no commits, or too large for GitHub"
  puts result
  append "GITHUB_OUTPUT", "complexity=#{report&.complexity}\neasy=#{easy}"
  append "GITHUB_STEP_SUMMARY", ["**#{result}**", *report&.suggestions&.map { "- #{_1}" }].join("\n\n")
rescue GhError, ArgumentError => e
  puts "::error::#{e.message.gsub("%", "%25").gsub("\n", "%0A")}"
  exit 1
end
