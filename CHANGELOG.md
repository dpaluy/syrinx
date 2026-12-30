# Changelog

## Unreleased

- Prepared the initial pre-release source for Syrinx and Parrot.
- Added the MIT source license and third-party attribution records.
- Added the native FluidAudio runtime, model lifecycle, loopback HTTP service,
  LaunchAgent lifecycle, and trusted release tooling.
- Recorded the unresolved Parakeet model-card license conflict as a release
  gate. Model bytes are not included.

## 1.2.0 - 2026-12-29

- Added two TinyASR speech models to Settings: English, Spanish, Italian, and
  Portuguese, and English, Russian, and Ukrainian. Each one detects the spoken
  language. Whisper Base stays the default.
- Included third-party notices and license texts in the app bundle.

## 1.1.2 - 2026-09-02

- Fixed audio capture crashes when the input route or buffer format changed
  mid-session by letting AVAudioEngine negotiate the tap format and refreshing
  the converter when callback buffers change source format.

## 1.1.1 - 2026-08-31

- Restored the black bottom-center recording indicator with three animated
  dots.
- Prevented a pending hide animation from dismissing a newly shown indicator.
