# Projects Gümüşay learns from

Gümüşay is AGPL-3.0, so code from all of these projects can become part of it. Whoever starts a new area looks at the listed places first and takes code where it fits. Copied files keep their notices and go into [THIRD_PARTY.md](../THIRD_PARTY.md).

| Project | License | What to look at |
| --- | --- | --- |
| [StemDeck](https://github.com/stemdeckapp/stemdeck) | AGPL-3.0 | Several models per stem, keeping finished stems, practice mode with speed, pitch and count-in |
| [Majiks Music Studio](https://github.com/Majiks-Studio/majiks-music-studio) | Apache-2.0 | Swift: timeline and piano-roll math, saving and recovering projects (`src/swift/Sources/Studio`). Python: revising, extending and layering parts with ACE-Step on MLX (`gen_protocol.py`) |
| [Remiqora](https://github.com/inikolax/remiqora) | MIT | One AI engine at a time in memory, arranging generated parts |
| [OpenStudio](https://github.com/sdevil7th/OpenStudio) | AGPL-3.0 | JUCE: recording (`Source/AudioRecorder`), plug-ins in a process of their own, audio to MIDI with Basic Pitch, signed update manifests |
| [openDAW](https://github.com/andremichelle/openDAW) | AGPL-3.0 | Project bundles, DAWproject exchange (`packages/lib/dawproject`), working together without accounts |
| [Stelix](https://github.com/stelix-app/stelix) | GPL-3.0 | Swift and MLX: stem separation |
| [ACE-Step-DAW](https://github.com/ace-step/ACE-Step-DAW) | AGPL-3.0 | Generating a song part by part |
| [MAGDA](https://github.com/Conceptual-Machines/magda-core) | GPL-3.0 | Audio and MIDI on one track, commands for an assistant |

## What came from where

Code:

| Version | File | From |
| --- | --- | --- |
| 0.0.4, 0.1 | `app/Sources/GumusayCore/TimelineMath.swift`: magnetic snapping, also to a grid, and trimming | Majiks Music Studio, `StudioTimelineMath.swift` |

Ideas:

| Version | Idea | From |
| --- | --- | --- |
| 0.0.3 | Six stems with `htdemucs_6s` by default, the finer four-stem model as a choice; stems are kept and never computed twice | StemDeck |
| 0.0.3 | The command is on the track itself, stems come in mixer order, the work goes on in the background, and a failure is shown in the words of the service | Majiks Music Studio |
| 0.0.5 | Meters and a growing take from the audio callback without locks; a journal of running takes, so that a crash loses none | OpenStudio's `AudioRecorder` |
| 0.0.4 | A project carries its audio with it | openDAW |
| 0.0.4 | A copy for recovery next to the saved project, offered after a crash | Majiks Music Studio |
| 0.0.3 | Before a download: where the model comes from, who made it and what is known about its license | Stelix |

## Planned

| Version | Work | Start with |
| --- | --- | --- |
| 0.2 | VST3 plug-ins in a process of their own | OpenStudio |
| 0.3 | Piano roll, audio to MIDI | Majiks' `StudioPianoRollMath`; OpenStudio's Basic Pitch |
| 0.4 | Generated parts | Majiks' `gen_protocol.py`, Remiqora's engine switching, ACE-Step-DAW |
| 1.0 | DAWproject exchange | openDAW's `dawproject` |
