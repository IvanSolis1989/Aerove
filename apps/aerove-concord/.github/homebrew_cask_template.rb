cask "aerove-concord" do
  version "VERSION"

  on_macos do
    arch arm: "arm64", intel: "amd64"

    sha256 arm:   "ARM_SHA256",
           intel: "AMD_SHA256"

    url "https://github.com/IvanSolis1989/Aerove/releases/download/concord-v#{version}/AEROVE-Concord-#{version}-macos-#{arch}.dmg"
  end

  name "AEROVE Concord"
  desc "Multi-platform proxy client based on the Concord core"
  homepage "https://github.com/IvanSolis1989/Aerove"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on :macos

  app "AEROVE Concord.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-rd", "com.apple.quarantine", "{{appdir}}/AEROVE Concord.app"],
        writable_paths: ["AEROVE Concord.app"],
        writable_base:  :appdir
  end

  uninstall quit: "dev.aerove.concord"

  zap trash: [
    "~/Library/Application Support/dev.aerove.concord",
    "~/Library/Caches/dev.aerove.concord",
    "~/Library/Preferences/dev.aerove.concord.plist",
    "~/Library/Saved Application State/dev.aerove.concord.savedState",
  ]
end
