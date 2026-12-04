#!/usr/bin/env bash

set -euo pipefail

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
apk_path="$project_dir/build/app/outputs/flutter-apk/app-debug.apk"
destination_dir="/home/trung/DataLinux/Shared/fina"
timestamp="$(date '+%Y%m%d-%H%M%S')"
destination_path="$destination_dir/t2tracking-debug-$timestamp.apk"

cd "$project_dir"
flutter build apk --debug

if [[ ! -f "$apk_path" ]]; then
    echo "Error: APK was not generated at $apk_path" >&2
    exit 1
fi

mkdir -p "$destination_dir"
cp "$apk_path" "$destination_path"
echo "APK copied to: $destination_path"
