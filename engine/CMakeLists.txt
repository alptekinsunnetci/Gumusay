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

add_library(GumusayEngine STATIC src/gumusay_engine.cpp)
target_include_directories(GumusayEngine PUBLIC include)
target_compile_features(GumusayEngine PUBLIC cxx_std_20)
set_target_properties(GumusayEngine PROPERTIES CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON)
target_compile_definitions(GumusayEngine PRIVATE
    JUCE_STANDALONE_APPLICATION=1
    JUCE_USE_CURL=0
    JUCE_WEB_BROWSER=0
    JUCE_PLUGINHOST_AU=1
    JUCE_PLUGINHOST_VST3=0 # comes with the mixer in 0.2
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
