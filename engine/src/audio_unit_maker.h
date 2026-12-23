// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#pragma once

#include <string>

/// Who made an Audio Unit; empty if macOS does not know. JUCE gives only the
/// name, unless the plug-in is loaded. `identifier` is JUCE's, such as
/// "AudioUnit:Effects/aufx,lpas,appl".
std::string audioUnitMaker (const std::string& identifier);
