# Syrinx client architecture

The end-user executable is the `syrinx` target, packaged as `Syrinx.app`.
`ParrotCLI` is a development-only executable target. Both use the shared
`SyrinxClient` library.

## Runtime flow

```text
Syrinx.app
   |
   +--> SetupWindowController (first run)
   |
   +--> HotkeyMonitor --> AudioCapture --> Transcriber ----------> TextOutputting
   |                         |                    |                      |
   |                         |                    |                CGEvent or paste
   |                         +--> RecordingOverlay
   |                         +--> MenuBarController
   |
   +--> local UserDefaults and speech model files
```

1. On first run, `SetupWindowController` walks the user through the Fn or Globe
   key, Microphone, Accessibility and the first model download, then a practice
   dictation. The model downloads while the user grants access. It opens again
   at launch while a permission is missing.
   For Accessibility, `AccessibilityGuide` follows the System Settings window
   with a panel that holds a draggable Syrinx, after `tccutil` removes the entry
   of an earlier build.
2. `HotkeyMonitor` observes Fn press and release after Accessibility access is
   granted.
3. `AudioCapture` records 16 kHz mono samples only while Fn is held.
4. `ModelRegistry.inProcessModels` supplies the shipping Settings
   picker. A valid persisted choice replaces the recommended default on launch.
5. Model changes start only while dictation is idle. The selected
   `WhisperKitTranscriber` or `TinyASRTranscriber` publishes download, load,
   progress, and error states, and Parakeet remains development-only.
6. The transcriber loads its local model and transcribes in process. TinyASR
   decodes finished sentences while recording continues, and the rest on
   release. Whisper waits for the completed sample buffer. `TinyASRTranscriber` always recognizes English.
   `TinyASRModelStore` checks each file against a pinned
   SHA-256 digest and downloads missing or damaged files.
7. The injected `TextOutputting` boundary sends the sanitized result through
   direct CGEvent typing by default or through explicit clipboard paste mode.
8. Clipboard paste restores all prior item representations only when the
   pasteboard change count still matches Syrinx's write.
9. `DictationSession` moves through idle, recording, transcribing, and
   outputting phases. Each dictation has a monotonically increasing token.
10. Escape, stop, and quit invalidate the active token, stop capture, cancel
    owned tasks, and clear the overlay and menu state. A late result cannot pass
    the token check.
11. The 60-second recording limit stops capture and starts one transcription.
12. The overlay and menu bar item show recording and transcription state.

Syrinx does not infer whether an application accepted direct typing. Secure
fields and some Electron applications can reject synthesized text. The last
successful transcript stays in process memory for Copy Last Dictation and is
not stored on disk.

The app does not request Full Disk Access, Screen Recording, Input Monitoring,
or Automation. It does not start a child model service or send audio to a
network endpoint.

## Development-only components

The package retains the Parakeet loopback adapter and the `parrot` CLI for
development and integration tests. The optional native service and Docker
commands belong to the root package. None of these components are used by the
`syrinx` app target or included in its first-run instructions.

## Source layout

```text
Sources/parrot/
  Audio/             Microphone capture and WAV test helpers
  Input/             Fn monitor and cursor text injection
  Models/            Speech model registry and TinyASR file pins
  Transcription/     In-process WhisperKit and TinyASR paths, dev adapters
  Settings/          Settings window, Playground, preferences and model state
  FirstRun/          Setup window
  UI/                Overlay, menu bar state and the signature waveform
  AppContract.swift  Product identity and permission copy
  DictationSession.swift
Sources/SyrinxApp/   App entry point and permission flow
Sources/ParrotCLI/   Development CLI entry point
Resources/SyrinxApp/Info.plist
```
