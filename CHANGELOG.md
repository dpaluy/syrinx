# Changelog

## Unreleased

- Prepared the initial pre-release source for Syrinx and Parrot.
- Added the MIT source license and third-party attribution records.
- Added the native FluidAudio runtime, model lifecycle, loopback HTTP service,
  LaunchAgent lifecycle, and trusted release tooling.
- Recorded the unresolved Parakeet model-card license conflict as a release
  gate. Model bytes are not included.

## 1.6.0 - 2026-12-31

- Syrinx now uses the Majestic colors: plum buttons, links and setup icons. If
  you chose your own accent color in System Settings, standard controls keep it.
- Detail text in Settings and setup is slightly larger.

## 1.5.0 - 2026-12-30

- Added a Playground tab to Settings, where you can try dictation and see the
  model, the wait after you let go, and what Syrinx heard before your
  replacements and spoken punctuation.

## 1.4.1 - 2026-12-30

- Fixed setup staying behind other apps after you answer the Microphone prompt
  or finish a step in System Settings.
- Fixed the downloadable zip, which could unpack to an app that would not open.

## 1.4.0 - 2026-12-30

- Setup now guides you through Accessibility access: a panel on the System
  Settings window lets you drag Syrinx into the list, and setup returns when
  access is on.
- Fixed Accessibility access that looked switched on but stopped working after
  an update. **Allow…** removes the old entry first.

## 1.3.2 - 2026-12-30

- TinyASR now transcribes while you speak, so long dictations appear sooner
  after you release the shortcut.

## 1.3.1 - 2026-12-30

- Added an About section to Settings with the version and a link to
  MajesticLabs.

## 1.3.0 - 2026-12-29

- Added a setup window that takes you to your first dictation: the Fn key,
  Microphone, Accessibility and the first model download.
- Regrouped Settings into General, Text and Model, and made replacements an
  editable table. Existing settings and replacements carry over.
- Redrew the menu bar icon as the app icon's microphone. It shows when Syrinx is
  recording or not ready, and the menu says what is wrong and opens the place to
  fix it.
- Redrew the recording pill. A live waveform means recording; a spinner means
  transcribing.
- Rewrote the app's wording in plain language.
- Fixed Copy, Paste, Undo and Close Window shortcuts in Syrinx's own windows.
- Fixed shortcut recovery: choosing a shortcut again after it stops working
  starts it again without leaving Settings.

## 1.2.0 - 2026-12-29

- Added TinyASR (English), a 34 MB speech model, to Settings. Whisper Base stays
  the default.
- Included third-party notices and license texts in the app bundle.

## 1.1.2 - 2026-09-02

- Fixed audio capture crashes when the input route or buffer format changed
  mid-session by letting AVAudioEngine negotiate the tap format and refreshing
  the converter when callback buffers change source format.

## 1.1.1 - 2026-08-31

- Restored the black bottom-center recording indicator with three animated
  dots.
- Prevented a pending hide animation from dismissing a newly shown indicator.
