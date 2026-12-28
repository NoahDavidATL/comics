# Comics — iOS TestFlight wrapper

This repository holds only the native iOS wrapper for the Comics web app and the GitHub Actions workflow that builds it and uploads it to TestFlight.

- The app loads the live site: https://comics--noah.kody.run
- `ios/` — the XcodeGen project (`ios/project.yml`) and Swift sources.
- `.github/workflows/ios-testflight.yml` — the cloud build. Run it from the Actions tab, or it runs on its schedule.
- `ios/Comics/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64` — the app icon, stored as base64 text. The workflow decodes it to `AppIcon-1024.png` before generating the Xcode project.

Setup steps and the required GitHub secrets are listed in `ios/TESTFLIGHT_SETUP.md`.
