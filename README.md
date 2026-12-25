<p align="center"><img src="docs/images/icon.png" width="128" height="128" alt="Gümüşay icon"></p>
<h1 align="center">Gümüşay</h1>
<p align="center">An open-source digital audio workstation for macOS whose AI runs on your own Mac.</p>
<p align="center">
  <a href="https://github.com/alptekinsunnetci/Gumusay/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/alptekinsunnetci/Gumusay?label=release&color=3a4a8c"></a>
  <a href="https://github.com/alptekinsunnetci/Gumusay/actions/workflows/build.yml"><img alt="Build" src="https://github.com/alptekinsunnetci/Gumusay/actions/workflows/build.yml/badge.svg?branch=main"></a>
  <img alt="macOS 15 or later, Apple silicon" src="https://img.shields.io/badge/macOS-15%2B%20Apple%20silicon-0a1028?logo=apple&logoColor=white">
  <a href="LICENSE"><img alt="AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-555555"></a>
</p>
<p align="center"><strong>English</strong> · <a href="README.tr.md">Türkçe</a></p>

<p align="center"><a href="https://github.com/alptekinsunnetci/Gumusay/releases/download/v1.0.0/Gumusay-tanitim.mp4"><img src="docs/images/tour-tr.jpg" width="800" alt="Video tour: a song in Gümüşay"></a></p>
<p align="center"><a href="https://github.com/alptekinsunnetci/Gumusay/releases/download/v1.0.0/Gumusay-tanitim.mp4"><strong>Download the video tour</strong></a> (in Turkish, 3:20, 38 MB): from installing to exporting, filmed in the app. The narrator is a synthetic voice.</p>

Gümüşay records on several tracks at once to a metronome, plays, loops, cuts and mixes audio, writes notes for its own or your plug-in instruments in a piano roll, has a mixer with buses, sends, effects of its own and your Audio Unit and VST3 ones, splits songs into up to six stems, lets an AI on your Mac play along with your song or write a new one, saves projects, and masters the song for streaming when it exports it.

The goal is a full DAW: recording, mixing, plug-ins, MIDI, stem separation, and generated parts that fit the key and tempo of your project. Your audio never leaves your Mac, and there is no account and no subscription.

![Three tracks cut into clips, with a loop of two bars playing](docs/images/main-en.png)

## Splitting songs into stems

**Split into Stems…** on a track separates it into vocals, drums, bass, guitar, piano and other, each on a track of its own. This runs on the graphics processor of your Mac; the audio is not sent anywhere.

The models do not come with the app. Before the first use, Gümüşay shows the source, size and license of the model and downloads it if you agree. The license of the Demucs weights is not clear, and their author says that the six-stem model probably [does not allow commercial use](https://github.com/adefossez/demucs#license).

![A song split into six stems](docs/images/stems-en.png)

## Letting the AI play

**Let the AI Play…** in the menu of the + button adds an instrument to your song. The AI listens to the tracks you hear at that moment, and plays a new part to them: drums, percussion, bass, guitar, keyboard, synth, strings, brass or woodwinds, for the loop or for the whole song. Say in your own words how it is to play, and let it try up to three times. For each attempt the AI begins several takes and finishes the one whose notes fit your song best. The attempts come as [takes](#recording) of one clip on a new audio track: ⌥↓ goes to the next, and if you split the clip, each piece can play another one.

It can also sing: choose **Vocals** or **Backing Vocals** and write the lyrics, in any of 50 languages. Give it only as many lines as fit the passage. Sometimes it repeats a line or mumbles a word, so let it try more than once.

If one passage is not good, put the loop over it, right-click the clip and choose **Let the AI Play It Again…** The AI then listens to the other tracks and to what this one plays before and after the passage, and plays something new that joins them. The rest of the track stays exactly as it is, and what was there before stays a take, one ⌥↑ away. This works with your own recordings too, and a loop that goes on after the end of a clip lets the AI continue it.

### A song from words

**Let the AI Write a Song…** in the same menu (⌥⌘Y) begins with nothing but a description: style, instruments, mood. Add lyrics and the AI sings them, or leave it instrumental. Choose the length, up to four minutes, and if you like the tempo and the key. The song arrives as one audio track; **Split into Stems…** and **Find Tempo and Key…** take it from there. In an empty project Gümüşay listens to it right away and offers its tempo and key.

The model is [ACE-Step 1.5](https://github.com/ace-step/ACE-Step-1.5) (MIT), which according to its authors was trained on licensed, royalty-free and synthetic music. Gümüşay downloads it once if you agree (6.7 GB) and runs it on your Mac; your song is not sent anywhere.

## Recording

Arm the tracks you want with **R**, choose the input of each one, and press the red button (or the R key). Without an armed track Gümüşay records on a new one. You can record while the song plays; the headphones button lets you hear the input through the effects of its track, sooner with a small **Audio Buffer** in the settings. macOS asks for access to the microphone the first time, and the input is only open while a track is armed or the tuner is open. If the app quits unexpectedly while it records, the take can be recovered as well.

**Tuner** in the Playback menu (⇧⌘A), and in the menu of the input on an armed track, shows which note your string plays and how far it is from it. It hears guitar, bass, bağlama, violin and any other instrument that plays one note at a time. Set the A to anything from 430 to 450 Hz.

To sing or play a passage until it is right, put the loop over it and record: the song goes round and round, and every round is a take of its own. The clip then says which one you hear, such as 2/5; click there to choose another, or press ⌥↑ and ⌥↓. Split the clip (⌘T), and each piece can play a different take, so that the best line of each round makes one track. Where two takes meet, one turns into the other without a click. Record in the same loop again, and the new takes join the old ones. This works with audio and with notes.

To repair one line and keep everything around it, put the loop over the line and choose **Record Only Inside the Loop** (⇧R, or right-click the red button). Now recording begins two bars earlier, so you can sing along with yourself. Your track falls silent where the loop begins, you sing, and Gümüşay stops at its end by itself. Only what you sang inside the loop goes on the track, and what was there before is the first take of the new clip. Press R again for another try.

The best idea often comes while nothing is being recorded. If you just played something good on the keys, choose **Playback > Capture What I Just Played** (⌘R): Gümüşay remembers the last ten minutes that an armed instrument track played, and makes a clip of it. If the song was playing, the notes go where you heard them, and in a loop every round is a take. What was there stays as the first take. If it stood still, you get what you played since your last pause of four seconds, beginning with a bar at the playhead. Press ⌘R again for what you played before that. This is for notes; sound from a microphone is only kept when you record.

![What was played along with the song, captured afterwards](docs/images/capture-en.png)

### Singing in tune

**Correct Pitch…** in the menu of a clip (⌥⌘U) shows what was sung and where each note belongs. It is for vocals and for instruments that play one note at a time. Choose the key, and every note goes to the nearest note of that key; without one it goes to the nearest of all twelve. You decide how much is corrected, and whether vibrato and glides stay as they were sung. If a note was meant to be another one, drag it there.

The corrected voice keeps its color, its length and its breaths. It becomes one more take of the clip, so ⌥↑ and ⌥↓ change between it and what was sung. Two voices or chords in one recording cannot be corrected, and moving a note by more than a few semitones is audible.

![The notes of a voice, and where they would go](docs/images/tune-en.png)

### Harmony voices

**Add Harmony Voices…** (⇧⌘H) lets your own voice sing along with itself: a third or a fifth above, a third or a sixth below, or the same melody once more as a double. The voices stay in the key, and if the project has chords, they follow them: on a note of the chord the second voice has one as well. Each comes on a track of its own, quieter than the lead, to one side and with its effects, so you can mix, cut and mute it like anything else. Breaths and s sounds are softer in them, so that you do not hear them several times. To have harmonies only in the chorus, select only its clips.

### Playing in time

**Correct Timing…** in the menu of a clip (⇧⌥⌘U) moves the hits of drums, a guitar or a piano to the grid. Gümüşay hears where each hit is and suggests the grid that suits them, from quarter notes to sixteenth triplets, and you decide how far they go. Quiet strokes just before a loud one, such as in a flam, and hits between two lines move along with those around them. The attack of every hit stays exactly as it was recorded, and here as well the original stays in the clip as a take.

Select the clips of several microphones or instruments that were played together, and they are moved together, so that the microphones stay in phase. The recording has to be in the tempo of the project: if you played without a click, let the grid follow the song first. Soft sounds without clear hits, such as strings, are not what this is for.

![Hits of a drum recording, and the lines they would go to](docs/images/timing-en.png)

### Less noise

**Reduce Noise…** in the menu of a clip (⌥⌘G) makes hiss, a fan or the hum of the mains quieter that is all through a recording. Gümüşay learns the noise from the quietest moments, says how loud it is, and you choose by how much it goes down, from 6 to 30 dB. If a second of silence was recorded before the first note, the noise is learned best. The original stays in the clip as a take.

It is for noise that stays the same. A door, a cough, the neighbor's dog and the echo of the room stay. The more you take away, the more the sound itself can change, so listen to both takes.

**Even Out the Loudness…** (⌥⇧⌘Y) is for a singer who moved away from the microphone, or a guest who speaks softly. Gümüşay measures how loud each phrase is to the ear and moves the fader of the track from phrase to phrase, as an engineer would. You choose how much, from not at all to all phrases alike; within a phrase nothing changes, so it keeps its expression, and breaths do not get louder than what is next to them. The way of the fader stands on the track as automation, and every point of it can be changed.

**Remove Silence…** (⇧⌘X) cuts a clip into the pieces in which something is sung or played. The window shows what stays, and you move the limit if a soft word would go. Nothing changes its place, and you can drag the edge of a piece to bring back what went. **Reverse** (⇧⌘R) plays a clip backwards, for a cymbal that swells into the chorus; the original stays in the clip as a take.

## Tempo and loops

Add a song to an empty project, and Gümüşay listens to it: how fast it is, where its bars begin, and which key it is in. **Use in Project…** takes that over and moves the song so that its bars are on the grid. For any other clip, choose **Find Tempo and Key…** in its menu. Whether a song has 70 or 140 beats is often a matter of taste, so half and double are one click away, and if the bars begin on the wrong beat, the arrows in the tempo window move the song by a beat. The AI that plays along then knows the tempo and the key as well.

People who play without a click get faster and slower. If Gümüşay hears that, it offers to **let the grid follow the song**: each bar of the project then begins where it begins in the music, so the metronome, new notes and the grid go along with the recording, which itself stays untouched. This works best with a clear beat, such as that of drums.

You can also click the tempo to type it or to tap it along with a song; the metronome (K) and the count-in follow it. Clips, the playhead and the loop snap to the grid you choose, and move freely while ⌘ is held. Drag in the strip above the ruler to repeat a part, and press C to turn the loop on and off. Audio stays as it is when the tempo changes, unless a clip follows the tempo.

A song can change its tempo and its signature on the way. Put the playhead where the new part begins and choose **Playback > New Tempo from Here…** (⌥⇧⌘T), and type the tempo. The tempo window shows all changes, the ruler shows where they are, and the metronome, the grid and the notes follow them. When you move or repeat sections, they take their tempo along. The changes also go to other programs, and come from there, in MIDI and DAWproject files.

In bars such as 5/8, 7/8, 9/8 or 10/8 the metronome can stress groups of beats, 2 + 2 + 2 + 3 for example: choose them in the tempo window. For fast music let it play only the first beat of each group. If you begin with a rhythm such as aksak, its groups are chosen already.

### Speed and pitch

A clip can play faster or slower without getting higher or lower, and the other way round: **Speed and Pitch…** in its menu (⌥⌘E) takes both. Or hold ⌥ and drag its right edge, and the sound fills the new length. A clip that follows the tempo of the project keeps its beats on the grid when you change the tempo.

To fit a song or a loop to the project you have, choose **Find Tempo and Key…** in the menu of its clip and then **Fit the song to the project**: it takes the tempo of the project, its bars go to the grid, and if both keys are known it can move to the key of the project as well. The original file is never changed.

**Playback > Transpose…** (⌥⇧⌘K) puts the whole song into another key, for a singer or for an instrument that only plays in some keys. Recordings are stretched, notes move, and the chords, the key and the [makam](#makams) follow; drums and the speed stay as they are. Choose only some tracks if you want an octave more in the strings.

### Practising

The tortoise beside the play button plays the whole song slower, down to half its speed, and as high as before; faster works too. ⌥⌘− and ⌥⌘+ go one step. The metronome, the notes and the loop follow, so you can go through a hard passage again and again: split a song into stems, mute your own instrument, let Gümüşay find the chords, loop four bars and play along at 70 %. Your project does not change. Recordings and exports go back to the speed of the song; in the export window you can choose the practice speed instead, for a file to take along.

The loop can also get faster by itself: choose **Play the Loop Faster and Faster…** there, say how fast it begins and ends, how much it gains and after how many rounds. The number beside the tortoise shows where you are.

### Tracks

Every track has a color by what it plays: voices are pink, drums orange, basses red, and so on. **Color** in the menu of a track gives it another one. Drag a track by its name to put it elsewhere, and duplicate it with ⇧⌘N: the copy has the same clips, effects, sends and automation. **Duplicate Without Clips** gives you an empty track with the same sound, for a second voice or guitar.

### Copying

⌘C, ⌘X and ⌘V work on clips and, in the piano roll, on notes. What you paste begins at the playhead, on the track of the selected clip or else where it came from, and the playhead goes on to its end, so ⌘V again puts the next copy right behind it. Clips can also go to another project: they bring their audio and their instrument along. Audio files copied in the Finder can be pasted too.

### Chords

**Chord > Find the Chords** (⇧⌘K) listens to a song, or reads the notes you selected, and writes the chords over the ruler. It is right most of the time, not always: double-click a chord to type another one, or drag it to where it begins. **Add a Track That Plays the Chords** then lets an instrument of your choice play them.

### A backing band

**Chord > Backing Band…** (⌥⇧⌘B) turns chords into a song to play or sing to: drums, bass, chords, an arpeggio and a pad, each on a track of its own. Take a progression in any key, such as I – V – vi – IV, a twelve-bar blues or the Andalusian descent, type your own (`Am | F G | C`), or let the band play the chords that your song has already. There are 24 styles: pop, rock, funk, bossa nova, jazz and others, and düyek, sofyan, semai, aksak and more for Turkish music. Listen while you choose; the band changes as it plays. Everything is written down as notes, by rules and without AI, so you can change each of them, or choose another instrument.

![Choosing a backing band](docs/images/band-en.png)

**No chords yet, only a melody?** Sing, whistle or play it, select its clip and choose **Clip > Find Chords for the Melody…** (⌥⇧⌘C). Gümüşay finds the key and suggests simple, lively, darker and jazzy chords, and the band plays them to your melody while you choose. Every chord can be changed. They are places to begin from: a melody has more than one right answer. Sing to the metronome, so that the recording lies on the bars.

### Lyrics

**Track > Write Down the Lyrics…** listens to the singing in your project and writes down the words, each with the time at which it is sung. **View > Lyrics** (⇧⌘Y) shows them large while the song plays, with the word that is being sung lit up; click a line to go there. **Edit** corrects the text, and words that you leave alone keep their times; you can also type or paste lyrics that you already have. They can be saved as LRC for players, SRT for videos, or plain text.

![The lyrics follow the song](docs/images/lyrics-tr.png)

The model is [Whisper](https://github.com/openai/whisper) by OpenAI (MIT), which knows about 100 languages. Gümüşay downloads it once if you agree (1.6 GB) and runs it on your Mac; your song is not sent anywhere. Singing is harder to understand than speech: with a clear voice nearly every word is right, with shouting or a loud band many are not. [How many](docs/ARCHITECTURE.md#lyrics) was measured. So read the lines before you use them.

### Editing speech by its words

For a podcast, an interview or a voice-over, cut the text instead of the sound. In the window with the lyrics, **Cut Words** shows every word: click one, or choose several with ⇧, and press ⌫. What is heard while they are spoken goes with them, and the rest moves up. Gümüşay puts the cut where it is quiet between the words and lets one side turn into the other without a click.

**Track > Clean Up Speech…** does it for the whole talk: it lists sounds such as “um” and words that were said twice, each with a button to hear it, and shortens long pauses to a length that you choose. Music on another track can go on as it was. Whisper leaves out many an “um” when it writes the words down, so Gümüşay can only find those that are in the text.

![Words that are cut out of a recording](docs/images/words-en.png)

### The sound of a video

**File > Add Video…** (⇧⌘I), or a video dropped into the window, puts its sound on a track and shows its pictures in a window that follows the playhead. Reduce the noise, add music and let it step back while somebody speaks, or cut words out: the pictures are cut with the sound, so an interview can be edited in its text. **File > Export Video…** (⌃⌘E) writes an MP4 file with the new sound, as loud as streaming services want it. Your video itself is not changed.

The words that Gümüşay wrote down can become subtitles in the picture, a few at a time, with the spoken word lit up if you like. For Shorts, Reels and TikTok it cuts a wide video to 9:16 or a square, and you choose which part of the picture is seen.

![A video whose sound is worked on](docs/images/film-en.png)

### Song sheets

**File > Song Sheet…** (⌘P) writes the lyrics on paper, with the chords above the words where they change and the names of the sections. Choose a capo and the chords become those that your hands play; Gümüşay says which fret makes the song easiest on a guitar. Print the sheet, or save it as a PDF, as ChordPro for apps on a tablet, or as plain text.

![A song sheet](docs/images/sheet-en.png)

### Sheet music

**File > Sheet Music…** (⇧⌘P) writes the notes of your tracks on staves, with the chords, the lyrics and the names of the sections: a part for one player or a score for all. Print it, save it as a PDF file, or save it as MusicXML and go on in MuseScore, Sibelius, Dorico or Finale. For clarinet, trumpet, alto saxophone or horn it writes what they read. In 9/8 the beams show how the beats are grouped.

What was played freely goes to the nearest sixteenth or triplet; your notes in the project stay as they are. For a recording, let Gümüşay turn the track into notes first. Each staff has one voice, so a long note under moving ones is written shorter.

If the project has a makam, its notes get the signs that scores of Turkish music use, with the signature of the makam: a B in uşşak is one comma lower, one in hicaz four. The last note stands where readers expect it, rast on G and hicaz on A, whatever the pitch at which you play.

### Lyric videos

**File > Lyric Video…** (⇧⌘E) makes an MP4 file for YouTube, Instagram or an evening of karaoke: the lyrics line by line, and each word fills with color while it is sung. After a pause three dots count until the voice comes in. Choose 16:9, square or 9:16, colors or a picture of your own behind the words, and whether the chords are shown. If the voice has a track of its own, after **Split into Stems…** for example, the video can go without it, so that others sing. Mind the rights of a song that is not yours.

![A lyric video](docs/images/video-en.png)

### Finding sounds

**View > Sounds** (⌘L) searches the folders where you keep loops, drum sounds and MIDI files, and the Apple Loops if they are on your Mac. Select one to hear it: a loop plays at the tempo of your song and, while the song plays, waits for the next bar. Double-click it to put it at the playhead, or drag it to the track and the moment you want. Files from the Finder can be dropped there too. If the name of a loop says its tempo or its key, as in `Bass 120bpm Am.wav`, it follows those of your song; you can turn that off.

![The sound browser](docs/images/sounds-en.png)

### Sections

Mark where the verse, the chorus and the rest of a song begin: ⇧⌘M starts a section at the playhead, and its name is a double click away. From then on you can work with whole sections. Repeat the chorus (⇧⌘D), let two sections change places, or delete one, always with the clips, notes and automation of all tracks. A click on a section goes there, and **Loop the Section** also makes it the passage that the AI writes its next part for. Sections go to other programs in DAWproject and MIDI files, and come from there.

![A song with sections](docs/images/sections-en.png)

### From a loop to a song

Many songs begin as a loop that sounds good and goes nowhere. Put the loop over it and choose **Section > Build a Song from the Loop…** (⌃⌘L). Gümüşay suggests a whole song: an intro, verses, choruses, a bridge and an ending, for pop and rock, a ballad, rap, dance music or a short video. The window shows who plays in each part: the chords alone at the beginning, drums and bass in the verse, everybody in the chorus. Click a square to let a track play or be silent, change how long a part is, or take it out. The drums play a fill from part to part if you like, and before the parts in which all play, everything can stop for a beat.

The song then stands on your tracks as clips and sections, and you go on from there. It repeats and leaves out what is in your loop and writes no new melody; for that there are the band and the AI. Music that came after the loop moves behind the song, and ⌘Z takes all of it back.

![The song that a loop would become](docs/images/build-en.png)

## Instruments and notes

**Instrument Track** in the menu of the + button gives you a track that plays notes. Gümüşay brings nine synthesizer sounds, two drum kits and a set of hand drums of its own, offers the 128 General MIDI sounds and the drums that come with macOS, and loads your Audio Unit and VST3 instruments.

**Shape the Sound…** in the menu of the instrument opens its settings. A synthesizer can get brighter or darker, softer or longer, with more or less chorus, delay and reverb. A drum kit has a level each for the kick, the snare, the hi-hats, the toms, the cymbals and the percussion, and a tuning, a length and a room for all of them.

**Make an Instrument from This Sound** in the menu of an audio clip puts the clip on the keys: a sung note, a glass, one hit of a drum. Gümüşay hears which note it is, so that the instrument is in tune, and you can correct that and choose whether a note stops when you let go. Trim the clip to what you want to hear first. Only the first minute is used.

**Put Its Hits on the Keys** cuts a drum loop where something is hit, up to 64 times. Every hit gets a key, from C1 on, on a new track. The notes there play the same beat, and the clip is muted. Now you can move single hits, leave some out, write a beat of your own with the sounds of the loop, or change the tempo without stretching anything. A very quiet hit can stay together with the one before it.

### Beats

**Drum Beat** in the menu of the + button adds a drum track that already plays: rock, pop, funk, disco, house, hip-hop, trap, reggae, bossa nova, jazz and more, with fills where they belong, and nine rhythms of Turkish music, such as düyek, aksak in 9/8, devr-i hindi in 7/8 and aksak semai in 10/8. Those play on hand drums: darbuka, bendir, davul, finger cymbals, tambourine and spoons, with bongos and congas beside them. An empty project takes the signature of the beat you choose.

**Fill** over the beat grid, or **Notes > Drum Fill**, lets the drummer lead over to what comes next: a short one, a snare or tom fill, one that rises over a whole bar, stops, and two for darbuka and bendir. It takes the place of what the drums play at the end of the bar at the playhead, and a cymbal begins the next bar.

Drums open in a grid of their own, with a row for each drum and a cell for each step. A click lets a drum sound there or not, a drag does so for several cells, and a click with ⌥ makes a hit loud, normal or soft. Choose steps from eighth notes to 1/32, also triplets, and let the beat swing. The grid shows what you played as well and leaves its timing alone. The keyboard at the right of the bar changes to the piano roll.

### Beatbox

**Clip > Beatbox to Drums…** (⌥⇧⌘D) turns a beat that you say, or tap on the table, into notes for drums. Gümüşay finds the hits, leaves out breaths, and puts those together that sound alike. Then it asks which drum each sound is: a guess is already there, and a button plays one of the hits. You can leave a sound out, and put the hits on the steps of the bars or keep them where you made them. The notes come on a new drum track below, as loud as you made them, and open in the grid; your recording is muted.

It goes best when each sound is clear and the same every time, and with a click in your headphones. In recordings of 28 people Gümüşay heard nine of ten hits, and its guess was the right drum for about three of four. So listen before you accept.

![Which sound is which drum](docs/images/beatbox-en.png)

### Notes

Double-click in the track for a clip, and in the piano roll below for a note. Drag notes to move them and their ends to change their length; the lane at the bottom shows how hard each is played. Q moves the selected notes to the grid, the arrow keys move them by a step or a semitone (with ⇧ by an octave), and a click on the keys at the left lets you hear them. Unlike audio, notes follow the tempo.

The lane at the bottom can also show the sustain pedal, the pitch wheel or the modulation wheel: choose one above the notes. What you do with them on your keyboard is recorded along with the notes. To press the pedal afterwards, drag in the lane from where it goes down to where it goes up, and drag an end to move it; draw the wheels with the mouse. A double click lets go. They also go to other programs, and come from there, in MIDI and DAWproject files.

**Shape…** above the notes changes how the selected ones are played, or all of them if none is selected: nearer to the grid or looser, with swing, louder or softer, with more or less difference between soft and hard, longer, shorter or legato, strummed like a guitar, or in a key. You hear every slider while the song plays, and one ⌘Z takes all of it back. **Notes > Turn Chords into Arpeggios** plays the notes of the selected chords one after the other.

**Play it like** gives the notes the feel of another clip: a drum loop, a guitar you recorded, or the notes of another track. Gümüşay measures for each sixteenth of the bar how late or early it comes there and how loud it is, and your notes go to the same places, as far as you like. So a stiff bass line sits with a drummer who plays behind the beat.

![The notes of the strings with the feel of a drum loop](docs/images/feel-en.png)

A new instrument track is armed, so that you can play it right away: on any connected MIDI keyboard, or on the keys of the Mac with ⌘K, where A to L are the white keys and Z and X change the octave. Record it like audio, with R; that does not open the microphone. **Turn into Notes…** on an audio track listens to it and writes what it hears on a new instrument track: a bass line, a voice or a piano, best from a single instrument. This also runs on your Mac, with a model of 270 KB that Gümüşay downloads if you agree.

**Notes > Easy Keys** lets the keys play only what fits the song, on a MIDI keyboard and on the keys of the Mac: a key that is not in the key of the song plays its neighbour, or the white keys play the scale of the song, also as a pentatonic or blues scale, or every key plays a note of the chord that sounds at that moment. One key can also play a whole chord of the key, a power chord or a seventh chord, with the bass note below it. The bar at the bottom shows what each key plays. The notes are recorded as you hear them, so you can edit them afterwards like all others. The song needs a key for it: **Chord > Find the Chords** finds it, and without one it is C major.

In the same menu, **Held Notes** plays what you hold one note after the other, up, down or both, or all of it again and again, in quarters up to thirty-seconds and in time with the song. With **Go On When the Keys Are Let Go** it needs no hand until you press other keys or stop the song. On a drum kit this gives rolls.

![Chords of the song on single keys](docs/images/easy-keys-en.png)

MIDI files can be dropped into the window, and **File > Export as MIDI…** writes one. So can sheet music as MusicXML (.musicxml, .mxl), which MuseScore, Sibelius, Dorico and Finale write: every part becomes a track, and in an empty project the tempo, the key, the chords, the lyrics and the rehearsal marks come along. Repeats are played as they are written. If the signature is that of a makam, the instruments are tuned to it. What Gümüşay writes names the instruments too, so an organ is an organ in the other program.

![The notes of an electric piano in the piano roll](docs/images/notes-en.png)

### Makams

**Playback > Makam and Tuning…** (⌥⇧⌘M) gives the project the notes of a makam of Turkish music, which lie between those of a piano: rast, uşşak, hüseyni, hicaz, hicazkâr, kürdi, nihavent, segâh, hüzzam, saba, karcığar, nikriz or mahur, from any tonic. The synthesizers, the instruments made from a sound and the General MIDI ones of macOS then play them, **Correct Pitch…** moves a voice to them instead of to the piano, and the tuner shows how far a string is from them. Players differ from the theory and from each other: drag a bar to put a note where you play it.

Plug-ins do not know about it, and MIDI and DAWproject files leave it out.

## Mixer

Press X for the mixer: every track with its effects, pan, fader and meter, and the master for the whole song. Add a bus to send several tracks through the same effect, such as one reverb, and drag the name of the bus on a track to choose how much. Effects can be turned off, and moved within their chain.

Gümüşay brings fourteen effects of its own: an equalizer whose curve you can drag, a compressor, a gate, a reverb, a delay that follows the tempo of the song, a chorus, a drive, a de-esser, which turns sharp s sounds of a voice down and leaves the notes alone, and a ducker. That one makes a track quieter while another is heard: music under a voice, or a bass that makes room for every kick. There is a **guitar amp** as well, from clean to metal, with three loudspeakers to choose from, so an electric guitar needs only an audio interface; a limiter, which lets no peak above its ceiling; a tremolo that can follow the tempo or go from side to side; a phaser; and one for the stereo width, which can keep the bass in the middle. Each has presets to start from, such as one for vocals and one for drums, and you can undo every change to their settings. Your Audio Unit and VST3 plug-ins are in the same menu.

**Meter** under the master (⇧⌘L) opens a window that measures the song while it plays: how loud it is now, over the last three seconds and since you pressed play, in LUFS; its highest true peak; how its frequencies are spread; and whether left and right would take each other away on a phone with one loudspeaker. A mark shows −14 LUFS, where most music platforms play songs.

**Track > Balance the Tracks…** (⌥⌘L) makes a first mix. Gümüşay listens to every track you hear, tells vocals, drums, bass and accompaniment apart by their names, instruments and sound, and shows where it would put the faders. Correct what a track plays, and the levels follow. If you like, the accompaniment is spread to the left and right. Drum tracks keep their balance among each other, and tracks whose level you automated stay as they are. It is a place to start from, and one ⌘Z brings the old mix back.

**Track > Freeze Track** (⇧⌘F) gives your Mac a rest when a project has many plug-ins. Gümüşay records what the instrument and the effects of the track make, plays that, and lets go of the plug-ins. Fader, pan, sends and mute still work. A snowflake marks the track; click it to unfreeze. If you change a note, a clip or an effect, the track unfreezes by itself, so you always hear what you see.

**Track > Bounce to Audio** (⇧⌘B) turns the track of the selected clip, with its instrument and its effects, into one recording. It comes on a track of its own below, with the same fader, pan and sends, and the first track is muted, so the song sounds as before. Then you can cut and stretch it like any recording, or give the project to someone who does not have your plug-ins. Unmute the first track to go back.

**Track > Compare with a Reference Song…** lets you change between your mix and a finished song with the B key while it plays. The louder of two always seems to be the better one, so Gümüşay measures both and plays the song as loud as your mix. Click in its waveform to choose which part is heard at the playhead, its chorus at yours for example. The song goes around the effects of your master, and it is never part of your project or of an export.

![A mix and a reference song at the same loudness](docs/images/compare-en.png)

**Track > Match the Tone of a Song…** compares your mix with a song you like and brings its balance of lows and highs near to it. The window shows both and the result, and you choose how near. What comes out is an equalizer on the master that you can change like any other. Choose a song with similar instruments: this is about the tone, not about the arrangement or the loudness.

Press A to draw automation: how the volume, the pan or any setting of an effect changes during the song. Click to add a point, drag it, double-click it to remove it. Or let your hand write it: press W, play the song and move a fader or a setting, and what you do becomes automation, from the first move until you let go. Drag the dots in the upper corners of a clip for fades; the level of a clip is in the Clip menu.

### Knobs and faders

With a MIDI keyboard or controller you can mix with your hands. Right-click a track in the mixer, or a setting in the window of an effect, choose **Link to a MIDI Knob…** and turn the knob. **Playback > MIDI Controller…** gives a row of faders to the tracks of every project, and buttons to play, record and loop. A knob that stands somewhere else does not make the sound jump: it waits until it comes past the value that the setting has.

### Ready chains

The **Effect** menu of a track begins with **Ready Chains**: several effects that make a sound together, such as an open and clear voice, a rock solo, crushed drums or a warm and loud song. What suits the track is there at once, by its name and instrument. A chain takes the place of the effects that were there, every setting of it can be changed, and ⌘Z brings the old ones back. Nearly all are about as loud as the track was without them, so you compare the sound and not the loudness.

**Keep These Effects…** saves the chain of a track, with your own plug-ins too, for all your projects. **Copy the Effects** and **Paste the Effects** take it to another track.

### Track folders

**Track > Put into a Folder…** (⇧⌘G) puts the tracks of the selected clips into a folder. Close it with the arrow, and ten tracks take one narrow row that still shows where they play. M and S on the folder count for all that is in it. Drag tracks in and out by their names, or the whole folder to another place; the menu of a track has the same under **Folder**. The stems of a song come in a folder of their own. A folder changes nothing about the sound; for a shared effect, use a bus.

**View > Taller Tracks** (⌃⌘+) and **View > Shorter Tracks** (⌃⌘−) change how high all tracks are: short ones to see a whole band at once, tall ones to cut a recording exactly. A short track shows its name, its switches and its fader; its effects are in the mixer (X).

![A folder with the players of a band](docs/images/folder-en.png)

## Telling it what to do

**Track > Tell the Assistant…** (⌘J) takes a request in your own words, in English, Turkish or another language: “play the chorus once more and turn the bass down a little”, “mute everything except the vocals”, “end the song with a fade over 8 bars”. The assistant can set levels and pan, mute and solo, add and remove effects, let one track make room for another (“the piano should step back when the singer comes in”), rename, duplicate and delete tracks, change the tempo and the key (“take it down three semitones”), repeat, move and delete sections, and set the loop. It changes how notes are played (“the piano sounds like a machine, make it more human”), tunes the instruments to a makam, slows the song down for practice, and keeps a version of the project under a name. It can also start the first mix, a new part, harmony voices, or the correction of pitch, timing and noise (“there is a hum on the guitar, get rid of it”), remove silence, or match the tone of a song, for which you then see the usual window. It lets a band play (“a rock band behind me”), freezes tracks when the Mac is too busy, and opens what you are looking for: sheet music, the song sheet, the lyric video, the loudness meter, the tuner, your sounds, the reference song or the export.

Say how something is to sound, and it puts a ready chain of effects there (“Ella should sound warm and close”, “the drums like an old tape”). It collects tracks in a folder and takes a folder away. It also opens a video, the export with subtitles, or the clean-up of speech. It builds a song from your loop (“make a rap song out of this”), lets the drums play a fill into the chorus, turns a beat from your mouth into drums, keeps what you just played though you were not recording, and writes down a comment (“note at bar 7: the piano is too busy”). And when you ask how something is done (“where do I find the metronome?”), it opens the help at that place.

![The assistant shows what it understood before it changes anything](docs/images/assistant-en.png)

First it shows what it understood, one line for each change. Nothing happens before you agree, and one ⌘Z takes all of it back. It does misunderstand things, so read the lines: see [how often](docs/ARCHITECTURE.md#assistant).

The model is [Qwen3 4B](https://huggingface.co/Qwen/Qwen3-4B) (Apache-2.0). Gümüşay downloads it once if you agree (2.3 GB) and runs it on your Mac; your request is not sent anywhere.

## Exporting and mastering

**File > Export…** (⌘E) writes the song as WAV or FLAC with 24 bits, as WAV for a CD (16 bits, 44.1 kHz) or as M4A. Choose where it is for, and Gümüşay masters it on the way: −14 LUFS for streaming services, −9 for clubs, −23 for radio and TV. It cuts the lowest lows that nobody hears, brings the mix to that loudness, and lowers the peaks that would go over −1 dB. Afterwards it says how loud the file is and by how much the peaks were lowered. If a mix would have to be squashed audibly for the target, it stays quieter and Gümüşay says so.

**About the song** in that window goes into the file: title, artist, album, year, genre and a cover picture. Music players show them, and so does the phone of whoever gets the song. Gümüşay adds the key and the tempo of the project, and the lyrics if you like. The project remembers all of it, and the artist is there for your next song.

![Title, artist and cover in the export window](docs/images/export-en.png)

**Each Track a File** in the same window writes a file of every track you hear, with its effects, its level and what it sends to the buses, for a mix in another studio. All of them begin at the same place, so they line up.

If your project has a loop, **Only the loop** exports just that part, as a song or as a file of each track. The file is exactly as long as the loop, so it repeats without a gap in a sampler or another program.

**File > Export as DAWproject…** writes the whole project for other programs: Cubase, Studio One and Bitwig open the format, with tracks, clips, fades, notes, levels, sends and automation. Your VST3 and Audio Unit plug-ins go along with their settings, if the other program can load them. The equalizer, the compressor and the gate of Gümüşay are written so that another program can use its own with the same settings, and the other way round. **File > Open…** opens DAWproject files from other programs in the same way: loops that were stretched to the tempo stay in time, and plug-ins you have come with their settings. Gümüşay names the ones it does not find.

## Projects

A project is one file in the Finder, `Name.gumusay`. It contains all of its audio, so you can move it to another Mac or back it up as it is. Changes to tracks, clips and effects can be undone, and if the app ever quits unexpectedly, it offers your unsaved work the next time you open it.

**Starting with a template.** An empty project offers five ready set-ups: a song with voice and guitar, a whole band, a beat, Turkish music in hicaz with a düyek rhythm, and a podcast in which the music goes down while somebody speaks. Each has its tracks, inputs, effects and a shared reverb, all with settings you can change. **File > Save as Template…** keeps a project of your own that way: tracks, effects, instruments and tempo, without the music. It then stands next to the others and in **File > New from Template**.

![Ways to begin a project](docs/images/start-en.png)

**File > Versions…** (⌥⌘S) shows how the project was before. Each time you save, Gümüşay keeps the state that was there: all of the last day, then the last one of each day and each month. Give one a name, such as “Sent to the band”, and it stays until you delete it. Going back changes the open project like any other step, so ⌘Z takes you forward again. The versions share their audio, so they take little space.

### Your work is safe

While you work, Gümüşay keeps a copy of the project. If the app or the Mac stops unexpectedly, it offers that copy at the next start, with the recording that was running. If a plug-in stops the app while a project is opened, you can open the project without its plug-ins; their settings stay for later.

You can move or rename a project in the Finder while it is open. If an audio file is gone, everything else is still saved, and Gümüşay names the file: put it back where it was and save again. Sounds from a USB stick are copied as soon as you add them. Whatever takes long can be stopped with the button beside its progress.

### Working on a song together

**File > Add Tracks from a Project…** (⌃⌘I) takes tracks out of another project: with their clips, instruments, effects, folder and the buses they send to, in the same bars even if the tempo is another one.

That is also how two people can work on one song without a server. Give a friend a copy of the project, with AirDrop or in a shared folder, and both go on. When the copy comes back, choose it here: Gümüşay knows its tracks again, says which are new and what is different in the others, such as “clips, level”, and ticks those. They come below yours, so that you can hear both, or take the place of yours. ⌘Z brings yours back. Sections, chords and lyrics can come along too; the master and your buses stay as they are.

![What is different in a friend's copy](docs/images/tracks-from-en.png)

**View > Comments** (⌃⌘N) keeps what you want to remember or tell the other: “the bass comes in too loud” at a place in the song, or something about all of it. A small bubble in the ruler shows where one is, and a click takes you there. Tick what is done. Comments go along with the project and move with the music when you move a section; those from a friend's copy are added to yours, and of one that is in both the newer stays.

![Comments in the song](docs/images/comments-en.png)

### Help and shortcuts

**New here?** Click **Listen to an example song first** in the empty window, or choose **Help > Open the Example Song**. It is a whole song made with the tools of this app: a band, a melody, sections and drum fills. Comments along it say what you can try, and whatever you change, the original is always there.

![The example song with its comments](docs/images/example-en.png)

**Help > Gümüşay Help** (⌘?) opens this text in the app, also without the internet. Type a word such as “noise” or “makam” to find the topic, and open the commands that it tells about with the buttons below it. The search field in the Help menu finds the topics too. **Help > Keyboard Shortcuts** (⌘/) lists all keys.

The arrow keys go from clip to clip, on one track and to the ones above and below; with ⇧ the others stay selected. **M** mutes the tracks of the selected clips and **S** plays only them. A click on the name of a track chooses it for the commands in the Track menu.

In the beat grid the arrows go from cell to cell, Return puts a hit there or takes it away, and ⌥Return changes how hard it is played. In the piano roll ← and → find a note and ⌥← and ⌥→ go to the next one; the arrows then move it. VoiceOver reads the controls, clips, notes and cells and can press them.

**Help > Report a Problem…** writes a report for you: what happened in your words, the versions, and what macOS noted down if Gümüşay stopped unexpectedly. You see every word of it, and nothing is sent by itself: copy it, or open it on GitHub, where you send it with your own account. The names of your projects, tracks and files are not in it.

![The report, before you send it](docs/images/problem-en.png)

**Gümüşay > About Gümüşay** shows the version, and more: what every version brought, also without the internet (**Help > What's New** opens the same), what the app does with your data and when it uses the internet, the projects it is built on, and their licenses.

![The window about the app](docs/images/about-en.png)

## Installing

You need a Mac with Apple silicon and macOS 15 Sequoia or later.

```bash
brew tap alptekinsunnetci/gumusay https://github.com/alptekinsunnetci/Gumusay
brew install --cask alptekinsunnetci/gumusay/gumusay
```

You can also download the disk image from the [releases page](https://github.com/alptekinsunnetci/Gumusay/releases/latest). The app is not notarized by Apple yet, so macOS blocks the first start of a downloaded copy; allow it in **System Settings > Privacy & Security > Open Anyway**. With Homebrew this step is not needed.

## Updating

**Gümüşay > Check for Updates…** shows what is new and installs it. The app checks the download against the published SHA-256 checksums, and the new copy's identity, version and code signature, before it replaces itself and reopens. It also looks for a new version once a day; you can turn that off in Settings. `brew upgrade --cask gumusay` works too.

Every build has to update itself in a [test](scripts/test-update.sh) before it can be released.

## Status

Gümüşay is stable since version 1.0: later versions will open every project that you save with it. Planned after 1.0 are changing a voice with a model you may use, and working on a song together live. Something is wrong or missing? **Help > Report a Problem…** or an [issue](https://github.com/alptekinsunnetci/Gumusay/issues) tells us.

| Version | Contents | State |
| --- | --- | --- |
| 0.0.1 | Installing and updating | Released |
| 0.0.2 | Audio engine: playing and mixing audio files, Audio Unit effects, WAV export | Released |
| 0.0.3 | Stem separation with up to six stems, on MLX in a process of its own | Released |
| 0.0.4 | Project files, clip editing, undo, recovery after a crash | Released |
| 0.0.5 | Multitrack recording with monitoring, choice of audio devices | Released |
| 0.1 | Tempo, metronome, count-in, loops and a grid | Released |
| 0.2 | Mixer with buses, sends and a master; fades; automation; VST3 effects | Released |
| 0.3 | Piano roll and instruments | Released |
| 0.3.1 | Recording from MIDI keyboards and the keys of the Mac, MIDI files | Released |
| 0.3.2 | Audio to MIDI | Released |
| 0.4 | Parts written by an AI that hears the project | Released |
| 0.5 | Mastering to a target loudness, M4A export | Released |
| 0.6 | DAWproject exchange with other programs | Released |
| 0.7 | Tempo, bars and key found in a song | Released |
| 0.8 | Other speeds and pitches; clips that follow the tempo | Released |
| 0.9 | Copy and paste, a file of each track | Released |
| 0.10 | Songs that the AI writes from a description and lyrics | Released |
| 0.11 | The AI begins several takes and goes on with the one that fits the song | Released |
| 0.12 | Sections of a song that can be repeated, moved and deleted | Released |
| 0.13 | Lyrics sung by the AI over your music | Released |
| 0.14 | Plug-ins with their settings, and stretched loops, in DAWproject files | Released |
| 0.15 | Recording round after round in a loop, and choosing the best take of each line | Released |
| 0.16 | What the AI tried as takes, and seams without clicks | Released |
| 0.17 | The chords of a song, found, corrected and played | Released |
| 0.18 | Songs that change their tempo and signature | Released |
| 0.19 | A grid that follows songs played without a click | Released |
| 0.20 | Effects of its own: equalizer, compressor, gate, reverb, delay, chorus and drive | Released |
| 0.21 | Shaping the sound of the instruments, and drums with a level for each group | Released |
| 0.22 | An instrument from any sound | Released |
| 0.23 | Equalizer, compressor and gate in DAWproject files | Released |
| 0.24 | The hits of a drum loop on the keys | Released |
| 0.25 | A first mix: levels and pan by what the tracks play | Released |
| 0.26 | An assistant that changes the project as you tell it | Released |
| 0.27 | Vocals in tune | Released |
| 0.28 | Drums and guitars in time | Released |
| 0.29 | Harmony voices from your own voice | Released |
| 0.30 | The assistant corrects pitch and timing, and adds harmony voices | Released |
| 0.31 | Less noise in recordings | Released |
| 0.32 | Turning a track with its effects into audio | Released |
| 0.33 | Cutting out silence, and clips that play backwards | Released |
| 0.34 | The tone of a song you like | Released |
| 0.35 | The assistant reduces noise, removes silence, bounces tracks and matches the tone | Released |
| 0.36 | A de-esser for sharp s sounds | Released |
| 0.37 | A beat grid for drums, with rhythms to start from | Released |
| 0.38 | Darbuka, bendir and other hand drums, and more usuls | Released |
| 0.39 | Shaping how notes are played: grid, swing, dynamics, legato, strumming, arpeggios | Released |
| 0.40 | Earlier versions of a project | Released |
| 0.41 | Export as FLAC, for a CD, or only the loop | Released |
| 0.42 | A ducker: one track makes room for another | Released |
| 0.43 | Practice speed: slower without a change of the pitch | Released |
| 0.44 | A meter for loudness, frequencies and mono while the song plays | Released |
| 0.45 | Sustain pedal, pitch bend and modulation: recorded, drawn, exchanged | Released |
| 0.46 | Colors for tracks, duplicating them, and moving them with the mouse | Released |
| 0.47 | A tuner for guitar, bass, bağlama and other instruments | Released |
| 0.48 | Makams: instruments, voices and the tuner with the notes of Turkish music | Released |
| 0.49 | Big projects answer at once | Released |
| 0.50 | A guitar amp, a limiter, a tremolo, a phaser and stereo width | Released |
| 0.51 | Songs in another key, and an assistant that knows more | Released |
| 0.52 | Lyrics: heard from a voice, shown word by word | Released |
| 0.53 | Song sheets: words, chords and the capo on paper | Released |
| 0.54 | Knobs and faders of MIDI controllers | Released |
| 0.55 | Automation written by moving faders and knobs | Released |
| 0.56 | All keyboard shortcuts in a window | Released |
| 0.57 | Chord progressions and a backing band in 24 styles | Released |
| 0.58 | A browser for loops and sounds that fit the song | Released |
| 0.59 | A metronome for 9/8 and other usuls, and loops that get faster | Released |
| 0.60 | Sheet music: scores and parts to print, and MusicXML | Released |
| 0.61 | Makams in sheet music, with the signs for commas | Released |
| 0.62 | Opening sheet music from other programs (MusicXML) | Released |
| 0.63 | Lyric and karaoke videos | Released |
| 0.64 | Templates for new projects | Released |
| 0.65 | Recording over one passage (punch in and out) | Released |
| 0.66 | Comparing the mix with a reference song | Released |
| 0.67 | Freezing tracks | Released |
| 0.68 | An assistant that adds bands, freezes tracks and opens windows | Released |
| 0.69 | Editing speech by its words, without “um” and long pauses | Released |
| 0.70 | The sound of a video, with its pictures | Released |
| 0.71 | Subtitles in the video, and upright or square videos | Released |
| 0.72 | Help in the app, with a search and the commands it tells about | Released |
| 0.73 | Track folders | Released |
| 0.74 | Ready chains of effects, and chains of your own | Released |
| 0.75 | An assistant that knows sounds, folders, videos and the help | Released |
| 0.76 | Low and high tracks, and instruments in sheet music and MIDI files | Released |
| 0.77 | From clip to clip with the arrow keys, M and S, and names for VoiceOver | Released |
| 0.78 | Easy keys: only notes that fit the song, and chords with one key | Released |
| 0.79 | Arpeggios while you play, in time with the song | Released |
| 0.80 | A beatbox becomes notes for drums | Released |
| 0.81 | Tracks from another project, and working on a song together | Released |
| 0.82 | Comments in the song | Released |
| 0.83 | Capturing what you played while nothing was recorded | Released |
| 0.84 | A whole song from a loop | Released |
| 0.85 | Drum fills | Released |
| 0.86 | An assistant that builds songs, adds fills and writes comments | Released |
| 0.87 | Title, artist, cover and lyrics in exported files | Released |
| 0.88 | Notes with the feel of another clip | Released |
| 0.89 | Reporting a problem | Released |
| 0.90 | An example song to begin with | Released |
| 0.91 | Loud and soft phrases of a voice evened out | Released |
| 0.92 | Chords for your melody | Released |
| 0.93 | A window about the app: news, privacy, credits and licenses | Released |
| 0.94 | The hardened runtime of macOS | Released |
| 0.95 | Projects that survive being moved, missing files and plug-ins that crash; work that can be stopped | Released |
| 0.96 | More with the keyboard and VoiceOver, more in the menus, clearer messages | Released |
| 1.0 | The first stable version | Released |

## Building

With Xcode 26.4 or later on an Apple silicon Mac:

```bash
brew install cmake ninja
bash scripts/build.sh      # build/Gumusay.app and the disk image
swift test --package-path app
```

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the parts fit together, [docs/REFERENCES.md](docs/REFERENCES.md) which projects Gümüşay learns from, [CONTRIBUTING.md](CONTRIBUTING.md) how to contribute and release.

## License

[AGPL-3.0](LICENSE). Software from other projects is listed in [THIRD_PARTY.md](THIRD_PARTY.md).
