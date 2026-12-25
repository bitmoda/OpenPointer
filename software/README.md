# OpenPointer software

This directory holds the OpenPointer apps and the command protocol. Brand files are in [../brand/](../brand/).

OpenPointer is the interface for controlling a computer with an iPhone or an Android phone. The companion turns that input into the pointer, the keyboard, and dictation.

The phone talks to the Mac companion over Wi-Fi when both are on the same network, and over Bluetooth when that network cannot reach the computer. It switches back to Wi-Fi when that path works again. The companion injects native mouse and keyboard events. Nothing is exposed to the Internet by default. The Windows companion and the Linux companion accept the phone over Wi-Fi. The Mac companion accepts the phone over Wi-Fi or Bluetooth.

<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="openpointer-iphone.svg" />
<img alt="The phone over Wi-Fi or Bluetooth connects to the OpenPointer companion. The Mac companion, the Windows companion, and the Linux companion accept the phone. The companion produces the pointer, the keyboard, and dictation." src="openpointer-iphone-light.svg" width="720" />
</picture>
</p>

## What’s in this directory

| App | Path | Role |
| --- | --- | --- |
| OpenPointer | `iOS/` | Native SwiftUI remote for iPhone |
| OpenPointer | `android/` | Native Kotlin remote for Android |
| OpenPointer Companion (macOS) | `macOS/` | Menu-bar companion you can run on this Mac |
| OpenPointer Companion (Windows) | `windows/OpenPointerCompanion/` | System-tray companion for Windows |
| OpenPointer Companion (Linux) | `linux/` | Companion for Ubuntu and other Linux desktops |
| Protocol | `protocol/PROTOCOL.md` | Versioned JSON command set |

The companion shows a pairing code. The phone scans it. Saved computers stay on the phone, and the phone reconnects to them automatically. One phone can keep as many computers as you want. Settings and the status button both list those computers, and both can scan another pairing code. After two or more computers are saved, arrows at the top of the remote switch which computer you control. The name in that control is the current computer. Clicks, typing, and the other controls stay on that computer. Several companions and phones can share one network. Each companion keeps its own computer id and pairing code, and each companion accepts one phone at a time. Scanning the pairing code connects that phone and disconnects the phone that was already there. The disconnected phone has to scan the code again, and the app tells it to do that the next time it tries to connect. A saved reconnect without a scan is refused while another phone is connected. The same phone can reconnect. Bonjour discovery is left for a later pass.

## iOS app

Requires iOS 17. Generate the Xcode project from this directory:

```bash
xcodegen generate
open OpenPointer.xcodeproj
```

1. Select the **OpenPointer** scheme, choose your development team, and run on a physical iPhone.
2. Air mouse and pairing need a real device. The phone camera scans the code in the companion.
3. Allow Camera, Local Network, Bluetooth, Microphone, and Speech Recognition when asked. The camera is used to scan the pairing code and to send a photo.

Open Settings or tap the status button and scan the code in the companion. Wi-Fi is used when the phone and the computer share a network. A Mac can also use Bluetooth when that network cannot reach the computer. Windows and Linux use the network only. The phone switches between Wi-Fi and Bluetooth on its own when the computer supports both.

When the app opens it shows a connecting screen while it reaches the saved computers. If no computer is saved, that connection times out, or the iPhone is disconnected, the computer list or the scanner opens. Switching between Wi-Fi and Bluetooth keeps the remote open. The remote controls appear after a computer is connected.

Settings and the status drawer list every saved computer. Tap one to control it, scan to add another, or forget one you no longer use. After a second computer is saved, arrows at the top of the remote switch which computer you control. Settings also has air-mouse sensitivity, acceleration, smoothing, dead zone, and axis inversion. Calibrate recenters the pointer: point the phone at the center of the screen and hold it still.

The remote works in portrait and landscape. Turning the phone fades the screen to the current background, then fades in the other orientation. Tap and hold to point stays in the center of the screen through that fade. Search and the computer switcher hide with the control bars. The hand button switches the rails for the left or right hand.

Portrait keeps Insert, Replace, Zoom, Enter, and Apps in a row along the bottom. The control bar and the scroll bar sit above that row. History sits above the scroll bar, and Right click sits below it. The control bar has Connect, Settings, Keyboard, Photo, and Hand. The keyboard types on the computer. Photo sends a picture from the camera or the library. Search sits above Zoom, matches that button’s size, and sends Command-Space on a Mac, the Windows key on a PC, or the Super key on Linux. Search hides while a text preview is up, while Insert or Replace is in use, while Zoom is held, and while the control-bar keyboard is open. The help button is at the top right of the screen.

Landscape puts Insert, Replace, Zoom, Enter, and Apps in a vertical column beside the scroll bar. History sits above the scroll bar, and Right click sits below it. The mic icons sit on the outer side of Insert and Replace, and the opposite control bar lines up with that column. Those bars sit a little below the vertical center and stay clear of the notch or Dynamic Island in either landscape orientation. The help button is above the control bar, opposite the scroll bar. Search sits at the bottom, in the middle of the screen, and matches the Zoom button’s size.

Hold Insert or Replace and that circle grows to three times the portrait control size in both orientations and follows the finger. The Apps button stays on the bar. Opening the app list waits until that hold ends. The help button hides for the hold. Zoom stays the same size. While a text preview is waiting, Enter becomes Send and turns blue. Help mode keeps Enter and adds Send above it. Send is the same size as the other keys.

## Android app

Requires Android 8 or later, Android Studio, and a JDK. From this directory:

```bash
cd android
./gradlew assembleDebug
```

The Mac system `java` command is a stub until a JDK is installed. The Gradle wrapper uses Android Studio’s JDK when that stub is the only `java` on the path. You can also set `JAVA_HOME` to `/Applications/Android Studio.app/Contents/jbr/Contents/Home`.

The debug APK is `android/app/build/outputs/apk/debug/app-debug.apk`. Install it on a physical phone. Air mouse and pairing need a real device.

1. Allow Camera, Microphone, Nearby devices or Location, and Bluetooth when asked. The camera scans the pairing code and sends a photo.
2. Open the app and scan the code in the companion. Wi-Fi is used when the phone and the computer share a network. Bluetooth is used when that network cannot reach a Mac. The phone switches between them on its own.
3. Windows and Linux accept the Android phone over Wi-Fi.

The Android remote follows the same layout, gestures, pairing, speech preview, keyboard, photo sending, search, help, and settings as the iPhone app.

## Remote gestures

- **Air Mouse**: hold the phone like a remote, point the top at the screen, and rotate your wrist. The cursor stays on the computer’s displays and can cross from one screen to the next
- Hold the pad: pointing starts as soon as the finger lands. Slide the finger to fine-tune. A dot grid fades in while that slide is moving the pointer, shifts with the finger, and fades out when you let go or wrist motion takes over again
- Tap the pad quickly: left click. If the tap moved the pointer, the cursor returns to where the finger went down before the click. A second tap is a double click, and double tap and hold keeps the mouse button down until you let go. Both land where the first tap started, even if the finger moves a little on the second tap. Sliding after the hold starts drags from that same point
- Two-finger drag: scroll
- Scroll bar: drag to scroll the computer
- Right click: tap the button below the scroll bar
- Hold the question mark: the button inverts, then fades back when you let go. In portrait the side controls, History, the scroll bar, and Right click lift so the names fit. In landscape the scroll bar slides away from the speak column. The names fade in once that move is mostly done, along with a short guide for air mouse, the touchpad, click, double click, and click and hold. Each line says what to do. Portrait labels for the bottom buttons sit on a diagonal above them. Landscape labels sit beside the columns. Help mode adds Send above Enter. Search stays visible, with its name beside it. Let go and the names fade out as those controls slide back. The help button hides while the app switcher is open, and while Insert or Replace is held
- Hold Insert or Replace: the circle grows to three times the portrait control size and follows the finger, in portrait and landscape. It covers the help labels. Speak, then release to preview. Hold Insert again and the new speech is added to that preview. Hold Replace and the new speech takes its place. Send uses that same choice on the computer: Insert types the preview, Replace overwrites the focused field. The Apps button stays in place
- Search: tap the magnifying glass. In portrait it sits above Zoom. In landscape it sits at the bottom, in the middle of the screen. A Mac receives Command-Space. A PC receives the Windows key. Linux receives the Super key. The button stays hidden while a text preview is showing, while Insert or Replace is held, while Zoom is held, and while the control-bar keyboard is open
- Edit the preview, or tap Clear to discard it
- Send or Enter: the same button sends the speech preview when one is waiting, and otherwise presses Return. One tap only sends. The next tap presses Return, even when it comes right after
- Hold Zoom: a large circular lens on the computer follows the pointer. The circle stays the same size and can continue onto the next display. A thin meter beside Zoom shows the level. A small slip when the finger lands does not change the level. Slide up to zoom in more. Wrist pointing still works. Sliding a finger on the pad does not fine-tune the cursor while zoom is held. Release to hide it. The Mac companion needs Screen Recording for the lens
- Open apps: tap the grid button on the speak bar. The button stays on the bar while Insert or Replace is in use. Opening the list waits until that hold ends. Portrait fills the space beside the side bars with the open apps, and those bars stay. Landscape keeps the list as wide as the speak column, so the scroll bar does not move. The list is most recently used first. Tap a row to bring that app forward; the list closes and that app moves to the front. Hold a row to pin or unpin it. Closing an app on the computer removes it from the list. The close control brings the speak bar back

## macOS companion

Requires macOS 14. Generate the project if needed (`xcodegen generate`, from this directory).

1. Run the **OpenPointerCompanion** scheme.
2. Grant **Accessibility** permission so the app can move the cursor and type.
3. Grant **Screen Recording** when you first hold Zoom, so the lens can show the screen around the pointer. Nothing is recorded.
4. Allow incoming connections if macOS asks (local network only).
5. Open the menu-bar extra. The phone scans the pairing code shown there.

The companion is a menu-bar app (`LSUIElement`). It uses the OpenPointer app icon. The menu bar shows the OpenPointer mark, dimmed until the phone connects. The menu-bar extra shows the logo, the OpenPointer name, the connection status, and a large pairing code, with Settings, disconnect, and quit above the code. Settings uses that same arrangement: a top bar with the logo and name, then Pairing, Computer, or General. Pairing shows the code and can make a new one. Computer holds the name and port. General holds Open at Login and Accessibility. Changing the name updates the connected phone, including the name shown in the phone’s settings. A new port starts working when you close Settings.

## Windows companion

On a Windows machine with the [.NET 8 SDK](https://dotnet.microsoft.com/download):

```powershell
cd windows\OpenPointerCompanion
dotnet run
```

The app lives in the system tray and uses the OpenPointer app icon. The tray menu and Settings show the logo and the OpenPointer name. Allow the Windows Firewall prompt for private networks. Open Settings from the tray and scan the pairing code with the phone. The phone and the PC need the same Wi-Fi network. Windows does not accept the phone over Bluetooth.

Settings includes the computer name, the port, the pairing code, and whether the companion starts with Windows. Scroll deltas from the phone are pixels; the Windows companion turns them into wheel notches.

To publish a standalone executable:

```powershell
dotnet publish -c Release -r win-x64 --self-contained false
```

## Linux companion

On Ubuntu or another Linux desktop with Python 3, GTK 3, and PyGObject:

```bash
cd linux
./install.sh
~/.local/bin/openpointer-companion
```

The companion opens a window with the pairing code. Scan that code with the phone. The phone and the computer need the same Wi-Fi network. Linux does not accept the phone over Bluetooth.

The window includes the computer name, the port, the pairing code, and whether the companion starts with the desktop session. Closing the window leaves the companion running. Open OpenPointer Companion from the app list to show the pairing code again. On Wayland, Ubuntu may ask to allow remote desktop control so the companion can move the pointer and type. While a phone is connected, the companion draws the pointer on screen so it stays visible. Scroll deltas from the phone are pixels; the Linux companion sends them as pointer-axis motion.

The listener uses port 48123. That port has to be reachable on the local network. The phone connects to Linux over Wi-Fi. Bluetooth is not used.

## Security

Every Wi-Fi or Bluetooth session must send a `hello` with the current pairing code. The phone also names the computer id from the pairing code, and the companion rejects a hello meant for a different computer. Unknown devices are rejected. A companion keeps one authenticated phone at a time. Scanning the pairing code replaces the phone that is already connected, and that phone must scan again before it can reconnect. A saved reconnect without a scan is refused while another phone is connected. The same phone can reconnect. Mouse and keyboard commands are ignored until authentication succeeds, and they are accepted only from the phone that holds the session. The listener is for the local network and is not meant to be exposed to the Internet.

Regenerate the pairing code from companion settings to revoke a phone.

## Protocol

See [protocol/PROTOCOL.md](protocol/PROTOCOL.md). Messages are compact JSON. Mouse movement is delta-based so it is independent of screen resolution.

## Later

The protocol and input handlers are structured so these can be added without rewriting the input path:

- Bonjour / mDNS discovery
- Per-device credentials
- macOS-only polish and a signed installer
- Media keys, macros, and voice commands such as “scroll down”
