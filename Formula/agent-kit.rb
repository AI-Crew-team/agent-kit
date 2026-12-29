# Installs from the kit's own repository:
#   brew tap AI-Crew-team/agent-kit https://github.com/AI-Crew-team/agent-kit.git
#   brew install AI-Crew-team/agent-kit/agent-kit
# `revision` is the commit of the tag, so this file changes in the commit after a release.
class AgentKit < Formula
  desc "Teach your coding agents how you work"
  homepage "https://github.com/AI-Crew-team/agent-kit"
  url "https://github.com/AI-Crew-team/agent-kit.git",
      tag:      "v0.0.6",
      revision: "d6b8095e3854402d1ee991df51e9431dd61fbd5a"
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
