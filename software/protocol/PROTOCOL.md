# OpenPointer Protocol v1

Compact JSON over a persistent WebSocket on the local network. The Mac companion also accepts the same messages over Bluetooth when that network cannot reach the computer. The Windows companion and the Linux companion accept Wi-Fi only.

Default URL: `ws://<host>:48123/ws`

The phone connects to `/ws`. The Mac companion also accepts a WebSocket upgrade on `/`. The Windows companion and the Linux companion upgrade `/ws` only.

The Wi-Fi server listens on the LAN only. It is not intended to be exposed to the Internet.

The pairing code may include `platform=macos`, `platform=windows`, or `platform=linux`. Windows and Linux accept the phone over Wi-Fi only. A phone that sees either of those platforms connects over the network and does not look for the computer over Bluetooth.

Bluetooth uses service `A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F48`. The phone writes commands to `A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F49` and receives replies on `A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F4A`. The phone reads the computer id from `A3C1E8F0-4B27-4D91-9E55-7C2A1B0D6F4B` before it sends commands. Each JSON message is sent as a 4-byte big-endian length followed by the UTF-8 payload, split across Bluetooth packets as needed. The Mac advertises as `OPMac-` plus the first 8 hex digits of its computer id when that name fits in the advertisement.

## Handshake

The client must authenticate before any input command is accepted.

Client → server:

```json
{"v":1,"type":"hello","clientId":"<uuid>","name":"Justin’s phone","auth":"123456","computerId":"<uuid>","resetFocus":true,"pair":true}
```

`resetFocus` is optional. When true, the companion rebuilds the open-app list from the apps open at that moment. The phone client sends this after a new install or rebuild so stale pins are not restored.

`computerId` is optional. When it is present, the companion accepts the hello only if that id is its own. That keeps a phone from pairing to a different computer that happens to be reachable at a saved address.

`pair` is optional. The phone sets it only when the connection starts from a scanned pairing code. A hello with `pair` takes the computer even if another phone is already connected. The previous phone is told to scan the pairing code before it can connect again.

A companion accepts one authenticated phone at a time. The same phone may reconnect and replace its own session, including when Wi-Fi takes over from Bluetooth. A different phone that connects without scanning is rejected while that session is open:

```json
{"v":1,"type":"error","code":"busy","message":"This computer is already connected to another phone."}
```

A phone that lost the computer to a scanned pairing code is rejected until it scans again:

```json
{"v":1,"type":"error","code":"rescan","message":"Another phone connected by scanning the pairing code. Scan the code to connect again."}
```

Each companion has its own computer id, pairing code, and address, so several companions and phones can share one network without taking each other’s sessions.

Server → client (success):

```json
{"v":1,"type":"hello_ack","ok":true,"computerId":"<uuid>","computerName":"John’s PC","protocol":1,"buildStamp":"<companion-binary-stamp>","platform":"macos"}
```

`buildStamp` is optional. The phone uses it to forget pinned apps after the companion itself is rebuilt. `platform` is optional and is `macos`, `windows`, or `linux`.

While a phone is connected, renaming the computer sends:

```json
{"v":1,"type":"computer_name","name":"Office Mac"}
```

The phone stores that name for the saved computer. An empty name is ignored.

Server → client (failure):

```json
{"v":1,"type":"error","code":"unauthorized","message":"Invalid pairing code"}
```

Unknown devices are rejected. The connection is closed after an unauthorized hello. A hello aimed at another computer is closed with `wrong_computer`.

When the companion disconnects the phone on purpose, it sends this and then closes the session. The phone stays disconnected until someone connects again. A dropped socket without this message is treated as a lost link, and the phone reconnects.

```json
{"v":1,"type":"disconnect"}
```

## Input messages

All client input messages include `"v":1`.

### Mouse movement (hot path)

Sent frequently. Deltas are in pixels relative to the current cursor. Companions keep the cursor on a display. A move that reaches another display is kept, so the pointer can cross between screens. Motion that would leave every display is dropped.

```json
{"v":1,"type":"mouse_move","dx":12.4,"dy":-3.8}
```

### Buttons

```json
{"v":1,"type":"mouse_click","button":"left","count":1}
{"v":1,"type":"mouse_down","button":"left"}
{"v":1,"type":"mouse_up","button":"left"}
```

`button`: `left` | `right` | `middle`  
`count` defaults to `1`. Use `2` for double-click.

A tap remembers the cursor, then puts it back if the tap itself moved the pointer. The click is sent after the restore, so it lands where the finger went down. A second tap keeps that same remembered point, so a double click or a double-tap hold lands where the first tap started even if the second tap moves the pointer a little. A drag that is not part of that double tap cancels the remembered point and keeps the movement.

```json
{"v":1,"type":"tap_anchor"}
{"v":1,"type":"tap_restore"}
{"v":1,"type":"tap_cancel"}
```

### Scroll

```json
{"v":1,"type":"scroll","dx":0,"dy":5}
```

Positive `dy` scrolls up (content moves down), matching typical trackpad convention. Deltas are pixels. The Mac companion posts those pixels as a wheel event at the current cursor. The Windows companion turns the same pixels into wheel notches. The Linux companion sends those pixels as pointer-axis motion.

### Text

```json
{"v":1,"type":"text","text":"Hello, this is a test."}
{"v":1,"type":"text","text":"Replacement","mode":"replace"}
```

Typed into the currently focused control using native Unicode input.  
`mode` is optional and defaults to `type` (append). `replace` overwrites the focused field.

### Undo last insert

```json
{"v":1,"type":"undo_insert"}
```

Removes the most recent `text` insertion if that same field is still focused. Companions no-op when focus has moved. The current phone remote does not send this command.

### Image

JPEG bytes, base64-encoded. Companions put the image on the clipboard and paste into the focused field (`Cmd+V` / `Ctrl+V`). Payloads should stay under 4 MB.

```json
{"v":1,"type":"image","mime":"image/jpeg","data":"<base64>"}
```

### Keys

```json
{"v":1,"type":"key","key":"ENTER","modifiers":[]}
{"v":1,"type":"key","key":"C","modifiers":["CTRL"]}
```

Platform-neutral key names:

`ENTER` `ESCAPE` `TAB` `BACKSPACE` `SPACE`  
`ARROW_UP` `ARROW_DOWN` `ARROW_LEFT` `ARROW_RIGHT`  
`HOME` `END` `PAGE_UP` `PAGE_DOWN`  
`DELETE` `F1` through `F12`

Letters and digits are sent as the `key` value (`A` through `Z`, `0` through `9`).

Modifiers: `CTRL` `ALT` `SHIFT` `META`  
`META` is the Command key on macOS, the Windows key on Windows, and the Super key on Linux. `META` may also be sent as the `key` value to press that key by itself.

### Recent focus

Companions push every open app, most recently used first, and remember the last field in that app when they can. Choosing an app on the phone moves it to the front of that list. An app that quits is removed.

```json
{"v":1,"type":"focus_targets","items":[
  {"id":"a1","key":"safari","app":"Safari","detail":"Search","field":true,"current":false,"icon":"<base64 png>"},
  {"id":"a2","key":"messages","app":"Messages","detail":"","field":false,"current":true}
]}
```

`key` is the stable identity the phone uses for pins. `icon` is optional. `field` is true when the companion still has a handle it can try to refocus. `id` may change when the list is rebuilt.

Client → server, restore that target. The phone puts the app's `key` in `id`. Companions accept either the list `id` or the `key`. They activate the app and attempt to focus the saved field. If the field is gone they still bring the app forward.

```json
{"v":1,"type":"focus_target","id":"safari"}
```

### Mute

While the phone is capturing speech, it asks the companion to silence computer playback so the mic does not hear the speakers. The companion restores the previous mute state when speech ends or the phone disconnects.

```json
{"v":1,"type":"mute","on":true}
{"v":1,"type":"mute","on":false}
```

### Search

Opens the computer's search. The Mac companion sends Command-Space for Spotlight. The Windows companion sends the Windows key. The Linux companion sends the Super key. The current phone remote sends those same key messages directly, so a companion that already types keys can open search.

```json
{"v":1,"type":"search"}
```

### Zoom lens

While the phone holds Zoom, it asks the companion to show a large circular magnifier centered on the pointer. The circle stays the same size and can continue onto the next display. `amount` runs from 0 to 1 with how far the finger has moved up, and the companion zooms in further as that value rises. Wrist pointing stays available, and the lens follows the cursor. Finger fine-tune on the pad is off while zoom is held. Releasing the hold hides the lens. The companion also hides it when the phone disconnects. A zoom message with no `amount` uses the starting magnification. The Mac companion needs Screen Recording to draw the lens. Nothing is recorded.

```json
{"v":1,"type":"zoom","on":true,"amount":0.35}
{"v":1,"type":"zoom","on":false}
```

### Keepalive

```json
{"v":1,"type":"ping"}
{"v":1,"type":"pong"}
```

Companions answer a JSON `ping` with `pong`. The phone Wi-Fi client also uses WebSocket ping frames.

## Versioning

`v` is the protocol version. Companions accept the current version and may reject newer versions they do not understand. Additive optional fields are allowed without bumping `v`. Breaking changes increment `v`.
