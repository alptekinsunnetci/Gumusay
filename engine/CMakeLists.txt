# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# The audio engine as one static library: Tracktion Engine and JUCE behind
# the C interface in include/gumusay_engine.h. scripts/build.sh builds it for
# the app. It also builds on Linux, for working on it without a Mac.

cmake_minimum_required(VERSION 3.24)
project(GumusayEngine LANGUAGES C CXX)
if(APPLE)
    enable_language(OBJC OBJCXX)
endif()

# Fixed commits. The release tags of Tracktion Engine are older than the
# current macOS SDK; its submodule names the JUCE commit it was tested with.
set(TRACKTION_COMMIT f222a3b23ccf4d3ffd4abe1c5eea9ae5e75b76d2)
set(JUCE_COMMIT f01dd340875e9858201327f703ea0ecea26a1623)

include(FetchContent)
FetchContent_Declare(juce
    URL https://github.com/juce-framework/JUCE/archive/${JUCE_COMMIT}.tar.gz
    EXCLUDE_FROM_ALL)
FetchContent_Declare(tracktion
    URL https://github.com/Tracktion/tracktion_engine/archive/${TRACKTION_COMMIT}.tar.gz
    SOURCE_SUBDIR modules # without the examples and the JUCE submodule
    EXCLUDE_FROM_ALL)
FetchContent_MakeAvailable(juce tracktion)
include(click_groups.cmake)
include(safe_files.cmake)
include(whole_takes.cmake)

add_library(GumusayEngine STATIC src/gumusay_engine.cpp src/effects.cpp src/instruments.cpp src/sampler.cpp src/stretch.cpp src/listener.cpp src/note_tuning.cpp src/audio_unit_maker.cpp)
target_include_directories(GumusayEngine PUBLIC include)
target_compile_features(GumusayEngine PUBLIC cxx_std_20)
set_target_properties(GumusayEngine PROPERTIES CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON)
target_compile_definitions(GumusayEngine PRIVATE
    JUCE_STANDALONE_APPLICATION=1
    JUCE_USE_CURL=0
    JUCE_WEB_BROWSER=0
    JUCE_PLUGINHOST_AU=1
    JUCE_PLUGINHOST_VST3=1
    JUCE_MODAL_LOOPS_PERMITTED=0
    TRACKTION_LOG_DEVICES=0)
target_link_libraries(GumusayEngine PRIVATE
    tracktion::tracktion_engine
    juce::juce_audio_utils)
if(APPLE)
    target_compile_options(GumusayEngine PRIVATE -fno-aligned-allocation)
endif()

enable_testing()
add_executable(engine_test tests/engine_test.cpp)
target_link_libraries(engine_test PRIVATE GumusayEngine)
add_test(NAME engine_test COMMAND engine_test)
if(APPLE)
    # A program that shows JUCE's symbols to its plug-ins breaks those that
    # are made with JUCE themselves: macOS replaces their own tables with the
    # ones of the program. app/Package.swift does the same for the app.
    target_link_options(engine_test PRIVATE LINKER:-no_exported_symbols)
endif()

# Plug-ins to test with: one that works, and one that crashes when it is loaded.
foreach(plugin TestGain TestCrash)
    string(SUBSTRING ${plugin} 4 4 code) # Gain, Cras
    juce_add_plugin(${plugin}
        VERSION 1.0.0
        FORMATS VST3
        PRODUCT_NAME "Gumusay ${plugin}"
        COMPANY_NAME "Gumusay"
        BUNDLE_ID net.sunnetci.Gumusay.${plugin}
        PLUGIN_MANUFACTURER_CODE Gmsy
        PLUGIN_CODE ${code}
        VST3_AUTO_MANIFEST FALSE
        COPY_PLUGIN_AFTER_BUILD TRUE
        VST3_COPY_DIR "${CMAKE_BINARY_DIR}/test-plugins")
    target_sources(${plugin} PRIVATE tests/test_plugin.cpp)
    target_compile_features(${plugin} PRIVATE cxx_std_20)
    target_compile_definitions(${plugin} PUBLIC
        JUCE_USE_CURL=0
        JUCE_WEB_BROWSER=0
        JUCE_VST3_CAN_REPLACE_VST2=0
        TEST_CRASH=$<STREQUAL:${plugin},TestCrash>)
    target_link_libraries(${plugin} PRIVATE juce::juce_audio_utils)
endforeach()
