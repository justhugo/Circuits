#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if ! list="$(xcrun simctl list devices available -j)"; then
    echo "Open Xcode and finish its component setup, then try again."
    exit 1
fi
udid="$(printf '%s' "$list" | /usr/bin/python3 -c '
import json,sys
devices=json.load(sys.stdin)["devices"]
options=[]
for runtime,entries in devices.items():
    if ".iOS-" not in runtime: continue
    version=tuple(map(int,runtime.split(".iOS-")[-1].split("-")))
    if version[0] < 17: continue
    for d in entries:
        if "iPad" in d.get("deviceTypeIdentifier",d["name"]):
            options.append((d["state"]=="Booted",version,d["name"],d["udid"]))
if options: print(max(options)[3])
')"
if [[ -z "$udid" ]]; then
    echo "Add an iPad simulator running iPadOS 17 or later in Xcode, then try again."
    exit 1
fi
app="$PWD/Simulator/Circuits.app"
if [[ ! -d "$app" ]]; then
    xcodebuild -quiet -project Circuits.xcodeproj -scheme "Circuits iPad" -configuration Release \
        -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$PWD/.build/Pad" build
    app="$PWD/.build/Pad/Build/Products/Release-iphonesimulator/Circuits.app"
fi
xcrun simctl bootstatus "$udid" -b
if [[ -d "$DEVELOPER_DIR/../Applications/DeviceHub.app" ]]; then
    open "$DEVELOPER_DIR/../Applications/DeviceHub.app"
else
    open -a Simulator --args -CurrentDeviceUDID "$udid"
fi
xcrun simctl install "$udid" "$app"
bundle="net.artifiction.circuits"
container="$(xcrun simctl get_app_container "$udid" "$bundle" data)"
dest="$container/Documents/Sample projects"
for samples in "$PWD/Sample projects" "$PWD/../Sample projects"; do
    if [[ -f "$samples/Git-blobs.txt" && ! -e "$dest" ]]; then
        mkdir -p "$container/Documents"
        ditto "$samples" "$dest"
        break
    fi
done
if [[ -d "$dest" ]]; then
    xcrun simctl launch --terminate-running-process "$udid" "$bundle" --open-samples
else
    xcrun simctl launch --terminate-running-process "$udid" "$bundle"
fi
