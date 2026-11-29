class Xepak < Formula
  desc "Declarative REST,RPC,MCP server builder. TOML-backed DSL with optional Lua scripting. SQLite-based."
  homepage "https://github.com/rustrum/xepak"
  version "0.1.1"
  license any_of: ["MIT", :cannot_represent]

  on_macos do
    on_arm do
      url "https://github.com/rustrum/xepak/releases/download/v#{version}/xepak-aarch64-apple-darwin.tar.gz"
      sha256 "570de90ee090c4dc23293271a3319f00d0b0fca28252e43dd676071ad85ddc02"
    end

    on_intel do
      odie "Xepak does not provide an Intel macOS build"
    end
  end

  on_linux do
    on_intel do
      url "https://github.com/rustrum/xepak/releases/download/v#{version}/xepak-x86_64-unknown-linux-gnu.tar.gz"
      sha256 "a065b3057072543f6c69d104c1d73867b4ddc725d906ec3f02b6d58906c0b9eb"
    end

    on_arm do
      url "https://github.com/rustrum/xepak/releases/download/v#{version}/xepak-aarch64-unknown-linux-gnu.tar.gz"
      sha256 "2756a25c11d83ee0074c226e6ed712e43d5d57a0c081f39be6f9aa94d753fcc0"
    end
  end

  def install
    # archive contains only a single binary at the root:
    bin.install "xepak"
  end

  test do
    # todo: make version check later
    # assert_match version.to_s, shell_output("#{bin}/xepak --version")
    assert_predicate bin/"xepak", :executable?
  end
end
