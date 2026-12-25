# OpenPointer for iPhone: Apple App Store listing

Everything below is ready to paste into App Store Connect. Character counts are checked against Apple's limits.

| Field | Value |
| --- | --- |
| Platform | iOS (iPhone only) |
| Bundle ID | `com.openpointer.app` |
| SKU | `openpointer-ios` |
| Version | 1.0.0 (build 1) |
| Price | Free |
| Seller / developer name | OpenPointer (the registered organization name; a domain such as openpointer.org cannot be used as the seller name) |

## Name (max 30)

```
OpenPointer
```

## Subtitle (max 30)

```
Multimodal computer remote
```

## Promotional Text (max 170)

```
Turn your iPhone into a remote for your Mac, Windows PC, or Linux computer. Point, click, scroll, type, dictate, zoom, and switch apps from the couch or your desk.
```

## Description (max 4000)

```
OpenPointer turns your iPhone into a multimodal remote for your computer. Install the free OpenPointer Companion on a Mac, Windows PC, or Linux computer, scan its pairing code, and control that computer from your phone.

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
The iPhone connects to a Mac over Wi-Fi on the same network, or over Bluetooth when that network cannot reach the Mac, and switches between them on its own. Windows and Linux connect over Wi-Fi.

MANY COMPUTERS
Save as many computers as you like and switch between them with the arrows at the top of the remote.

PRIVATE BY DESIGN
OpenPointer has no accounts, analytics, or tracking. Your phone talks directly to the companion on your computer over your local network or Bluetooth.

REQUIRES THE FREE COMPANION
OpenPointer controls a computer running the free OpenPointer Companion for macOS 14 or later, Windows, or Linux. Download it from the companion releases linked at openpointer.org/support.
```

## Keywords (max 100, comma separated, no spaces after commas)

```
remote,mouse,trackpad,keyboard,air mouse,pointer,computer,control,dictation,presenter,mac,pc
```

## Categories

- Primary: Utilities
- Secondary: Productivity

## Age Rating

Answer **None** for every content descriptor (violence, sexual content, profanity, horror, gambling, contests, alcohol/tobacco/drugs, medical, mature themes). Answer **No** for unrestricted web access, user-generated content, messaging and chat, and advertising. Expected rating: **4+**.

## App Privacy (privacy nutrition label)

- Do you or your third-party partners collect data from this app? **No, we do not collect data from this app.**
- Result: the product page shows **Data Not Collected**.
- Tracking: none. The privacy manifest (`PrivacyInfo.xcprivacy`) declares `NSPrivacyTracking = false` and no collected data types.
- Privacy Policy URL: `https://openpointer.org/privacy`

## URLs and copyright

| Field | Value |
| --- | --- |
| Privacy Policy URL | `https://openpointer.org/privacy` |
| Support URL | `https://openpointer.org/support` |
| Marketing URL (optional) | `https://openpointer.org/` |
| Copyright | `2026 OpenPointer` (App Store Connect adds the © symbol) |

## Export compliance

`ITSAppUsesNonExemptEncryption` is set to `NO` in `software/iOS/Info.plist`, so App Store Connect will not ask the encryption question for each build. OpenPointer uses only the standard networking and Bluetooth provided by iOS and does not implement its own encryption.

## Screenshots

In `store/assets/apple/`, all flattened to RGB with no alpha channel:

| File | Size | Orientation |
| --- | --- | --- |
| `portrait-idle-light.png` | 1206 × 2622 | Portrait |
| `portrait-idle-dark.png` | 1206 × 2622 | Portrait |
| `help-portrait-light.png` | 1206 × 2622 | Portrait |
| `help-portrait-dark.png` | 1206 × 2622 | Portrait |
| `landscape-idle-light.png` | 2622 × 1206 | Landscape |
| `landscape-idle-dark.png` | 2622 × 1206 | Landscape |

1206 × 2622 is an accepted 6.9-inch iPhone screenshot size, so these fill the required iPhone slot. Upload the portrait set and the landscape set; App Store Connect groups them by orientation.

## App Review notes (paste into App Review Information → Notes)

```
OpenPointer is a remote control for a computer. The iPhone app controls a Mac, Windows PC, or Linux computer that is running the free OpenPointer Companion. Without the companion, the app shows the computer list and the pairing scanner.

HOW TO TEST
1. Download the companion for your computer from the GitHub releases page: https://github.com/bitmoda/OpenPointer/releases (also linked from https://openpointer.org/support).
   - macOS 14 or later: OpenPointer-Companion-macOS-<version>.zip. Unzip and open "OpenPointer Companion". It appears in the menu bar.
   - Windows: OpenPointerCompanion-win-x64-<version>.zip. Unzip and run OpenPointerCompanion.exe. It appears in the system tray.
   - Linux: OpenPointer-Companion-linux-<version>.tar.gz. Extract and run ./install.sh, then start openpointer-companion.
2. On a Mac, grant Accessibility when asked so the companion can move the pointer and type. Screen Recording is only needed for the zoom lens.
3. Put the iPhone and the computer on the same Wi-Fi network.
4. Open the companion to show its pairing code. In the iPhone app, open Settings or tap the status button, choose scan, and scan the code.
5. The remote appears. Tap and hold the pad to point, tap to click, drag the scroll bar to scroll, hold Insert or Replace to dictate, and hold Zoom for the magnifier.

A demo video is attached to this submission: [ADD LINK TO DEMO VIDEO BEFORE SUBMISSION, or attach the video in App Review Information]

PERMISSIONS
- Camera: scans the pairing code and takes a photo to send to the computer.
- Local Network: connects to the companion over Wi-Fi.
- Bluetooth: controls a Mac when Wi-Fi cannot reach it.
- Microphone and Speech Recognition: dictation. Speech is converted to text by the iOS speech recognition service; the text is sent only to the paired computer.
- Photos: chosen with the system photo picker, which shares only the selected photo.

ACCOUNTS AND PURCHASES
There are no user accounts, sign-ins, in-app purchases, or subscriptions. The app is free.

PRIVACY
No data is collected. The phone talks directly to the companion on the local network or over Bluetooth.

Contact: support@openpointer.org
```

## Sign-in required?

Uncheck **Sign-in required** in App Review Information. There is no account.

## Before submitting (checklist)

1. Enroll the OpenPointer organization in the Apple Developer Program and accept the latest agreements in App Store Connect (including the free-apps agreement).
2. Create an Apple Distribution certificate (only an Apple Development certificate is on the Mac today) and register the bundle ID `com.openpointer.app`.
3. In Xcode, run `xcodegen generate` in `software/` if the project was regenerated, then Product → Archive with the OpenPointer scheme, and distribute to App Store Connect.
4. Check the archive's privacy report (right-click the archive → Generate Privacy Report) to confirm `PrivacyInfo.xcprivacy` is included.
5. Publish `https://openpointer.org/privacy` and `https://openpointer.org/support` so they load publicly.
6. Make sure reviewers can download the companion (see `store/releases/PUBLISH-COMMANDS.md`: the GitHub repo is private today).
7. Add the demo video link to the review notes.
8. Set up `support@openpointer.org`.
