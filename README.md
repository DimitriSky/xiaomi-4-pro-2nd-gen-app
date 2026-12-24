# ScooterKey

Standalone Flutter app (Android & iOS) for the **Xiaomi Electric Scooter 4 Pro (2nd Gen)** (`xiaomi.scooter.t2336`, MiBeacon Product ID `0x403D`). Check verified motor lock status, battery percentage, estimated range, and odometer, and lock or unlock your parked scooter directly over Bluetooth Low Energy — 100% offline after a one-time setup.

<p>
  <img src="docs/unlock.gif" alt="Sliding to unlock: warm light travels through the glass scooter, then the wheels and headlamp switch on" width="230">
  <img src="docs/v2-welcome.png" alt="Welcome screen" width="230">
  <img src="docs/instrument-unlocked.png" alt="Instrument theme" width="230">
  <img src="docs/clay-locked.png" alt="Clay theme" width="230">
  <img src="docs/pocket-locked.png" alt="Pocket theme" width="230">
</p>

> **Disclaimer:** ScooterKey is an independent open-source client and is not affiliated with or endorsed by Xiaomi. Keep Xiaomi Home available as a backup and always use a physical lock when parking.

---

## Features

- **Direct Offline Bluetooth LE Control:** Connects straight to your scooter over BLE using Xiaomi's `securitychip` ECDH P-256 + HKDF-SHA256 + AES-CCM MIoT SPEC protocol. No cloud round-trip and no Xiaomi Home shortcut required for daily use.
- **Built-in Xiaomi Browser / QR Sign-In:** Confirm sign-in on Xiaomi's official page in your system browser (or scan the QR code from another signed-in device). ScooterKey never asks for your Xiaomi password, automatically discovers compatible `xiaomi.scooter.t2336` scooters across Xiaomi Cloud regions, fetches the owner BLE key, and wipes session tokens from memory immediately.
- **Supports Both Xiaomi BLE Key Formats (`encrypt_type` 0 & 1):**
  - `encrypt_type = 0`: Direct 32-byte LTMK (no scooter PIN required).
  - `encrypt_type = 1`: Passcode-protected BLE key decrypted locally via `AES-128-CBC-NoPadding(key = MD5(PIN))`.
- **Multi-Scooter Safety:** Passively matches your scooter's saved peripheral identifier or MiBeacon `0xFE95` hardware MAC address and never attempts trial-and-error authentication against nearby third-party scooters.
- **Motor Actuation Safeguards:** Reads live lock state first, skips redundant writes, checks `IS_RIDING == 0` (parked/idle), requires app foreground presence, writes once without automatic retries on timeout, and confirms the new state via readback.
- **Quick Access & Demo Mode:** Includes an interactive **Try demo mode** (simulated telemetry, zero BLE traffic) plus an Android Quick Settings tile and home-screen widget that open the dashboard without actuating the motor directly.

---

## Dashboard and charging

**Glass v2** is the default theme. The scooter is one piece of clear glass with a light filament inside, and the filament is the battery gauge. It fills from the tail, along the deck and up the stem. Locked is cool moonlight. As the latch slides, warm light follows your finger from the tail toward the headlamp. The wheels, headlamp and beam switch on only after the scooter confirms the unlock. While charging, a pulse of light runs along the filament. At 15% or below it turns red. A tap on the locked latch never unlocks.

Glass v2 has its own options in Settings. **Motor control** switches between a round handle and a taller bar with a [wide handle](docs/v2-wide.png). **Full-width Lock button** turns the unlocked latch into one large button that shrinks back into the handle as it locks. The sample latch in Settings never contacts the scooter. **Logo** offers a large rear or front wheel and can animate its letters; switching the wheel also switches the launcher icon. **App icon** lets you pick **Big rear wheel** (default) or **Big front wheel** on Android and iPhone without changing the in-app logo. [Key settings](docs/v2-key.png) shows the saved scooter. **Replace key** opens its own screen: sign in with Xiaomi, then enter the scooter PIN. Manual entry is under **Other ways** there. Run `flutter test tool/icons.dart` to regenerate both app icons and `design/app-icons/compare.png`.

**Instrument** is a faceplate of bead-blasted aluminium. The scooter is engraved into the metal, a needle shows the range, a round gauge shows the battery, and a mechanical counter shows the total distance. The end of the range scale is a round number just above a full charge. The pilot lamp warms as you slide, burns while the motor is unlocked and blinks while the scooter answers. The knob uncovers a signal-orange slot as it moves. It shares the handle, Lock button, logo and app icon options with Glass v2, and has one light look. Run `/usr/bin/python3 tool/instrument/bake.py` on a Mac to render its parts again. The engraving is computed from the same 3D model as the Glass v2 scooter (`tool/instrument/engrave.py`). After a change, `flutter test tool/instrument/preview.dart` redraws the picture in Appearance.

<p align="center">
  <img src="docs/instrument-locked.png" alt="Instrument, locked" width="230">
  <img src="docs/instrument-unlocked.png" alt="Instrument, unlocked" width="230">
</p>

**Clay** uses violet on putty when locked and tomato red on butter yellow when unlocked. The palette follows the last motor reading. Ten pellets show battery charge, including a partially filled pellet for the last few percent. The raised range digits use the configured divider. The small tiles show the odometer in tenths of a kilometre. Select **Round handle** and turn off **Full-width Lock button** for the layout below.

<p align="center">
  <img src="docs/clay-locked.png" alt="Clay, locked" width="230">
  <img src="docs/clay-unlocked.png" alt="Clay, unlocked" width="230">
</p>

**Pocket** is a monochrome LCD with a one-bit scooter, a ten-cell battery gauge and an inverted tenths drum on the odometer. An outlined lightning bolt becomes solid when charging. The lock badge follows the motor reading. The handle and its chevrons show which way to slide. Select **Round handle** for the layout shown here.

<p align="center">
  <img src="docs/pocket-locked.png" alt="Pocket, locked and charging" width="230">
  <img src="docs/pocket-unlocked.png" alt="Pocket, unlocked" width="230">
</p>

The rest of this section describes the earlier themes where they differ.

The arc behind the scooter shows the battery level. A bolt appears beside the percentage during charging. The mechanical counter below the range shows the odometer in kilometers, with tenths on the light wheel.

**Range divider** in [Settings](docs/settings.png) adjusts the estimate in steps of 0.1. The preview shows the scooter’s estimate and the corrected distance. The default of **2.0** halves the estimate. Choose **1.0** for the original distance or **Reset** to return to 2.0. The odometer stays unchanged. Settings save automatically.

**Appearance** offers Glass v2 by [night](docs/v2-unlocked.png) and [day](docs/v2-day.png), [Instrument](docs/instrument-unlocked.png), [Clay](docs/clay-locked.png), [Pocket](docs/pocket-locked.png), plus [Dark glass](docs/dashboard.png), [Light glass](docs/light.png) and [Original](docs/original.png) exactly as they were. Settings saved before 0.7.0 move from Dark or Light glass to the matching Glass v2 mode once. Later choices are kept. The separate **Glass controls** switch chooses the motor controls. Both glass themes use the same refracting handle, reflective panels and touch highlights. Controls give haptic feedback on supported phones.

Drag the lock handle at least 70% across and release to unlock. Tap **Lock motor** or **Reconnect** once. The glass controls show the same stage as the status card. The amber wave fills completely on success and drains on failure. A moving reflection on the handle indicates that unlocking is in progress. Locking finishes with a green ripple that leads into the unlock slider. Unlocking finishes with a blue ripple that leads into the lock button. Both resting lights are inside the glass and can be disabled separately in Appearance.

[**Motor sounds**](docs/sounds.png) offers ten sounds: **Metal latch** (default), **Deep clunk**, **Bank vault**, **Shutter**, **Airlock**, **Glass chime**, **Soft magnet**, **Marimba**, **Water drop** and **Car remote**. Choosing one plays it. Preview each action using **Play lock** and **Play unlock** without sending a scooter command. In normal use the cues play only after the motor change is confirmed. The charge reminder keeps its own chime. Run `python3 tool/motor_sounds.py` to regenerate the bundled sounds.

**Switching apps** keeps the current Bluetooth session for five seconds. A quick return checks the motor quietly on the existing connection. An ongoing read-only search continues through a quick switch. If it finds your scooter while the dashboard is hidden, it waits for your return before connecting. After five seconds the search stops and idle connections are released unless Android monitoring is active. Returning to the dashboard then reconnects automatically. To start over, tap the circular **Reconnect** arrow next to the motor status. It closes the current Bluetooth session, scans for the saved scooter, verifies the key and reads the motor and battery again. Reconnecting sends no motor command. Opening **Key settings** leaves the session open. Back returns to the same place in Settings.

While the dashboard is open, ScooterKey checks the motor about every three seconds and refreshes battery readings roughly every 15 seconds. A motor action takes priority after the current reading. The **Battery & charging** card shows voltage, current, power, battery health and cycle count. The card is hidden on the dashboard by default. Turn on **Show battery details on dashboard** in [Settings](docs/settings.png) to see it there. The live card remains available in Settings. A dash means the scooter did not provide a valid reading.

**90% charge alert** is on by default. Open the dashboard near the charging scooter. At or above 90% while charging, ScooterKey shows a reminder to unplug. It does not control the charger.

- On Android, allow notifications when prompted. Wait for **90% alert active** before switching apps or locking the screen. The ongoing notification indicates that ScooterKey is holding the Bluetooth connection for the alert. Stay nearby and leave the app in recents. The charge watch ends at the target or on unplugging.
- On iOS or with Android notifications disabled, keep the dashboard open for the in-app alert.
- The demo uses sample readings and never sends charge notifications.

**Android background reconnect** works during a charge watch or while **Stay connected when locked** is active. If the connection drops, ScooterKey searches for the paired scooter even with the display off. Retries wait 10, 15, 25 and then 45 seconds between attempts. The app limits repeated scans and reserves capacity for a manual reconnect. Monitoring stops when its time limit expires or you tap **Disconnect** in the notification. Tap **Reconnect** in the dashboard to reconnect after a manual disconnect.

## One-Time Setup

1. Open **ScooterKey** and tap **Sign in with Xiaomi** → **Continue in browser**.
2. Confirm sign-in on Xiaomi's page in your browser. ScooterKey returns automatically and lists your compatible **Xiaomi Electric Scooter 4 Pro (2nd Gen)**.
3. **If your scooter shows `No passcode` (`encrypt_type = 0`):** no PIN is needed.
   **If your scooter shows `Passcode required` (`encrypt_type = 1`):** enter your numeric Xiaomi Home scooter passcode (`Scooter PIN`).
   - *Tip:* If Xiaomi Cloud reports `Passcode required` (`encrypt_type = 1`) and you do not recall the PIN, open **Xiaomi Home** while connected to the scooter → **`⋯` → Additional settings → Security settings → Passcode**, set a new 6-digit passcode so Xiaomi Cloud re-encrypts the BLE key with a PIN you know, close Xiaomi Home completely, and tap **Continue in browser** once in ScooterKey to fetch the updated key.
4. Stand next to your powered-on, parked scooter with **Xiaomi Home closed** (the scooter accepts only one active BLE connection at a time) and tap **Verify & connect**.
5. Initial verification is **read-only**: it authenticates over BLE, reads the current lock status and telemetry without moving the lock, and stores the verified profile in hardware-backed storage (**Android Keystore** / **iOS Keychain**).
6. Every subsequent launch connects directly over Bluetooth offline.

### Alternative Setup Options

- **Import Owner Key Data:** Paste an owner `askbluetoothkey` JSON payload (containing `key` and explicit `encrypt_type` `0` or `1`) or a `scooter.env` export on the **Sign in with Xiaomi** screen.
- **Advanced Setup:** Manually enter a 64-character hexadecimal BLE key, choose **No passcode (type 0)** or **With passcode (type 1)**, and optionally specify your scooter's Bluetooth MAC (`AA:BB:CC:DD:EE:FF`).

---

## Privacy & Security

- **Local Hardware-Backed Vault:** Credentials and scooter identifiers are stored exclusively on-device via `flutter_secure_storage` (Android Keystore / iOS Keychain).
- **Zero Secret Logging:** Tokens, cookies, BLE keys, PINs, and raw identifiers are redacted from `toString()` representations and never written to logs or analytics.
- **Screenshots:** Allowed on every screen. The BLE key and PIN fields stay masked unless you tap **Show**.
- **Scoped Permissions:** Android 12+ uses `BLUETOOTH_SCAN` (`neverForLocation`) and `BLUETOOTH_CONNECT` for Bluetooth. Android 13+ also requests notification access for charge alerts.

---

## Project Structure

- `lib/protocol.dart` — `OwnerKey` (`KeyFormat.plain` / `KeyFormat.pinEncrypted`), ECDH P-256 + HKDF-SHA256 + AES-CCM login handshake, framed MIoT SPEC channel transport, transaction ID matching, unsolicited push filtering, and bounded read retries.
- `lib/bluetooth.dart` — BLE permission handling, MiBeacon `0x403D` + embedded MAC discovery, Android MTU negotiation, and serialized GATT notification/write queue.
- `lib/xiaomi_auth.dart` — System-browser / QR long-polling Xiaomi sign-in, RC4-signed regional device and `/share/askbluetoothkey` lookup, and strict owner JSON / `.env` parser.
- `lib/scooter.dart` — Backward-compatible secure vault, serialized live readings, session reuse, and parked-motor safety checks.
- `lib/appearance.dart`, `lib/surfaces.dart` and `lib/settings.dart` — Themes, interactive surfaces and persistent controls.
- `lib/glass.dart`, `lib/glass_motion.dart`, `lib/unlock_slider.dart` & `shaders/magnetic.frag` — Glass controls, spring motion, refraction, and progress animations.
- `lib/pocket/` and `tool/pocket/` — LCD controls and sprite. The sprite is drawn once when Pocket loads. Rebuild the pixel font with `python3 tool/pocket/font.py` (requires fonttools) and the theme card with `flutter test tool/pocket/preview.dart`.
- `lib/clay/`, `assets/clay/` & `tool/clay/` — Clay dashboard, controls and offline renderer. The build command in `tool/clay/render.cpp` requires C++17 and libwebp. Run `flutter test tool/clay/preview.dart` to update the picker card.
- `lib/instrument/`, `assets/instrument/` & `tool/instrument/` — Instrument: dials, pilot lamp, slide switch and the renderer of its metal parts.
- `lib/controls/` — Shared latch gestures, settings controls, picker, dashboard layout, logo animation and key screens. The picker displays small PNGs from `assets/previews/`.
- `lib/glass2/` & `shaders/glass2_*.frag` — Glass v2 lighting, glass controls, scooter and readout.
- `tool/glass2/` — The path tracer and texture packer behind the glass scooter (`assets/glass2`).
- `lib/main.dart` & `lib/art.dart` — Dashboard, instrument display, Xiaomi onboarding, scooter selector, advanced setup, demo mode, and custom vector artwork.
- `android/` & `ios/` — Native platform runners, Android Quick Settings `TileService`, home-screen `AppWidgetProvider`, and ephemeral Android 14+ `dataSync` sign-in keep-alive service.

---

## Adding a finish

1. Create `lib/<name>/skin.dart`. Extend `Skin` from `lib/controls/skin.dart`, supply a `Palette` and implement the drawing methods. Keep pointer handling, sounds and scooter commands in the shared controls.
2. Add artwork under `assets/<name>/`. Register the directory and any shaders in `pubspec.yaml`. Return the decoded images from `Skin.load` in a `ThemeAssets` object. Read the current set through `context.assets`. The dashboard retires the previous set after the replacement frame. A variant can reuse shared images with `ThemeAssets.decode(..., reuse: previous)` when both sets use the same artwork.
3. Add `assets/previews/<name>.png` for each variant. Existing cards use 360 × 391 px. The picker supplies the rounded clip and label.
4. Import the skin in `lib/appearance.dart` and add one `Finish` entry with its label, icon and const skin. The enum name is both the saved ID and the preview filename stem. Keep existing names stable. For a paired day finish, set `night:` to the corresponding night entry. Both pickers follow registry order.
5. Run `flutter analyze` and `flutter test --no-pub -j 4`. Check the picker, demo latch and key screens in widget tests. `test/theme_test.dart` covers image lifetime and switching between finishes.

## Build & Test

Requires the Flutter SDK, Android SDK (for Android builds), and Xcode on macOS (for physical iOS device builds). Physical BLE hardware is required for live scooter communication.

```sh
flutter pub get
dart format lib test
flutter analyze
flutter test
```

Android release builds target ARM64 (`arm64-v8a`) by default. Debug and profile builds retain Flutter's standard architectures. The minimum Android version is unchanged.

```sh
# Android ARM64 release APK
flutter build apk --release

# iOS physical-device release bundle (configure your own signing team in Xcode before deploying)
flutter build ios --release --no-codesign
```

---

## Attribution

Clay uses [Fredoka](https://github.com/google/fonts/tree/main/ofl/fredoka) under the [SIL Open Font License](assets/fonts/Fredoka-OFL.txt).

Glass v2 is set in [Mona Sans](https://github.com/github/mona-sans) under the [SIL Open Font License](assets/fonts/MonaSans-OFL.txt).

Protocol interoperability test vectors and MIoT SPEC framing documentation are adapted from [mehesbalazs/xiaomi-scooter-4-pro-2](https://github.com/mehesbalazs/xiaomi-scooter-4-pro-2) under the [MIT License](docs/REFERENCE-LICENSE.txt).
