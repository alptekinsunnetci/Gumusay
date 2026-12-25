// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "audio_unit_maker.h"
#include "effects.h"
#include "listener.h"
#include "gumusay_engine.h"
#include "instruments.h"
#include "key_notes.h"
#include "note_tuning.h"
#include "sampler.h"

#include <juce_audio_utils/juce_audio_utils.h>
#include <tracktion_engine/tracktion_engine.h>
#include <tracktion_graph/tracktion_graph.h>

#include <array>
#include <atomic>
#include <cstring>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <utility>

#include <csignal>
#include <unistd.h>

#if JUCE_MAC
 #include <CoreFoundation/CoreFoundation.h>
#endif

namespace te = tracktion;
using namespace juce;

namespace
{

/// Keeps the engine's settings and caches in the folder the app chose.
struct Storage final : te::PropertyStorage
{
    explicit Storage (const File& folderToUse) : PropertyStorage ("Gumusay"), folder (folderToUse) {}

    File getAppCacheFolder() override { return folder.getChildFile ("Cache"); }
    File getAppPrefsFolder() override { return folder; }

    PropertiesFile& getPropertiesFile() override
    {
        if (properties == nullptr)
        {
            PropertiesFile::Options options;
            options.millisecondsBeforeSaving = 2000;
            options.storageFormat = PropertiesFile::storeAsXML;
            properties = std::make_unique<PropertiesFile> (folder.getChildFile ("Engine.settings"), options);
        }
        return *properties;
    }

    void flushSettingsToDisk() override { getPropertiesFile().saveIfNeeded(); }
    void removeProperty (te::SettingID id) override { getPropertiesFile().removeValue (key (id)); }
    var getProperty (te::SettingID id, const var& fallback) override { return getPropertiesFile().getValue (key (id), fallback.toString()); }
    void setProperty (te::SettingID id, const var& value) override { getPropertiesFile().setValue (key (id), value); }
    std::unique_ptr<XmlElement> getXmlProperty (te::SettingID id) override { return getPropertiesFile().getXmlValue (key (id)); }
    void setXmlProperty (te::SettingID id, const XmlElement& xml) override { getPropertiesFile().setValue (key (id), &xml); }
    void removePropertyItem (te::SettingID id, StringRef item) override { getPropertiesFile().removeValue (key (id, item)); }
    var getPropertyItem (te::SettingID id, StringRef item, const var& fallback) override { return getPropertiesFile().getValue (key (id, item), fallback.toString()); }
    void setPropertyItem (te::SettingID id, StringRef item, const var& value) override { getPropertiesFile().setValue (key (id, item), value); }
    std::unique_ptr<XmlElement> getXmlPropertyItem (te::SettingID id, StringRef item) override { return getPropertiesFile().getXmlValue (key (id, item)); }
    void setXmlPropertyItem (te::SettingID id, StringRef item, const XmlElement& xml) override { getPropertiesFile().setValue (key (id, item), &xml); }

private:
    static String key (te::SettingID id) { return settingToString (id); }
    static String key (te::SettingID id, StringRef item) { return key (id) + "_" + item; }

    File folder;
    std::unique_ptr<PropertiesFile> properties;
};

/// The window around a plug-in's own editor.
struct EffectWindow final : DocumentWindow
{
    explicit EffectWindow (te::Plugin& p)
        : DocumentWindow (p.getName(), Colours::black, DocumentWindow::closeButton), plugin (p)
    {
        editor = plugin.createEditor();
        if (editor == nullptr)
            return;
        setUsingNativeTitleBar (true);
        setContentNonOwned (editor.get(), true);
        setResizable (editor->allowWindowResizing(), false);
        centreWithSize (getWidth(), getHeight());
        setVisible (true);
        toFront (true);
    }

    ~EffectWindow() override
    {
        plugin.edit.flushPluginStateIfNeeded (plugin);
        clearContentComponent();
    }

    void closeButtonPressed() override { plugin.windowState->closeWindowExplicitly(); }

    te::Plugin& plugin;
    std::unique_ptr<te::Plugin::EditorComponent> editor;
};

struct UI final : te::UIBehaviour
{
    std::unique_ptr<Component> createPluginWindow (te::PluginWindowState& state) override
    {
        if (auto* pluginState = dynamic_cast<te::Plugin::WindowState*> (&state))
        {
            auto window = std::make_unique<EffectWindow> (pluginState->plugin);
            if (window->editor != nullptr)
                return window;
        }
        return {};
    }

    void showWarningAlert (const String&, const String& message) override { lastMessage = message; }
    void showWarningMessage (const String& message) override { lastMessage = message; }
    void showInfoMessage (const String&) override {}

    String lastMessage;
};

struct Behaviour final : te::EngineBehaviour
{
    // The engine opens the output itself, and no microphone before the app records.
    bool autoInitialiseDeviceManager() override { return false; }
    bool shouldOpenAudioInputByDefault() override { return false; }

    // Every channel of the input by itself and every pair, so that a track
    // can record either, and one pair of the output.
    bool isDescriptionOfWaveDevicesSupported() override { return true; }
    void describeWaveDevices (std::vector<te::WaveDeviceDescription>& list, AudioIODevice& device, bool isInput) override
    {
        list.clear();
        const auto channels = (uint32_t) (isInput ? device.getInputChannelNames() : device.getOutputChannelNames()).size();
        if (isInput)
            for (uint32_t i = 0; i < channels; ++i)
                list.push_back (te::WaveDeviceDescription::withNumChannels ({}, i, 1, true));
        for (uint32_t i = 0; i + 1 < (isInput ? channels : jmin (channels, 2u)); i += 2)
            list.push_back (te::WaveDeviceDescription::withNumChannels ({}, i, 2, true));
        if (! isInput && channels == 1)
            list.push_back (te::WaveDeviceDescription::withNumChannels ({}, 0, 1, true));
    }

    // What does not fit would be missing without a word: Tracktion allows four
    // effects on the master, 16 on a track and 1500 clips.
    te::EditLimits getEditLimits() override
    {
        te::EditLimits limits;
        limits.maxNumTracks = limits.maxClipsInTrack = 1000000;
        limits.maxPluginsOnTrack = limits.maxNumMasterPlugins = 1000;
        return limits;
    }

    bool muteTrackContentsWhilstRecording() override { return true; }
    bool shouldProcessAuxSendWhenTrackIsMuted (te::AuxSendPlugin&) override { return false; }
    File getFileForNewAudioRecording (te::Track&, const String& extension) override
    {
        for (int number = 1;; ++number)
            if (const auto file = recordings.getChildFile ("Recording " + String (number) + extension); ! file.exists())
                return file;
    }

    File recordings;
};

/// The levels of all input channels, whether a track uses them or not.
struct InputMeter final : AudioIODeviceCallback
{
    void audioDeviceIOCallbackWithContext (const float* const* in, int inputs, float* const* out, int outputs,
                                           int samples, const AudioIODeviceCallbackContext&) override
    {
        const auto old = loudest;
        for (int i = 0; i < jmin (inputs, (int) peaks.size()); ++i)
        {
            if (in[i] == nullptr)
                continue;
            const auto range = FloatVectorOperations::findMinAndMax (in[i], samples);
            const auto peak = jmax (-range.getStart(), range.getEnd());
            // Read and reset by the other thread; losing one block is fine.
            if (peak > peaks[(size_t) i].load (std::memory_order_relaxed))
                peaks[(size_t) i].store (peak, std::memory_order_relaxed);
            // Not from one to another and back all the time.
            recent[(size_t) i] = jmax (peak, recent[(size_t) i] * 0.98f);
            if (recent[(size_t) i] > 2 * recent[(size_t) loudest])
                loudest = i;
        }
        if (loudest >= inputs || in[loudest] == nullptr)
            loudest = 0;
        if (listening && loudest < inputs && in[loudest] != nullptr && loudest == old)
        {
            int from = 0;
            const auto part = fifo.write (samples);
            part.forEach ([&] (int place) { kept[(size_t) place] = in[loudest][from++]; });
        }
        for (int i = 0; i < outputs; ++i)
            if (out[i] != nullptr)
                FloatVectorOperations::clear (out[i], samples);
    }

    void audioDeviceAboutToStart (AudioIODevice*) override {}
    void audioDeviceStopped() override {}

    void listen (bool on)
    {
        if (on && ! listening)
            take (nullptr, size); // what is left from the last time
        listening = on;
    }

    int take (float* samples, int frames)
    {
        const auto part = fifo.read (jmin (frames, fifo.getNumReady()));
        part.forEach ([&] (int place) {
            if (samples != nullptr)
                *samples++ = kept[(size_t) place];
        });
        return part.blockSize1 + part.blockSize2;
    }

    std::array<std::atomic<float>, 64> peaks {};

private:
    static constexpr int size = 1 << 16;
    std::array<float, 64> recent {};
    int loudest = 0;
    AbstractFifo fifo { size };
    std::vector<float> kept = std::vector<float> (size);
    std::atomic<bool> listening { false };
};

/// What is known about the VST3 files, kept from one start to the next.
struct PluginFiles
{
    struct Entry
    {
        String version;                                 // changes with the file
        std::optional<std::vector<PluginDescription>> plugins; // nothing if it could not be loaded
    };

    explicit PluginFiles (const File& fileToUse) : file (fileToUse)
    {
        if (const auto xml = parseXML (file))
            for (auto* element : xml->getChildWithTagNameIterator ("FILE"))
                entries[element->getStringAttribute ("path")] = { element->getStringAttribute ("version"), read (element->getChildByName ("PLUGINS")) };
    }

    void save() const
    {
        XmlElement xml ("FILES");
        for (auto& [path, entry] : entries)
        {
            auto* element = xml.createNewChildElement ("FILE");
            element->setAttribute ("path", path);
            element->setAttribute ("version", entry.version);
            if (entry.plugins)
                element->addChildElement (write (*entry.plugins).release());
        }
        xml.writeTo (file);
    }

    static std::unique_ptr<XmlElement> write (const std::vector<PluginDescription>& plugins)
    {
        auto xml = std::make_unique<XmlElement> ("PLUGINS");
        for (auto& plugin : plugins)
            xml->addChildElement (plugin.createXml().release());
        return xml;
    }

    static std::optional<std::vector<PluginDescription>> read (const XmlElement* xml)
    {
        if (xml == nullptr)
            return {};
        std::vector<PluginDescription> plugins;
        for (auto* element : xml->getChildIterator())
            if (PluginDescription plugin; plugin.loadFromXml (*element))
                plugins.push_back (plugin);
        return plugins;
    }

    /// The bundle's own date stays the same when an installer writes a new
    /// program into it.
    static String versionOf (const File& bundle)
    {
        const auto contents = bundle.getChildFile ("Contents");
        auto files = contents.findChildFiles (File::findFiles, false);
        for (auto& folder : contents.findChildFiles (File::findDirectories, false))
            if (folder.getFileName() != "Resources")
                folder.findChildFiles (files, File::findFiles, false);
        int64 size = bundle.getSize(), time = bundle.getLastModificationTime().toMilliseconds();
        for (auto& f : files)
        {
            size += f.getSize();
            time = jmax (time, f.getLastModificationTime().toMilliseconds());
        }
        return String (time) + "-" + String (size);
    }

    File file;
    std::map<String, Entry> entries;
};

/// Has some VST3 files loaded, each by a program of its own.
struct PluginScan
{
    struct Job { String file, version; std::optional<std::vector<PluginDescription>> plugins; };

    PluginScan (String programToUse, const File& folderToUse, std::vector<Job> files)
        : program (std::move (programToUse)), folder (folderToUse), jobs (std::move (files)), left ((int) jobs.size())
    {
        for (size_t i = 0; i < jmin (jobs.size(), size_t (4)); ++i)
            threads.emplace_back ([this] { run(); });
    }

    ~PluginScan()
    {
        stopped = true;
        for (auto& thread : threads)
            thread.join();
    }

    void run()
    {
        for (size_t i; ! stopped && (i = next++) < jobs.size(); --left)
        {
            const TemporaryFile result (folder.getChildFile ("Plugin " + String (i) + ".xml"));
            ChildProcess process;
            if (! process.start (StringArray { program, "--scan-plugin", jobs[i].file, result.getFile().getFullPathName() }, 0))
                continue;
            for (int waited = 0; ! stopped && waited < 60 * 1000 && ! process.waitForProcessToFinish (50); waited += 50) {}
            if (process.isRunning())
                process.kill();
            jobs[i].plugins = PluginFiles::read (parseXML (result.getFile()).get());
        }
    }

    const String program;
    const File folder;
    std::vector<Job> jobs; // each is used by one thread, and by others when `left` is 0
    std::atomic<size_t> next { 0 };
    std::atomic<int> left;
    std::atomic<bool> stopped { false };
    std::vector<std::thread> threads;
};

/// Keeps what is moved on the keyboards and controllers until the app asks,
/// and hands on what is played.
struct Knobs final : te::PhysicalMidiInputDevice::Listener
{
    std::function<void (const MidiMessage&)> played;

    /// On the thread of the device.
    void handleIncomingMidiMessage (const MidiMessage& message) override
    {
        if (played)
            played (message);
        if (! message.isController() || message.getControllerNumber() >= 120)
            return;
        const GMKnob now { message.getChannel(), message.getControllerNumber(), message.getControllerValue() };
        const std::scoped_lock guard (lock);
        // A turn has many steps, of which only the last matters. But a button
        // goes from one end to the other.
        const auto isEnd = [] (int value) { return value == 0 || value == 127; };
        for (auto last = moved.rbegin(); last != moved.rend(); ++last)
        {
            if (last->channel != now.channel || last->number != now.number)
                continue;
            if (! (isEnd (last->value) && isEnd (now.value)))
            {
                last->value = now.value;
                return;
            }
            break;
        }
        if (moved.size() < 1024) // nobody asks
            moved.push_back (now);
    }

    int take (GMKnob* knobs, int most)
    {
        const std::scoped_lock guard (lock);
        const auto count = jmin (moved.size(), (size_t) jmax (0, most));
        std::copy_n (moved.begin(), count, knobs);
        moved.erase (moved.begin(), moved.begin() + (std::ptrdiff_t) count);
        return (int) count;
    }

private:
    std::mutex lock;
    std::vector<GMKnob> moved;
};

/// Keeps what the instruments got from the keys until the app asks.
struct Played
{
    /// On any thread.
    void add (const MidiMessage& message)
    {
        GMPlayed now { Time::getMillisecondCounterHiRes(), message.isNoteOnOrOff(), 0, 0 };
        if (now.note)
            std::tie (now.number, now.value) = std::pair (message.getNoteNumber(), message.isNoteOn() ? (int) message.getVelocity() : 0);
        else if (message.isPitchWheel())
            std::tie (now.number, now.value) = std::pair (GM_PITCH_WHEEL, message.getPitchWheelValue());
        else if (message.isController())
            std::tie (now.number, now.value) = std::pair (message.getControllerNumber(), message.getControllerValue());
        else
            return;
        const std::scoped_lock guard (lock);
        if (played.size() < 8192) // nobody asks
            played.push_back (now);
    }

    int take (GMPlayed* result, int most)
    {
        const std::scoped_lock guard (lock);
        const auto count = jmin (played.size(), (size_t) jmax (0, most));
        const auto now = Time::getMillisecondCounterHiRes();
        for (size_t i = 0; i < count; ++i)
        {
            result[i] = played[i];
            result[i].ago = jmax (0.0, (now - played[i].ago) / 1000);
        }
        played.erase (played.begin(), played.begin() + (std::ptrdiff_t) count);
        return (int) count;
    }

private:
    std::mutex lock;
    std::vector<GMPlayed> played; // `ago` is the time until then
};

constexpr float silence = -100.0f;

constexpr int drumChannel = 10; // of General MIDI

constexpr auto keysName = "Gumusay Keys";

} // namespace

struct GMEngine
{
    GMEngine (const File& folder, bool openDevice)
        : engine (std::make_unique<Storage> (folder), std::make_unique<UI>(), std::make_unique<Behaviour>()),
          hosted (! openDevice),
          pluginFiles (folder.getChildFile ("VST3.xml"))
    {
        for (auto& cents : noteCents)
            cents = 0;
        auto& devices = engine.getDeviceManager();
        if (openDevice)
        {
            // Not the input of the last time, only its name.
            auto& storage = engine.getPropertyStorage();
            if (auto setup = storage.getXmlProperty (te::SettingID::audio_device_setup))
            {
                setup->removeAttribute ("audioInputDeviceName");
                setup->setAttribute ("audioDeviceInChans", "0");
                storage.setXmlProperty (te::SettingID::audio_device_setup, *setup);
            }
            devices.initialise (0, 2);
            // A scan for MIDI devices that finds one stops the playback. So it
            // only happens when the app asks for it: gm_keyboards_find.
            devices.setMidiDeviceScanIntervalSeconds (0);
            // Until its preparation has run, the device plays nothing.
            devices.dispatchPendingUpdates();
            devices.deviceManager.addAudioCallback (&inputMeter);
        }
        else
        {
            auto& device = devices.getHostedAudioDeviceInterface();
            device.initialise ({ .sampleRate = 48000.0, .blockSize = 512, .inputChannels = 2, .outputChannels = 2 });
            device.prepareToPlay (48000.0, 512);
            devices.applyWaveDeviceLayout (XmlElement ("LAYOUT")); // it made all inputs mono
            devices.dispatchPendingUpdates();
        }

        // It gets nothing by itself, only what `play` hands to it. The name
        // stays in the settings, so from the second time on it is there.
        [[maybe_unused]] auto result = devices.createVirtualMidiDevice (keysName);
        findMidiDevices();
        knobs.played = [this] (auto& message) { keyNotes.play (message); };

        edit = te::Edit::createEdit ({ .engine = engine,
                                       .editState = te::createEmptyEdit (engine),
                                       .editProjectItemID = te::ProjectItemID::createNewID (te::ProjectID (0)),
                                       .numUndoLevelsToStore = 1, // undo is up to the project
                                       .numAudioTracks = 0,
                                       .defaultMasterVolumedB = 0.0f });

        edit->clickTrackEmphasiseBars = true;
        edit->setCountInMode (te::Edit::CountIn::none);

        // A fader and a meter at the end of the master's effects; Tracktion's
        // own master fader comes after them and stays at 0 dB.
        auto& master = edit->getMasterPluginList();
        masterVolume = dynamic_cast<te::VolumeAndPanPlugin*> (edit->getPluginCache().createNewPlugin (te::VolumeAndPanPlugin::create()).get());
        masterMeter = dynamic_cast<te::LevelMeterPlugin*> (edit->getPluginCache().createNewPlugin (te::LevelMeterPlugin::create()).get());
        master.insertPlugin (*masterVolume, -1, nullptr);
        master.insertPlugin (*masterMeter, -1, nullptr);
        registerListener (engine);
        listener = dynamic_cast<Listener*> (edit->getPluginCache().createNewPlugin (Listener::xmlTypeName, {}).get());
        master.insertPlugin (*listener, -1, nullptr);

        registerInstruments (engine);
        registerEffects (engine);
        registerSampler (engine);
        listPlugins();
    }

    AudioPluginFormat* format (const String& name) const
    {
        for (auto* format : engine.getPluginManager().pluginFormatManager.getFormats())
            if (format->getName() == name)
                return format;
        return nullptr;
    }

    void listPlugins()
    {
        installed.clear();
        for (auto& instrument : builtInInstruments())
            installed.push_back ({ instrument.id, instrument.name, "Gumusay", true });
        for (auto& effect : builtInEffects())
            installed.push_back ({ effect.id, effect.name, "Gumusay", false });
        if (auto* units = format ("AudioUnit"))
            for (auto& id : units->searchPathsForPlugins ({}, true, false))
                if (id.startsWith ("AudioUnit:Synths/aumu,dls"))
                {
                    macSynth = id;
                    installed.push_back ({ "GM:drums", "Standard Drums", "General MIDI/Drums", true });
                    for (int i = 0; i < 128; ++i)
                        installed.push_back ({ "GM:" + String (i), MidiMessage::getGMInstrumentName (i),
                                               String ("General MIDI/") + MidiMessage::getGMInstrumentBankName (i / 8), true });
                }
                else if (const bool instrument = id.startsWith ("AudioUnit:Synths/"); instrument || id.startsWith ("AudioUnit:Effects/"))
                {
                    installed.push_back ({ id, units->getNameOfPluginFromIdentifier (id),
                                           String::fromUTF8 (audioUnitMaker (id.toStdString()).c_str()), instrument });
                }
        for (auto& [path, entry] : pluginFiles.entries)
            if (entry.plugins && File (path).exists())
                for (auto& plugin : *entry.plugins)
                {
                    const auto id = "VST3:" + String::toHexString (plugin.uniqueId);
                    // The same one can be there for one user and for all.
                    if (std::none_of (installed.begin(), installed.end(), [&] (auto& other) { return other.id == id; }))
                        installed.push_back ({ id, plugin.name, plugin.manufacturerName, plugin.isInstrument, plugin });
                }

        // Those of General MIDI and of the engine keep their order.
        const auto first = std::stable_partition (installed.begin(), installed.end(),
                                                  [] (auto& p) { return p.id.startsWith ("GM:") || p.id.startsWith ("Gumusay:"); });
        std::sort (first, installed.end(), [] (auto& a, auto& b) { return a.name.compareNatural (b.name) < 0; });
    }

    ~GMEngine()
    {
        keyClock.stopTimer();
        keyNotes.setArpeggio (nullptr);
        edit->getTransport().stop (false, true);
        engine.getDeviceManager().deviceManager.removeAudioCallback (&inputMeter);
        meters.clear();
        byHand.clear();
        plugins.clear();
        programs.clear();
        clips.clear();
        noteClips.clear();
        tracks.clear();
        masterVolume = nullptr;
        masterMeter = nullptr;
        listener = nullptr;
        edit.reset();
    }

    te::AudioTrack* track (const char* id) const
    {
        auto found = tracks.find (id);
        return found != tracks.end() ? found->second.get() : nullptr;
    }

    /// What a track, a bus and the master have in common.
    struct Strip
    {
        te::PluginList* plugins = nullptr;
        te::VolumeAndPanPlugin* volume = nullptr;
        te::LevelMeterPlugin* meter = nullptr;
    };

    Strip strip (const std::string& id) const
    {
        if (id == GM_MASTER)
            return { &edit->getMasterPluginList(), masterVolume.get(), masterMeter.get() };
        if (auto* found = track (id.c_str()))
            return { &found->pluginList, found->getVolumePlugin(), found->getLevelMeterPlugin() };
        return {};
    }

    /// The number of a bus; 0 if it is not one.
    int bus (const te::AudioTrack& track) const
    {
        auto* entry = track.pluginList.findFirstPluginOfType<te::AuxReturnPlugin>();
        return entry != nullptr ? entry->busNumber.get() : 0;
    }

    /// Sets a value for as long as no automation changes it.
    void setByHand (te::AutomatableParameter& parameter, float value)
    {
        if (parameter.hasAutomationPoints())
            byHand[&parameter] = value;
        else
            parameter.setParameter (value, sendNotification);
    }

    /// What it was set to, also while automation changes it.
    float valueByHand (te::AutomatableParameter& parameter) const
    {
        const auto found = byHand.find (&parameter);
        return found != byHand.end() ? found->second : parameter.getCurrentValue();
    }

    te::Plugin* effect (const char* id) const
    {
        auto found = plugins.find (id);
        return found != plugins.end() ? found->second.get() : nullptr;
    }

    /// The news of a changed device goes from JUCE to Tracktion as a message,
    /// and from there to the edit as another; this delivers both now.
    void updateDevices()
    {
        engine.getDeviceManager().deviceManager.dispatchPendingMessages();
        engine.getDeviceManager().dispatchPendingUpdates();
    }

    /// Makes the list of the MIDI devices, and with it the device that stands
    /// for all of them. Tracktion only starts a timer for that, which it also
    /// calls off when it is initialised.
    void findMidiDevices()
    {
        struct Later final : Timer
        {
            void timerCallback() override { stopTimer(); }
        } later;
        engine.getDeviceManager().rescanMidiDeviceList();
        later.startTimer (10); // after the one of Tracktion
        while (later.isTimerRunning())
        {
            Thread::sleep (2);
            Timer::callPendingTimersSynchronously();
        }
    }

    /// Connects the tracks with the inputs they record. After a device was
    /// opened its inputs are new.
    /// The device of the engine that gets the notes of all keyboards.
    std::shared_ptr<te::VirtualMidiInputDevice> keyboard()
    {
        for (auto& device : engine.getDeviceManager().getMidiInDevices())
            if (auto found = std::dynamic_pointer_cast<te::VirtualMidiInputDevice> (device); found != nullptr && found->getName() == keysName)
                return found;
        return nullptr;
    }

    /// What the armed tracks play, on any thread.
    void hear (const MidiMessage& message)
    {
        played.add (message);
        if (auto keys = keyboard())
            keys->handleIncomingMidiMessage (message, {});
    }

    void connectInputs()
    {
        updateDevices();
        edit->getTransport().ensureContextAllocated();
        for (auto* instance : edit->getAllInputDevices())
        {
            if (auto* keys = dynamic_cast<te::MidiInputDevice*> (&instance->getInputDevice()); keys != nullptr && keys == keyboard().get())
            {
                keys->mergeRecordings = false; // every recording is a clip
                for (auto& [id, input] : inputs)
                    if (auto* target = track (id.c_str()); target != nullptr && instance->getTargets().contains (target->itemID) != input.keys)
                    {
                        // The notes find their way only once it is built anew.
                        edit->restartPlayback();
                        if (! input.keys)
                            [[maybe_unused]] auto result = instance->removeTarget (target->itemID, nullptr);
                        else if (instance->setTarget (target->itemID, false, nullptr))
                            instance->setRecordingEnabled (target->itemID, true);
                    }
                keys->setMonitorMode (te::InputDevice::MonitorMode::on);
                continue;
            }
            auto* device = dynamic_cast<te::WaveInputDevice*> (&instance->getInputDevice());
            if (device == nullptr || device->isTrackDevice())
                continue;
            const auto range = device->deviceDescription.getDeviceChannelRange();
            bool monitor = false;
            for (auto& [id, input] : inputs)
            {
                auto* target = track (id.c_str());
                if (target == nullptr)
                    continue;
                const bool wanted = range == std::pair ((uint32_t) input.channel, (uint32_t) (input.channel + input.channels));
                monitor = monitor || (wanted && input.monitor);
                if (wanted && ! instance->getTargets().contains (target->itemID))
                {
                    if (instance->setTarget (target->itemID, false, nullptr))
                        instance->setRecordingEnabled (target->itemID, true);
                }
                else if (! wanted)
                {
                    [[maybe_unused]] auto result = instance->removeTarget (target->itemID, nullptr);
                }
            }
            device->setMonitorMode (monitor ? te::InputDevice::MonitorMode::on : te::InputDevice::MonitorMode::off);
        }
        edit->dispatchPendingUpdatesSynchronously();
        // The inputs take note of their tracks a moment later, and would end
        // a recording that has begun by then.
       #if JUCE_MAC
        for (int i = 0; i < 100 && CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.002, true) == kCFRunLoopRunHandledSource; ++i) {}
       #endif
    }

    /// Waits until the audio device runs and has the playhead where a
    /// recording is to begin. Right after a device was opened, or after the
    /// playhead was moved, the first block would else be recorded as if it
    /// belonged to the old position, and the rest after it.
    bool prepareToRecord()
    {
        if (hosted)
            return true;
        auto& transport = edit->getTransport();
        const auto start = transport.getPosition();
        transport.ensureContextAllocated();

        // Opening a device ends in the run loop, and can take seconds.
        const auto block = [&transport]() -> int64
        {
            auto* context = transport.getCurrentPlaybackContext();
            const auto point = context != nullptr ? context->getSyncPoint() : std::nullopt;
            return point ? point->referenceSamplePosition : 0;
        };
        const auto first = block();
        for (int i = 0; block() == first; ++i)
        {
            if (i == 1000)
                return false;
           #if JUCE_MAC
            CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.005, false);
           #else
            Thread::sleep (5);
           #endif
        }

        // From here on without the run loop, in which the transport takes the
        // position of the playhead over.
        auto& tempos = edit->tempoSequence;
        auto playhead = start;
        if (const auto countIn = edit->getNumCountInBeats(); countIn > 0)
            playhead = tempos.toTime (tempos.toBeats (start) - te::BeatDuration::fromBeats (countIn + 0.5));
        transport.setPosition (start);
        auto* context = transport.getCurrentPlaybackContext();
        // The transport tells it only now and then that a loop has ended, and
        // until then there is no way to a place before the loop.
        if (auto* head = context->getNodePlayHead())
            head->setLoopRange (false, {});
        context->postPosition (playhead);
        for (int i = 0; context->getPendingPositionChange() || std::abs ((context->getPosition() - playhead).inSeconds()) > 0.001; ++i)
        {
            if (i == 1000)
                return false;
            Thread::sleep (1);
        }
        return true;
    }

    /// What is being recorded now.
    void findTakes()
    {
        std::vector<Take> found;
        for (auto* instance : edit->getAllInputDevices())
            for (auto& [id, input] : inputs)
                if (auto* target = track (id.c_str()); target != nullptr && instance->isRecording (target->itemID))
                    found.push_back ({ id, instance->getRecordingFile (target->itemID), instance->getPunchInTime (target->itemID).inSeconds() });
        takes = std::move (found);
    }

    const char* text (const String& string)
    {
        returned = string;
        return returned.toRawUTF8();
    }

    bool fail (const String& message)
    {
        error = message;
        return false;
    }

    /// Reads the meter of a track; it is attached the first time.
    struct Meter
    {
        explicit Meter (te::LevelMeterPlugin& p) : plugin (&p) { p.measurer.addClient (client); }
        ~Meter() { static_cast<te::LevelMeterPlugin&> (*plugin).measurer.removeClient (client); }

        te::Plugin::Ptr plugin;
        te::LevelMeasurer::Client client;
    };

    /// What a track records; no channels for nothing.
    struct Input
    {
        int channel = 0, channels = 0;
        bool monitor = false, keys = false;
    };

    struct Take
    {
        std::string track;
        File file;
        double start = 0, length = 0;
        std::vector<GMNote> notes = {};
        std::vector<GMControl> controls = {};
    };

    struct Installed
    {
        String id, name, maker;
        bool isInstrument = false;
        std::optional<PluginDescription> description = {}; // of an Audio Unit only once it is needed
    };

    ScopedJuceInitialiser_GUI juce;
    /// Tells the arpeggio where the song is.
    struct KeyClock final : Timer
    {
        explicit KeyClock (GMEngine& engine) : owner (engine) {}
        void timerCallback() override { owner.setKeyClock(); }
        GMEngine& owner;
    };

    void setKeyClock()
    {
        auto& transport = edit->getTransport();
        auto* context = edit->getCurrentPlaybackContext();
        const bool moves = transport.isPlaying() && context != nullptr;
        const auto position = moves ? context->getAudibleTimelineTime() : transport.getPosition();
        auto& tempos = edit->tempoSequence;
        const auto place = tempos.toBarsAndBeats (position);
        // The beats of Tracktion are those of the signature.
        const auto& signature = tempos.getTimeSigAt (position);
        const double quarters = 4.0 / signature.denominator;
        keyNotes.setClock (moves, place.bars, place.beats.inBeats() * quarters, signature.numerator * quarters, tempos.getBpmAt (position) / 60);
    }

    Played played; // before what hands notes to it
    KeyNotes keyNotes { [this] (const MidiMessage& message) { hear (message); } };
    KeyClock keyClock { *this };
    Knobs knobs; // before the devices, which call it until they are gone
    te::Engine engine;
    std::unique_ptr<te::Edit> edit;
    /// The values that automated parameters had before, and will have again.
    std::map<te::AutomatableParameter::Ptr, float> byHand;
    te::VolumeAndPanPlugin::Ptr masterVolume;
    juce::ReferenceCountedObjectPtr<te::LevelMeterPlugin> masterMeter;
    juce::ReferenceCountedObjectPtr<Listener> listener;
    int lastBus = 0;
    // By the names the app gave them.
    std::map<std::string, te::AudioTrack::Ptr> tracks;
    std::map<std::string, te::WaveAudioClip::Ptr> clips;
    std::map<std::string, te::MidiClip::Ptr> noteClips;
    std::map<std::string, te::Plugin::Ptr> programs; // in front of the instrument with this name
    std::map<std::string, te::Plugin::Ptr> plugins;
    std::map<std::string, std::unique_ptr<Meter>> meters;
    std::map<std::string, Input> inputs;
    std::vector<Take> takes;
    /// For tests: there is no device, and nothing runs by itself.
    const bool hosted;
    std::vector<Installed> installed;
    /// The synthesizer of macOS with the 128 sounds and the drums of General
    /// MIDI.
    String macSynth;
    PluginFiles pluginFiles;
    std::unique_ptr<PluginScan> pluginScan;
    bool looping = false; // the transport's own flag is off while recording
    InputMeter inputMeter;
    Array<MidiDeviceInfo> keyboards;
    String returned, error;
};

GMEngine* gm_create (const char* folder, bool openDevice)
{
    File directory (String::fromUTF8 (folder));
    directory.createDirectory();
    return new GMEngine (directory, openDevice);
}

void gm_destroy (GMEngine* e) { delete e; }

const char* gm_last_error (GMEngine* e) { return e->text (e->error); }

//==============================================================================
static StringArray deviceNames (GMEngine* e, bool input)
{
    auto* type = e->engine.getDeviceManager().deviceManager.getCurrentDeviceTypeObject();
    return type != nullptr ? type->getDeviceNames (input) : StringArray();
}

static constexpr auto lastInput = "lastInputDevice";

static PropertiesFile& settings (GMEngine* e)
{
    return static_cast<Storage&> (e->engine.getPropertyStorage()).getPropertiesFile();
}

int gm_device_count (GMEngine* e, bool input)
{
    if (auto* type = e->engine.getDeviceManager().deviceManager.getCurrentDeviceTypeObject())
        type->scanForDevices();
    return deviceNames (e, input).size();
}

const char* gm_device_at (GMEngine* e, bool input, int index) { return e->text (deviceNames (e, input)[index]); }

const char* gm_device_name (GMEngine* e, bool input)
{
    auto& devices = e->engine.getDeviceManager().deviceManager;
    if (devices.getCurrentAudioDevice() == nullptr)
        return e->text ({});
    const auto setup = devices.getAudioDeviceSetup();
    return e->text (input ? setup.inputDeviceName : setup.outputDeviceName);
}

const char* gm_input_preferred (GMEngine* e)
{
    auto* type = e->engine.getDeviceManager().deviceManager.getCurrentDeviceTypeObject();
    if (type == nullptr)
        return e->text ({});
    const auto names = type->getDeviceNames (true);
    const auto last = settings (e).getValue (lastInput);
    return e->text (names.contains (last) ? last : names[type->getDefaultDeviceIndex (true)]);
}

bool gm_device_open (GMEngine* e, bool input, const char* wanted)
{
    auto& devices = e->engine.getDeviceManager().deviceManager;
    auto* type = devices.getCurrentDeviceTypeObject();
    if (type == nullptr)
        return e->fail ({});
    type->scanForDevices();
    auto name = String::fromUTF8 (wanted);
    if (input && name.isEmpty())
        name = String::fromUTF8 (gm_input_preferred (e));
    if (! type->getDeviceNames (input).contains (name))
        name = type->getDeviceNames (input)[type->getDefaultDeviceIndex (input)];
    if (name.isEmpty())
        return e->fail ({});
    if (name == String::fromUTF8 (gm_device_name (e, input)))
        return true;

    e->edit->getTransport().stop (false, false);
    const auto old = devices.getAudioDeviceSetup();
    auto setup = old;
    if (input)
    {
        setup.inputDeviceName = name;
        setup.useDefaultInputChannels = false;
        setup.inputChannels.clear();
        setup.inputChannels.setRange (0, (int) e->inputMeter.peaks.size(), true);
    }
    else
    {
        setup.outputDeviceName = name;
        setup.useDefaultOutputChannels = false;
        setup.outputChannels.clear();
        setup.outputChannels.setRange (0, 2, true);
    }
    const auto problem = devices.setAudioDeviceSetup (setup, true);
    if (problem.isNotEmpty())
        devices.setAudioDeviceSetup (old, true); // what worked before
    else if (input)
        settings (e).setValue (lastInput, name);
    e->connectInputs();
    return problem.isEmpty() || e->fail (problem);
}

void gm_input_close (GMEngine* e)
{
    auto& devices = e->engine.getDeviceManager().deviceManager;
    auto setup = devices.getAudioDeviceSetup();
    if (setup.inputDeviceName.isEmpty())
        return;
    e->edit->getTransport().stop (false, false);
    setup.inputDeviceName = {};
    setup.useDefaultInputChannels = false;
    setup.inputChannels.clear();
    devices.setAudioDeviceSetup (setup, true);
    e->updateDevices();
}

int gm_device_buffers (GMEngine* e, int* sizes, int most)
{
    int count = 0;
    if (auto* device = e->engine.getDeviceManager().deviceManager.getCurrentAudioDevice())
    {
        const auto all = device->getAvailableBufferSizes();
        for (int size = 32; size <= 2048 && count < most; size *= 2)
            if (all.contains (size))
                sizes[count++] = size;
    }
    return count;
}

int gm_device_buffer (GMEngine* e)
{
    auto* device = e->engine.getDeviceManager().deviceManager.getCurrentAudioDevice();
    return device != nullptr ? device->getCurrentBufferSizeSamples() : 0;
}

bool gm_device_set_buffer (GMEngine* e, int samples)
{
    auto& devices = e->engine.getDeviceManager().deviceManager;
    const auto old = devices.getAudioDeviceSetup();
    if (devices.getCurrentAudioDevice() == nullptr)
        return e->fail ({});
    if (gm_device_buffer (e) == samples)
        return true;
    e->edit->getTransport().stop (false, false);
    auto setup = old;
    setup.bufferSize = samples;
    const auto problem = devices.setAudioDeviceSetup (setup, true);
    if (problem.isNotEmpty())
        devices.setAudioDeviceSetup (old, true);
    e->connectInputs();
    return problem.isEmpty() || e->fail (problem);
}

double gm_device_latency (GMEngine* e)
{
    auto* device = e->engine.getDeviceManager().deviceManager.getCurrentAudioDevice();
    if (device == nullptr || device->getCurrentSampleRate() <= 0)
        return 0;
    const bool hears = device->getActiveInputChannels().countNumberOfSetBits() > 0;
    return (device->getOutputLatencyInSamples() + (hears ? device->getInputLatencyInSamples() : 0)) / device->getCurrentSampleRate();
}

int gm_input_channels (GMEngine* e)
{
    auto* device = e->engine.getDeviceManager().deviceManager.getCurrentAudioDevice();
    return device != nullptr ? jmin (device->getActiveInputChannels().countNumberOfSetBits(), (int) e->inputMeter.peaks.size()) : 0;
}

void gm_input_listen (GMEngine* e, bool on) { e->inputMeter.listen (on); }

int gm_input_heard (GMEngine* e, float* samples, int frames, double* rate)
{
    *rate = e->engine.getDeviceManager().getSampleRate();
    return e->inputMeter.take (samples, frames);
}

float gm_input_level (GMEngine* e, int channel)
{
    if (! isPositiveAndBelow (channel, (int) e->inputMeter.peaks.size()))
        return silence;
    return Decibels::gainToDecibels (e->inputMeter.peaks[(size_t) channel].exchange (0.0f, std::memory_order_relaxed), silence);
}

//==============================================================================
double gm_file_length (GMEngine* e, const char* path)
{
    const te::AudioFile audio (e->engine, File (String::fromUTF8 (path)));
    return audio.isValid() ? audio.getLength() : 0.0;
}

//==============================================================================
void gm_track_add (GMEngine* e, const char* id)
{
    if (e->track (id) == nullptr)
        if (auto track = e->edit->insertNewAudioTrack (te::TrackInsertPoint::getEndOfTracks (*e->edit), nullptr))
            e->tracks[id] = track;
}

void gm_track_remove (GMEngine* e, const char* id)
{
    auto* track = e->track (id);
    if (track == nullptr)
        return;
    std::erase_if (e->clips, [track] (auto& entry) { return entry.second->getTrack() == track; });
    std::erase_if (e->noteClips, [track] (auto& entry) { return entry.second->getTrack() == track; });
    std::erase_if (e->plugins, [track] (auto& entry) { return entry.second->getOwnerTrack() == track; });
    std::erase_if (e->programs, [track] (auto& entry) { return entry.second->getOwnerTrack() == track; });
    std::erase_if (e->byHand, [track] (auto& entry) { return entry.first->getTrack() == track; });
    e->meters.erase (id);
    if (e->inputs.contains (id))
    {
        gm_track_input (e, id, 0, 0, false);
        e->inputs.erase (id);
    }
    if (e->bus (*track) > 0)
        for (auto& [other, unused] : e->tracks)
            gm_track_send (e, other.c_str(), id, silence);
    e->edit->deleteTrack (track);
    e->tracks.erase (id);
}

void gm_track_set (GMEngine* e, const char* id, float db, float pan, bool mute, bool solo)
{
    if (auto* volume = e->strip (id).volume)
    {
        e->setByHand (*volume->volParam, te::decibelsToVolumeFaderPosition (db));
        e->setByHand (*volume->panParam, jlimit (-1.0f, 1.0f, pan));
    }
    if (auto* track = e->track (id))
    {
        track->setMute (mute);
        track->setSolo (solo);
    }
}

void gm_bus_add (GMEngine* e, const char* id)
{
    gm_track_add (e, id);
    auto* track = e->track (id);
    if (track == nullptr || e->bus (*track) > 0)
        return;
    auto entry = e->edit->getPluginCache().createNewPlugin (te::AuxReturnPlugin::xmlTypeName, {});
    dynamic_cast<te::AuxReturnPlugin&> (*entry).busNumber = ++e->lastBus;
    track->pluginList.insertPlugin (entry, 0, nullptr);
    track->setSoloIsolate (true);
}

void gm_track_send (GMEngine* e, const char* id, const char* busID, float db)
{
    auto* track = e->track (id);
    auto* target = e->track (busID);
    const int bus = target != nullptr ? e->bus (*target) : 0;
    if (track == nullptr || bus == 0)
        return;
    te::AuxSendPlugin* send = nullptr;
    for (auto* plugin : track->pluginList)
        if (auto* found = dynamic_cast<te::AuxSendPlugin*> (plugin); found != nullptr && found->busNumber == bus)
            send = found;
    if (db <= silence)
    {
        if (send != nullptr)
            send->deleteFromParent();
        return;
    }
    if (send == nullptr)
    {
        auto added = e->edit->getPluginCache().createNewPlugin (te::AuxSendPlugin::create());
        send = dynamic_cast<te::AuxSendPlugin*> (added.get());
        send->busNumber = bus;
        track->pluginList.insertPlugin (added, track->pluginList.indexOf (track->getVolumePlugin()) + 1, nullptr);
    }
    send->setGainDb (db);
}

void gm_master_listen (GMEngine* e, bool on) { e->listener->listen (on); }

int gm_master_heard (GMEngine* e, float* samples, int frames, double* rate)
{
    *rate = e->listener->rate();
    return e->listener->take (samples, frames);
}

float gm_track_level (GMEngine* e, const char* id)
{
    auto* plugin = e->strip (id).meter;
    if (plugin == nullptr)
        return silence;
    auto& meter = e->meters[id];
    if (meter == nullptr || meter->plugin.get() != plugin)
        meter = std::make_unique<GMEngine::Meter> (*plugin);
    float level = silence;
    for (int channel = 0; channel < meter->client.getNumChannelsUsed(); ++channel)
        level = jmax (level, meter->client.getAndClearAudioLevel (channel).dB);
    return level;
}

void gm_track_input (GMEngine* e, const char* id, int channel, int channels, bool monitor)
{
    if (e->track (id) == nullptr || gm_is_recording (e))
        return;
    e->inputs[id] = { channel, channels, monitor };
    e->connectInputs();
}

/// A velocity of 0 ends the note.
static MidiMessage noteMessage (int pitch, int velocity)
{
    return velocity > 0 ? MidiMessage::noteOn (1, pitch, (uint8) jmin (127, velocity)) : MidiMessage::noteOff (1, pitch);
}

void gm_track_keys (GMEngine* e, const char* id, bool on)
{
    if (e->track (id) == nullptr || gm_is_recording (e))
        return;
    e->inputs[id] = { .keys = on };
    e->connectInputs();
}

int gm_keyboards_find (GMEngine* e)
{
    // The names of those that are there now, and of those that the engine has.
    const auto here = e->hosted ? Array<MidiDeviceInfo>() : MidiInput::getAvailableDevices();
    auto& devices = e->engine.getDeviceManager();
    if (here != e->keyboards && ! gm_is_playing (e))
    {
        e->keyboards = here;
        e->findMidiDevices();
        for (auto& device : devices.getMidiInDevices())
            if (auto* keyboard = dynamic_cast<te::PhysicalMidiInputDevice*> (device.get()))
            {
                if (! keyboard->isEnabled())
                    keyboard->setEnabled (true);
                keyboard->addListener (&e->knobs); // is in the list only once
            }
        e->connectInputs();
    }
    return e->keyboards.size();
}

int gm_knobs_moved (GMEngine* e, GMKnob* knobs, int most) { return e->knobs.take (knobs, most); }

int gm_keys_played (GMEngine* e, GMPlayed* played, int most) { return e->played.take (played, most); }

const char* gm_keyboard_name (GMEngine* e, int index) { return e->text (e->keyboards[index].name); }

void gm_keys_play (GMEngine* e, int pitch, int velocity)
{
    if (isPositiveAndBelow (pitch, 128))
        e->keyNotes.play (noteMessage (pitch, velocity));
}

void gm_keys_map (GMEngine* e, const GMKeyMap* map) { e->keyNotes.setMap (map); }

void gm_keys_arpeggio (GMEngine* e, const GMArpeggio* arpeggio)
{
    if (arpeggio == nullptr)
        e->keyClock.stopTimer();
    else
    {
        e->setKeyClock();
        e->keyClock.startTimer (20);
    }
    e->keyNotes.setArpeggio (arpeggio);
}

//==============================================================================
bool gm_clip_set (GMEngine* e, const char* id, const char* trackID, const char* path,
                  double start, double offset, double length, bool mute)
{
    auto* track = e->track (trackID);
    if (track == nullptr)
        return e->fail ({});
    const te::ClipPosition position { { te::TimePosition::fromSeconds (jmax (0.0, start)), te::TimeDuration::fromSeconds (length) },
                                      te::TimeDuration::fromSeconds (jmax (0.0, offset)) };

    auto found = e->clips.find (id);
    if (found == e->clips.end())
    {
        const File file (String::fromUTF8 (path));
        if (gm_file_length (e, path) <= 0.0)
            return e->fail (file.getFileName());
        auto clip = track->insertWaveClip (file.getFileNameWithoutExtension(), file, position, false);
        if (clip == nullptr)
            return e->fail (file.getFileName());
        // Files play as recorded: no stretching to the tempo of the project.
        clip->setAutoTempo (false);
        clip->setAutoPitch (false);
        clip->setSyncType (te::Clip::syncAbsolute);
        found = e->clips.emplace (id, clip).first;
    }
    auto& clip = *found->second;
    if (clip.getTrack() != track)
        clip.moveTo (*track);
    clip.setPosition (position);
    clip.setMuted (mute);
    return true;
}

void gm_clip_shape (GMEngine* e, const char* id, float db, double fadeIn, double fadeOut)
{
    auto found = e->clips.find (id);
    if (found == e->clips.end())
        return;
    auto& clip = *found->second;
    clip.setGainDB (db);
    // Without the old ones, or it would shrink both to make them fit.
    clip.setFadeIn ({});
    clip.setFadeOut ({});
    clip.setFadeIn (te::TimeDuration::fromSeconds (fadeIn));
    clip.setFadeOut (te::TimeDuration::fromSeconds (fadeOut));
}

void gm_clip_remove (GMEngine* e, const char* id)
{
    if (auto found = e->clips.find (id); found != e->clips.end())
    {
        found->second->removeFromParent();
        e->clips.erase (found);
    }
    if (auto found = e->noteClips.find (id); found != e->noteClips.end())
    {
        found->second->removeFromParent();
        e->noteClips.erase (found);
    }
}

bool gm_notes_set (GMEngine* e, const char* id, const char* trackID, double start, double length, bool mute, const GMNote* notes, int count)
{
    auto* track = e->track (trackID);
    if (track == nullptr)
        return e->fail ({});
    const auto from = te::TimePosition::fromSeconds (jmax (0.0, start));
    const te::TimeRange range (from, te::TimeDuration::fromSeconds (length));
    auto& clip = e->noteClips[id];
    if (clip == nullptr)
        clip = track->insertMIDIClip (range, nullptr);
    if (clip == nullptr)
        return e->fail ({});
    if (clip->getTrack() != track)
        clip->moveTo (*track);
    clip->setPosition ({ range, {} });
    clip->setMuted (mute);
    auto& sequence = clip->getSequence();
    sequence.clear (nullptr);
    const auto& tempo = e->edit->tempoSequence;
    const auto beat = [&] (double time) { return tempo.toBeats (from + te::TimeDuration::fromSeconds (time)) - tempo.toBeats (from); };
    for (auto& note : Span (notes, (size_t) jmax (0, count)))
    {
        const double end = jmin (note.start + note.length, length);
        if (note.start < 0 || end <= note.start || ! isPositiveAndBelow (note.pitch, 128))
            continue;
        sequence.addNote (note.pitch, te::BeatPosition() + beat (note.start), beat (end) - beat (note.start), jlimit (1, 127, note.velocity), 0, nullptr);
    }
    return true;
}

bool gm_controls_set (GMEngine* e, const char* id, const GMControl* controls, int count)
{
    const auto found = e->noteClips.find (id);
    if (found == e->noteClips.end())
        return e->fail ({});
    auto& clip = *found->second;
    auto& sequence = clip.getSequence();
    for (int i = sequence.getNumControllerEvents(); --i >= 0;)
        sequence.removeControllerEvent (*sequence.getControllerEvent (i), nullptr);
    const auto from = clip.getPosition().getStart();
    const auto& tempo = e->edit->tempoSequence;
    for (auto& control : Span (controls, (size_t) jmax (0, count)))
    {
        const auto beat = te::BeatPosition() + (tempo.toBeats (from + te::TimeDuration::fromSeconds (jmax (0.0, control.time))) - tempo.toBeats (from));
        if (control.kind == GM_PITCH_WHEEL)
            sequence.addControllerEvent (beat, te::MidiControllerEvent::pitchWheelType, jlimit (0, 16383, control.value), nullptr);
        else if (isPositiveAndBelow (control.kind, 128))
            sequence.addControllerEvent (beat, control.kind, jlimit (0, 127, control.value) << 7, nullptr);
    }
    return true;
}

void gm_note_play (GMEngine* e, const char* id, int pitch, int velocity)
{
    auto* track = e->track (id);
    if (track == nullptr || ! isPositiveAndBelow (pitch, 128))
        return;
    e->edit->getTransport().ensureContextAllocated();
    track->injectLiveMidiMessage (noteMessage (pitch, velocity), {});
}

//==============================================================================
void gm_set_tempo (GMEngine* e, const GMTempo* tempos, int count)
{
    if (count < 1)
        return;
    auto& sequence = e->edit->tempoSequence;
    for (int i = sequence.getNumTempos(); --i > 0;)
        sequence.removeTempo (i, false);
    for (int i = sequence.getNumTimeSigs(); --i > 0;)
        sequence.removeTimeSig (i);
    const auto setSignature = [] (te::TimeSigSetting& signature, const GMTempo& tempo) {
        if (signature.numerator != tempo.beats || signature.denominator != tempo.unit)
        {
            signature.numerator = tempo.beats;
            signature.denominator = tempo.unit;
        }
    };
    setSignature (*sequence.getTimeSig (0), tempos[0]);
    // The curve 1 stays the same until the next tempo.
    constexpr float held = 1.0f;
    if (auto* tempo = sequence.getTempo (0); ! approximatelyEqual (tempo->getBpm(), tempos[0].bpm) || tempo->getCurve() < held)
        tempo->set (te::BeatPosition(), tempos[0].bpm, held, false);
    sequence.updateTempoData();
    // A beat is as long as the signature says.
    te::BeatPosition beat;
    for (int i = 1; i < count; ++i)
    {
        const auto &last = tempos[i - 1], &next = tempos[i];
        beat = beat + te::BeatDuration::fromBeats ((next.bar - last.bar) * last.beats);
        if (! approximatelyEqual (next.bpm, last.bpm))
            sequence.insertTempo (beat, next.bpm, held);
        if (next.beats != last.beats || next.unit != last.unit)
        {
            sequence.updateTempoData();
            setSignature (*sequence.insertTimeSig (beat), next);
        }
        sequence.updateTempoData();
    }
}

namespace
{
    std::atomic<float> clickVolume { 1.0f };
    /// For the signatures n/2 to n/16. The highest bit silences the other beats.
    std::atomic<uint32_t> clickGroups[4][33] {};

    std::atomic<uint32_t>* clicksOf (int beats, int unit)
    {
        const int row = unit == 2 ? 0 : unit == 4 ? 1 : unit == 8 ? 2 : unit == 16 ? 3 : -1;
        return row >= 0 && beats > 0 && beats <= 32 ? &clickGroups[row][beats] : nullptr;
    }
}

/// How loud a beat is, for click_groups.cmake. Less than 0 is the sound of the
/// first beat.
float gumusayClickLevel (int beat, int beats, int unit)
{
    const float volume = clickVolume;
    const auto* clicks = clicksOf (beats, unit);
    const uint32_t starts = clicks == nullptr ? 0 : clicks->load();
    if (beat <= 0 || (starts & 0x7fffffff) == 0)
        return volume;
    if (beat < 31 && (starts >> beat & 1) != 0)
        return -0.5f * volume;
    return (starts >> 31) != 0 ? 0 : 0.7f * volume;
}

void gm_metronome_volume (float volume) { clickVolume = juce::jlimit (0.0f, 1.0f, volume); }

void gm_metronome_groups (int beats, int unit, uint32_t starts, bool onlyGroups)
{
    if (auto* clicks = clicksOf (beats, unit))
        *clicks = (starts & 0x7fffffff) | (onlyGroups ? 0x80000000 : 0);
}

void gm_set_metronome (GMEngine* e, bool on, int countIn)
{
    e->edit->clickTrackEnabled = on;
    e->edit->setCountInMode (countIn <= 0 ? te::Edit::CountIn::none : countIn == 1 ? te::Edit::CountIn::oneBar : te::Edit::CountIn::twoBar);
}

void gm_set_loop (GMEngine* e, bool on, double start, double end)
{
    if (gm_is_recording (e))
        return;
    e->looping = on && end - start >= 0.1;
    auto& transport = e->edit->getTransport();
    if (e->looping)
        transport.setLoopRange ({ te::TimePosition::fromSeconds (start), te::TimePosition::fromSeconds (end) });
    transport.looping = e->looping;
}

//==============================================================================
void gm_play (GMEngine* e) { e->edit->getTransport().play (false); }

void gm_note_cents (GMEngine*, const double cents[12])
{
    for (size_t i = 0; i < 12; ++i)
        noteCents[i] = (float) jlimit (-100.0, 100.0, cents[i]);
}

/// A pedal that was down when the playing ended would keep every note that is
/// played afterwards.
static void letPedalsUp (GMEngine* e)
{
    for (auto& [id, track] : e->tracks)
    {
        track->injectLiveMidiMessage (MidiMessage::controllerEvent (1, 64, 0), {});
        track->injectLiveMidiMessage (MidiMessage::pitchWheel (1, 8192), {});
    }
}

void gm_stop (GMEngine* e)
{
    e->keyNotes.endHold();
    auto& transport = e->edit->getTransport();
    if (gm_is_recording (e) && transport.looping)
    {
        // Else the engine cuts the file into one for each round.
        auto* context = transport.getCurrentPlaybackContext();
        const auto position = context != nullptr ? context->getPosition() : transport.getPosition();
        transport.looping = false;
        transport.stop (false, false);
        transport.setPosition (position);
    }
    else
    {
        transport.stop (false, false);
    }
    transport.looping = e->looping;
    letPedalsUp (e);
}

bool gm_is_playing (GMEngine* e) { return e->edit->getTransport().isPlaying(); }
double gm_position (GMEngine* e) { return e->edit->getTransport().getPosition().inSeconds(); }

void gm_set_position (GMEngine* e, double position)
{
    e->edit->getTransport().setPosition (te::TimePosition::fromSeconds (jmax (0.0, position)));
}

//==============================================================================
bool gm_record (GMEngine* e, const char* folder)
{
    if (gm_is_recording (e))
        return e->fail ({});
    auto& behaviour = static_cast<Behaviour&> (e->engine.getEngineBehaviour());
    auto& ui = static_cast<UI&> (e->engine.getUIBehaviour());
    behaviour.recordings = File (String::fromUTF8 (folder));
    behaviour.recordings.createDirectory();
    ui.lastMessage = {};
    e->takes.clear();
    auto& transport = e->edit->getTransport();
    const auto range = transport.getLoopRange();
    // The engine does not do it with shorter ones.
    const bool rounds = e->looping && range.getLength().inSeconds() >= 2;
    if (rounds)
    {
        transport.stop (false, false);
        transport.setPosition (range.getStart());
    }
    transport.looping = false; // else there is no way to the count-in
    const bool ready = e->prepareToRecord();
    transport.looping = rounds;
    if (ready)
        transport.record (false);
    e->findTakes();
    if (! e->takes.empty())
        return true;
    if (! ready)
        ui.lastMessage = "The audio device does not run";
    transport.stop (true, false);
    transport.looping = e->looping;
    return e->fail (ui.lastMessage);
}

bool gm_is_recording (GMEngine* e) { return e->edit->getTransport().isRecording(); }

int gm_take_count (GMEngine* e)
{
    if (gm_is_recording (e))
        e->findTakes();
    return (int) e->takes.size();
}

/// The notes of a clip that a recording has made.
static GMEngine::Take takeOf (te::MidiClip& clip, const std::string& track)
{
    const auto range = clip.getEditTimeRange();
    GMEngine::Take take { track, {}, range.getStart().inSeconds(), range.getLength().inSeconds() };
    const auto& tempo = clip.edit.tempoSequence;
    // Where the notes are counted from.
    const auto origin = tempo.toBeats (range.getStart()) - clip.getOffsetInBeats();
    for (auto* note : clip.getSequence().getNotes())
    {
        const double start = (tempo.toTime (origin + toDuration (note->getStartBeat())) - range.getStart()).inSeconds();
        const double end = (tempo.toTime (origin + toDuration (note->getEndBeat())) - range.getStart()).inSeconds();
        // One that was held before the recording began, too.
        if (end > 0 && start < take.length)
            take.notes.push_back ({ jmax (0.0, start), end - jmax (0.0, start), note->getNoteNumber(), note->getVelocity() });
    }
    for (auto* control : clip.getSequence().getControllerEvents())
    {
        const double time = (tempo.toTime (origin + toDuration (control->getBeatPosition())) - range.getStart()).inSeconds();
        const bool wheel = control->getType() == te::MidiControllerEvent::pitchWheelType;
        if (time < take.length && (wheel || isPositiveAndBelow (control->getType(), 128)))
            take.controls.push_back ({ jmax (0.0, time), wheel ? GM_PITCH_WHEEL : control->getType(), control->getControllerValue() >> (wheel ? 0 : 7) });
    }
    return take;
}

const char* gm_take_message (GMEngine* e) { return e->text (static_cast<UI&> (e->engine.getUIBehaviour()).lastMessage); }

int gm_takes_finish (GMEngine* e)
{
    e->edit->getTransport().looping = e->looping;
    // The engine has made clips of them, which the app does not know.
    std::vector<te::Clip::Ptr> made;
    e->takes.clear();
    for (auto& [id, input] : e->inputs)
    {
        auto* track = e->track (id.c_str());
        if (track == nullptr)
            continue;
        for (auto* clip : track->getClips())
        {
            const auto known = std::any_of (e->clips.begin(), e->clips.end(), [clip] (auto& entry) { return entry.second.get() == clip; });
            if (auto* notes = dynamic_cast<te::MidiClip*> (clip);
                notes != nullptr && std::none_of (e->noteClips.begin(), e->noteClips.end(), [clip] (auto& entry) { return entry.second.get() == clip; }))
            {
                e->takes.push_back (takeOf (*notes, id));
                made.push_back (notes);
                continue;
            }
            auto* wave = dynamic_cast<te::WaveAudioClip*> (clip);
            if (known || wave == nullptr)
                continue;
            const auto file = wave->getSourceFileReference().getFile();
            const auto position = wave->getPosition();
            e->takes.push_back ({ id, file, position.getStart().inSeconds(),
                                  jmin (position.getLength().inSeconds(), gm_file_length (e, file.getFullPathName().toRawUTF8())) });
            made.push_back (wave);
        }
    }
    for (auto& clip : made)
        clip->removeFromParent();
    return (int) e->takes.size();
}

static const GMEngine::Take& takeAt (GMEngine* e, int index)
{
    static const GMEngine::Take none;
    return isPositiveAndBelow (index, (int) e->takes.size()) ? e->takes[(size_t) index] : none;
}

const char* gm_take_track (GMEngine* e, int index) { return e->text (String::fromUTF8 (takeAt (e, index).track.c_str())); }
const char* gm_take_file (GMEngine* e, int index) { return e->text (takeAt (e, index).file.getFullPathName()); }
double gm_take_start (GMEngine* e, int index) { return takeAt (e, index).start; }
double gm_take_length (GMEngine* e, int index) { return takeAt (e, index).length; }
int gm_take_notes (GMEngine* e, int index) { return (int) takeAt (e, index).notes.size(); }

GMNote gm_take_note (GMEngine* e, int index, int note)
{
    const auto& take = takeAt (e, index);
    return isPositiveAndBelow (note, (int) take.notes.size()) ? take.notes[(size_t) note] : GMNote();
}

int gm_take_controls (GMEngine* e, int index) { return (int) takeAt (e, index).controls.size(); }

GMControl gm_take_control (GMEngine* e, int index, int control)
{
    const auto& take = takeAt (e, index);
    return isPositiveAndBelow (control, (int) take.controls.size()) ? take.controls[(size_t) control] : GMControl();
}

/// For tests: what an arpeggio of eighths with three keys plays at 120 to the
/// minute, if the clock of the song comes at these times (seconds, bar and
/// quarter). Returns how many notes there were.
extern "C" int gm_test_arpeggio (const double* clocks, int count, double end, int* pitches, int most)
{
    std::atomic<int> found { 0 };
    KeyNotes keys { [&] (const MidiMessage& message) {
        if (message.isNoteOn() && found < most)
            pitches[found++] = message.getNoteNumber();
    } };
    const GMArpeggio up { GM_ARPEGGIO_UP, 0.5, false };
    keys.setArpeggio (&up);
    const double start = Time::getMillisecondCounterHiRes();
    const auto until = [start] (double seconds) { Thread::sleep (jmax (0, roundToInt (start + seconds * 1000 - Time::getMillisecondCounterHiRes()))); };
    for (int i = 0; i < count; ++i)
    {
        until (clocks[3 * i]);
        keys.setClock (true, (int) clocks[3 * i + 1], clocks[3 * i + 2], 4, 2);
        if (i == 0)
            for (const int key : { 60, 64, 67 })
                keys.play (MidiMessage::noteOn (1, key, (uint8) 100));
    }
    until (end);
    keys.setArpeggio (nullptr);
    return found;
}

/// Only for the test: the engine stops by itself, as when the disk is full.
extern "C" void gm_test_give_up (GMEngine* e) { te::TransportControl::stopAllTransports (e->engine, false, false); }

/// Only for the test: a pedal or a wheel of the keyboard moves.
extern "C" void gm_test_control (GMEngine* e, int kind, int value)
{
    const auto message = kind == GM_PITCH_WHEEL ? MidiMessage::pitchWheel (1, value) : MidiMessage::controllerEvent (1, kind, value);
    e->knobs.handleIncomingMidiMessage (message);
}

/// Only for the test, in an engine without a device: `frames` samples come in
/// on two channels, and what is played replaces them.
extern "C" void gm_test_process (GMEngine* e, float* left, float* right, int frames)
{
    // The timers of the engine do not run in the tests.
    if (e->keyClock.isTimerRunning())
        e->setKeyClock();
    float* channels[] { left, right };
    AudioBuffer<float> buffer (channels, 2, frames);
    // Input and output share the buffer here, unlike in a real device.
    e->inputMeter.audioDeviceIOCallbackWithContext (channels, 2, nullptr, 0, frames, {});
    MidiBuffer midi;
    e->engine.getDeviceManager().getHostedAudioDeviceInterface().processBlock (buffer, midi);
}

//==============================================================================
/// Compressed files are unpacked in the background before they can be played.
/// The engine's timers, which run on this thread, start that; a mix that
/// began earlier would wait for them for ever.
static bool waitUntilUnpacked (GMEngine* e, te::WaveAudioClip& clip)
{
    auto& files = e->engine.getAudioFileManager();
    clip.beginRenderingNewProxyIfNeeded();
    const auto playback = clip.getPlaybackFile();
    if (playback == clip.getAudioFile())
        return true;

    for (int idle = 0; ! playback.getFile().existsAsFile() || files.proxyGenerator.isProxyBeingGenerated (playback);)
    {
        idle = files.proxyGenerator.isProxyBeingGenerated (playback) ? 0 : idle + 1;
        if (idle > 250) // five seconds in which nothing happened
            return false;
       #if JUCE_MAC
        CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.02, false);
       #else
        Thread::sleep (20);
       #endif
    }
    files.forceFileUpdate (playback);
    return playback.isValid();
}

/// Cuts off the silence at the end of a WAV file, but nothing before `length`.
static bool endWithSound (const File& file, double length)
{
    WavAudioFormat format;
    std::unique_ptr<AudioFormatReader> reader (format.createReaderFor (file.createInputStream().release(), true));
    if (reader == nullptr)
        return false;
    constexpr float silence = 3e-5f; // -90 dB
    const auto shortest = jmin (reader->lengthInSamples, (int64) std::ceil (length * reader->sampleRate));
    auto end = reader->lengthInSamples;
    AudioBuffer<float> block ((int) reader->numChannels, 4096);
    while (end > shortest)
    {
        const int count = (int) jmin ((int64) block.getNumSamples(), end - shortest);
        if (! reader->read (&block, 0, count, end - count, true, true))
            return false;
        int heard = count;
        while (heard > 0 && block.getMagnitude (heard - 1, 1) <= silence)
            --heard;
        end -= count - heard;
        if (heard > 0)
            break;
    }
    if (end == reader->lengthInSamples)
        return true;

    TemporaryFile shorter (file);
    {
        std::unique_ptr<OutputStream> out = shorter.getFile().createOutputStream();
        if (out == nullptr)
            return false;
        const auto options = AudioFormatWriterOptions().withSampleRate (reader->sampleRate).withNumChannels ((int) reader->numChannels)
                                 .withBitsPerSample (32).withSampleFormat (AudioFormatWriterOptions::SampleFormat::floatingPoint);
        auto writer = format.createWriterFor (out, options);
        if (writer == nullptr || ! writer->writeFromAudioReader (*reader, 0, end))
            return false;
    }
    reader.reset();
    return shorter.overwriteTargetFileWithTemporary();
}

bool gm_export_wav (GMEngine* e, const char* path) { return gm_export_wav_while (e, path, nullptr, nullptr); }

bool gm_export_wav_while (GMEngine* e, const char* path, GMGoesOn goesOn, void* context)
{
    const File file (String::fromUTF8 (path));
    if (e->edit->getLength().inSeconds() <= 0.0)
        return e->fail ({});
    for (auto& [id, clip] : e->clips)
        if (! waitUntilUnpacked (e, *clip))
            return e->fail (clip->getName());

    // The highest sample rate of the files, so that none loses quality.
    double rate = 44100.0;
    for (auto& [id, clip] : e->clips)
        rate = jmax (rate, clip->getAudioFile().getSampleRate());

    // Into a temporary file first: a failed export keeps the old one.
    TemporaryFile temporary (file);
    te::Renderer::Parameters parameters (*e->edit);
    parameters.destFile = temporary.getFile();
    parameters.audioFormat = e->engine.getAudioFileFormatManager().getWavFormat();
    parameters.bitDepth = 32; // floating point
    parameters.sampleRateForAudio = rate;
    // Longer than the song, for what still sounds then, such as a reverb. The
    // engine could end it by itself, but would do so before a late echo.
    parameters.time = { te::TimePosition(), e->edit->getLength() + te::TimeDuration::fromSeconds (10) };
    parameters.tracksToDo = te::toBitSet (te::getAllTracks (*e->edit));
    parameters.useMasterPlugins = true;
    parameters.canRenderInMono = false;
    parameters.checkNodesForAudio = false;

    const te::Edit::ScopedRenderStatus status (*e->edit, true);
    te::TransportControl::stopAllTransports (e->engine, false, true);
    auto task = te::render_utils::createRenderTask (parameters, "Export", nullptr, nullptr);
    if (task == nullptr)
        return e->fail (file.getFileName());
    auto asked = Time::getMillisecondCounter();
    while (task->runJob() == ThreadPoolJob::jobNeedsRunningAgain)
    {
        if (goesOn == nullptr || Time::getMillisecondCounter() - asked < 50)
            continue;
        if (! goesOn (context, jlimit (0.0, 1.0, (double) task->getCurrentTaskProgress())))
            return e->fail ({});
        asked = Time::getMillisecondCounter(); // without the time that the question took
    }
    const auto message = task->errorMessage;
    task.reset(); // closes the file
    if (message.isNotEmpty() || ! temporary.getFile().existsAsFile())
        return e->fail (message);
    if (! endWithSound (temporary.getFile(), e->edit->getLength().inSeconds()))
        return e->fail (file.getFullPathName());
    return temporary.overwriteTargetFileWithTemporary() || e->fail (file.getFullPathName());
}

//==============================================================================
int gm_plugin_count (GMEngine* e) { return (int) e->installed.size(); }

const char* gm_plugin_name (GMEngine* e, int index)
{
    return e->text (isPositiveAndBelow (index, gm_plugin_count (e)) ? e->installed[(size_t) index].name : String());
}

const char* gm_plugin_maker (GMEngine* e, int index)
{
    return e->text (isPositiveAndBelow (index, gm_plugin_count (e)) ? e->installed[(size_t) index].maker : String());
}

const char* gm_plugin_identifier (GMEngine* e, int index)
{
    return e->text (isPositiveAndBelow (index, gm_plugin_count (e)) ? e->installed[(size_t) index].id : String());
}

bool gm_plugin_is_instrument (GMEngine* e, int index)
{
    return isPositiveAndBelow (index, gm_plugin_count (e)) && e->installed[(size_t) index].isInstrument;
}

void gm_plugins_scan (GMEngine* e, const char* program, const char* folder, bool again)
{
    auto* format = e->format ("VST3");
    if (e->pluginScan != nullptr || format == nullptr)
        return;
    const auto places = folder != nullptr ? FileSearchPath (String::fromUTF8 (folder)) : format->getDefaultLocationsToSearch();
    std::vector<PluginScan::Job> jobs;
    std::map<String, PluginFiles::Entry> known;
    for (auto& path : format->searchPathsForPlugins (places, true, false))
    {
        const auto version = PluginFiles::versionOf (File (path));
        const auto entry = e->pluginFiles.entries.find (path);
        if (entry != e->pluginFiles.entries.end() && entry->second.version == version && (entry->second.plugins || ! again))
            known.insert (*entry);
        else
            jobs.push_back ({ path, version, {} });
    }
    std::swap (e->pluginFiles.entries, known); // without those that are gone
    e->pluginScan = std::make_unique<PluginScan> (String::fromUTF8 (program), e->pluginFiles.file.getParentDirectory(), std::move (jobs));
}

int gm_plugins_left (GMEngine* e)
{
    if (e->pluginScan == nullptr)
        return 0;
    if (const int left = e->pluginScan->left; left > 0)
        return left;
    for (auto& job : e->pluginScan->jobs)
        e->pluginFiles.entries[job.file] = { job.version, std::move (job.plugins) };
    e->pluginScan.reset();
    e->pluginFiles.save();
    e->listPlugins();
    return 0;
}

int gm_plugins_failed (GMEngine* e)
{
    return (int) std::count_if (e->pluginFiles.entries.begin(), e->pluginFiles.entries.end(), [] (auto& entry) { return ! entry.second.plugins; });
}

const char* gm_plugin_failed (GMEngine* e, int index)
{
    for (auto& [path, entry] : e->pluginFiles.entries)
        if (! entry.plugins && index-- == 0)
            return e->text (path);
    return e->text ({});
}

bool gm_plugin_scan_file (const char* file, const char* result)
{
    // A crash is an answer here, not something to report to the user.
    for (int signal : { SIGSEGV, SIGBUS, SIGILL, SIGABRT, SIGFPE, SIGTRAP })
        std::signal (signal, [] (int) { _exit (1); });
    alarm (120); // should the app be gone

    ScopedJuceInitialiser_GUI juce;
    VST3PluginFormat format;
    OwnedArray<PluginDescription> found;
    format.findAllTypesForFile (found, String::fromUTF8 (file));
    std::vector<PluginDescription> plugins;
    for (auto* plugin : found)
        plugins.push_back (*plugin);
    return ! plugins.empty() && PluginFiles::write (plugins)->writeTo (File (String::fromUTF8 (result)));
}

/// The settings of a plug-in in the format of its kind.
static MemoryBlock presetOf (AudioPluginInstance& plugin)
{
    MemoryBlock data;
    if (auto* vst3 = plugin.getVST3Client())
        data = vst3->getPreset();
    else if (plugin.getAudioUnitClient() != nullptr)
        plugin.getStateInformation (data); // which is the file
    return data;
}

static void setPreset (AudioPluginInstance& plugin, const MemoryBlock& data)
{
    if (auto* vst3 = plugin.getVST3Client())
        vst3->setPreset (data);
    else if (plugin.getAudioUnitClient() != nullptr)
        plugin.setStateInformation (data.getData(), (int) data.getSize());
}

static const String presetPrefix = "preset:";

bool gm_effect_add (GMEngine* e, const char* id, const char* trackID, int index, const char* identifier, const char* state)
{
    const auto strip = e->strip (trackID);
    // Without a sound it is of no use, so it is not in the list.
    static GMEngine::Installed sampler { samplerID, "Sampler", "Gumusay", true };
    const auto found = std::find_if (e->installed.begin(), e->installed.end(),
                                     [&] (auto& p) { return p.id == String::fromUTF8 (identifier); });
    auto* plugin = found != e->installed.end() ? &*found : std::strcmp (identifier, samplerID) == 0 ? &sampler : nullptr;
    if (strip.plugins == nullptr || plugin == nullptr)
        return e->fail (String::fromUTF8 (identifier));

    const auto settings = String::fromUTF8 (state != nullptr ? state : "");
    const bool isGeneralMidi = plugin->id.startsWith ("GM:");
    auto tree = createEffect (plugin->id.toStdString());
    if (! tree.isValid())
        tree = plugin == &sampler ? createSampler() : createInstrument (plugin->id.toStdString());
    if (! tree.isValid()) // The others get their settings when they are there.
    {
        if (! plugin->description)
        {
            OwnedArray<PluginDescription> found;
            e->format ("AudioUnit")->findAllTypesForFile (found, isGeneralMidi ? e->macSynth : plugin->id);
            if (found.isEmpty())
                return e->fail (plugin->name);
            plugin->description = *found[0];
        }
        // Tracktion loads only plug-ins from this list.
        e->engine.getPluginManager().knownPluginList.addType (*plugin->description);
        tree = te::ExternalPlugin::create (e->engine, *plugin->description);
        if (settings.isNotEmpty() && ! settings.startsWith (presetPrefix))
            tree.setProperty (te::IDs::state, settings, nullptr);
    }
    auto loaded = e->edit->getPluginCache().createNewPlugin (tree);
    if (loaded == nullptr)
        return e->fail (plugin->name);

    // Never behind the volume, so that the fader works on the processed sound,
    // nor before what comes into a bus.
    const bool afterOther = strip.plugins->findFirstPluginOfType<te::AuxReturnPlugin>() != nullptr
                         || std::any_of (e->programs.begin(), e->programs.end(), [&] (auto& entry) { return strip.plugins->contains (entry.second.get()); });
    const int first = afterOther ? 1 : 0;
    strip.plugins->insertPlugin (loaded, jlimit (first, strip.plugins->indexOf (strip.volume), first + index), nullptr);
    if (auto* external = dynamic_cast<te::ExternalPlugin*> (loaded.get()); external != nullptr && external->getAudioPluginInstance() == nullptr)
    {
        const auto message = external->getLoadError();
        loaded->deleteFromParent();
        return e->fail (plugin->name + ": " + message);
    }
    if (auto* external = dynamic_cast<te::ExternalPlugin*> (loaded.get()); external != nullptr && settings.startsWith (presetPrefix))
    {
        MemoryOutputStream preset;
        // One that cannot be read leaves the plug-in as it is when new.
        if (Base64::convertFromBase64 (preset, settings.substring (presetPrefix.length())) && preset.getDataSize() > 0)
        {
            setPreset (*external->getAudioPluginInstance(), preset.getMemoryBlock());
            external->flushPluginStateToValueTree();
        }
    }
    e->plugins[id] = loaded;
    gm_effect_settings (e, id, state != nullptr ? state : "");
    if (isGeneralMidi)
    {
        const bool drums = plugin->id == "GM:drums";
        auto program = e->edit->getPluginCache().createNewPlugin (createProgram (drums ? drumChannel : 1, drums ? 0 : plugin->id.getTrailingIntValue()));
        strip.plugins->insertPlugin (program, strip.plugins->indexOf (loaded.get()), nullptr);
        e->programs[id] = program;
    }
    return true;
}

void gm_effect_follow (GMEngine* e, const char* id, const char* trackID)
{
    const auto found = e->plugins.find (id);
    if (found == e->plugins.end() || found->second == nullptr || ! follows (*found->second))
        return;
    auto& plugin = *found->second;
    auto* track = e->track (trackID);
    const auto source = track != nullptr ? track->itemID : te::EditItemID();
    if (plugin.getSidechainSourceID() == source)
        return;
    // Its own two channels, and then those of the other track.
    if (track != nullptr && plugin.getNumWires() == 0)
        for (int channel = 0; channel < 4; ++channel)
            plugin.makeConnection (channel, channel, nullptr);
    plugin.setSidechainSourceID (source);
}

void gm_effect_remove (GMEngine* e, const char* id)
{
    if (auto found = e->plugins.find (id); found != e->plugins.end())
    {
        std::erase_if (e->byHand, [&found] (auto& entry) { return entry.first->getPlugin() == found->second.get(); });
        found->second->deleteFromParent();
        e->plugins.erase (found);
        if (auto program = e->programs.find (id); program != e->programs.end())
        {
            program->second->deleteFromParent();
            e->programs.erase (program);
        }
    }
}

void gm_effect_enable (GMEngine* e, const char* id, bool on)
{
    if (auto* plugin = e->effect (id))
        plugin->setEnabled (on);
}

static void setSetting (GMEngine* e, Adjustable& own, int index, double value)
{
    auto& setting = own.settings()[(size_t) index];
    value = jlimit (setting.low, setting.high, value);
    auto& parameter = own.parameter (index);
    // The text is a little shorter than the value that it comes from.
    if (std::abs (setting.position (value) - setting.position (own.value (index, e->valueByHand (parameter)))) > 1e-5)
        e->setByHand (parameter, own.raw (index, value));
    own.adjusted (index, value);
}

const char* gm_effect_state (GMEngine* e, const char* id)
{
    auto* plugin = e->effect (id);
    if (plugin == nullptr)
        return e->text ({});
    if (auto* own = dynamic_cast<Adjustable*> (plugin))
    {
        StringArray values;
        for (int i = 0; i < (int) own->settings().size(); ++i)
        {
            auto& setting = own->settings()[(size_t) i];
            char text[64];
            double value = own->value (i, e->valueByHand (own->parameter (i)));
            // Nothing between two numbers of a slider is meant.
            if (std::abs (value) < 1e-5 * (setting.high - setting.low))
                value = 0;
            std::snprintf (text, sizeof (text), "%s=%.5g", setting.id, value);
            values.add (text);
        }
        return e->text (values.joinIntoString (";"));
    }
    plugin->flushPluginStateToValueTree();
    if (dynamic_cast<te::ExternalPlugin*> (plugin) != nullptr)
        return e->text (plugin->state[te::IDs::state].toString());
    auto settings = plugin->state.createCopy();
    settings.removeProperty (te::IDs::id, nullptr); // only for this session
    return e->text (settings.toXmlString (XmlElement::TextFormat().singleLine().withoutHeader()));
}

/// A part of a file, with short fades at its ends; empty if it cannot be read.
static std::pair<AudioBuffer<float>, double> readPart (GMEngine* e, const char* path, double start, double length)
{
    const File file (String::fromUTF8 (path));
    std::unique_ptr<AudioFormatReader> reader (e->engine.getAudioFileFormatManager().readFormatManager.createReaderFor (file));
    if (reader == nullptr || reader->sampleRate <= 0)
        return {};
    const auto first = jlimit ((int64) 0, reader->lengthInSamples, (int64) (start * reader->sampleRate));
    const auto count = (int) jlimit ((int64) 0, reader->lengthInSamples - first, (int64) (jmin (length, 60.0) * reader->sampleRate));
    if (count < 8)
        return {};
    AudioBuffer<float> part (jmin (2, (int) reader->numChannels), count);
    if (! reader->read (&part, 0, count, first, true, true))
        return {};
    const int fade = jmin (count / 4, (int) (0.003 * reader->sampleRate));
    if (start > 0)
        part.applyGainRamp (0, fade / 3, 0.0f, 1.0f);
    part.applyGainRamp (count - fade, fade, 1.0f, 0.0f);
    return { std::move (part), reader->sampleRate };
}

bool gm_effect_sample (GMEngine* e, const char* effect, const char* file, double start, double length, const double* pads, int padCount)
{
    auto* instrument = dynamic_cast<Sampler*> (e->effect (effect));
    auto [part, rate] = readPart (e, file, start, length);
    if (instrument == nullptr || part.getNumSamples() == 0)
        return e->fail (String::fromUTF8 (file));
    std::vector<int> places;
    for (int i = 0; i < jmin (padCount, mostPads); ++i)
        if (const int place = roundToInt (pads[i] * rate); place >= 0 && place < part.getNumSamples() && (places.empty() || place > places.back()))
            places.push_back (place);
    instrument->setSound (std::move (part), rate, std::move (places));
    return true;
}

int gm_file_hits (GMEngine* e, const char* file, double start, double length, double hits[64])
{
    const auto [part, rate] = readPart (e, file, start, length);
    if (part.getNumSamples() == 0)
        return 0;
    const auto found = hitsOf (part, rate, mostPads);
    std::copy (found.begin(), found.end(), hits);
    return (int) found.size();
}

double gm_file_pitch (GMEngine* e, const char* file, double start, double length)
{
    const auto [part, rate] = readPart (e, file, start, length);
    return part.getNumSamples() > 0 ? pitchOf (part, rate) : 0.0;
}

void gm_effect_settings (GMEngine* e, const char* id, const char* state)
{
    auto* own = dynamic_cast<Adjustable*> (e->effect (id));
    if (own == nullptr)
        return;
    const auto text = String::fromUTF8 (state);
    std::map<String, double> values;
    // Up to version 0.20 the instruments had XML.
    if (const auto old = ValueTree::fromXml (text); old.isValid())
        for (auto& setting : own->settings())
        {
            const int index = (int) (&setting - own->settings().data());
            if (old.hasProperty (setting.id))
                values[setting.id] = own->value (index, (float) old[setting.id]);
        }
    else
        for (auto& entry : StringArray::fromTokens (text, ";", {}))
            if (entry.containsChar ('='))
                values[entry.upToFirstOccurrenceOf ("=", false, false).trim()] = entry.fromFirstOccurrenceOf ("=", false, false).getDoubleValue();
    for (int i = 0; i < (int) own->settings().size(); ++i)
    {
        auto& setting = own->settings()[(size_t) i];
        const auto found = values.find (setting.id);
        setSetting (e, *own, i, found != values.end() && std::isfinite (found->second) ? found->second : own->normal (i));
    }
}

bool gm_effect_response (GMEngine* e, const char* id, const double* frequencies, double* decibels, int count)
{
    auto* effect = dynamic_cast<EffectPlugin*> (e->effect (id));
    for (int i = 0; i < count; ++i)
        if (effect == nullptr || ! effect->response (frequencies[i], decibels[i]))
            return false;
    return true;
}

float gm_effect_reduction (GMEngine* e, const char* id)
{
    auto* effect = dynamic_cast<EffectPlugin*> (e->effect (id));
    return effect != nullptr ? effect->reduction() : 0.0f;
}

const char* gm_effect_preset (GMEngine* e, const char* id)
{
    auto* external = dynamic_cast<te::ExternalPlugin*> (e->effect (id));
    auto* instance = external != nullptr ? external->getAudioPluginInstance() : nullptr;
    if (instance == nullptr)
        return e->text ({});
    const auto preset = presetOf (*instance);
    return e->text (Base64::toBase64 (preset.getData(), preset.getSize()));
}

static te::AutomatableParameter* parameterAt (GMEngine* e, const char* effect, int index)
{
    auto* plugin = e->effect (effect);
    return plugin != nullptr && isPositiveAndBelow (index, plugin->getNumAutomatableParameters())
             ? plugin->getAutomatableParameter (index).get() : nullptr;
}

int gm_parameter_count (GMEngine* e, const char* effect)
{
    auto* plugin = e->effect (effect);
    return plugin != nullptr ? plugin->getNumAutomatableParameters() : 0;
}

const char* gm_parameter_id (GMEngine* e, const char* effect, int index)
{
    auto* parameter = parameterAt (e, effect, index);
    return e->text (parameter != nullptr ? parameter->paramID : String());
}

const char* gm_parameter_name (GMEngine* e, const char* effect, int index)
{
    auto* parameter = parameterAt (e, effect, index);
    return e->text (parameter != nullptr ? parameter->getParameterName() : String());
}

float gm_parameter_value (GMEngine* e, const char* effect, int index)
{
    auto* parameter = parameterAt (e, effect, index);
    return parameter != nullptr ? parameter->valueRange.convertTo0to1 (parameter->getCurrentValue()) : 0.0f;
}

const char* gm_parameter_text (GMEngine* e, const char* effect, int index)
{
    auto* parameter = parameterAt (e, effect, index);
    return e->text (parameter != nullptr ? parameter->getCurrentValueAsStringWithLabel() : String());
}

void gm_parameter_set (GMEngine* e, const char* effect, int index, float value)
{
    if (auto* parameter = parameterAt (e, effect, index))
        e->setByHand (*parameter, parameter->valueRange.convertFrom0to1 (jlimit (0.0f, 1.0f, value)));
}

//==============================================================================
static Adjustable* ownSetting (GMEngine* e, const char* effect, int index)
{
    auto* own = dynamic_cast<Adjustable*> (e->effect (effect));
    return own != nullptr && isPositiveAndBelow (index, (int) own->settings().size()) ? own : nullptr;
}

int gm_setting_count (GMEngine* e, const char* effect)
{
    auto* own = dynamic_cast<Adjustable*> (e->effect (effect));
    return own != nullptr ? (int) own->settings().size() : 0;
}

const char* gm_setting_id (GMEngine* e, const char* effect, int index)
{
    auto* own = ownSetting (e, effect, index);
    return e->text (own != nullptr ? own->settings()[(size_t) index].id : "");
}

float gm_setting_value (GMEngine* e, const char* effect, int index)
{
    auto* own = ownSetting (e, effect, index);
    return own != nullptr ? (float) own->settings()[(size_t) index].position (own->value (index, own->parameter (index).getCurrentValue())) : 0.0f;
}

float gm_setting_normal (GMEngine* e, const char* effect, int index)
{
    auto* own = ownSetting (e, effect, index);
    return own != nullptr ? (float) own->settings()[(size_t) index].position (own->normal (index)) : 0.0f;
}

const char* gm_setting_text (GMEngine* e, const char* effect, int index, float value)
{
    auto* own = ownSetting (e, effect, index);
    if (own == nullptr)
        return e->text ({});
    auto& setting = own->settings()[(size_t) index];
    return e->text (setting.text (setting.value (value)));
}

int gm_setting_choices (GMEngine* e, const char* effect, int index)
{
    auto* own = ownSetting (e, effect, index);
    return own != nullptr ? own->settings()[(size_t) index].choices() : 0;
}

void gm_setting_set (GMEngine* e, const char* effect, int index, float value)
{
    if (auto* own = ownSetting (e, effect, index))
        setSetting (e, *own, index, own->settings()[(size_t) index].value (value));
}

//==============================================================================
bool gm_automation_set (GMEngine* e, const char* track, const char* effect, const char* name, const double* times, const float* values, int count)
{
    te::AutomatableParameter::Ptr parameter;
    Adjustable* own = nullptr;
    int setting = 0;
    if (*effect != 0)
    {
        if (auto* plugin = e->effect (effect))
        {
            parameter = plugin->getAutomatableParameterByID (String::fromUTF8 (name));
            own = dynamic_cast<Adjustable*> (plugin);
        }
        while (own != nullptr && &own->parameter (setting) != parameter.get())
            if (++setting == (int) own->settings().size())
                own = nullptr;
    }
    else if (auto* volume = e->strip (track).volume)
    {
        parameter = std::strcmp (name, "volume") == 0 ? volume->volParam : std::strcmp (name, "pan") == 0 ? volume->panParam : nullptr;
    }
    if (parameter == nullptr)
        return e->fail (String::fromUTF8 (name));

    auto& curve = parameter->getCurve();
    if (count > 0 && curve.getNumPoints() == 0)
        e->byHand[parameter] = own != nullptr ? own->raw (setting, own->value (setting, parameter->getCurrentValue())) : parameter->getCurrentValue();
    curve.clear (nullptr);
    const auto range = parameter->getValueRange();
    for (int i = 0; i < count; ++i)
        curve.addPoint (te::TimePosition::fromSeconds (jmax (0.0, times[i])),
                        range.getStart() + jlimit (0.0f, 1.0f, values[i]) * range.getLength(), 0.0f, nullptr);
    parameter->updateStream();
    // A part of an instrument that is off by hand has to be on for its curve.
    if (own != nullptr)
        own->adjusted (setting, own->value (setting, e->valueByHand (*parameter)));
    if (count > 0)
        parameter->updateToFollowCurve (e->edit->getTransport().getPosition()); // also while it is stopped
    else if (auto before = e->byHand.extract (parameter))
        parameter->setParameter (before.mapped(), sendNotification);
    return true;
}

bool gm_effect_show (GMEngine* e, const char* id)
{
    auto* plugin = dynamic_cast<te::ExternalPlugin*> (e->effect (id));
    if (plugin != nullptr)
        plugin->showWindowExplicitly();
    return plugin != nullptr;
}
