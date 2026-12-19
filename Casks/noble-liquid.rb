cask "noble-liquid" do
  version "0.1.1"
  sha256 :no_check

  url "https://github.com/graffold/noble_liquid/releases/download/v#{version}/NobleLiquid-macOS.zip"
  name "Noble Liquid"
  desc "A cozy brewery you run yourself"
  homepage "https://github.com/graffold/noble_liquid"

  app "Noble Liquid.app"
end
