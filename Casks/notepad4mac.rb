cask "notepad4mac" do
  arch arm: "arm64", intel: "x86_64"

  version "1.6.0"
  sha256 arm:   "543b4dbd156424bdbcde321ea88d420670c467fa0dbe2891afb1e11a8a2953a3",
         intel: "8fe980932e10b3532a5db4615a43d74086a5485c16804c03272caff96857516e"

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
