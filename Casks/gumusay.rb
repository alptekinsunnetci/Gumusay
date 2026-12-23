cask "gumusay" do
  version "0.1.0"
  sha256 "4fa3d3ce53fc48c7e5547601e31a02ba4b0486f73c08012bda2c0a9a280c9adc"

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

  # The app is ad-hoc signed, not notarized. Its download is checked against
  # the sha256 above; without the quarantine flag macOS starts it without the
  # "Apple could not verify" warning.
  postflight_steps do
    run "/usr/bin/xattr",
        args:         ["-dr", "com.apple.quarantine", "{{appdir}}/Gumusay.app"],
        must_succeed: false
  end

  zap trash: [
    "~/Library/Application Support/Gumusay",
    "~/Library/Preferences/net.sunnetci.Gumusay.plist",
    "~/Library/Saved Application State/net.sunnetci.Gumusay.savedState",
  ]

  caveats <<~EOS
    Gümüşay is not notarized by Apple. This cask removes the quarantine
    flag after installing, so the app opens without a Gatekeeper warning.
  EOS
end
