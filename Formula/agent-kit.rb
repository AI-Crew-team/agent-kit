# Installs from the kit's own repository:
#   brew tap AI-Crew-team/agent-kit https://github.com/AI-Crew-team/agent-kit.git
#   brew install AI-Crew-team/agent-kit/agent-kit
# It installs only homebrew/agent-kit.sh, a launcher that downloads the newest release of the kit. So this file changes
# only when the launcher does, not at every release: then, before the release, point `revision` at the commit on main that
# holds the new launcher, and give a `version` line in place of `tag`. bin/check-formula checks it.
class AgentKit < Formula
  desc "Teach your coding agents how you work"
  homepage "https://github.com/AI-Crew-team/agent-kit"
  url "https://github.com/AI-Crew-team/agent-kit.git",
      tag:      "v0.0.7",
      revision: "8b030b4e8a49be48618c395e06de3c11d235ae9f"
  license "MIT"

  depends_on "gitleaks"
  depends_on "jq"
  depends_on :macos
  depends_on "node"

  def install
    bin.install "homebrew/agent-kit.sh" => "agent-kit"
  end

  test do
    system "bash", "-n", bin/"agent-kit"
  end
end
