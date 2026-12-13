# SkyGlass setup

## Route A: no Mac (GitHub Actions → unsigned IPA → AppDB)

1. **Create a GitHub repo.** On github.com tap **+ → New repository**, name it 'SkyGlass' and leave it empty (no README). A private repo is fine, since private repos get free Actions minutes too. macOS minutes count 10× against the free quota, and one build takes about 5–10 minutes.
2. **Upload the project.** Unzip 'SkyGlass.zip'. On the repo page choose **Add file → Upload files** and drag in *the contents* of the SkyGlass folder: 'project.yml', 'Package.swift', 'SkyGlass/', 'Tests/', the docs **and the hidden '.github' folder**.
   - Phone or iPad browsers often skip hidden folders. If '.github/workflows/build-ipa.yml' is missing after the upload, create it yourself with **Add file → Create new file**, type the path '.github/workflows/build-ipa.yml' and paste the file's contents.
   - Alternatively, from any computer with git: 'git init && git add . && git commit -m init && git branch -M main && git remote add origin https://github.com/<you>/SkyGlass.git && git push -u origin main'.
3. **Run the build.** Open the **Actions** tab. If asked, enable workflows. Pick **Build unsigned IPA → Run workflow → main**. Pushes to 'main' also trigger it.
4. **Download the IPA.** When the run turns green, scroll to **Artifacts** and download **SkyGlass-unsigned-ipa**. GitHub wraps it in a zip, so unzip it to get 'SkyGlass.ipa'.
5. **Sign and install with AppDB.** Upload 'SkyGlass.ipa' in AppDB, using "Upload IPA" or your personal app storage. Let AppDB sign it with your developer or AppDB signing profile, then install it.
   - The app has **no extensions, no App Groups and no special entitlements**, so any standard signing profile works.
   - On first launch, allow Location (for the Overhead and Weather tabs) and Notifications (for tracked flights).
6. **If the build fails,** download the **xcodebuild-log** artifact and search it for 'error:'. Send me the errors and I'll fix them.

### What the workflow does
- 'core-tests' (Ubuntu): 'swift test' runs the decoders against real captured API JSON.
- 'build' (macOS 15 runner): selects the newest installed Xcode (Xcode 26 gives Liquid Glass), installs XcodeGen, runs 'xcodegen generate', then builds 'generic/platform=iOS' in Release with 'CODE_SIGNING_ALLOWED=NO'. It copies 'SkyGlass.app' into 'Payload/', zips it as 'SkyGlass.ipa' and uploads that as an artifact.

### Liquid Glass and the Xcode version
The Liquid Glass APIs ('glassEffect', 'GlassEffectContainer', '.glass' / '.glassProminent' button styles) need the iOS 26 SDK (Xcode 26). The code wraps them in '#if compiler(>=6.2)' and 'if #available(iOS 26, *)'. So:
- Built with Xcode 26 and running on iOS 26: real Liquid Glass.
- Built with Xcode 26 and running on iOS 17–25: '.ultraThinMaterial' fallback.
- Built with Xcode 16: still compiles, and uses the material fallback everywhere.

If the runner's newest Xcode is older than 26, change 'runs-on: macos-15' to 'macos-26' (when available) in the workflow.

## Route B: with a Mac
1. Install Xcode 26 or later and XcodeGen ('brew install xcodegen').
2. 'cd SkyGlass && xcodegen generate && open SkyGlass.xcodeproj'
3. Under Signing & Capabilities, pick your Team. Change 'PRODUCT_BUNDLE_IDENTIFIER' in 'project.yml' if 'app.skyglass.SkyGlass' is taken, then regenerate.
4. Run on a device or simulator. Run the tests with ⌘U (the 'SkyGlassTests' target) or 'swift test' for Core only.

## Customising
- **Contact User-Agent:** 'HTTPClient.userAgent' contains 'https://github.com/dl8239881/SkyGlass'. planespotters.net *requires* a contact URL in the User-Agent, so point it at your real repo or contact page.
- **airplanes.live key:** this source started requiring an API key in 2026. Paste a key in Settings → Live data to enable it.
- **App icon:** 'SkyGlass/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png' is a single 1024×1024 universal icon with no alpha.
