cask "noble-liquid" do
  version "0.1.7"
  sha256 :no_check

  url "https://github.com/graffold/noble_liquid/releases/download/v#{version}/NobleLiquid-macOS.dmg"
  name "Noble Liquid"
  desc "A cozy brewery you run yourself"
  homepage "https://github.com/graffold/noble_liquid"

  app "Noble Liquid.app"

  # Unsigned Godot builds are quarantined by Homebrew. Current cask style
  # requires postflight_steps; --no-quarantine is no longer a supported flag.
  postflight_steps do
    on_macos do
      run "/usr/bin/xattr",
          args: ["-dr", "com.apple.quarantine", "{{appdir}}/Noble Liquid.app"],
          must_succeed: false
    end
  end
end
