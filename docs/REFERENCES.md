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
| 0.4 | `ai/Sources/ACEStep`: the layers of the music model on MLX | [mlx-ace-step-swift](https://github.com/xocialize/mlx-ace-step-swift) (MIT) |

Rewritten in Swift:

| Version | File | From |
| --- | --- | --- |
| 0.3.2 | `app/Sources/GumusayCore/NoteFinder.swift`: notes from what the model hears | [Basic Pitch](https://github.com/spotify/basic-pitch) (Apache-2.0), `note_creation.py` |
| 0.4 | `ai/Sources/ACEStep/Accompaniment.swift`: asking the model for one more part, and its guidance | [ACE-Step 1.5](https://github.com/ace-step/ACE-Step-1.5) (MIT), `acestep/core/generation/handler`, `modeling_acestep_v15_base.py` and `apg_guidance.py` |
| 0.4.1 | The same file: a new passage in an old part | ACE-Step 1.5, `repaint_step_injection.py` |
| 0.10 | The same file: a song from a description and lyrics | ACE-Step 1.5, its `text2music` task |

Ideas:

| Version | Idea | From |
| --- | --- | --- |
| 0.0.3 | Six stems with `htdemucs_6s` by default, the finer four-stem model as a choice; stems are kept and never computed twice | StemDeck |
| 0.0.3 | The command is on the track itself, stems come in mixer order, the work goes on in the background, and a failure is shown in the words of the service | Majiks Music Studio |
| 0.0.5 | Meters and a growing take from the audio callback without locks; a journal of running takes, so that a crash loses none | OpenStudio's `AudioRecorder` |
| 0.0.4 | A project carries its audio with it | openDAW |
| 0.0.4 | A copy for recovery next to the saved project, offered after a crash | Majiks Music Studio |
| 0.3.2 | Audio to MIDI with Basic Pitch, a model small enough to need no graphics processor | OpenStudio, openDAW |
| 0.8 | Audio that follows the tempo has the tempo it was played in, and the project says how fast that makes it | openDAW |
| 0.7 | Tempo from how well the rhythm repeats, fitted to the whole song and measured with sounds whose tempo is known | Majiks Music Studio, `engine/media/src/tempo.rs` |
| 0.7 | Key profiles from popular music, with a small advantage for minor keys | StemDeck, `app/pipeline/analyze.py` |
| 0.6 | An audio clip keeps its time in seconds within an arrangement in beats, so that no program stretches it | openDAW's `DawProjectExporter.ts` |
| 0.5 | Mastering starts from where the song is for, and the export says how loud it became | Majiks' `StudioExportModel.swift` |
| 0.4 | A part is written in answer to the song that is heard, and one model after the other is in memory | Majiks' `gen_protocol.py` (its "layer"), Remiqora, ACE-Step-DAW |
| 0.2.2 | Every new VST3 plug-in is first opened in a process of its own | OpenStudio |
| 0.26 | The assistant answers with commands of the app, which checks them, and not with a changed project | MAGDA |
| 0.27 | The pitch of a voice from how soon the sound repeats, the likeliest path through it, and moving it by its pulses | The papers on YIN, pYIN and PSOLA; no code was taken |
| 0.31 | Each frequency as quiet as it is likely to be noise, with a second step for attacks | The papers of Ephraim and Malah (1985) and of Plapous, Marro and Scalart (2006); no code was taken |
| 0.0.3 | Before a download: where the model comes from, who made it and what is known about its license | Stelix |
