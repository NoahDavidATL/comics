# Comics for iPhone: TestFlight setup

The app in `ios/` is a small native wrapper around https://comics--noah.kody.run.
It adds background downloads (they keep going when the screen locks or you switch apps),
saves comics in the app's own storage, and downloads up to 3 comics at once.
GitHub Actions builds it on a cloud Mac and uploads it to TestFlight. No local Mac is needed.

## The 6 GitHub Secrets

In the GitHub repository: **Settings → Secrets and variables → Actions → New repository secret**.

| Secret | What it is |
| --- | --- |
| `APPLE_TEAM_ID` | Your 10-character Team ID (Apple Developer → Membership details). |
| `BUILD_CERTIFICATE_BASE64` | Your Apple Distribution certificate exported as a .p12, then base64-encoded. |
| `P12_PASSWORD` | The password you chose when exporting that .p12. |
| `APP_STORE_CONNECT_KEY_ID` | Key ID of the App Store Connect API key. |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID shown above the API keys list. |
| `APP_STORE_CONNECT_PRIVATE_KEY_B64` | The downloaded `AuthKey_XXXX.p8` file, base64-encoded. |

Optional repository variable `COMICS_BUNDLE_ID` overrides the default bundle ID `com.noahkronemeyer.comics`.

## 4-step App Store Connect setup

1. **Register the bundle ID.** developer.apple.com → Certificates, IDs & Profiles → Identifiers → **+** → App IDs → App.
   Bundle ID: `com.noahkronemeyer.comics` (explicit). Enable **Background Modes** is not required for downloads; leave defaults.
2. **Create the app.** App Store Connect → Apps → **+** → New App. Platform iOS, name **Comics**,
   bundle ID `com.noahkronemeyer.comics`, SKU `comics-ios`.
3. **Create an API key.** App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys → **+**.
   Access: **App Manager**. Download the .p8 (it can only be downloaded once). Note the Key ID and Issuer ID.
4. **Create a distribution certificate.** Without a Mac, use a cloud option, or ask for help generating one:
   Certificates → **+** → Apple Distribution. Export it as a .p12 with a password.
   Then base64-encode the .p12 and the .p8 (`base64 -i file.p12 | tr -d '\n'`) and add all 6 secrets.

## Run the build

GitHub → **Actions** → **iOS TestFlight** → **Run workflow**.
When it finishes, the build appears in App Store Connect → TestFlight after Apple processes it (usually 5–30 minutes).
Add yourself as an internal tester, then install **TestFlight** on the iPhone and install Comics from there.

The workflow also runs about every 60 days so a build never reaches TestFlight's 90-day expiry.
