# Architecture

```
SwiftUI app            app/Sources/Gumusay         windows and menus; Session holds the open project
  ├ GumusayCore        app/Sources/GumusayCore     no window, no engine: the project, waveforms, stem models, updates
  ├ GumusayEngine      app/Sources/GumusayEngine   the engine in Swift terms
  │   └ C interface    engine/include              all that Swift sees of the engine
  │       └ C++        engine/src                  Tracktion Engine and JUCE
  └ AI service         ai                          a program of its own, MLX Swift; returns only audio files
```

[REFERENCES.md](REFERENCES.md) lists the projects Gümüşay learns from.

Two rules shape the design:

- **The AI runs in its own process.** If a model crashes or runs out of memory, recording and the project go on. The service returns audio or MIDI clips and nothing else, so every result can be undone and edited by hand.
- **The engine is replaceable.** Swift code sees one small C header, never Tracktion types.

## The project

`Project` is a plain Swift value. Every change goes through `Session.change`, which makes a new value and does three things with it: `History` keeps the old one for undo, `AudioEngine.apply` compares the new one with what the engine has and sends only the difference, and `RecoveryStore` writes a copy a second later. Tracks, clips and effects have ids that never change, also in the engine. Clips on one track do not overlap: where one is put on another, it cuts it.

All times are in seconds. A project has a tempo and changes of it, each of which begins with a bar and lasts until the next. `TempoMap` puts them together and says where bars, beats and quarter notes are; the ruler, the grid, the piano roll, the notes and the metronome of the engine all ask it. Audio does not follow the tempo unless its clip is told to, and then that of the place where it begins, while `Project.keepingBars` moves clips of notes and what is in them, so that they stay on their beats. Notes count quarter notes from the beginning of their clip, or of what was cut from it (`Project.origin`), so a clip that moves into another tempo gets longer or shorter. The loop is saved with the project but is not a step of undo. The metronome, the count-in and the grid are settings of the app.

The metronome is that of Tracktion Engine, which only stresses the first beat of a bar. `engine/click_groups.cmake` changes four places in its source when the engine is built, so that it asks `gumusayClickLevel` how loud each beat is, and stops the build if these places look different one day. The groups belong to a signature and are saved with the project.

A project on disk is a folder that the Finder shows as one file:

| In `Name.gumusay` | Contents |
| --- | --- |
| `project.json` | `format`, the version of the format, and `project`. An app refuses a format newer than it knows. A project without instruments is still written in format 1, one without stretched clips in format 2 at most, one without a sampler in format 3 at most, and one without pads in format 4 at most, so that older versions can open them. |
| `Audio` | Copies of all audio files. On the same APFS disk a copy takes no space. |

`Versions/` has earlier states of `project.json`, one file each, with the date in its name (UTC) and the name that the user gave it inside. `ProjectPackage` keeps the old state right before it writes a new one, if it was there for ten minutes or the last version is that old, so that saving often does not fill the list. As the audio of a package is never removed, a version needs nothing but this file. If one cannot be written, the project is saved all the same.

`project.json` is replaced in one step after the audio is there, so a save that fails leaves the last one intact. Audio that no clip uses any more stays in the package, because undo may need it; **Save As** leaves it out. The recovery copy is `Recovery/project.json` in `~/Library/Application Support/Gumusay` and goes when the project is saved or closed. One that this version cannot read is set aside for one that can.

### Templates

A `ProjectTemplate` builds a new `Project` each time, with the presets that the effect windows offer, so that there is no file to keep in step with the code. Templates that somebody makes are project packages in Application Support/Gumusay/Templates: `Project.asTemplate` drops the clips, words, chords, sections and automation, and with them all audio except the sounds of samplers. A project that begins with a template counts as unchanged until something is done to it.

## The timeline

A window that draws every clip anew after every click is slow long before a project is big. So a clip on the timeline gets a `ClipLook`, all that it shows, and is only drawn anew when that has changed; `ShownPart` says which lanes and which seconds the window shows, in steps, and what lies further away is not there at all, except what is being dragged. The copy for recovery is written on a queue of its own, and of several in a row only the last one.

`scripts/measure.sh` measures it in every build with 50 tracks, 5000 clips and 100,000 notes: how long the window does not answer. On the virtual Macs of GitHub Actions, before these changes and after them:

| | Before | After |
| --- | --- | --- |
| Open the project | 19.6 s | 4.4 s |
| Select a clip | 3.6 s | 0.10 s |
| Mute a clip | 2.7 s | 0.10 s |
| Undo | 2.6 s | 0.09 s |
| Move a fader | 2.4 s | 0.08 s |
| Copy for recovery | 2.9 s | 0.09 s |

### Keys

`Shortcut.all` reads the commands and their keys from the menus of the running app, so the window with all shortcuts needs no list of its own. The screenshots check for every version that no keys call two commands: macOS would only do the first, without a word.

The help is README itself: `Guide` splits the README of the app's language, which is in the bundle, into topics and searches them without regard to accents. A button below a topic runs the command of the menus that has the same name as a text in bold (`Shortcut.command`), so nothing has to be listed twice. `scripts/check-strings.py` fails if README names a menu command that is not there, and the tests if a topic is missing in one of the two languages.

The window about the app has no texts of its own that could grow old: `ReleaseHistory` reads the notes in `docs/releases` (the English part or the Turkish paragraph) with the titles of the status table in README, `Credits` reads the tables of `THIRD_PARTY.md`, and `LicenseTexts` splits the file that `scripts/collect-licenses.py` joins. `scripts/build.sh` puts all of them into the bundle. Only the page about privacy is written by hand: whoever adds a connection to the internet has to add it there too.

`SoundLibrary` knows the sounds in the folders of the user only by their names and paths; it is made anew whenever the window opens and never written down. `SoundName` reads the tempo and the key from a name. A number without "bpm" only counts if the sound has whole bars at that tempo, within 0.02 beats, so that a "Kick 100" does not follow anything. What is heard in the window plays beside the engine: at the tempo of the song by the time stretching of macOS, but not in its key.

## Audio engine

The engine lives on the main thread, like JUCE's message loop, which runs inside the app's own run loop. Tracktion Engine creates the audio threads. `engine/tests/engine_test.cpp` mixes tones and measures the exported file: levels, panning, mute, solo, clip positions a VST3 plug-in made for it and, on a Mac, an Audio Unit. The C++ part also builds on Linux, which is enough to work on everything but Audio Units.

A VST3 file has to be loaded to know what is in it, and a broken one could take the app with it. So the app starts itself once for each new or changed file, with `--scan-plugin`, and that process writes down what it found; one that crashes or takes longer than a minute is listed as broken in the settings. The results are kept in `VST3.xml` in the app's folder, so only what has changed is looked into again. The idea is from [OpenStudio](https://github.com/sdevil7th/OpenStudio). An effect in use runs inside the app.

The app is linked with `-no_exported_symbols`. macOS lets all libraries of a process share some C++ symbols, also between two different copies of JUCE, and most plug-ins contain one. They crash if they get the tables of the app's copy. `scripts/build.sh` checks this.

A bus is a track of Tracktion Engine that begins with an aux return, and a send is an aux send behind the fader of a track. The master is a chain of effects with a fader and a meter of its own at the end. In the project all of them are a `Track`, so volume, pan, effects and undo work the same everywhere. A project from before a feature existed gets its defaults in `init(from:)`.

`Automation` has values from 0 to 1 for every setting, so that the lane, the project and the engine agree on what a straight line is; for the volume that is an even move of a fader. The engine remembers the value that was set by hand and returns to it when the last point is gone.

### The effects and instruments of the app

`engine/src/effects.cpp` has fourteen effects. A `Kernel` calculates one of them, and `EffectOf` around it handles the settings: they glide to a new value within milliseconds, so that no slider clicks. For the engine every setting goes from 0 to 1, as automation is drawn. The project keeps them in their own units, as in `threshold=-20;ratio=4`, which stays readable and does not depend on the range of a slider; `EffectSettings` in the core reads the same text.

The de-esser compares the highs of some milliseconds with the whole sound, not with a fixed loudness, so that it works the same on a quiet and on a loud voice. Where the highs are most of the sound, a high shelf takes them down; everywhere else the shelf is flat and the sound stays as it is. We measured when that happens on the 40 singers of the vocadito dataset, whose notes are marked. With the normal settings it works in 87 % of the moments that are loud in the highs and have no note, and turns them down by 6 dB on average. Of the moments with a note it changes 2.7 % by more than 1 dB, and 9 % with the worst singer; those are within 0.1 seconds of a moment without a note, because it takes a moment to let go.

The ducker follows another track through the side-chain of Tracktion Engine: that track comes in on two more channels, behind its own effects and its fader. It is followed while it is muted too. That is what makes the files of the single tracks add up to the song, since all others are muted for each of them; `scripts/screenshots.sh` checks it. `Effect.key` in the project names the track, and `Project.canFollow` keeps two tracks from waiting for each other, also by way of a third. DAWproject has no place for it, so an exported project loses what a ducker follows.

The guitar amp calculates two tubes at four times the sample rate, so that their overtones do not fold back, then three filters for the knobs and six for the loudspeaker. There are no recordings of amplifiers in it. The limiter hears the peaks 2 ms before they come out. The other tracks wait for it, as Tracktion Engine does for every plug-in that says how late it is.

The instruments (`engine/src/instruments.cpp`) have settings of the same kind: both are `Adjustable`, which is all that the window and the project need to know. `SynthPlugin` is Tracktion's 4OSC with the fourteen settings of it that matter most. Its automation still uses Tracktion's parameters with their own ranges, so that curves from older versions sound the same. Up to version 0.20 a project had the state of an instrument as XML; `gm_effect_settings` reads that too.

A drum track has the same notes as any other; `BeatGrid` only shows them as cells. It lists the steps bar by bar, so that every signature begins its bars with a cell, and a note belongs to the cell nearest to it. That is why swing stops at 70 %: beyond 75 % a note would be nearer to the next step. `Rhythm` has the beats to start from as text, one line for each drum. Each line has to have as many signs as its bar has steps, which a test checks.

`NoteShape` calculates the notes always from those that were there when its window opened, so that a slider can go back without a trace. What is left to chance comes from the id of each note: the same note is always early or always late, and the slider only says by how much.

`Groove` is what another clip gives them: for each sixteenth of the bar the median of how late it is and how loud, over all bars. The places come from the notes, or from the hits that `PlayedHit` finds in a recording. An eighth that swings as much as a triplet is nearer to the next sixteenth; if nobody plays the straight eighth, it counts as that one. Notes that lie between the sixteenths, such as triplets, stay where they are.

The drums are calculated when the kit is loaded, not recorded. A skin is the first eight tones of a round membrane, of which the higher ones fade sooner; the rim brings them out and the middle does not, which is the difference between tek and düm. The strings of a bendir are noise that follows the movement of its skin. The hand drums have the low stroke where General MIDI has the kick, and the high ones where it has the snare and its rim, so the usuls can also be heard on a drum kit, and in other programs.

The sampler (`engine/src/sampler.cpp`) is one more `Adjustable`, but not in the list of plug-ins, because it needs a sound: `Effect.sample` says which part of which file. That file counts as used, so it stays in the package when its clips are gone and goes along when notes are copied to another project. `gm_file_pitch` finds the note of a sound with the YIN method, and says 0 if less than 60 % of the sound agrees on one, as with drums; the sound is then on C3 as it is. With `Sample.pads` every key plays one piece of the sound. `gm_file_hits` finds where they begin, after the SuperFlux method: where the spectrum grows, and within that, where the loudness of a millisecond leaves what was there before. On random beats of our own drum kits it found about 95 % of the hits, nine in ten within 3 ms, and nothing that was none; those it misses are quiet and under a louder sound. DAWproject has no place for a sampler of another program, so an exported project loses it.

Unlike a plug-in, they have their settings in the project all the time. So a slider goes through `Session.change` like everything else and can be undone, and `AudioEngine.apply` gives the engine the settings that are different. Their windows are SwiftUI (`EffectWindow.swift`), and what the engine alone knows it is asked for: the text of a value, the curve of the equalizer, how much a compressor lowers the sound. `scripts/check-presets.py` makes sure that the presets have only settings and values that exist.

`MixBalance` makes the first mix from numbers alone, so all of it has tests. The app renders every track once without its fader, pan, sends and master (`Project.beforeFader`), and `TrackSound.Listener` measures its loudness after BS.1770, its share of lows and its width. Every role has a level beside the vocals, tracks of one role share it, and all together come to −18 LUFS. The levels are a convention and were not learned from data.

The engine would end an export at the first silence after the last clip, which can be before a late echo. So `gm_export_wav` mixes ten seconds more and cuts the silence off itself.

### Instruments and notes

A clip has either a file or notes, and a note has a time from the beginning of its clip, a length, a pitch and a velocity. The instrument of a track is an effect at the beginning of its chain. `engine/src/instruments.cpp` has the instruments of Gümüşay: nine settings of Tracktion's 4OSC synthesizer, and drums that are calculated when the kit is loaded, so there are no samples to license or to download. The General MIDI sounds come from the synthesizer that is a part of macOS; the app only stores their number.

`NoteEditing` moves, lengthens and quantizes notes, and `PianoRollLayout` knows where each one is drawn and which one is under the mouse. Both are in `GumusayCore` and have tests, so the view only draws and passes on the mouse.

Tracktion Engine has a virtual device that gets the notes of all MIDI keyboards, and the keys of the Mac go into the same one. An armed instrument track listens to it. A take of notes comes back from `gm_takes_finish` like one of audio, but with notes in place of a file. Until the recording ends it exists only in the engine, so after a crash it is gone, unlike audio.

`EasyKeys` turns the keys into notes that fit the song. It makes a table for all 128 keys from the key, the makam and the chord at the playhead, and `Session.followSong` gives it to the engine whenever one of them changes. The engine looks the notes up on the thread of the MIDI device, so that a chord comes as fast as a note. A held key remembers what it plays: the chord can change in the meantime, and the right notes still end. The engine has a virtual device of its own for that, `Gumusay Keys`, as what goes through the device of Tracktion Engine for all keyboards cannot be changed on its way.

`KeyNotes` in the engine also plays arpeggios, from a timer of 2 ms. It cannot ask Tracktion Engine for the position on that thread, so the main thread tells it 50 times a second where the song is in its bar. In between it counts on by itself, and corrects itself slowly: the position moves in blocks of the audio device, and the notes are not to follow that. While the song stands still, the first key begins the count.

Pedals and wheels are in `Clip.controls`: a controller of MIDI, or the pitch wheel, with a time like a note and the value it has from then on. Only those that belong to the playing are kept, not the level or the bank that some keyboards send. `heardControls` says what a clip sends: if a pedal was down before the part that is heard, it is down from the beginning, and at the end of the clip everything is let go, so that no clip changes how the next one sounds. For the same reason the engine lets all pedals go when the playing stops. The sampler of Gümüşay follows the pedal and bends by two semitones, as 4OSC does; drums ignore both.

`MidiFile` reads and writes Standard MIDI Files. It takes damaged files as far as they go. A track of a file gets the General MIDI sound it asks for.

### Knobs of a controller

The engine listens to every MIDI device besides Tracktion and keeps the control changes until the app asks, 30 times a second: of a turn only the newest value, but of a button every press. `KnobDesk` then looks for the knob in the project (`Project.knobs`: a level, a pan, a send, mute, solo, or a setting of an effect by its id) and after that in `KnobMap`, which belongs to the Mac and not to the project. Controllers 64 to 69 are pedals and cannot be linked. `KnobPickup` decides whether a knob already holds a setting: it is there, it was there the last time, or it has just come past.

### Automation by hand

While W is on and the song plays, the first move of a fader takes the automation of that setting out of the project, so that the hand is heard, and begins an `AutomationPass`. It keeps the values with their times. When the hand lets go, the pass is put into what was there before: nothing before its beginning changes, and 0.1 seconds after its end the old curve goes on. If the loop jumps back meanwhile, a new pass begins. `thinned` leaves out every point that a straight line comes nearer to than 0.4 % of the range (the method of Douglas and Peucker). All steps have one gesture, so one undo brings back everything.

### Tempo and key of a song

`SongListener` hears a song once from beginning to end, in Swift and without a model. It measures 100 times a second how suddenly 36 bands of the spectrum get louder. How well these changes repeat after one to six beats says how long a beat is; their phase over the whole song then makes the tempo exact to a few hundredths, and says whether the song keeps it. The bars begin on the beat where the chords and the lows change the most. The key is the one whose typical share of the twelve notes ([Albrecht and Shanahan, 2013](https://doi.org/10.1525/mp.2013.31.1.59)) is most like that of the song.

On the 1000 excerpts of GTZAN, songs of ten genres with 30 seconds each, the tempo is right in 72 % and in 92 % if half and double count; of the 836 whose key is known it is right in 61 %, and another 12 % are a fifth away. So the window always lets the user correct what was heard. The datasets are not part of the repository.

The tempo is steady if the phase of the rhythm stays the same over the whole song. If it does not, `BeatFollower` looks for every single beat: it measures twice a second how long a beat is around there, chooses the way through these lengths that jumps least, and then finds the chain of beats on the strongest changes whose steps are that long, as Ellis described it in 2007. `Project.follow` makes changes of the tempo from the bars, as few as keep every bar within 25 ms of where it was heard. Of the 158 songs of GTZAN whose tempo is found but not steady, the beats agree with the annotated ones by an F-measure of 0.77 instead of 0.48 for an even grid; for the beginnings of bars it is 0.45 instead of 0.29, so the arrows in the tempo window still move the bars by a beat.

`Project.setTempo` keeps notes in their bars, and `alignAudio` moves the audio, with its automation, until its bars are there too.

### Chords

`SongListener` already knows which of the twelve notes sound, and how much, about eleven times a second, for all of the sound and for the bass. `ChordFinder` adds this up for each beat and compares it with what sounds when each of the 24 major and minor chords is played, including the overtones. The best way through the song is found with the Viterbi algorithm: a chord goes on unless another one fits clearly better, and it changes more easily at the beginning of a bar. Chords of the key get a small advantage; this also decides whether two notes without a third are major or minor. Where the notes are as even as in the noise of drums, there is no chord.

The numbers were chosen with the recordings that are listed below: most of them with one half, those for the key and for silence and drums with all. So other music may give worse results. The share of the time with the right chord is 88% for 26 mixes of the AAM dataset and 71% for 20 accompaniments of GuitarSet; diminished and augmented chords were left out. Clips with notes go the same way, with the notes instead of what is heard. Sevenths are not told apart, but can be typed.

If a tempo has been chosen for the project, chords change on the beats of the project. Otherwise the listener uses the beats it hears.

- [AAM: Artificial Audio Multitracks](https://zenodo.org/records/5794629) by Ostermann and Vatolkin (CC BY 4.0)
- [GuitarSet](https://zenodo.org/records/3371780) by Xi, Bittner, Pauwels, Ye and Bello (CC BY 4.0)

Neither is part of the repository or the app. In a project a `ChordMark` has a chord, or none, and a start, like a section; it is saved by its name, so that a chord which only a later version knows is simply left out.

`BandStyle` writes the notes of a band over such chords, in `Band.swift`. The instruments of macOS are up to 20 dB quieter than our own, so the app hears the first eight seconds of each new player and sets its fader for the loudness that its role has in a band. A style belongs to a rhythm of the drums, and its bars have a sign for each step of that rhythm, so that all players swing together: the bass says which note of the chord it takes, or that it leads to the next one, and the chords and the arpeggio say when they play. The hands of the pianist go the shortest way from chord to chord. While its window is open the project has the band already; each choice builds it anew from the project before, players whose instrument stays keep their tracks, so that nothing is loaded again, and giving up leaves nothing to undo. The tests let every style play and check each note against the chord that it sounds in.

### Sections

A section only has a name and a start; it ends where the next one begins. `Project.arrange` puts a song together anew from pieces of time, and repeating, moving and deleting a section are three lists of such pieces. Pieces that still follow each other stay in one, so that no clip is cut without need. Automation gets points at the seams only where its value jumps.

A `SongPlan` makes a song of a loop. A `SongForm` says for each of its parts how many of the tracks play and which of them first, by their `Role`, which comes from the name, the instrument or else the notes. `Project.build` puts the pieces of the loop together with `arrange`, so automation, chords and tempo come along, and then clears the tracks that are silent in a part. `DrumFill` is written like a `Rhythm`; `Project.add(_:to:bar:)` puts one at the end of a bar, and a `SongPlan` uses it between its parts.

### The clipboard

`ClipCopy` has the clips with the files, instruments and the tempo that another project needs for them. The menu commands go to the text if one is being typed, and otherwise to `Session`.

`OtherProject` holds a project whose tracks are to come into the open one. It moves everything in it to the tempo of the open project first, with the same code that a change of the tempo uses (`keepingBars`), so that both have the same bars. Tracks keep their ids in every copy of a project. That is how a track is recognised, and why there is no need to guess which one is meant when somebody has renamed it. It cannot say who of the two has changed something, only what is different, so a track never takes the place of another one unless somebody asks for it. What would be there twice, such as a clip that was moved to another track in the copy, gets a new id.

A `Remark` is a comment, about the whole song or about a time in it. It moves like the lyrics when the tempo or the order of the song changes, but it never goes with a part that is cut out: it stays where that part was. Coming from another copy, a comment that is known here is replaced only if it was changed later there (`changed`), and the others are added.

### Speed and pitch

A clip has a speed, a pitch and, if it follows the project, a tempo of its own; all its times are those that are heard. The engine only plays files as they are. `gm_stretch` writes a file of another speed and pitch with [Signalsmith Stretch](https://github.com/Signalsmith-Audio/signalsmith-stretch), and `Project.baked` gives the project with ordinary clips of these files, which is what the engine, the mixes for the AI and the DAWproject export get. So all of them hear the same, and playing costs nothing.

`Stretcher` makes the files in the background, up to four at once, and stops when they are not needed any more. A clip is silent until its file is there, and an export waits for it. The files are in `~/Library/Caches/Gumusay/Stretched`, under a checksum of the original with the speed and the pitch, for a month after their last use. They are not saved with the project, since they can be made again.

### Chains

An `EffectChain` is a list of effects with their settings. The ready ones are in `EffectChain.Kind`, sorted by what they are for; `Kind(of:)` guesses from a track what suits it. `scripts/check-presets.py` compares their settings with what the engine takes. Their levels were set by playing recordings at -20 LUFS through each of them on Linux: a voice, a guitar without an amp, drums, a bass, a pad and a song. 21 of the 24 come out within 1.5 LU of what went in; crushed drums are 2.7 and a wide pad 2 LU quieter, and “warm and loud” is meant to be 4.6 LU louder. How they sound was not judged by listening. Those that somebody keeps are in `Chains.json` in the folder of the app.

### Folders

A track knows its folder (`Track.folder`), and `Project.folders` has their names. The tracks of a folder are always next to each other: `tidyFolders` sees to that after every change, so the order of the tracks stays the only one. `TrackRows` says which row is where, without the tracks of closed folders; the headers, the lanes, the mixer and the dragging of clips all ask it. Whether a folder is closed is in the project, but neither a step to undo nor a change to save. The engine knows nothing of folders. In DAWproject a folder is a group whose channel does nothing, and the outermost group of another program becomes a folder.

### Colours

A track keeps only a colour that somebody chose. Without one, `TrackColor.usual` says what it gets: by its instrument and by words in its name, the same ones that tell the first mix what a track plays. So projects of earlier versions have colours as well, and a track that is renamed to “Bass” turns red. A colour that only a later version knows is left out when the project is read.

### Meter

`Listener` in `engine/src/listener.cpp` is the last plug-in of the master. While the meter is open it copies what is heard into a queue without locks, and `gm_master_heard` takes it out, about 30 times a second. An export passes by it. `MixAnalyzer` in the core does the measuring: the loudness and the true peak with the same `LoudnessMeter` that masters an export (ITU-R BS.1770), the spectrum with an FFT over 8192 samples in 60 bands of a sixth of an octave, in which noise with as much in every octave is flat, and the correlation of both sides over about 0.4 seconds.

### Tuner

While the tuner is open, `InputMeter` in the engine keeps the loudest channel of the input in a queue without locks, and `gm_input_heard` takes it out 20 times a second. It goes to another channel only if that one has twice the level. `Tuner` in the core looks for the period in the last 0.17 seconds with the same steps as `SungPitch`, but down to 29 Hz, and takes the shortest period that is about as good as the best one, so that it does not hear a string an octave too low. It shows the middle of the last six results. With synthetic plucked strings from B0 to E6, whose overtones are slightly too high as those of real strings are, it is off by 1.2 cents at most.

### Makams

`Makam` has the notes of thirteen makams in commas, 53 to an octave, after the theory of Arel, Ezgi and Uzdilek. We compared them with the notes of up to 14 pieces of each in [SymbTr](https://github.com/MTG/SymbTr), a collection of scores with the comma of every note, and took what is written there where it differs: the second note of uşşak, saba and karcığar is seven commas above the first one, not eight. `Intonation` puts them on the keys of a piano: each goes to the nearest one, with up to 50 cents of difference, and no two share a key.

`gm_note_cents` gives the differences to the engine. The sampler plays its sound that much faster. The synthesizers know nothing about it, so `NoteChannels` sends each of the twelve notes to a channel of its own, whose pitch wheel holds it in place; movements of the wheel are added. Without a makam the notes go to them unchanged.

### Transposing

`Project.transpose` changes the pitch of audio clips, which `Stretcher` then writes as for any stretched clip, and the keys of notes, in takes that are not heard too. It does all of the chosen tracks or nothing: if one of them would leave the range of 24 semitones or of the 128 keys, the song would no longer be in tune with itself. Drums are left out, whether they are a kit or a recording that is called one (`MixBalance.namedRole`). The key, the chord marks and the makam only follow when no track with a pitch stays behind. A makam keeps its cents: they move to the new notes with their tonic.

### Sheet music

`Score` turns the notes of tracks into bars, in twelfths of a quarter so that sixteenths and triplets are whole numbers: for each quarter it takes the grid that is nearer to what was played, closes short gaps, splits what goes over beats and bars into tied notes, and gives a piano two staves. `MusicXML.swift` writes that down, with accidentals that fit the key, beams for each group of beats, and other pitches for instruments that read them. `ScoreTests` plays hundreds of random notes in six signatures and checks that every bar is full and each length has a sign.

`MakamWriting` finds the letter and the sign for each note of a makam: one of 1, 4 or 5 commas, up or down, on a letter that no other note of the scale has. The signatures are those of 314 scores of the 13 makams in SymbTr; within each makam all of them agree, and `ScoreTests` checks that the scales fit them.

[Verovio](https://www.verovio.org) draws it. `ScoreEngraver` loads its WebAssembly build into a `WKWebView` that is never shown; `Score.html` forbids it any connection. Each page becomes a page of a PDF file, which is what the dialog shows, prints and saves.

`ScoreFile` reads MusicXML of other programs. It plays the measures in the order of their repeats, endings, segno and coda, joins tied notes and syllables, and gives the second round the second verse. A signature with signs for commas is compared with those of the makams, and the last note decides between makams that share one: of 314 scores in SymbTr it finds the makam of 305; in the other nine the last note that is played is not the karar. What Gümüşay writes comes back the same, which `ScoreFileTests` checks with all makams.

### Song sheet

`SongSheet` turns the lyrics, chords and sections of a project into rows, and rows into text, ChordPro or pages. A chord goes to the last word that has begun when it does, or begins 0.2 seconds later at most: singers and chords do not meet exactly. The layout only needs to know how wide a text is, so it is tested without fonts; `SongPaper` in the app draws it as a PDF, which is also what is shown and printed.

### Lyric videos

`LyricVideo` says what can be seen at each moment: the page of lines, how much of each word is sung, the dots before an entry, the title and the chords. It knows nothing of pictures, so its timing is tested without a Mac. `LyricPicture` lays the pages out and draws a scene with Core Text, for the preview and for the file alike, and `LyricMovie` writes 30 pictures a second and the sound with `AVAssetWriter`. A picture whose scene is the same as before is not drawn again.

### Practice speed

`Project.slowed` gives the whole song in more or less time: clips with another speed, a slower tempo, and later points of automation and loop ends. The engine gets that project, and the files for it come from `Stretcher` like those of any stretched clip. `AudioEngine.position` counts in seconds of the song itself, so nothing else in the app knows of it. Whatever needs the song as it is, such as an export or the AI, waits in `Session.finishStretching`, which goes back to the normal speed first. A change of the speed stops the engine, and it goes on from the same place when all files are there.

### Recording

Tracktion Engine offers every input channel and every pair as a device of its own, writes the files, and makes up for the latency. When a recording ends, `gm_takes_finish` takes the new clips out of the engine again and hands over their files, starts and lengths; the project adds them like any other change, so undo works. The files are written to `Recordings` in `~/Library/Application Support/Gumusay` and copied into the package when the project is saved.

The first block of a recording tells Tracktion Engine where in the song the file begins. `gm_record` therefore waits until the device runs and has moved to the start, which takes a moment after an input was opened. The device test records right after opening one and compares the start and the length with the file.

With a loop, the transport goes round and round, but each track still writes one file. `gm_stop` turns the loop off just before it ends the recording, because Tracktion Engine would otherwise cut the file up. `Project.addTakes` divides the recording into rounds: a clip has a list of takes, each with its file and where in that file the passage begins, or with its notes. Choosing a take only changes the file and the offset of the clip. That is why each piece of a clip that was split can play another take at the same place, and why pulling its edge outwards brings back what was sung just before.

Recording only inside the loop needs nothing new from the engine. `Session.record` gives it the project as `Project.open` makes it, in which the armed tracks have nothing in that part and the loop is off, and begins some bars before. The file therefore holds the lead-in as well. `Project.punch` splits the clip that covers the part, so that what was there becomes the first take, and lets the new clip begin where the part does. A recording that was stopped before leaves the track as it was.

What is played while nothing is recorded goes the same way in the engine: `GMEngine::hear` also puts it into a queue with its time, and `gm_keys_played` takes it out. `PlayedMemory` in the core keeps the last ten minutes, and follows where the song was 30 times a second. The position of the player moves in steps of a block, so the median of the second around a note says where the note belongs. `Project.capture` makes a clip of it with the code for recordings: `punch` in a song that was playing, `addTakes` in a loop, `addTake` where nothing is if the song stood still.

What the AI writes uses the same takes: several attempts are the takes of one clip, and a passage that was rewritten keeps the old sound as a take.

Where two clips meet that do not go on with the same sound, `Project.withSoftSeams` lets the second one begin 10 ms earlier for the engine and fades between them. The seam itself is not touched, so that a drum that begins there keeps its attack. The project only knows the clips as they were cut.

The recovery copy also names the takes that are being recorded. A WAV file that was never closed says that it is empty; `WavRepair` writes the lengths into its header. The engine never opens an input by itself, and the app closes it when no track is armed.

The notes of a recording that is still running are in the engine only. `RunningNotes` follows the same keys and puts them into the recovery copy every few seconds; when the recording ends, those of the engine count.

### What must not get lost

- **The project is moved in the Finder.** `Session` keeps a bookmark of the package. When the app becomes active and before every save, `followPackage` looks whether the package is still where it was; if not, the bookmark says where it is now, and the paths in the project, in the history and in the engine follow. A project in the Trash becomes one without a name.
- **An audio file is missing.** `ProjectPackage.write` saves all the rest and returns the names. Files from a disk that can be unplugged or from a folder for temporary files are copied when they are added, not only when the project is saved.
- **A plug-in ends the app while a project is opened.** `RecoveryStore.beginLoading` leaves a mark before the plug-ins of other makers are loaded. If it is still there at the next start, the app offers to open that project without them (`AudioEngine.skipsForeign`); they count as not installed, so the project keeps their settings.
- **Settings in the window of a plug-in** are no change that the app hears of. Every half minute it asks the plug-ins and writes the recovery copy if they differ.
- **Something else comes in between.** What takes long waits with `recordingEnds` for the end of a recording, a mix or a band that is being tried, and gives up if another project was opened. An update waits for all of it.

What listens, writes or exports has a `Job`, which the Stop button ends: the functions that report how far they are throw then. A mix runs on the main thread, because the engine wants that. `MixPanel` lets a small modal window live meanwhile, so nothing else can be changed; `Session.isMixing` keeps timers and other tasks away from the engine.

**Projects of earlier versions.** `EarlierProjectsTests` opens projects that the code of earlier versions has written (`app/Tests/GumusayCoreTests/Earlier`, made by `scripts/earlier-projects.sh`) and compares every value. One project in it uses everything a project can keep; whoever adds something to `Project` adds it there too, or a test fails. When the format changes, the file of the version before stays.

### Correcting pitch

This needs no model; all of it is in `GumusayCore` and runs in the app.

- `SungPitch` finds the pitch every 10 ms. It follows YIN (de Cheveigné and Kawahara, 2002): it looks for the time after which the sound repeats itself. As in pYIN (Mauch and Dixon, 2014) it keeps several answers for each moment and then takes the path through all of them that jumps the least. Around 11 kHz are enough for that; the result is then refined with all samples.
- `PitchCorrection` divides what was sung into notes, where that explains the pitch better than one longer note would, and chooses the note of the key that is nearest. In minor keys the raised seventh is allowed as well. From that comes a shift for every 10 ms. Without flattening, a whole note moves by the same amount, which keeps its vibrato.
- `VoiceShifter` cuts the sound at the pulses of the voice and puts the pieces closer together or further apart (TD-PSOLA, Moulines and Charpentier, 1990). The pieces themselves do not change, so the vowels do not either. Where nothing has to move, the samples stay as they are.
- `LoadedSound` reads and writes the files. `Project.addTake` adds the result as a take, with one second more on both sides than the clip plays, so that its edges can still be moved.

It was measured with the 40 solo vocals of [Vocadito](https://zenodo.org/records/5578807) (CC BY 4.0), which two people annotated and which are not part of this repository. Where Gümüşay heard a pitch, 99 % of the moments were within half a semitone of the annotation and less than 0.4 % an octave away; it found 96 % of what was sung. Of 1987 notes, 47 % were more than a quarter of a semitone beside their note before the correction and 0.7 % after it. These numbers say that the notes are in tune, not how natural it sounds.

### Harmony voices

`HarmonyVoice.note` chooses the note for a note of the melody: so many steps up or down the scale, and if the melody is on a note of the chord, the nearest one of the chord instead. A minor key gets its raised seventh where the chord has it. The result is a `PitchCorrection` in which every note is chosen, so `VoiceShifter` sings it like a correction. `VoiceShifter.voice` also lets it wander by about a tenth of a semitone, delays it by 12 to 26 ms, and makes what has no pitch 9 dB quieter. `Project.addVoices` puts the voices below the lead, 8 dB quieter and with copies of its effects.

With the 40 vocals of Vocadito, half of all moments were within 0.05 semitones of the wanted note and nine in ten within 0.14, with the wandering; at most 0.5 % were an octave off.

### Correcting timing

`PlayedHit.all` finds the hits with the method of `gm_file_hits`, for recordings of any length. `TimingCorrection` chooses the grid that makes the hits most likely (a finer one explains more, but has more lines to choose from), gives each line its strongest hit, and lets all others move along. Hits outside the clip stay where they are, and none goes over its end.

`HitMover` leaves nearly all samples alone. Every hit is copied with the 45 ms after it, and in the rest of the time up to the next hit it leaves out or repeats pieces of at most 30 ms. Each cut is a fade of 12 ms at the place where the sound before and after it differs least, which is also where it is quiet. Clips that were selected together are cut at the same places.

It was measured with 35 recordings of nine drummers who played to a click, from the [Groove MIDI Dataset](https://magenta.tensorflow.org/datasets/groove) (CC BY 4.0), which is not part of this repository. The hits were 18 ms beside their line on average and 0.5 ms afterwards, more than 99 % of the attacks were the same sample by sample, and the level stayed within 0.3 dB. Of the hits that the drum kit had noted, Gümüşay heard 94 % of the louder ones (a MIDI velocity of 40 or more) and 84 % of all; those it does not hear move along with their neighbors. 9 of the 35 were played so freely that the window says that the grid may not fit.

`HeardBeat` turns a beatbox into notes for drums. `PlayedHit` finds everything that begins suddenly, which with a voice is a lot: in the recordings below 4752 times for 3237 hits. So a small network (`HeardBeatModel`, 126 numbers in, 12 in the middle) decides for each whether somebody meant it, from the strength of 24 bands at five moments of the first 0.13 seconds and from its level and its distance to the others. A second one (120, 16, 4) says how likely a kick, a snare and the two hi-hats are. Because nobody makes the same sound for a snare, it does not decide alone: k-means puts the hits of the recording together that sound alike, by the bands and by what the network says, and each group gets the drum that is most likely for all its hits. That is what the dialog shows, and what one can change.

Both were trained with the [Amateur Vocal Percussion Dataset](https://zenodo.org/records/5036529) (9777 sounds of 28 people) and, so that a drum loop works as well, with the recordings of the Groove MIDI Dataset. The numbers here are of people who were not in the training, in four rounds, with the 56 recordings in which they make up a beat: 91 % of the 3237 hits are found, 174 others remain (at first there were 1693), 77 % of the hits get the right drum of the three at once, and 85 % if the right drum is chosen for each group. A person gets four groups on average. `HeardBeatTests` repeats that with a folder of recordings; its numbers are higher, since the networks of the app were trained with all of them.

### Reducing noise

`NoiseReduction` cuts the recording into pieces of a fifth of a second and takes the noise from the quietest twelfth of them; at frequencies where other pieces are much quieter still, these count, so that it also works without a pause. A recording that was cut out or never recorded somewhere is not judged by that silence. Then every frequency in windows of 46 ms gets quieter by how likely it is to be noise (Ephraim and Malah's log-spectral amplitude, with a second step that keeps attacks sharp), but never by more than the user chose. All channels get the same, so nothing moves to a side.

It was measured with ten of the vocals of Vocadito, to which hiss, pink noise or hum was added, with the 15 dB that the window suggests. Where the noise was 15 dB below the voice, the result was 5.6 to 9 dB nearer to the clean recording than the noisy one, and where it was 25 dB below, 2.5 to 5 dB (the middle one of the ten for each kind of noise). In single recordings with that little noise the result was up to 2.4 dB further away, because the noise there is learned together with breaths and the room. The voice itself stayed as loud within 0.1 dB. These numbers do not say how it sounds.

### Tone

`ToneCurve` is the average level of a song in each third of an octave, without its loudness. `ToneMatch` takes the difference of two of them, evens it out over an octave, and looks for the four bands of the equalizer that come nearest to it: it tries where they can be, and for each place the gains follow from linear equations. No band does more than 9 dB.

It was tried with 75 pairs of songs of the same genre (pop, rock, disco, country and hip hop), with half a minute of each. They were 5.2 dB apart (the middle one of all pairs) and 3.1 dB after the equalizer had done all it can, and every pair came nearer. The window suggests 70 % of that. Whether it sounds better is for ears to say.

### Frozen tracks

A frozen track has the id of a file next to its clips and effects, which stay in the project. `Project.withFrozen` gives the engine a track with one clip of that file and nothing else, so the plug-ins are removed from the engine and get out of the memory. `Session.change` calls `thawChanged`, which compares the clips, the effects and what else would be heard with the project before the change, and thaws a track that would sound different. The recording is made as for Bounce to Audio: before the fader, with what still sounds at the end.

### Reference song

`Comparison` is not in the project. `Session.played`, which makes what the engine gets, adds the song as one more track with `Project.compared`: muted while the mix is heard; while the song is heard, everything else is muted and the effects of the master are off. No clip changes between the two, so playback goes on. `SoundFile.loudness` measures both files, and the fader of the hidden track takes the difference. `Session.mix`, which every export and every AI job uses, leaves the song out.

### Chords for a melody

`MelodyChords` looks for the best way through the chords of the key, bar by bar or half bar by half bar (Viterbi). Each chord is judged by the notes of the melody that sound with it, the long ones and those on the beat most, and by how it follows the last one: a fifth down is best. The tastes have other chords and other costs. A recording is heard with `SungPitch` first, and its notes go to the nearest sixteenth; notes before the first full bar only lead to it. The weights were chosen with one half of the 1021 tunes of the Nottingham Music Database. In the other half 62 % of the beats have the very chord that is written there and 74 % one that shares two of its three notes, and nine of ten times the key is right. A tune can have many good chords, so this is no share of errors. `BandDialog` shows the suggestions.

### Even loudness

`LevelRide` cuts a voice into phrases where `SoundFinder` hears pauses, and a part of more than 5 s without one at its softest tenth of a second. The loudness of a phrase is that of BS.1770 without its pauses. Half of what is sung is above the target; what lies 15 dB below it, or 6 dB if it lasts less than 0.7 s, is a breath or a noise and gets no phrase. The gain of the clips counts. The fader goes the chosen part of the way to the target, at most 10 dB, stands still within a phrase and moves in the pauses. `Project.apply` writes this as volume automation, from where the fader or the line that was drawn is outside of the clips, so doing it twice changes nothing. In the 40 vocals of Vocadito the phrases differed by 1.6 dB (standard deviation, median of the voices), and by 0.5 dB afterwards with the 70 % that the window suggests.

### Silence

`SoundFinder` measures the level every 10 ms and suggests a limit between the quiet moments and the loud ones, a third of the way up. What is louder is sound, from 50 ms before until 100 ms after it, and pauses under 0.3 s stay. With the 40 vocals of Vocadito, half of them lost none of the moments that are sung and none lost more than 1.3 %; with added noise 20 dB below the voice, none lost more than 2.7 %. `Project.keep` then cuts the clip.

### Speech

`Project.cut` in `Speech.swift` takes words of the lyrics out of the song together with their sound, and pauses. A word is over when the next one begins, because that is all that is known; Whisper is often a tenth of a second off, so `VoiceLevels.quietest` looks for the most quiet moment within 0.12 s of both ends. The pieces between the cuts are put together by the same code that moves the sections of a song, and `withSoftSeams` crosses them over for 10 ms. For the voice alone it does that to a copy of the project with only the tracks that have a voice, and takes them back. The lines of the text stay whole.

`speechFlaws` knows the hesitation sounds of a few languages, but only those that are no word in another of them: “er” is a man in Turkish. A word that was said twice is shown and not chosen, since “yavaş yavaş” is meant so. A pause is where all voices are below the limit that `SoundFinder` suggests; half of what stays of it is before the cut and half after.

### Video

`Project.Video` is a film as pieces, like clips: when they begin in the song and in the film, and how long they are. Its file is one of the files of the project, so it is saved with it, and `Project.arrange` cuts it with everything else. Its sound was decoded into a WAV file by `VideoFile` and is on an ordinary track; the engine never sees the film. If only the voices are cut, the film goes with them.

`VideoWindow` puts the pieces together as an `AVMutableComposition` and plays it beside the engine. It looks at the playhead about 30 times a second and only seeks when the two are more than 0.1 s apart, or when the song stands still. An export mixes the song, masters it for streaming, and writes both into an MP4 file with `AVAssetExportSession`; the pictures are compressed once more, because a cut can be between two whole pictures of the film.

`Captions` cuts the lines of the lyrics into subtitles of about two rows, as equal as possible and rather after a comma or a pause. `FilmPainter` draws them with Core Text, once for each word that lights up, and lays them over every picture of the film with Core Image; the same code makes the picture in the dialog.

## AI service

`Gumusay.app/Contents/Helpers/GumusayAI.app` is a command-line program in a bundle of its own, which is where MLX finds its Metal shaders. The app starts it for one job (`ServiceJob`) and reads a line of JSON for each step. The process ends with the job, which gives back all of its memory. It also ends when the app is gone, and cancelling is a SIGTERM. The stems appear in their folder all at once or not at all.

| Folder in `~/Library/Application Support/Gumusay` | Contents |
| --- | --- |
| `Models` | Downloaded models. Their SHA-256 is fixed in demucs-mlx-swift, `PitchModel.swift` and `ModelFolder.swift`, and checked. |
| `Parts` | What the AI wrote, 32-bit float WAV. |
| `Stems` | Finished stems, 32-bit float WAV. The name of each folder contains a checksum of the song and the model, so nothing is computed twice. |

Model weights are never part of the repository or the app. The app only downloads one after showing its source, author and license; without `--download` the service does not use the network.

Notes are heard by [Basic Pitch](https://github.com/spotify/basic-pitch), a small model that Core ML runs without a library of its own. The service only returns how likely each key sounds at each moment. `PitchActivity` in `GumusayCore` makes notes of that, with the algorithm of Basic Pitch written in Swift, so another sensitivity does not need the model again.

Parts are written by the base model of [ACE-Step 1.5](https://github.com/ace-step/ACE-Step-1.5), the only one of its models that knows the task "lego": it hears a song and writes one more track for it. The app exports what is heard as a WAV file, and the service answers with a WAV file of the same length. In between (`Accompaniment`):

1. The encoder of the VAE turns the song into 25 steps of 64 numbers for each second. The model gets them as the context of what it writes.
2. A text model reads the instrument, the description, the tempo, the bar and the key.
3. The diffusion model starts with noise and removes it in 30 steps, most of them early, when the tones are decided. At each step it is asked with and without the text, and the difference is made larger (adaptive projected guidance).
4. The decoder of the VAE turns the result into sound. It is made quieter if it is louder than the song.

Which notes a part plays depends a lot on the noise it begins with. So four takes begin, and after a few steps `Fit` listens to what each is going to be: it compares the twelve notes that sound in short pieces of the take with those of the song. Only the best one is finished. Drums and effects have no notes to compare, and a sung melody has other notes than the chords, so for these there is only one take.

Vocals are a part like any other, except that the lyrics go to the encoder described below for songs. In a trial with two songs, in English and in Turkish, a speech recognizer understood nearly all words of ten such parts.

A passage of a track is rewritten in the same way. The model hears the song without that track, for the passage and up to 16 seconds on both sides. During the first half of the steps, everything outside of the passage is set back to the old part with as much noise as that step has, so that the new passage grows between what is there. At the end the old sound is put back, except for half a second at each side, where the two turn into each other. The old part goes to the service without the effects of its track (`Project.dry`), because the new clip will go through them again.

A song from words (`SongWish`, `compose`) comes from the same model with ACE-Step's instruction for that. In the place of a song it hears the numbers that stand for silence, and the lyrics go to an encoder of their own, with the language they are in.

One model after the other is in memory, and the VAE works on windows of ten seconds that overlap by more than it can hear. On a Mac with less than 16 GB the diffusion model is used with 8 bits per weight. ACE-Step's planner, a language model, is not needed for this task. The download goes on where it stopped if it was interrupted.

`scripts/test-ai.sh` splits a real song on macOS 15 and 26 and hears the chords in it. It checks that the stems add up to the song, in step with it, and that a cancelled or abandoned job leaves nothing behind.

### Assistant

The assistant never touches the project. [Qwen3 4B](https://huggingface.co/Qwen/Qwen3-4B), with weights of 4 bits, gets a request and a short description of the project (names, levels, effects, sections and the tempo, but no audio), and answers with a list of commands in JSON. `Assistant` in `GumusayCore` checks each one, the window shows in words what it would do, and `Project.apply` does it when the user agrees, all as one step to undo. What needs a decision, such as a new part or the correction of a voice, only opens its usual window. `NoteFeel` has the few ways to play notes that can be said in a word, each one a setting of `NoteShape`. Practice speed and metronome are no part of the project, so the session sets them.

The model cannot write anything else. `Assistant.forms` lists the forms that a command can have in this project, with the names of its tracks and sections in them. For every token the service (`LanguageModel`) takes the best one that these forms allow (`Forms`), so there is no broken JSON, no command that does not exist, and no track that is not there. The model writes names and not numbers because it mixed the numbers up. The name of a folder can stand among the tracks, and `Assistant` puts the tracks of the folder in its place.

It is asked without its thinking aloud, which would take many times as long, and always gives the same answer to the same question. The service ends afterwards and gives back its memory.

`AssistantExamTests` asks it 395 requests, and on a Mac 364 of the answers are right. 193 of them were asked before anybody had looked at the answers while writing the text for the model and its examples: of these, 176 were right at first. Wrong answers are mostly one command too many, or another track than was meant. `scripts/test-assistant.sh` repeats the exam on a Mac for every version, and then asks the app something in its window and looks at what is saved.

### Lyrics

The service hears a voice with [Whisper large-v3-turbo](https://github.com/openai/whisper), whose MLX version was carried over to Swift (`Whisper.swift`, `WhisperWords.swift`). It works through the recording in windows of 30 seconds. What it writes is compared with how loudly the model listened to each moment while it wrote a word, which gives the time of the word. If a window comes out as the same words again and again, it is heard once more with some chance in the choice. The window in the app separates the voice from the music first unless that is turned off.

This was measured with 17 songs in English, German, French and Spanish from [JamendoLyrics](https://github.com/f90/jamendolyrics), whose words and times people wrote down. The files are not part of the repository or the app. A word error rate of 0.30 means that 30 words of 100 are wrong, missing or too many.

| | Word error rate | Words within 0.3 s | Median distance |
| --- | --- | --- | --- |
| The whole song | 0.33 | 86 % | 0.07 s |
| The separated voice | 0.30 | 87 % | 0.07 s |

Songs differ a lot: ten of the 17 have a rate of at most 0.23, German with clear singing 0.13 to 0.15, fast rap and a loud band about 0.5. The separation helps little on average, but it saved two songs that were nearly lost: in one the language was heard wrongly, in the other the first words were repeated for minutes. There was no Turkish song among them, so for Turkish nothing is known.

The model learned from films and videos. Where nobody sings it thanks for watching, or says who made the subtitles; `HeardLyrics.corrected` leaves such lines out, a "Thank you" only if it is 3 seconds away from other lines on one side. It also moves all words by 0.1 seconds, because they began too early by that much. Both were decided with the same 17 songs, so the numbers for other songs can be a little worse.

## Reports of problems

The app has no telemetry. `ProblemReport` puts a text together that the user reads and sends: versions, the model of the Mac, how many tracks and clips there are, the names of installed plug-ins from others, and the last crash that macOS wrote into `~/Library/Logs/DiagnosticReports`. Of that it takes only the kind of crash and the names of the functions of one thread. What the program said last is left out, because the path of a project can be in it. GitHub gets the text in the address of a new issue, which the user then sends.

## Exporting

The engine mixes the project into a WAV file in floating point, so nothing is cut off yet. `SoundFile.export` reads it in blocks and writes the file that the user gets. In between, `Mastering` measures the loudness as ITU-R BS.1770-4 defines it (`LoudnessMeter`), cuts what is below 20 Hz, applies the gain that the target needs, and catches the peaks with a limiter. The limiter looks 4 ms ahead, also at the levels between the samples, and acts on both channels together. Limiting makes the song a little quieter, so up to three trial runs find the right gain. More than 12 dB of limiting is never done.

The system converts to the format of the file. For a CD it resamples with its best converter and adds triangular dither, so what is quieter than the last of the 16 bits fades into noise instead of breaking up; `SoundFileTests` finds a tone of 0.4 of that bit again. For a part of the song, the whole song is mixed and only the samples of the part are read, by the mastering too: so echoes from before the part are in it, and it is as loud as the target says by itself. There is no MP3, because macOS has no encoder for it.

`SoundTags` then writes `SongDetails` into the finished file, without touching the sound: a `LIST` chunk and an ID3 chunk at the end of a WAV file, new blocks at the beginning of a FLAC file, and in an M4A file a new `moov` box at the end, while the old one becomes free room, so that the table of places stays right and the encoder's note about gapless playing is kept. If that fails, the file is exported without them. The cover is made smaller first, which also leaves out what a camera wrote into the picture.

For a file of each track, the engine mixes the project once for every track that is heard, with `Project.alone`: the others are muted, and the master lets everything through. `scripts/check-tracks.py` adds the files up and compares them with the song.

A track is turned into audio in the same way, but as loud as it comes to its fader (`Project.soundOnly`), and `Project.bounce` gives the new track the fader, the pan, the sends and their automation. `scripts/check-same.py` compares the song before and after.

The readings agree with the `ebur128` filter of FFmpeg to 0.1 dB, for tones, bursts of noise and a mix, at 22 to 96 kHz.

### DAWproject

`DAWProject` turns a `Project` into the XML of [DAWproject 1.0](https://github.com/bitwig/dawproject) and back; `DAWProjectFile` packs it with the audio as WAV files. Times in the arrangement are in beats, those within an audio clip in seconds. A tempo that changes is written as steps; of a file with ramps, or with changes within a bar, `TempoCollector` makes steps at the nearest bars. The format has no level for clips, so a clip with one gets a copy of its audio. Automation of the volume is a curve in the format's linear scale and gets points in between.

The format knows three effects itself: an equalizer, a compressor and a gate. `StandardEffect` writes ours as these and reads those of other programs into ours, in whatever unit they have. Gümüşay also adds its own text of the settings and prefers that when it reads its own files, because the format has no word for the mix of a compressor or the hold of a gate. The specification does not say how to write a ratio; we write 4:1 as 4, and read percentages as the part that is taken away.

Other programs nest more than Gümüşay does, so reading flattens: clips within clips show only their part, loops become clips one after the other, and the level of a group goes to its tracks. A clip that was stretched evenly becomes one with a speed, and follows the tempo if it did so before; of one whose speed changes on the way only the average is left. `Imported.losses` says what could not be taken over, and the app shows it. The files that are written are valid by the XSD of the format.

Plug-ins are exchanged with a file of their settings: `.vstpreset` for VST3, which begins with the ID of the plug-in, and `.aupreset` for Audio Units. The engine asks the plug-in for it (`gm_effect_preset`). The other way, an effect gets the state `preset:` with the contents of the file; the plug-in reads it when it is loaded, and from then on has a state like any other. `DAWProject.Device` finds the plug-in on this Mac by its ID and not by its name.

## Updates

`UpdateClient` reads the newest release from GitHub and downloads its disk image. `UpdateInstaller` copies the app out of the image, checks it, and swaps it with the installed app in a single rename. `Updater` (the window) and `--self-update` (the command line) run the same steps.

An update is installed only if all of these hold:

1. The files come from this repository's releases, over HTTPS.
2. The disk image matches `SHA256SUMS.txt` and the digest GitHub computed when it was uploaded.
3. The new app has the expected bundle identifier and version, and an intact code signature.
4. Once Gümüşay is signed with a Developer ID: the new app is signed by the same team.

GitHub's API refuses an internet address that asks too often. `UpdateClient` then takes the version from the address that the page of the latest release leads to, and the same four checks apply, without the digest of GitHub in the second.

Whoever controls the GitHub account controls the updates: the releases do not carry a signature of their own yet.

The app and the AI service are signed with the hardened runtime (`scripts/sign.sh`), with the certificate in the secrets of the repository if there is one, and ad hoc otherwise.
