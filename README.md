# OpenPointer

Multimodal computer remote.

OpenPointer is an interface for controlling a computer with an iPhone or an Android phone. A companion on the computer takes that input and turns it into the pointer, the keyboard, and dictation in the app you are using.

<p align="center">
<picture>
<source media="(prefers-color-scheme: dark)" srcset="brand/logo/lockup/dark.svg" />
<img alt="OpenPointer logo with the slogan multimodal computer remote." src="brand/logo/lockup/light.svg" width="720" />
</picture>
</p>

This directory is the OpenPointer organization. Brand files and software live here, each in its own directory.

## Organization

| Path | What it is |
| --- | --- |
| [brand/](brand/) | Logo, slogan, and print files |
| [software/](software/) | iPhone app, Android app, Mac companion, Windows companion, Linux companion, and the command protocol |

## Devices

**Phone.** The OpenPointer app is a remote in portrait or landscape. On open it shows a connecting screen while it reaches the saved computers. If no computer is saved, that connection times out, or the phone is disconnected, the computer list or the scanner opens. One phone can save as many computers as you want. Settings and the status button both list those computers and can scan another pairing code. After two or more computers are saved, arrows at the top of the remote switch which computer you control. The name in that control is the current computer. Clicks, typing, and the other controls stay on that computer. Switching between Wi-Fi and Bluetooth keeps the remote open. Hold the pad to point with the phone, and tap to click. The pointer stays on the computer’s displays and can move between them. Insert and Replace dictate into a preview that can be edited, cleared, or sent. Zoom shows a magnifier on the computer. The remote also has a keyboard, a scroll bar, the open apps, photo sending, search, and a help button. Search sends Command-Space on a Mac, the Windows key on a PC, and the Super key on Linux. It scans the pairing code shown by the companion. Scanning that code connects this phone and disconnects a phone that was already there. The disconnected phone has to scan the code again, and the app tells it to do that the next time it tries to connect. The Mac companion takes that connection over Wi-Fi on the same network, or over Bluetooth when that network cannot reach the computer, and switches back when Wi-Fi can reach it again. The Windows companion and the Linux companion take it over Wi-Fi.

How to build and run the apps is in [software/README.md](software/README.md).
