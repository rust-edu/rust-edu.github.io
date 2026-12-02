require "minitest/autorun"
require "yaml"

class PagesTriggerTest < Minitest::Test
  # YAML 1.1 readers load the unquoted GitHub Actions key "on" as true.
  WORKFLOW = YAML.safe_load(File.read(".github/workflows/deploy.yml"))
  EVENTS = WORKFLOW.fetch("on") { WORKFLOW.fetch(true) }

  def publishes?(*paths)
    ignored = EVENTS.fetch("push").fetch("paths-ignore")
    paths.any? do |path|
      ignored.none? { |pattern| File.fnmatch?(pattern, path, File::FNM_DOTMATCH) }
    end
  end

  def test_production_branch_and_manual_deploys
    assert_equal ["main"], EVENTS.fetch("push").fetch("branches")
    assert EVENTS.key?("workflow_dispatch")
  end

  def test_edits_that_skip_publication
    paths = %w[generator/crates/site/src/build.rs generator/README.md docs/editing.md
               docs/design/plan.md README.md AGENTS.md SECURITY.md LICENSE
               .agents/skills/new-news-post/SKILL.md .claude/CLAUDE.md .gemini/settings.json
               .github/workflows/ci.yml .github/pull_request_template.md .github/dependabot.yml
               .github/annotate-errors.sed]
    paths.each { |path| refute publishes?(path), path }
    refute publishes?(*paths)
  end

  def test_site_build_inputs_and_mixed_pushes
    paths = %w[content/news/post.md layouts/page.html static/CNAME site.yaml urls.yaml
               generator.rev Makefile Dockerfile .dockerignore rust-toolchain.toml
               scripts/resolve-generator.sh scripts/check-generator-lock.sh tests/check-feed-ids.sh
               .github/workflows/deploy.yml new-input]
    paths.each { |path| assert publishes?(path), path }
    assert publishes?("generator/Cargo.lock", "docs/guide.md", "generator.rev")
  end
end
