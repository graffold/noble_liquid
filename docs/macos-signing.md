# macOS signing and Gatekeeper

Noble Liquid's Mac builds are produced by `.github/workflows/release.yml`. Until Apple Developer ID secrets are added, the `macos-latest` packaging job **ad-hoc signs** `Noble Liquid.app` and ships that signed bundle in both `NobleLiquid-macOS.zip` and `NobleLiquid-macOS.dmg`.

Ad-hoc signing plus the installer's / Homebrew cask's `xattr -dr com.apple.quarantine` step is what we can do without an Apple Developer account. A fully silent first launch on a stock Mac still needs Developer ID signing **and** Apple notarization.

## Optional GitHub Actions secrets

Add these repository secrets when you have an Apple Developer ID Application certificate. The workflow stays green when they are absent.

| Secret | What to put there |
|---|---|
| `APPLE_CERTIFICATE_P12` | Base64 of the Developer ID Application `.p12` (`base64 -i cert.p12 \| pbcopy` on a Mac) |
| `APPLE_CERTIFICATE_PASSWORD` | Password used when exporting that `.p12` |
| `APPLE_ID` | Apple ID email for the developer account |
| `APPLE_APP_SPECIFIC_PASSWORD` | App-specific password from [appleid.apple.com](https://appleid.apple.com) |
| `APPLE_TEAM_ID` | 10-character Team ID from the Apple Developer membership page |

When `APPLE_CERTIFICATE_P12` and `APPLE_CERTIFICATE_PASSWORD` are set, the packaging job signs with `--options runtime --timestamp`. When the Apple ID, app-specific password, and Team ID are also set, it submits the app with `xcrun notarytool submit --wait` and staples the ticket onto the `.app` (and tries the DMG).

No workflow edit is required after the secrets are saved; the next tagged release picks them up.
