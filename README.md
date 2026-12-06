# Light Meter (iPhone, for film photography)

A reflected-light meter that uses the iPhone's back camera. The app doesn't analyse pixels.
Instead it reads the camera's own auto-exposure solution (lens aperture, shutter time, ISO, and
how far that is from the exposure target) and turns it into an exposure value (EV). This is
more accurate and stable than estimating brightness from the image.

```
EV₁₀₀ = log₂(N² / t) + log₂(100 / ISO) + exposureTargetOffset
```

## Features
- **Center-weighted or spot metering.** Tap the preview to meter a spot.
- **Aperture priority** (you set the f-stop and get a shutter speed) or **shutter priority**
  (you set the shutter speed and get an f-stop). Uses standard marked values in full or
  ⅓ stops, and also shows the exact value.
- **ISO** from 6 to 6400 in ⅓ stops.
- **HOLD** freezes a reading so you can lower the phone and set your camera.
- **Filter compensation** for ND filters and B&W colour filters.
- **Reciprocity correction** for long exposures (Ilford film presets or your own exponent).
- **Calibration offset**, with a "match a reference meter" helper.
- Range warnings when the scene is too dark or too bright for the phone's sensor.
- Keeps the screen awake while open. All settings are saved.

## Build and install (needs a Mac with Xcode 15 or newer)

**Option A: XcodeGen (quickest)**
```
brew install xcodegen
cd LightMeter && xcodegen
open LightMeter.xcodeproj
```

**Option B: plain Xcode**
1. In Xcode, go to File → New → Project → iOS → App. Name it `LightMeter`, choose SwiftUI as
   the interface, and set the minimum deployment to iOS 17.
2. Delete the `ContentView.swift` and `LightMeterApp.swift` that Xcode generated. Then drag in
   all six `.swift` files from the `LightMeter/` folder and tick "Copy items if needed".
3. Select the target and open the **Info** tab. Add `Privacy - Camera Usage Description` with
   any text, for example "Used to measure light".
4. On the **General** tab, under iPhone Orientation, select only Portrait.
5. *Xcode 26 only:* on **Build Settings**, search "Default Actor Isolation" and set it to
   `nonisolated`. This avoids concurrency errors.

**Then:**
1. Go to Signing & Capabilities and choose your team. A free Apple ID works.
2. Connect your iPhone and turn on Developer Mode
   (Settings → Privacy & Security → Developer Mode).
3. Press Run (⌘R). The first time, you may need to trust the developer on the phone:
   Settings → General → VPN & Device Management.

With a free Apple ID, the app stops opening after 7 days. Press Run again from Xcode to
reinstall it.

## Getting accurate readings
1. **Calibrate once.** Apple doesn't publish the exact exposure target, and it varies a little
   between models, so the offset matters. Meter an evenly lit grey card or mid-tone wall with
   both the phone and a meter you trust, or your camera's built-in meter converted to EV at
   ISO 100. Then use Settings → Calibration → Match reference. Check again in dim light.
2. **Sanity check with Sunny 16.** In full midday sun, a front-lit mid-tone subject should read
   about EV 15. At ISO 100 and f/16, that gives a shutter speed of about 1/125.
3. **Know what spot metering means here.** The iPhone's spot meters a small region, not a
   precise 1° spot. For a true spot reading, move closer so the subject fills more of the frame.
4. **Use HOLD.** Meter, hold, then point your camera.
5. **Mind the range.** The iPhone sensor covers roughly EV −2 to EV 20 at ISO 100. Outside that,
   the app shows a warning.

EV reference: EV 15 = bright sun, 12 = overcast, 8 = bright interior, 5 = home interior at
night, 2 = floodlit building at night.
