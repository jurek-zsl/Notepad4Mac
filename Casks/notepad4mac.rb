cask "notepad4mac" do
  arch arm: "arm64", intel: "x86_64"

  version "1.7.1"
  sha256 arm:   "56de6808360ba956b6ac362c3695c605b9de8389db90fa4dc32a3f1b1a5f8230",
         intel: "6535d44a2385fd25fcab9e6afa22f0dbf545cfb036e85c0c9738840db1c8f5e5"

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
