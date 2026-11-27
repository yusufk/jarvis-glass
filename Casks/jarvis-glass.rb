cask "jarvis-glass" do
  version "0.1.0"
  sha256 "ed57ae981f7253fb39d12689f0fc5672623faa3936d2ededca6ae2821ccef899"

  url "https://github.com/yusufk/jarvis-glass/releases/download/v#{version}/JarvisGlass-v#{version}-macos-universal.zip"
  name "JarvisGlass"
  desc "Native macOS 26 (Tahoe) Liquid Glass desktop HUD inspired by J.A.R.V.I.S."
  homepage "https://github.com/yusufk/jarvis-glass"

  depends_on macos: ">= :sequoia"

  app "JarvisGlass.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/JarvisGlass.app"],
                   sudo: false
  end

  zap trash: [
    "~/.jarvis-glass",
    "/tmp/jarvis-glass.sock",
  ]
end
