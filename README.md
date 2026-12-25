# Gemini Best-Point Camera

iOS camera app. Gemini scans each frame and marks the best composition point (subject or sunset). Drag the circle center, zoom in/out.

## Build the IPA (GitHub Actions)

1. Add your Gemini API key inside the app (Settings gear) after install, OR set it as a GitHub secret `GEMINI_API_KEY` if you wire it in.
2. Push to `main` (or run the workflow manually).
3. Open the repo's **Actions** tab, wait for **Build iOS IPA**, then download the `BestPoint-unsigned-ipa` artifact.
4. The IPA is unsigned (no Apple account needed to build). To install on a normal iPhone you need an Apple Developer account + signing; see Code mode / Xcode for signed builds.

## Run locally

Requires a Mac with Xcode 15+.

```bash
brew install xcodegen
xcodegen generate
open BestPoint.xcodeproj
```

## Files

- `project.yml` - XcodeGen spec
- `BestPoint/` - Swift source
- `.github/workflows/build-ipa.yml` - builds unsigned IPA on macOS runner
