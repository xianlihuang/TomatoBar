cask "tomatobar" do
  version "4.1.1"
  sha256 :no_check

  url "https://github.com/xianlihuang/TomatoBar/releases/download/v#{version}/TomatoBar-#{version}.zip"
  name "TomatoBar"
  desc "Menu bar Pomodoro timer with focus ambience and local statistics"
  homepage "https://github.com/xianlihuang/TomatoBar"

  livecheck do
    url :url
    strategy :github_latest
  end

  app "TomatoBar.app"

  caveats <<~EOS
    TomatoBar is ad-hoc signed and not notarized. If macOS blocks the first
    launch, right-click TomatoBar in /Applications and choose Open, or allow
    it under System Settings > Privacy & Security.
  EOS
end
