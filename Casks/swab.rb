cask "swab" do
  version "2.0.0"
  sha256 "8c6bd6fba3290fcdf32492ac32b31814144a43c157c55ca08faa9d1448d04f73"

  url "https://github.com/jxnxts/swab/releases/download/v#{version}/Swab.dmg",
      verified: "github.com/jxnxts/swab/"
  name "Swab"
  desc "Frees disk space and memory from the menu bar and the terminal"
  homepage "https://swab.jonatassoares.com/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Swab.app"
  binary "#{appdir}/Swab.app/Contents/Helpers/swab"

  uninstall quit: "io.github.jxnxts.swab"

  zap trash: [
    "~/Library/Application Support/Swab",
    "~/Library/Preferences/io.github.jxnxts.swab.plist",
  ]

  caveats <<~EOS
    Swab is not notarized by Apple yet, so macOS stops it the first time.
    Open Swab once, then go to System Settings > Privacy & Security and
    choose Open Anyway.

    This cask and the swab formula both install the swab command. Install one of them.
  EOS
end
