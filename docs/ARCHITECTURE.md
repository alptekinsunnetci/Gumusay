# Architecture

```
SwiftUI app            app/Sources/Gumusay         windows and menus; Session holds the open project
  ├ GumusayCore        app/Sources/GumusayCore     no window, no engine: updates, waveforms, time texts
  ├ GumusayEngine      app/Sources/GumusayEngine   the engine in Swift terms
  │   └ C interface    engine/include              all that Swift sees of the engine
  │       └ C++        engine/src                  Tracktion Engine and JUCE
  └ AI service         (planned)                   separate process, MLX Swift; returns only audio or MIDI clips
```

Two rules shape the design:

- **The AI runs in its own process.** If a model crashes or runs out of memory, recording and the project go on. The service returns audio or MIDI clips and nothing else, so every result can be undone and edited by hand.
- **The engine is replaceable.** Swift code sees one small C header, never Tracktion types.

## Audio engine

The engine lives on the main thread, like JUCE's message loop, which runs inside the app's own run loop. Tracktion Engine creates the audio threads. `engine/tests/engine_test.cpp` mixes tones and measures the exported file: levels, panning, mute, solo, clip positions and, on a Mac, an Audio Unit. The C++ part also builds on Linux, which is enough to work on everything but Audio Units.

## Updates

`UpdateClient` reads the newest release from GitHub and downloads its disk image. `UpdateInstaller` copies the app out of the image, checks it, and swaps it with the installed app in a single rename. `Updater` (the window) and `--self-update` (the command line) run the same steps.

An update is installed only if all of these hold:

1. The files come from this repository's releases, over HTTPS.
2. The disk image matches `SHA256SUMS.txt` and the digest GitHub computed when it was uploaded.
3. The new app has the expected bundle identifier and version, and an intact code signature.
4. Once Gümüşay is signed with a Developer ID: the new app is signed by the same team.

Whoever controls the GitHub account controls the updates: the releases do not carry a signature of their own yet.
