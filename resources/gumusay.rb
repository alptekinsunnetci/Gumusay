cask "gumusay" do
  version "__VERSION__"
  sha256 "__SHA256__"

  url "https://github.com/alptekinsunnetci/Gumusay/releases/download/v#{version}/Gumusay-#{version}.dmg"
  name "Gümüşay"
  desc "Digital audio workstation with on-device AI"
  homepage "https://github.com/alptekinsunnetci/Gumusay"

  livecheck do
    url :url
    strategy :github_latest
  end

  # Gümüşay > Check for Updates… installs new versions as well.
  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "Gumusay.app"

  # {not notarized
  # The app is ad-hoc signed, not notarized. Its download is checked against
  # the sha256 above; without the quarantine flag macOS starts it without the
  # "Apple could not verify" warning.
  postflight_steps do
    run "/usr/bin/xattr",
        args:         ["-dr", "com.apple.quarantine", "{{appdir}}/Gumusay.app"],
        must_succeed: false
  end
  # }

  zap trash: [
    "~/Library/Application Support/Gumusay",
    "~/Library/Preferences/net.sunnetci.Gumusay.plist",
    "~/Library/Saved Application State/net.sunnetci.Gumusay.savedState",
  ]

  # {not notarized
  caveats <<~EOS
    Gümüşay is not notarized by Apple. This cask removes the quarantine
    flag after installing, so the app opens without a Gatekeeper warning.
  EOS
  # }
end
