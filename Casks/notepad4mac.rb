cask "notepad4mac" do
  arch arm: "arm64", intel: "x86_64"

  version "1.7.0"
  sha256 arm:   "092a5c876db514b361cbbd4f3891f6eb2ffda8b8693349896059e8383b3fc662",
         intel: "a5b721e4c937e93a1d9ceaa72702c456f5b38d8fd55cf7570e6466b618bf1e14"

  url "https://github.com/jurek-zsl/Notepad4Mac/releases/download/v#{version}/Notepad4Mac-#{version}-#{arch}.dmg"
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
