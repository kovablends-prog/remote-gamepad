# Remote Gamepad

Turn your phone into a low-latency wireless gamepad for a Linux Mint PC.

- **`mobile_app/`** – Flutter app (Android + iOS), landscape locked, dark high-contrast UI, 5 preset controller layouts, tilt/gyro input, custom layout editor, sensor calibration and hardware controller passthrough. The phone sends UDP packets at 60, 90 or 120 Hz.
- **`linux-server/`** – Python receiver that creates a virtual **Xbox 360 gamepad** with Linux `uinput` (`python3-evdev`), plus a GTK desktop app window (**Remote Gamepad**) that starts it for you. It is packaged as an installable `.deb` (`remotegamepad_1.1.0_all.deb`).
- **`.github/workflows/build-apk.yml`** – GitHub Actions workflow that analyzes and tests the app, regenerates the standard Android/iOS scaffolding, builds the release APK and the Linux `.deb`, and publishes both as a GitHub Release.

```
phone (Flutter)                           PC (Linux Mint)
┌──────────────────────────┐   UDP 5555   ┌──────────────────────────┐
│ touch + tilt + hardware  │ ───────────▶ │ remotegamepad-server     │
│ 60 / 90 / 120 Hz packets │ ◀─────────── │  → uinput Xbox 360 pad   │
└──────────────────────────┘  rumble 6 B  └──────────────────────────┘
        │  UDP 5556 broadcast "RGPING"  →  "RGPONG {json}" (auto-discovery)
        └─ or manual IP entry in the app
```

## Repository layout

```
.
├── .github/workflows/build-apk.yml     # CI: build + publish release APK
├── README.md
├── mobile_app/                         # Flutter app
│   ├── android/ … MainActivity.kt      # hardware gamepad EventChannel
│   ├── ios/
│   ├── lib/
│   │   ├── main.dart                   # landscape lock, immersive mode, theme
│   │   ├── protocol.dart               # 18-byte packet, rumble, discovery
│   │   ├── models.dart                 # settings, control defs, layout overrides
│   │   ├── profiles.dart               # the 5 preset layouts
│   │   ├── controller.dart             # send loop, tilt, toggles, layouts
│   │   ├── net/gamepad_net.dart        # UDP data/discovery/ping/rumble
│   │   ├── input/tilt_sensor.dart      # accelerometer tilt + zeroing
│   │   ├── input/hardware_gamepad.dart # Bluetooth/USB controller passthrough
│   │   └── ui/                         # controls, profiles, editor, dialogs
│   ├── test/protocol_test.dart
│   └── pubspec.yaml
└── linux-server/
    ├── remotegamepad-server            # Python receiver (installs to /usr/bin)
    ├── remotegamepad-app               # GTK desktop app (installs to /usr/bin)
    ├── remotegamepad-fix-permission    # root helper for the "Fix access" button
    ├── build-deb.sh                    # builds remotegamepad_1.1.0_all.deb
    ├── remotegamepad_1.1.0_all.deb     # built package
    ├── tests/test_server.py            # protocol + uinput mapping + UDP tests
    └── pkgroot/
        ├── DEBIAN/control, postinst, prerm, postrm
        ├── etc/udev/rules.d/99-remotegamepad-uinput.rules
        └── usr/share/applications/remotegamepad.desktop
```

---

## 1. Install the receiver on Linux Mint (`.deb`)

The package is already built at `linux-server/remotegamepad_1.1.0_all.deb`.
Copy it to your Mint laptop, then run:

```bash
sudo apt install ./remotegamepad_1.1.0_all.deb
```

`apt` pulls in `python3`, `python3-evdev`, `python3-gi` and `gir1.2-gtk-3.0` and runs the post-install script, which:

- loads the `uinput` kernel module and adds it to `/etc/modules-load.d/remotegamepad.conf`,
- installs `/etc/udev/rules.d/99-remotegamepad-uinput.rules` and reloads udev, so `/dev/uinput` is `root:input` mode `0660` and tagged `uaccess` (the active desktop user gets access without a logout),
- adds your desktop users (UID 1000–59999) to the `input` group and gives them a write ACL on `/dev/uinput` right away.

### Open the app

Open **Remote Gamepad** from the Linux Mint application menu. You do not need a terminal. The window:

- starts the receiver when it opens, and has a **Start server** / **Stop server** button,
- shows the **PC address** to type in the phone app,
- shows **Waiting for phone** or **Phone connected** (with packet rate) and a **Test rumble** button,
- shows the server messages at the bottom,
- if it cannot write to `/dev/uinput`, shows a red banner with a **Fix access** button. Click it and type your admin password once. The app then starts the receiver by itself.

You can still run `remotegamepad-server` in a terminal if you prefer. If a terminal still says `"/dev/uinput" cannot be opened for writing`, do a full **Log Out** and log in again (or click **Fix access** in the app):

```bash
sudo usermod -aG input "$USER"   # group change needs a new login
ls -l /dev/uinput                # should show: crw-rw---- root input
```

If `/dev/uinput` does not exist after install:

```bash
sudo modprobe uinput
# if that fails, install the extra modules for your kernel:
sudo apt install "linux-modules-extra-$(uname -r)"
```

### Run the receiver from a terminal (optional)

```bash
remotegamepad-server
```

The terminal shows the PC address, active connection, packet rate and the rumble test port:

```
PC 192.168.1.20 | UDP 5555 | CONNECTED 192.168.1.50:41234  60 pkt/s  last packet 3 ms ago | rumble ctrl UDP 5557 | Ctrl+C to quit
```

Options: `remotegamepad-server --help` (`--deadzone 0.08`, `--trigger-deadzone 0.04`, `--tilt-blend 0.3 --tilt-target rx_ry`, `--no-discovery`, `--port`, `--check`, …).

If the phone stops sending for **more than 500 ms**, the server centers all sticks/triggers and releases every button, so games never see stuck input.

### Uninstall

```bash
sudo apt remove remotegamepad
```

### Rebuild the `.deb` yourself

```bash
cd linux-server
./build-deb.sh                 # writes ./remotegamepad_1.1.0_all.deb
./build-deb.sh /tmp/out        # or write it to another folder
```

Package metadata: `Depends: python3, python3-evdev, udev, python3-gi, gir1.2-gtk-3.0`, `Architecture: all`, `Version: 1.1.0`. It is built with `dpkg-deb --root-owner-group --build`; the virtual gamepad is created as **Microsoft X-Box 360 pad** (`vendor 0x045e`, `product 0x028e`, `bustype USB`).

---

## 2. Build / install the Flutter app

### Quick install (APK from GitHub Actions)

Every push to `main` (and every manual run of the workflow) builds the release APK and publishes it here:

**https://github.com/kovablends-prog/remote-gamepad/releases/latest**

Download `RemoteGamepad-latest.apk` (and `remotegamepad_1.1.0_all.deb`), allow "Install unknown apps" for your browser/file manager, and install it. Android 6.0 or newer is required.

The repository stores the hand-written sources and build configs. The workflow runs `flutter create --org com.remotegamepad --project-name remote_gamepad --platforms android,ios .` to regenerate the standard platform boilerplate (Gradle wrapper, launcher icons, iOS Runner project, styles) before building. The full generated `android/` and `ios/` folders are kept in the workspace copy of `mobile_app/`.

To trigger a build manually: GitHub → **Actions** → **Build release APK** → **Run workflow**. The APK is attached to the run as an artifact and to a new release tag `v1.0.0-build.<n>`.

### Build locally (Android)

Requirements: Flutter 3.50.x (Dart 3.14), Android SDK with platform 36, JDK 17.

```bash
cd mobile_app
flutter pub get
flutter test                 # protocol / profile / layout unit tests
flutter analyze
flutter build apk --release  # → build/app/outputs/flutter-apk/app-release.apk
# or run directly on a connected phone:
flutter run --release
```

The release build is signed with the debug keystore so it installs directly without extra signing setup.

### Build locally (iOS)

iOS builds need macOS with Xcode:

```bash
cd mobile_app
flutter pub get
cd ios && pod install && cd ..
open ios/Runner.xcworkspace     # set your Team under Signing & Capabilities
flutter run -d <ios-device> --release
```

`Info.plist` allows landscape left/right only. Bluetooth/USB controller passthrough is implemented for Android; on iOS the app works with touch and tilt only.

### Connect the phone to the PC

1. Put the phone and the PC on the **same Wi-Fi network** (disable "AP isolation" / guest-network client isolation on the router).
2. Open **Remote Gamepad** on the PC (or run `remotegamepad-server`) and open the app on the phone.
3. The status pill at the top edge shows `Searching…` → `Connected · 12 ms`. That means auto-discovery (UDP 5556 broadcast ping/pong) found the PC and the server is echoing latency probes.
4. If auto-discovery is blocked: tap the status pill, type the PC address printed by the server (for example `192.168.1.20`) and press **Connect**. Tap **Auto-discover** to go back.
5. Allow UDP ports 5555 and 5556 in your firewall if Mint asks (`sudo ufw allow 5555/udp && sudo ufw allow 5556/udp`).

---

## 3. Test the virtual gamepad on Linux Mint

```bash
sudo apt install jstest-gtk evtest joystick
jstest-gtk
```

Pick **Microsoft X-Box 360 pad (Remote Gamepad)** and open the test view, or use `jstest /dev/input/jsX` / `evtest`.

| Phone control | Evdev axis / button |
|---|---|
| Left stick / steering | `ABS_X` (lx), `ABS_Y` (ly) |
| Right stick / look | `ABS_RX` (rx), `ABS_RY` (ry) |
| Brake / throttle (LT) | `ABS_Z` (0–255) |
| Throttle / fire (RT) | `ABS_RZ` (0–255) |
| A, B, X, Y | `BTN_SOUTH`, `BTN_EAST`, `BTN_WEST`, `BTN_NORTH` |
| LB, RB | `BTN_TL`, `BTN_TR` |
| LT / RT clicks | `BTN_TL2`, `BTN_TR2` |
| Back, Start, Home | `BTN_SELECT`, `BTN_START`, `BTN_MODE` |
| L3, R3 | `BTN_THUMBL`, `BTN_THUMBR` |
| D-pad | `BTN_DPAD_UP/DOWN/LEFT/RIGHT` |
| Simulation buttons (bits 17–31) | `BTN_TRIGGER_HAPPY1` … `BTN_TRIGGER_HAPPY15` |

- **Steam**: *Steam → Settings → Controller → General Controller Settings* should list the pad as an Xbox 360 controller. In a game, enable Steam Input if the game expects an X360 pad. You can also map the `TRIGGER_HAPPY` buttons to keyboard keys in Steam Input (Truck/Flight sims).
- **Rumble test**: the phone vibrates when the PC sends a 6-byte rumble packet. Test the reverse channel with:
  ```bash
  python3 -c "import socket; s=socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.sendto(b'RUMBLE 15000 45000 400', ('127.0.0.1', 5557))"
  ```
  (turn **Game rumble** on in the app's settings). Real game force-feedback is not forwarded automatically; `remotegamepad-server --test-rumble 10000 50000 400` sends one after the phone connects.

### Sim-button action map per profile

The 32-bit button mask is shared by all profiles. Bits 17–31 are **context buttons**:

| Bit | Generic name | Car | Truck | Flight | FPS |
|---|---|---|---|---|---|
| 13–16 | D-pad | – | D-pad left/right = turn signals (latching) | – | 14 = prone |
| 17 | HORN | Horn | Horn | – | – |
| 18 | LIGHTS | Headlights | Lights | – | – |
| 19 | WIPERS | – | Wipers | – | – |
| 20 | GEAR UP | Gear + | Gear + | Trim + | – |
| 21 | GEAR DOWN | Gear − | Gear − | Trim − | – |
| 22 | FLAPS UP | – | Range | Flaps + | – |
| 23 | FLAPS DOWN | – | Splitter | Flaps − | – |
| 24 | LANDING GEAR | – | High beam | Landing gear | – |
| 25 | AIRBRAKE | – | Engine start/stop | Airbrake / spoiler | – |
| 26 | CRUISE | – | Cruise control | – | – |
| 27 | HANDBRAKE | Handbrake | Parking brake | – | – |
| 28 | NITRO | Nitro / boost | Nitro | – | – |
| 29 | CAMERA | Camera view | Camera view | View | – |
| 30 | RELOAD | – | Hazard lights | – | – |
| 31 | SPECIAL | – | – | – | – |

FPS uses the standard Xbox buttons so games work with native controller bindings: `A` jump, `B` crouch, `X` reload, `Y` weapon swap, `LB` sprint, `RB` grenade, `R3` melee, `RT` fire, `LT` aim down sights.

---

## Using the app

### Top bar

- **Profile switcher** – one tap on `GAMEPAD`, `CAR`, `TRUCK`, `FLIGHT`, `FPS`. Switching releases all inputs and clears latched toggles.
- **Connection pill** – `Connected · <ping> ms` (green), `Reconnect…` (red, no pong for 3 s), `Connecting…/Searching…` (amber). Tap it to open the connection dialog (auto-discovery info + manual IP entry).
- **Pencil button** – toggles the layout editor.
- **Tune button** – settings: polling rate, tilt calibration, haptics, rumble, screen wake, layout reset.

### 1. Normal Gamepad

Xbox/PS layout: D-pad, left/right analog sticks, A/B/X/Y diamond, LB/RB, analog LT/RT trigger sliders, Back/Home/Start, L3/R3.

### 2. Steering Wheel / Car

- Large steering wheel: **rotate it with a finger** (drag around the hub) or enable **TILT STEER** and tilt the phone. Touch steering wins while a finger is on the wheel; release returns to tilt.
- **THROTTLE** (RT) and **BRAKE** (LT) are vertical analog pedals that spring back when released.
- **GEAR +/−** paddles, **HANDBRAKE**, **HORN**, **LIGHTS** toggle, **NITRO**, **CAMERA** toggle.
- **RECENTER TILT**, sensitivity and deadzone sliders are on screen.

### 3. Truck Simulator (ETS2 / ATS style)

- Everything from the car profile, with a wider steering lock: the wheel maps to a **±450° (900° total) virtual wheel** and a smooth curve for finer control near the center.
- Dashboard switch bank with indicator LEDs when on: **SIG ◀ / SIG ▶** turn signals, **HAZARD**, **HIGH BEAM**, **WIPERS**, **ENGINE**, **PARK BRK**, **CRUISE**, **LIGHTS**, **RANGE**, **SPLITTER**, **HORN**, **CAMERA**, **NITRO**.

### 4. Flight Simulator

- **Tilt-to-fly**: roll/pitch tilt the phone and drive LX/LY (and the tilt fields). Press **TILT / TOUCH** to switch to the on-screen touch stick instead. **RECENTER TILT** zeroes the current posture.
- **THROTTLE lever** holds its position when you lift your finger (0–100 % → RT).
- **LOOK** stick (RX/RY), **RUDDER** slider plus **RUD ◀ / RUD ▶** buttons (all drive RX; the look stick takes priority while deflected).
- **TRIM +/−**, **FLAPS +/−**, **GEAR** toggle, **AIRBRAKE** toggle, **BRAKES**, **VIEW** toggle, **FIRE** (A).

### 5. FPS Shooter

- Left **floating movement stick** (touch anywhere in the pad to grab it) + **SPRINT**.
- Right **AIM / LOOK trackpad**: drag to deflect RX/RY, release to center.
- **GYRO AIM** toggle adds tilt-based fine aim on top of the trackpad. **FIRE** (RT analog), **ADS** (LT analog), **RELOAD**, **JUMP**, **CROUCH**, **PRONE**, **MELEE**, **GRENADE**, **SWAP**, **RECENTER**.

### Layout editor

Tap the pencil in the top bar:

- Tap any control to select it; **drag** it to move; drag the cyan **corner knob** to resize.
- Bottom toolbar: **opacity slider**, **12 colour swatches**, **remove** (trash), **add a button** (choose gamepad bit + Hold/Toggle), **reset layout**, **DONE**.
- The wheel/look pad/stick zones can be moved and resized too. Layouts are saved **per profile** in local storage (`SharedPreferences`, key `rg_layouts`).

### Settings, calibration and feedback

- **Sensor calibration**: Recenter tilt now, sensitivity (0.3×–2×), deadzone (0–0.3), Invert X, Invert Y; zero point, sensitivity and deadzone are saved.
- **Keep screen awake** (`wakelock_plus`) while the app is in controller mode; orientation is locked to landscape and system bars are hidden.
- **Button press haptics** and **Game rumble** are separate switches.
- **Polling rate**: 60 Hz (default, 16.7 ms), 90 Hz or 120 Hz.

### Physical controller passthrough

On Android, a Bluetooth/USB controller connected to the phone is forwarded to the PC as well. `MainActivity.kt` listens to key and joystick events and sends them over an `EventChannel`; the app merges them with the phone input (buttons are OR-ed, sticks/triggers use the strongest value) before sending each packet. A small gamepad icon appears in the status pill while hardware input is active.

---

## Wire protocol

Little-endian, fixed-size, no padding:

```
data packet (phone → PC), 18 bytes:  struct "<IhhhhhhBB"
  uint32 buttons      bitmask, see Bits in protocol.dart / linux-server
  int16  lx, ly       left stick / steering, -32767..32767
  int16  rx, ry       right stick / look / camera, -32767..32767
  int16  tilt_x       normalised roll / steer tilt, -32767..32767
  int16  tilt_y       normalised pitch tilt, -32767..32767
  uint8  lt, rt       analog brake / throttle, 0..255

rumble packet (PC → phone), 6 bytes: struct "<HHH"
  uint16 weak, uint16 strong, uint16 duration_ms
```

- **Data**: UDP 5555. `RGPING` on this port gets `RGPONG {}` back and is used for latency (ping in ms).
- **Discovery**: UDP 5556. The phone broadcasts `RGPING`; the PC answers `RGPONG {"name","hostname","ip","ips","port","version","device"}`. The PC also broadcasts an `RGPBCN {…}` beacon every 2 s.
- **Rumble control**: local UDP 5557 on the PC accepts `RUMBLE <weak> <strong> <ms>` and forwards the 6-byte rumble packet to the connected phone, which calls `HapticFeedback`.
- **Server processing**: radial stick deadzone with rescaling, trigger deadzone, optional tilt blending into either stick (`--tilt-blend`, `--tilt-target`), button mapping to Xbox 360 evdev codes, change-only event writes, and a full axis/button reset 500 ms after the last packet.

## Tests

```bash
# Linux receiver: 21 tests (packet math, deadzone, tilt blend, uinput mapping,
# reset behavior, discovery ping/pong, UDP data, timeout reset, rumble forwarding,
# desktop app status parsing)
cd linux-server && python3 -m unittest discover -s tests -v

# Flutter app: protocol, discovery parsing, profile layout integrity, layout JSON
cd mobile_app && flutter test
```

The Python tests inject a fake `evdev` module, so they run without `/dev/uinput`. They do not replace a real check on a Mint machine with `jstest-gtk`.

## Notes and limits

- The `.deb` is built and inspected here, but this cloud workspace is not your Mint laptop: it has no `/dev/uinput` or GTK and cannot install anything on your machine. Run the one-line `sudo apt install ./remotegamepad_1.1.0_all.deb` above on your laptop, then open **Remote Gamepad** from the menu.
- The APK is debug-key signed (installs normally, not intended for Play Store upload).
- `tilt` mapping can differ between phones (landscape orientation and sensor sign); use **Recenter tilt** and the **Invert X/Y** switches if steering or pitch feels reversed.
- Reverse rumble is a working test channel (UDP 5557 / `--test-rumble`), not a forwarder of game force-feedback uploads from uinput.
- iOS has no hardware-controller passthrough; auto-discovery needs a local network that allows broadcast.
