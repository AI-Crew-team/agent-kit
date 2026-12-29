# Installs from the kit's own repository, private or public:
#   brew tap AI-Crew-team/agent-kit https://github.com/AI-Crew-team/agent-kit.git
#   brew install AI-Crew-team/agent-kit/agent-kit
# While the repository is private, sign in first: gh auth login, then gh auth setup-git.
# `revision` is the commit of the tag, so this file changes in the commit after a release.
class AgentKit < Formula
  desc "Teach your coding agents how you work"
  homepage "https://github.com/AI-Crew-team/agent-kit"
  url "https://github.com/AI-Crew-team/agent-kit.git",
      tag:      "v0.0.4",
      revision: "f169b0f313ae2120a194aefd5989ccacff48c8d4"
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
