# OpenPointer for Android: Google Play listing

Everything below is ready to paste into Google Play Console. Character counts are checked against Google's limits.

| Field | Value |
| --- | --- |
| Package name | `com.openpointer.app` |
| Version | 1.0 (versionCode 1) |
| App or game | App |
| Free or paid | Free |
| Developer name | OpenPointer (the registered organization name) |
| Default language | English (United States) |

## App name (max 30)

```
OpenPointer
```

## Short description (max 80)

```
Multimodal computer remote for Mac, Windows, and Linux.
```

## Full description (max 4000)

```
OpenPointer turns your Android phone into a multimodal remote for your computer. Install the free OpenPointer Companion on a Mac, Windows PC, or Linux computer, scan its pairing code, and control that computer from your phone.

POINT AND CLICK
Tap and hold the pad to point, and tap to click. Hold the phone and point with it like an air mouse. Double tap to double click, and double tap and hold, then slide, to drag.

SCROLL, TYPE, AND DICTATE
Scroll with the scroll bar. Open the keyboard to type on the computer. Hold Insert or Replace and speak: your words appear in a preview you can edit, add to, or clear, and Send types them on the computer. Insert adds the text, and Replace overwrites the focused field.

ZOOM, SEARCH, AND APPS
Hold Zoom to show a large lens on the computer that follows the pointer, and slide up to zoom in more. Search opens Spotlight on a Mac, the Start menu on Windows, or the Activities overview on Linux. The Apps button lists the open apps on the computer so you can bring one forward, pin the ones you use most, or close one.

PHOTOS
Send a photo to the computer from the camera or your photo library.

PORTRAIT AND LANDSCAPE
The remote works in portrait and landscape, and the hand button switches the controls for the left or right hand. Tap the help button to see what every control does.

WI-FI AND BLUETOOTH
The phone connects to a Mac over Wi-Fi on the same network, or over Bluetooth when that network cannot reach the Mac, and switches between them on its own. Windows and Linux connect over Wi-Fi.

MANY COMPUTERS
Save as many computers as you like and switch between them with the arrows at the top of the remote.

PRIVATE BY DESIGN
OpenPointer has no accounts, analytics, or tracking. Your phone talks directly to the companion on your computer over your local network or Bluetooth.

REQUIRES THE FREE COMPANION
OpenPointer controls a computer running the free OpenPointer Companion for macOS 14 or later, Windows, or Linux. Download it from the companion releases linked at openpointer.org/support.
```

## Store settings

| Field | Value |
| --- | --- |
| App category | Tools (alternative: Productivity) |
| Tags | Remote control, Utilities |
| Email address (shown publicly) | `support@openpointer.org` |
| Website | `https://openpointer.org/` |
| Phone | leave blank |
| Privacy Policy URL | `https://openpointer.org/privacy` |

## Graphics

| Asset | File | Spec |
| --- | --- | --- |
| App icon | `store/assets/google-play/icon-512.png` | 512 × 512, 32-bit PNG with alpha, under 1 MB |
| Feature graphic | `store/assets/google-play/feature-graphic-1024x500.png` | 1024 × 500, PNG, no alpha |
| Phone screenshots | **Still needed from an Android phone** | 2 to 8 screenshots, PNG or JPEG, 16:9 or 9:16, each side 320–3840 px |

The screenshots in `store/assets/apple/` are iPhone captures with the iOS status bar and Dynamic Island, so do not upload them to Google Play. Capture the same screens on an Android phone (for example with `adb exec-out screencap -p > portrait-idle.png`) in portrait light, portrait dark, help, and landscape.

## Data safety

- Does your app collect or share any of the required user data types? **No.**
- Data is encrypted in transit: not applicable (no data collected). Note: the local connection to the companion uses the local network only.
- Account creation: the app does not allow account creation.
- Independent security review: No.
- Result: the listing shows **No data collected** and **No data shared with third parties**.

Why “No” is accurate: photos you pick are read through the system photo picker and sent directly to your own paired computer, and dictation audio is handled by the Android speech recognition service. Data sent only to a device you control on your local network, and processed ephemerally, is not “collected” under Google's definition. If the Play Console questionnaire wording leads you to declare otherwise, declare Photos as collected only if they were sent off the device to a server, which OpenPointer does not do.

## Other App content declarations

| Section | Answer |
| --- | --- |
| Ads | No, my app does not contain ads |
| Content rating (IARC questionnaire) | Category: Utility, Productivity, Communication, or Other. Answer No to violence, sexuality, language, controlled substances, gambling, user interaction / user-generated content sharing, and sharing location. Expected: Everyone / PEGI 3 |
| Target audience and content | 18 and over (or 13 and over). Do not select under-13 age groups, which would put the app in the Families program |
| News app | No |
| COVID-19 contact tracing or status | No |
| Data safety | See above |
| Government apps | No |
| Financial features | None |
| Health apps | No |
| Advertising ID | No, the app does not use the advertising ID |
| Foreground service permissions | Not used |
| Photo and video permissions | The app uses the system photo picker and no longer declares `READ_MEDIA_IMAGES` or `READ_EXTERNAL_STORAGE`, so the photo and video permissions declaration is not required |

## App access (reviewer instructions)

Choose **All or some functionality is restricted** and add these instructions:

```
OpenPointer is a remote control for a computer. The Android app controls a Mac, Windows PC, or Linux computer running the free OpenPointer Companion. There is no login; no username or password is needed.

1. Download the companion for your computer from https://github.com/bitmoda/OpenPointer/releases (linked from https://openpointer.org/support).
   - macOS 14 or later: unzip OpenPointer-Companion-macOS-<version>.zip and open "OpenPointer Companion" (menu bar).
   - Windows: unzip OpenPointerCompanion-win-x64-<version>.zip and run OpenPointerCompanion.exe (system tray).
   - Linux: extract OpenPointer-Companion-linux-<version>.tar.gz, run ./install.sh, then start openpointer-companion.
2. On a Mac, grant Accessibility so the companion can move the pointer and type.
3. Put the phone and the computer on the same Wi-Fi network.
4. In the Android app, allow Camera, Microphone, and Nearby devices when asked. Open Settings or tap the status button, choose scan, and scan the pairing code shown by the companion.
5. The remote appears. Tap and hold the pad to point, tap to click, and use the scroll bar, keyboard, dictation, Zoom, Search, Apps, and Photo controls.
```

## Release notes (What's new, max 500 per language)

```
<en-US>
First release of OpenPointer. Control your Mac, Windows PC, or Linux computer from your phone: point, click, scroll, type, dictate, zoom, search, switch apps, and send photos.
</en-US>
```

## Upload signing

Google Play uses Play App Signing: Google keeps the app signing key, and you sign uploads with an upload key that you create once.

1. Create the upload keystore outside the repository (it prompts for a password and your organization details; use `OpenPointer` for organization):

```bash
mkdir -p ~/OpenPointer-keys
keytool -genkeypair -v -keystore ~/OpenPointer-keys/openpointer-upload.jks -alias openpointer-upload -keyalg RSA -keysize 4096 -validity 10000
```

2. Create `software/android/keystore.properties` (ignored by git) with:

```properties
storeFile=/Users/justinfilip/OpenPointer-keys/openpointer-upload.jks
storePassword=YOUR_KEYSTORE_PASSWORD
keyAlias=openpointer-upload
keyPassword=YOUR_KEY_PASSWORD
```

3. Build the signed Android App Bundle:

```bash
cd ~/Documents/OpenPointer/software/android
./gradlew bundleRelease
```

The bundle is `software/android/app/build/outputs/bundle/release/app-release.aab`. If `keystore.properties` is missing, `bundleRelease` still builds, but the bundle is unsigned and Play Console will reject it.

Back up `openpointer-upload.jks` and its passwords somewhere safe. You can reset a lost upload key through Play support, but it takes time.

## Before submitting (checklist)

1. Create the OpenPointer organization Google Play developer account (organization accounts need a D-U-N-S number).
2. Create the app in Play Console, choose Play App Signing when you upload the first bundle.
3. Capture Android phone screenshots.
4. Publish `https://openpointer.org/privacy` and make sure reviewers can download the companion (see `store/releases/PUBLISH-COMMANDS.md`: the GitHub repo is private today).
5. Organization accounts are exempt from the 12-testers-for-14-days closed testing rule that applies to new personal accounts, but running a short internal or closed test first is still useful.
6. Set up `support@openpointer.org`.
