cask "notepad4mac" do
  version "1.5.0"
  sha256 "825e368cf5614372d32c0be45ed0cb486e47a5263c85b38f4d5c80f162cbcea7"

  url "https://github.com/jurek-zsl/Notepad4Mac/releases/download/v#{version}/Notepad4Mac-#{version}.dmg"
  name "Notepad4Mac"
  desc "Tiny, fast Notepad-style text editor with skins"
  homepage "https://github.com/jurek-zsl/Notepad4Mac"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Notepad4Mac.app"
  binary "#{appdir}/Notepad4Mac.app/Contents/Resources/notepad4mac"

  zap trash: [
    "~/Library/Application Support/Notepad4Mac",
    "~/Library/Preferences/com.local.Notepad4Mac.plist",
    "~/Library/Saved Application State/com.local.Notepad4Mac.savedState",
  ]
end
