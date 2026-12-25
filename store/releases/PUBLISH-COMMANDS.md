# Publishing the OpenPointer Companion releases

Run these from your Mac terminal. Nothing here has been committed, pushed, or published.

> **Reviewers cannot download from a private repository.** `bitmoda/OpenPointer` is private, so App Store and Google Play reviewers (and anyone else without access) will get a 404 on `https://github.com/bitmoda/OpenPointer/releases`. Before you submit either app, either make the repository public, or publish the companion downloads somewhere public, such as a separate public releases repository or `openpointer.org`, and put that public link in the review notes and on `/support`. You can still prepare the releases on the private repo now.

> **macOS Gatekeeper.** A Mac companion signed only with your Apple Development certificate, or not signed at all, is blocked by Gatekeeper on other Macs ("cannot be opened because the developer cannot be verified"). For reviewers, sign it with a **Developer ID Application** certificate and notarize it (needs the paid Apple Developer Program membership), or tell reviewers in the notes how to open it from System Settings → Privacy & Security → Open Anyway.

## 0. Check the GitHub CLI and the repository

```bash
gh auth status
cd ~/Documents/OpenPointer
gh repo view bitmoda/OpenPointer --json name,visibility,url
git status --short
```

Commit and push the store-prep changes first if you want the releases to point at them (optional; a release can be created from the current default branch).

The notes and commands below assume one release per platform (`macos-v1.0.0`, `windows-v1.0.0`, `linux-v1.0.0`). If you prefer a single `v1.0.0` release with all three downloads, use section 4 instead.

## 1. macOS companion (build on your Mac)

```bash
cd ~/Documents/OpenPointer/software
xcodegen generate
mkdir -p ~/OpenPointer-releases

# Archive the companion
xcodebuild -project OpenPointer.xcodeproj -scheme OpenPointerCompanion -configuration Release \\
  -archivePath ~/OpenPointer-releases/OpenPointerCompanion.xcarchive archive

# Copy the app out of the archive
cp -R ~/OpenPointer-releases/OpenPointerCompanion.xcarchive/Products/Applications/"OpenPointer Companion.app" ~/OpenPointer-releases/

# Optional but recommended once you have the Developer ID certificate: sign and notarize
# codesign --force --deep --options runtime --timestamp --sign "Developer ID Application: OpenPointer (TEAMID)" ~/OpenPointer-releases/"OpenPointer Companion.app"
# ditto -c -k --keepParent ~/OpenPointer-releases/"OpenPointer Companion.app" ~/OpenPointer-releases/notarize.zip
# xcrun notarytool submit ~/OpenPointer-releases/notarize.zip --keychain-profile "openpointer-notary" --wait
# xcrun stapler staple ~/OpenPointer-releases/"OpenPointer Companion.app"

# Zip it for the release (ditto keeps the app bundle intact)
ditto -c -k --keepParent ~/OpenPointer-releases/"OpenPointer Companion.app" ~/OpenPointer-releases/OpenPointer-Companion-macOS-1.0.0.zip

# Publish
cd ~/Documents/OpenPointer
gh release create macos-v1.0.0 ~/OpenPointer-releases/OpenPointer-Companion-macOS-1.0.0.zip \\
  --repo bitmoda/OpenPointer \\
  --title "OpenPointer Companion for macOS 1.0.0" \\
  --notes-file store/releases/release-notes-macos.md
```

## 2. Windows companion (build on a Windows PC)

The Windows companion targets `net8.0-windows` and uses Windows Forms, so it has to be published on Windows.

In PowerShell, from the repository folder:

```powershell
cd software\windows\OpenPointerCompanion
dotnet publish -c Release -r win-x64 --self-contained false
Compress-Archive -Path .\bin\Release\net8.0-windows\win-x64\publish\* -DestinationPath .\OpenPointerCompanion-win-x64-1.0.0.zip -Force
```

Copy `OpenPointerCompanion-win-x64-1.0.0.zip` to your Mac (for example into `~/OpenPointer-releases/`), then on the Mac:

```bash
cd ~/Documents/OpenPointer
gh release create windows-v1.0.0 ~/OpenPointer-releases/OpenPointerCompanion-win-x64-1.0.0.zip \\
  --repo bitmoda/OpenPointer \\
  --title "OpenPointer Companion for Windows 1.0.0" \\
  --notes-file store/releases/release-notes-windows.md
```

## 3. Linux companion (build anywhere)

```bash
cd ~/Documents/OpenPointer/software
mkdir -p ~/OpenPointer-releases
COPYFILE_DISABLE=1 tar --exclude='__pycache__' --exclude='*.pyc' --exclude='.DS_Store' -czf ~/OpenPointer-releases/OpenPointer-Companion-linux-1.0.0.tar.gz linux
tar -tzf ~/OpenPointer-releases/OpenPointer-Companion-linux-1.0.0.tar.gz

cd ~/Documents/OpenPointer
gh release create linux-v1.0.0 ~/OpenPointer-releases/OpenPointer-Companion-linux-1.0.0.tar.gz \\
  --repo bitmoda/OpenPointer \\
  --title "OpenPointer Companion for Linux 1.0.0" \\
  --notes-file store/releases/release-notes-linux.md
```

## 4. Alternative: one combined release

Build all three downloads as above, then:

```bash
cd ~/Documents/OpenPointer
gh release create v1.0.0 \\
  ~/OpenPointer-releases/OpenPointer-Companion-macOS-1.0.0.zip \\
  ~/OpenPointer-releases/OpenPointerCompanion-win-x64-1.0.0.zip \\
  ~/OpenPointer-releases/OpenPointer-Companion-linux-1.0.0.tar.gz \\
  --repo bitmoda/OpenPointer \\
  --title "OpenPointer Companion 1.0.0" \\
  --notes-file store/releases/release-notes-v1.0.0.md
```

## 5. Check a release

```bash
gh release list --repo bitmoda/OpenPointer
gh release view macos-v1.0.0 --repo bitmoda/OpenPointer
```

To replace a file on an existing release: `gh release upload macos-v1.0.0 <file> --repo bitmoda/OpenPointer --clobber`.

Add `--draft` to any `gh release create` command to create the release as a draft you can review on GitHub before publishing.
