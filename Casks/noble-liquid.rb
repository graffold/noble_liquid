cask "noble-liquid" do
  version "0.1.9"
  sha256 :no_check

  url "https://github.com/graffold/noble_liquid/releases/download/v#{version}/NobleLiquid-macOS.dmg"
  name "Noble Liquid"
  desc "A cozy brewery you run yourself"
  homepage "https://github.com/graffold/noble_liquid"

  app "Noble Liquid.app"

  # Current Homebrew Cask style uses postflight_steps (legacy postflight is
  # deprecated). Unsigned / ad-hoc builds are quarantined on download; strip
  # that so Gatekeeper does not block first launch. {{appdir}} is the
  # install-time Applications folder token.
  postflight_steps do
    on_macos do
      run "/usr/bin/xattr",
          args: ["-dr", "com.apple.quarantine", "{{appdir}}/Noble Liquid.app"],
          must_succeed: false
    end
  end
end
