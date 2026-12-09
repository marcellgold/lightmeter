# Halfstop

A pocket toolkit for film photographers and cinematographers (iPhone).

- **Meter**: reflected light meter using the phone camera. Center or true spot metering with
  zoom; film/stills mode (aperture or shutter priority, reciprocity correction) and cine/video
  mode (EI, fps, shutter angle → T-stop, or target T-stop → ND needed). Calibrate against your
  own camera or meter.
- **Frame**: frame lines for real camera sensors, lenses, aspect ratios and anamorphic squeeze,
  on a live landscape viewfinder.
- **Gels**: which CTO/CTB gel converts your lamp to the colour temperature you want, and what a
  given gel stack does.
- **Reference**: T-stop ladder, ND chart, shutter angle table, EV guide and a glossary.

## Building

Every push builds an unsigned `.ipa` with GitHub Actions (see `.github/workflows/build.yml`).
Download **Halfstop-ipa** from the run's Artifacts and install it with Sideloadly.

On a Mac: `brew install xcodegen && xcodegen && open Halfstop.xcodeproj`.

Source lives in `Halfstop/`; `project.yml` describes the Xcode project.
