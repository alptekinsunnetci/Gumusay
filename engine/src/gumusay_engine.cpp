// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "gumusay_engine.h"

#include <juce_audio_utils/juce_audio_utils.h>
#include <tracktion_engine/tracktion_engine.h>

#include <map>
#include <string>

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
                                       .numUndoLevelsToStore = 1, // undo is up to the project
                                       .numAudioTracks = 0,
                                       .defaultMasterVolumedB = 0.0f });

        for (auto* format : engine.getPluginManager().pluginFormatManager.getFormats())
            if (format->getName() == "AudioUnit")
                for (auto& id : format->searchPathsForPlugins ({}, true, false))
                    if (id.startsWith ("AudioUnit:Effects/"))
                        installed.push_back ({ format, id, format->getNameOfPluginFromIdentifier (id) });

        std::sort (installed.begin(), installed.end(),
                   [] (auto& a, auto& b) { return a.name.compareNatural (b.name) < 0; });
    }

    ~GMEngine()
    {
        edit->getTransport().stop (false, true);
        meters.clear();
        plugins.clear();
        clips.clear();
        tracks.clear();
        edit.reset();
    }

    te::AudioTrack* track (const char* id) const
    {
        auto found = tracks.find (id);
        return found != tracks.end() ? found->second.get() : nullptr;
    }

    te::ExternalPlugin* effect (const char* id) const
    {
        auto found = plugins.find (id);
        return found != plugins.end() ? dynamic_cast<te::ExternalPlugin*> (found->second.get()) : nullptr;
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

    struct Installed
    {
        AudioPluginFormat* format;
        String id, name;
    };

    ScopedJuceInitialiser_GUI juce;
    te::Engine engine;
    std::unique_ptr<te::Edit> edit;
    // By the names the app gave them.
    std::map<std::string, te::AudioTrack::Ptr> tracks;
    std::map<std::string, te::WaveAudioClip::Ptr> clips;
    std::map<std::string, te::Plugin::Ptr> plugins;
    std::map<std::string, std::unique_ptr<Meter>> meters;
    std::vector<Installed> installed;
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
    std::erase_if (e->plugins, [track] (auto& entry) { return entry.second->getOwnerTrack() == track; });
    e->meters.erase (id);
    e->edit->deleteTrack (track);
    e->tracks.erase (id);
}

void gm_track_set (GMEngine* e, const char* id, float db, float pan, bool mute, bool solo)
{
    if (auto* track = e->track (id))
    {
        track->getVolumePlugin()->setVolumeDb (db);
        track->getVolumePlugin()->setPan (jlimit (-1.0f, 1.0f, pan));
        track->setMute (mute);
        track->setSolo (solo);
    }
}

float gm_track_level (GMEngine* e, const char* id)
{
    auto* track = e->track (id);
    auto* plugin = track != nullptr ? track->getLevelMeterPlugin() : nullptr;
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
        found = e->clips.emplace (id, clip).first;
    }
    auto& clip = *found->second;
    if (clip.getTrack() != track)
        clip.moveTo (*track);
    clip.setPosition (position);
    clip.setMuted (mute);
    return true;
}

void gm_clip_remove (GMEngine* e, const char* id)
{
    if (auto found = e->clips.find (id); found != e->clips.end())
    {
        found->second->removeFromParent();
        e->clips.erase (found);
    }
}

//==============================================================================
void gm_play (GMEngine* e) { e->edit->getTransport().play (false); }
void gm_stop (GMEngine* e) { e->edit->getTransport().stop (false, false); }
bool gm_is_playing (GMEngine* e) { return e->edit->getTransport().isPlaying(); }
double gm_position (GMEngine* e) { return e->edit->getTransport().getPosition().inSeconds(); }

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
int gm_plugin_count (GMEngine* e) { return (int) e->installed.size(); }

const char* gm_plugin_name (GMEngine* e, int index)
{
    return e->text (isPositiveAndBelow (index, gm_plugin_count (e)) ? e->installed[(size_t) index].name : String());
}

const char* gm_plugin_identifier (GMEngine* e, int index)
{
    return e->text (isPositiveAndBelow (index, gm_plugin_count (e)) ? e->installed[(size_t) index].id : String());
}

bool gm_effect_add (GMEngine* e, const char* id, const char* trackID, int index, const char* identifier, const char* state)
{
    auto* track = e->track (trackID);
    const auto plugin = std::find_if (e->installed.begin(), e->installed.end(),
                                      [&] (auto& p) { return p.id == String::fromUTF8 (identifier); });
    if (track == nullptr || plugin == e->installed.end())
        return e->fail (String::fromUTF8 (identifier));

    OwnedArray<PluginDescription> found;
    plugin->format->findAllTypesForFile (found, plugin->id);
    if (found.isEmpty())
        return e->fail (plugin->name);
    // Tracktion loads only plug-ins from this list.
    e->engine.getPluginManager().knownPluginList.addType (*found[0]);
    auto tree = te::ExternalPlugin::create (e->engine, *found[0]);
    if (state != nullptr && *state != 0)
        tree.setProperty (te::IDs::state, String::fromUTF8 (state), nullptr);
    auto loaded = e->edit->getPluginCache().createNewPlugin (tree);
    auto* external = dynamic_cast<te::ExternalPlugin*> (loaded.get());
    if (external == nullptr)
        return e->fail (plugin->name);

    // Never behind the volume, so that the fader works on the processed sound.
    const int volume = track->pluginList.indexOf (track->getVolumePlugin());
    track->pluginList.insertPlugin (loaded, jlimit (0, volume, index), nullptr);
    if (external->getAudioPluginInstance() == nullptr)
    {
        const auto message = external->getLoadError();
        loaded->deleteFromParent();
        return e->fail (plugin->name + ": " + message);
    }
    e->plugins[id] = loaded;
    return true;
}

void gm_effect_remove (GMEngine* e, const char* id)
{
    if (auto found = e->plugins.find (id); found != e->plugins.end())
    {
        found->second->deleteFromParent();
        e->plugins.erase (found);
    }
}

const char* gm_effect_state (GMEngine* e, const char* id)
{
    auto* plugin = e->effect (id);
    if (plugin == nullptr)
        return e->text ({});
    plugin->flushPluginStateToValueTree();
    return e->text (plugin->state[te::IDs::state].toString());
}

void gm_effect_show (GMEngine* e, const char* id)
{
    if (auto* plugin = e->effect (id))
        plugin->showWindowExplicitly();
}
