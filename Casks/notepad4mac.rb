cask "notepad4mac" do
  version "1.5.1"
  sha256 "ca93d2a43a0aa99fc1661c32918805aaf2cd098dc32f9bb12c4881cf603f2982"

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
