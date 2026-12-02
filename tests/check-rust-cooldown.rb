require "minitest/autorun"
require_relative "../scripts/check-rust-cooldown"

class RustCooldownTest < Minitest::Test
  OLD_RUST = "channel = \"1.100.0\"\n"
  NEW_RUST = "channel = \"1.100.1\"\n"
  TAG = "1.100.1-slim-trixie"
  DIGEST = "sha256:#{'a' * 64}"
  IMAGE = "FROM rust:#{TAG}@#{DIGEST} AS toolchain\n"
  OLD_IMAGE = IMAGE.sub(DIGEST, "sha256:#{'b' * 64}")
  PUSHED = "2026-12-01T01:44:57.709379Z"
  ELIGIBLE = Time.iso8601("2026-12-08T01:44:57.709379Z")

  def test_seven_full_days_from_rust_publication
    release = {"tag_name" => "1.100.1", "published_at" => PUSHED}
    fetch = lambda do |url|
      assert_equal "https://api.github.com/repos/rust-lang/rust/releases/tags/1.100.1", url
      release
    end
    error = assert_raises(RuntimeError) do
      RustCooldown.check_pin("rust-toolchain", OLD_RUST, NEW_RUST, 7, ELIGIBLE - 0.001, &fetch)
    end
    assert_includes error.message, ELIGIBLE.iso8601(6)
    RustCooldown.check_pin("rust-toolchain", OLD_RUST, NEW_RUST, 7, ELIGIBLE, &fetch)
  end

  def test_digest_only_update_uses_the_matching_push_time
    fetch = lambda do |url|
      assert_equal "https://hub.docker.com/v2/namespaces/library/repositories/rust/tags/#{TAG}", url
      {"digest" => DIGEST, "tag_last_pushed" => PUSHED, "last_updated" => "2025-01-01T00:00:00Z"}
    end
    assert_raises(RuntimeError) do
      RustCooldown.check_pin("docker", OLD_IMAGE, IMAGE, 7, ELIGIBLE - 0.001, &fetch)
    end
    RustCooldown.check_pin("docker", OLD_IMAGE, IMAGE, 7, ELIGIBLE, &fetch)
  end

  def test_unknown_dates_and_wrong_artifacts_block_updates
    [{"digest" => "sha256:#{'c' * 64}", "tag_last_pushed" => PUSHED},
     {"digest" => DIGEST}, {"digest" => DIGEST, "tag_last_pushed" => "invalidZ"}].each do |response|
      assert_raises(RuntimeError) { RustCooldown.check_pin("docker", OLD_IMAGE, IMAGE, 7, ELIGIBLE) { response } }
    end
    assert_raises(RuntimeError) do
      RustCooldown.check_pin("rust-toolchain", OLD_RUST, NEW_RUST, 7, ELIGIBLE) do
        {"tag_name" => "1.99.0", "published_at" => PUSHED}
      end
    end
    assert_raises(RuntimeError) do
      RustCooldown.check_pin("rust-toolchain", OLD_RUST, NEW_RUST, 7, ELIGIBLE) { raise IOError, "registry unavailable" }
    end
  end

  def test_edits_that_keep_the_same_pin_do_not_contact_the_registry
    offline = ->(url) { flunk "unexpected request for #{url}" }
    RustCooldown.check_pin("docker", IMAGE, IMAGE + "WORKDIR /src\n", 7, ELIGIBLE, &offline)
    RustCooldown.check_pin("rust-toolchain", NEW_RUST, NEW_RUST + "profile = \"minimal\"\n", 7, ELIGIBLE, &offline)
  end
end
