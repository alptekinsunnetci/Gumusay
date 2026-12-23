# Architecture

```
SwiftUI app            app/Sources/Gumusay       windows, menus, update window
  └ GumusayCore        app/Sources/GumusayCore   no UI: updates today; project file, undo, commands later
      ├ audio engine   (planned)                 C++: Tracktion Engine and JUCE behind a small C interface
      └ AI service     (planned)                 separate process, MLX Swift; returns only audio or MIDI clips
```

Two rules shape the design:

- **The AI runs in its own process.** If a model crashes or runs out of memory, recording and the project go on. The service returns audio or MIDI clips and nothing else, so every result can be undone and edited by hand.
- **The engine is replaceable.** Swift code sees one interface, never Tracktion types.

## Updates

`UpdateClient` reads the newest release from GitHub and downloads its disk image. `UpdateInstaller` copies the app out of the image, checks it, and swaps it with the installed app in a single rename. `Updater` (the window) and `--self-update` (the command line) run the same steps.

An update is installed only if all of these hold:

1. The files come from this repository's releases, over HTTPS.
2. The disk image matches `SHA256SUMS.txt` and the digest GitHub computed when it was uploaded.
3. The new app has the expected bundle identifier and version, and an intact code signature.
4. Once Gümüşay is signed with a Developer ID: the new app is signed by the same team.

Whoever controls the GitHub account controls the updates: the releases do not carry a signature of their own yet.
