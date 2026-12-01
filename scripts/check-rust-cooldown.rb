require "json"
require "net/http"
require "open3"
require "time"
require "yaml"

module RustCooldown
  PINS = {
    "rust-toolchain" => ["rust-toolchain.toml", /^channel = "(\d+\.\d+\.\d+)"$/],
    "docker" => ["Dockerfile", /^FROM rust:([\w.-]+)@(sha256:[a-f0-9]{64})(?=\s|$)/]
  }.freeze

  def self.fetch_json(url)
    uri = URI(url)
    request = Net::HTTP::Get.new(uri)
    request["User-Agent"] = "rust-edu-cooldown"
    if uri.host == "api.github.com" && ENV["GITHUB_TOKEN"]
      request["Authorization"] = "Bearer #{ENV.fetch("GITHUB_TOKEN")}"
    end
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) do |http|
      response = http.request(request)
      response.value
      JSON.parse(response.body)
    end
  end

  def self.check_pin(ecosystem, previous, current, days, now)
    path, pattern = PINS.fetch(ecosystem)
    return if current == previous

    pin = pattern.match(current)
    raise "expected a pinned Rust version or a tagged Rust image with a SHA-256 digest" unless pin
    return if pattern.match(previous)&.captures == pin.captures

    line = current[0...pin.begin(0)].count("\n") + 1
    unless days.is_a?(Integer) && days.positive?
      raise "set cooldown.default-days for #{ecosystem} in .github/dependabot.yml"
    end
    version, digest = pin.captures
    if ecosystem == "docker"
      tag = yield("https://hub.docker.com/v2/namespaces/library/repositories/rust/tags/#{version}")
      unless tag["digest"] == digest
        raise "Docker Hub reports a different digest for rust:#{version}. Verify the proposed digest #{digest}"
      end
      date = tag["tag_last_pushed"]
    else
      release = yield("https://api.github.com/repos/rust-lang/rust/releases/tags/#{version}")
      raise "the Rust release tag differs from #{version}" unless release["tag_name"] == version
      date = release["published_at"]
    end
    unless date.is_a?(String) && date.match?(/(?:Z|[+-]\d\d:\d\d)\z/)
      raise "missing publication timestamp for #{version}"
    end
    eligible = Time.iso8601(date).utc + days * 86_400
    if now < eligible
      raise "#{version} is within its #{days}-day cooldown. Rerun on or after #{eligible.iso8601(6)}"
    end
    "#{path}: #{version} has cleared its #{days}-day cooldown"
  rescue StandardError => error
    raise "#{path}:#{line || 1}:1: error: #{error.message}"
  end

  def self.run
    base_ref = ENV.fetch("RUST_COOLDOWN_BASE", "origin/main")
    base, status = Open3.capture2("git", "merge-base", "--", "HEAD", base_ref)
    abort "Cannot find the comparison commit. Check that #{base_ref} is available locally." unless status.success?
    updates = YAML.safe_load(File.read(".github/dependabot.yml")).fetch("updates")
    now = Time.now
    passed = true
    PINS.each do |ecosystem, (path, _)|
      previous, status = Open3.capture2("git", "show", "#{base.strip}:#{path}")
      raise "cannot read #{path} at #{base.strip}" unless status.success?
      entry = updates.find { |item| item["package-ecosystem"] == ecosystem && item["directory"] == "/" }
      days = entry&.dig("cooldown", "default-days")
      result = check_pin(ecosystem, previous, File.read(path), days, now, &method(:fetch_json))
      puts result if result
    rescue StandardError => error
      warn error.message
      passed = false
    end
    passed
  end
end

exit(RustCooldown.run) if $PROGRAM_NAME == __FILE__
