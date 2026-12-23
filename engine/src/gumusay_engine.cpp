// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "gumusay_engine.h"

#include <juce_audio_utils/juce_audio_utils.h>
#include <tracktion_engine/tracktion_engine.h>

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
};

constexpr float silence = -100.0f;

} // namespace

struct GMEngine
{
    GMEngine (const File& folder, bool openDevice)
        : engine (std::make_unique<Storage> (folder), std::make_unique<UI>(), std::make_unique<Behaviour>())
    {
        auto& devices = engine.getDeviceManager();
        if (openDevice)
        {
            devices.initialise (0, 2);
            // Nothing uses MIDI yet, and the first scan for MIDI devices, four
            // seconds after the start, would stop the playback.
            devices.setMidiDeviceScanIntervalSeconds (0);
            // Until its preparation has run, the device plays nothing.
            devices.dispatchPendingUpdates();
        }
        else
        {
            auto& hosted = devices.getHostedAudioDeviceInterface();
            hosted.initialise ({ .sampleRate = 48000.0, .blockSize = 512, .inputChannels = 0, .outputChannels = 2 });
            hosted.prepareToPlay (48000.0, 512);
        }

        edit = te::Edit::createEdit ({ .engine = engine,
                                       .editState = te::createEmptyEdit (engine),
                                       .editProjectItemID = te::ProjectItemID::createNewID (te::ProjectID (0)),
                                       .numAudioTracks = 0,
                                       .defaultMasterVolumedB = 0.0f });

        for (auto* format : engine.getPluginManager().pluginFormatManager.getFormats())
            if (format->getName() == "AudioUnit")
                for (auto& id : format->searchPathsForPlugins ({}, true, false))
                    if (id.startsWith ("AudioUnit:Effects/"))
                        effects.push_back ({ format, id, format->getNameOfPluginFromIdentifier (id) });

        std::sort (effects.begin(), effects.end(),
                   [] (auto& a, auto& b) { return a.name.compareNatural (b.name) < 0; });
    }

    ~GMEngine()
    {
        edit->getTransport().stop (false, true);
        meters.clear();
        edit.reset();
    }

    te::AudioTrack* track (int index) const
    {
        return te::getAudioTracks (*edit)[index];
    }

    te::WaveAudioClip* clip (int index) const
    {
        if (auto* t = track (index))
            for (auto* c : t->getClips())
                if (auto* wave = dynamic_cast<te::WaveAudioClip*> (c))
                    return wave;
        return {};
    }

    /// The effects the user added: not the volume and the meter of the track.
    std::vector<te::ExternalPlugin*> trackEffects (int index) const
    {
        std::vector<te::ExternalPlugin*> result;
        if (auto* t = track (index))
            for (auto* plugin : t->pluginList)
                if (auto* external = dynamic_cast<te::ExternalPlugin*> (plugin))
                    result.push_back (external);
        return result;
    }

    te::ExternalPlugin* trackEffect (int index, int effect) const
    {
        auto all = trackEffects (index);
        return isPositiveAndBelow (effect, (int) all.size()) ? all[(size_t) effect] : nullptr;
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

    struct Effect
    {
        AudioPluginFormat* format;
        String id, name;
    };

    ScopedJuceInitialiser_GUI juce;
    te::Engine engine;
    std::unique_ptr<te::Edit> edit;
    std::map<te::EditItemID, std::unique_ptr<Meter>> meters;
    std::vector<Effect> effects;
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

const char* gm_device_name (GMEngine* e)
{
    auto* device = e->engine.getDeviceManager().deviceManager.getCurrentAudioDevice();
    return e->text (device != nullptr ? device->getName() : String());
}

//==============================================================================
int gm_track_count (GMEngine* e) { return te::getAudioTracks (*e->edit).size(); }

int gm_track_add (GMEngine* e, const char* path, double start, int below)
{
    const File file (String::fromUTF8 (path));
    const te::AudioFile audio (e->engine, file);
    if (! audio.isValid() || audio.getLength() <= 0.0)
    {
        e->fail (file.getFileName());
        return -1;
    }

    const auto name = file.getFileNameWithoutExtension();
    auto* above = e->track (below);
    auto track = e->edit->insertNewAudioTrack (above != nullptr ? te::TrackInsertPoint (*above, false)
                                                                : te::TrackInsertPoint::getEndOfTracks (*e->edit),
                                               nullptr);
    if (track == nullptr)
    {
        e->fail (name);
        return -1;
    }
    track->setName (name);

    const auto from = te::TimePosition::fromSeconds (jmax (0.0, start));
    const auto length = te::TimeDuration::fromSeconds (audio.getLength());
    auto clip = track->insertWaveClip (name, file, { { from, length }, {} }, false);
    if (clip == nullptr)
    {
        e->edit->deleteTrack (track.get());
        e->fail (name);
        return -1;
    }
    // Files play as recorded: no stretching to the tempo of the project.
    clip->setAutoTempo (false);
    clip->setAutoPitch (false);
    return te::getAudioTracks (*e->edit).indexOf (track.get());
}

bool gm_track_remove (GMEngine* e, int index)
{
    auto* track = e->track (index);
    if (track == nullptr)
        return false;
    e->meters.erase (track->itemID);
    e->edit->deleteTrack (track);
    return true;
}

const char* gm_track_name (GMEngine* e, int index)
{
    auto* track = e->track (index);
    return e->text (track != nullptr ? track->getName() : String());
}

void gm_track_set_name (GMEngine* e, int index, const char* name)
{
    if (auto* track = e->track (index))
        track->setName (String::fromUTF8 (name));
}

const char* gm_track_file (GMEngine* e, int index)
{
    auto* clip = e->clip (index);
    return e->text (clip != nullptr ? clip->getOriginalFile().getFullPathName() : String());
}

double gm_track_start (GMEngine* e, int index)
{
    auto* clip = e->clip (index);
    return clip != nullptr ? clip->getPosition().getStart().inSeconds() : 0.0;
}

void gm_track_set_start (GMEngine* e, int index, double start)
{
    if (auto* clip = e->clip (index))
        clip->setStart (te::TimePosition::fromSeconds (jmax (0.0, start)), false, true);
}

double gm_track_length (GMEngine* e, int index)
{
    auto* clip = e->clip (index);
    return clip != nullptr ? clip->getPosition().getLength().inSeconds() : 0.0;
}

float gm_track_volume (GMEngine* e, int index)
{
    auto* track = e->track (index);
    return track != nullptr ? track->getVolumePlugin()->getVolumeDb() : silence;
}

void gm_track_set_volume (GMEngine* e, int index, float db)
{
    if (auto* track = e->track (index))
        track->getVolumePlugin()->setVolumeDb (db);
}

float gm_track_pan (GMEngine* e, int index)
{
    auto* track = e->track (index);
    return track != nullptr ? track->getVolumePlugin()->getPan() : 0.0f;
}

void gm_track_set_pan (GMEngine* e, int index, float pan)
{
    if (auto* track = e->track (index))
        track->getVolumePlugin()->setPan (jlimit (-1.0f, 1.0f, pan));
}

bool gm_track_mute (GMEngine* e, int index)
{
    auto* track = e->track (index);
    return track != nullptr && track->isMuted (false);
}

void gm_track_set_mute (GMEngine* e, int index, bool mute)
{
    if (auto* track = e->track (index))
        track->setMute (mute);
}

bool gm_track_solo (GMEngine* e, int index)
{
    auto* track = e->track (index);
    return track != nullptr && track->isSolo (false);
}

void gm_track_set_solo (GMEngine* e, int index, bool solo)
{
    if (auto* track = e->track (index))
        track->setSolo (solo);
}

float gm_track_level (GMEngine* e, int index)
{
    auto* track = e->track (index);
    auto* plugin = track != nullptr ? track->getLevelMeterPlugin() : nullptr;
    if (plugin == nullptr)
        return silence;
    auto& meter = e->meters[track->itemID];
    if (meter == nullptr || meter->plugin.get() != plugin)
        meter = std::make_unique<GMEngine::Meter> (*plugin);
    float level = silence;
    for (int channel = 0; channel < meter->client.getNumChannelsUsed(); ++channel)
        level = jmax (level, meter->client.getAndClearAudioLevel (channel).dB);
    return level;
}

//==============================================================================
void gm_play (GMEngine* e) { e->edit->getTransport().play (false); }
void gm_stop (GMEngine* e) { e->edit->getTransport().stop (false, false); }
bool gm_is_playing (GMEngine* e) { return e->edit->getTransport().isPlaying(); }
double gm_position (GMEngine* e) { return e->edit->getTransport().getPosition().inSeconds(); }
double gm_length (GMEngine* e) { return e->edit->getLength().inSeconds(); }

void gm_set_position (GMEngine* e, double position)
{
    e->edit->getTransport().setPosition (te::TimePosition::fromSeconds (jmax (0.0, position)));
}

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

bool gm_export_wav (GMEngine* e, const char* path)
{
    const File file (String::fromUTF8 (path));
    if (gm_length (e) <= 0.0)
        return e->fail ({});
    for (int i = 0; i < gm_track_count (e); ++i)
        if (auto* clip = e->clip (i); clip != nullptr && ! waitUntilUnpacked (e, *clip))
            return e->fail (clip->getName());

    // The highest sample rate of the files, so that none loses quality.
    double rate = 44100.0;
    for (int i = 0; i < gm_track_count (e); ++i)
        if (auto* clip = e->clip (i))
            rate = jmax (rate, clip->getAudioFile().getSampleRate());

    // Into a temporary file first: a failed export keeps the old one.
    TemporaryFile temporary (file);
    te::Renderer::Parameters parameters (*e->edit);
    parameters.destFile = temporary.getFile();
    parameters.audioFormat = e->engine.getAudioFileFormatManager().getWavFormat();
    parameters.bitDepth = 24;
    parameters.sampleRateForAudio = rate;
    parameters.time = { te::TimePosition(), e->edit->getLength() };
    parameters.tracksToDo = te::toBitSet (te::getAllTracks (*e->edit));
    parameters.useMasterPlugins = true;
    parameters.canRenderInMono = false;
    parameters.checkNodesForAudio = false;

    const te::Edit::ScopedRenderStatus status (*e->edit, true);
    te::TransportControl::stopAllTransports (e->engine, false, true);
    auto task = te::render_utils::createRenderTask (parameters, "Export", nullptr, nullptr);
    if (task == nullptr)
        return e->fail (file.getFileName());
    while (task->runJob() == ThreadPoolJob::jobNeedsRunningAgain) {}
    const auto message = task->errorMessage;
    task.reset(); // closes the file
    if (message.isNotEmpty() || ! temporary.getFile().existsAsFile())
        return e->fail (message);
    return temporary.overwriteTargetFileWithTemporary() || e->fail (file.getFullPathName());
}

//==============================================================================
int gm_effect_count (GMEngine* e) { return (int) e->effects.size(); }

const char* gm_effect_name (GMEngine* e, int index)
{
    return e->text (isPositiveAndBelow (index, (int) e->effects.size()) ? e->effects[(size_t) index].name : String());
}

bool gm_track_add_effect (GMEngine* e, int index, int effect)
{
    auto* track = e->track (index);
    if (track == nullptr || ! isPositiveAndBelow (effect, (int) e->effects.size()))
        return e->fail ({});
    auto& [format, id, name] = e->effects[(size_t) effect];

    OwnedArray<PluginDescription> found;
    format->findAllTypesForFile (found, id);
    if (found.isEmpty())
        return e->fail (name);
    // Tracktion loads only plug-ins from this list.
    e->engine.getPluginManager().knownPluginList.addType (*found[0]);
    auto plugin = e->edit->getPluginCache().createNewPlugin (te::ExternalPlugin::xmlTypeName, *found[0]);
    auto* external = dynamic_cast<te::ExternalPlugin*> (plugin.get());
    if (external == nullptr)
        return e->fail (name);

    // Before the volume, so that the fader works on the processed sound.
    track->pluginList.insertPlugin (plugin, track->pluginList.indexOf (track->getVolumePlugin()), nullptr);
    if (external->getAudioPluginInstance() == nullptr)
    {
        const auto message = external->getLoadError();
        plugin->deleteFromParent();
        return e->fail (name + ": " + message);
    }
    return true;
}

int gm_track_effect_count (GMEngine* e, int index) { return (int) e->trackEffects (index).size(); }

const char* gm_track_effect_name (GMEngine* e, int index, int effect)
{
    auto* plugin = e->trackEffect (index, effect);
    return e->text (plugin != nullptr ? plugin->getName() : String());
}

bool gm_track_remove_effect (GMEngine* e, int index, int effect)
{
    auto* plugin = e->trackEffect (index, effect);
    if (plugin == nullptr)
        return false;
    plugin->deleteFromParent();
    return true;
}

void gm_track_show_effect (GMEngine* e, int index, int effect)
{
    if (auto* plugin = e->trackEffect (index, effect))
        plugin->showWindowExplicitly();
}
