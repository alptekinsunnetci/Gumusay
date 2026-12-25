#!/bin/bash
# Writes the projects in app/Tests/GumusayCoreTests/Earlier with the code of
# earlier versions, which EarlierProjectsTests then opens:
#
#   EARLIER_OUT=/tmp/new.json swift test --package-path app --filter testEverythingIsKept
#   bash scripts/earlier-projects.sh /tmp/new.json 0.1.0 0.45.0 …
#
# Each version reads the project of today, forgets what it doesn't know, and
# writes the rest in its own way.
set -euo pipefail
cd "$(dirname "$0")/.."
new=$1; shift
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
out=$PWD/app/Tests/GumusayCoreTests/Earlier
mkdir -p "$out"
for version in "$@"; do
    package=$work/$version core=$work/$version/Sources/GumusayCore
    mkdir -p "$core" "$package/Sources/Write"
    git archive "v$version" app/Sources/GumusayCore | tar -x -C "$package" --strip-components 2
    mv "$package"/GumusayCore/*.swift "$core/"
    # The format is private in some versions.
    sed -i.bak -E 's/^private struct ProjectDocument/struct ProjectDocument/' "$core/ProjectPackage.swift"
    rm "$core"/*.bak
    cat > "$core/Rewritten.swift" <<'SWIFT'
import Foundation
public func rewritten(_ data: Data) throws -> Data {
    var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    object["format"] = ProjectDocument.currentFormat
    if let document = try? ProjectDocument.decode(JSONSerialization.data(withJSONObject: object)) { return try document.encoded() }
    // Before version 0.3 every clip had a file.
    var project = object["project"] as! [String: Any], tracks = project["tracks"] as! [[String: Any]]
    for index in tracks.indices { tracks[index]["clips"] = (tracks[index]["clips"] as! [[String: Any]]).filter { $0["file"] != nil } }
    project["tracks"] = tracks
    object["project"] = project
    return try ProjectDocument.decode(JSONSerialization.data(withJSONObject: object)).encoded()
}
SWIFT
    cat > "$package/Sources/Write/main.swift" <<'SWIFT'
import Foundation
import GumusayCore
let paths = CommandLine.arguments
try rewritten(Data(contentsOf: URL(filePath: paths[1]))).write(to: URL(filePath: paths[2]))
SWIFT
    cat > "$package/Package.swift" <<'SWIFT'
// swift-tools-version:6.0
import PackageDescription
let package = Package(name: "Write", platforms: [.macOS(.v15)],
                      targets: [.target(name: "GumusayCore"), .executableTarget(name: "Write", dependencies: ["GumusayCore"])], swiftLanguageModes: [.v5])
SWIFT
    if [ "$(uname)" = Linux ]; then # without what needs the frameworks of Apple
        for file in DAWProjectFile HeardSong LoadedSound Release ScoreArchive ServiceJob SoundFile StemModel StemService \
            Timecode ToneFile UpdateClient UpdateInstaller Waveform; do rm -f "$core/$file.swift"; done
    fi
    swift run --package-path "$package" Write "$new" "$out/$version.json"
    echo "$version.json"
done
