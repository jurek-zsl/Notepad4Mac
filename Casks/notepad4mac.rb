cask "notepad4mac" do
  version "1.2.0"
  sha256 "fa97adf0ccdcbe8bb6f3b50da063395b05745d7fa81689508755a0e6d882b580"

  url "https://github.com/jurek-zsl/Notepad4Mac/releases/download/v#{version}/Notepad4Mac-#{version}.dmg"
  name "Notepad4Mac"
  desc "Tiny, fast Notepad-style text editor with skins"
  homepage "https://github.com/jurek-zsl/Notepad4Mac"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Notepad4Mac.app"
  binary "#{appdir}/Notepad4Mac.app/Contents/Resources/notepad4mac"

  zap trash: [
    "~/Library/Application Support/Notepad4Mac",
    "~/Library/Preferences/com.local.Notepad4Mac.plist",
    "~/Library/Saved Application State/com.local.Notepad4Mac.savedState",
  ]
end
