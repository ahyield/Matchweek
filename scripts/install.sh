#!/bin/zsh
# Builds Matchweek in Release and installs it to /Applications, so Spotlight,
# Raycast and Launchpad find it. Run again after pulling changes to update.
set -euo pipefail

cd "$(dirname "$0")/.."
DERIVED="$HOME/Library/Developer/Xcode/DerivedData/Matchweek-release"
BUILT="$DERIVED/Build/Products/Release/Matchweek.app"
TARGET="/Applications/Matchweek.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

echo "Building Matchweek (Release)…"
xcodebuild -project Matchweek.xcodeproj -scheme Matchweek -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" build -quiet ONLY_ACTIVE_ARCH=NO

echo "Installing to $TARGET…"
osascript -e 'tell application id "com.ahyield.Matchweek" to quit' 2>/dev/null || true
sleep 1
rm -rf "$TARGET"
ditto "$BUILT" "$TARGET"

# Only the installed copy should show up in launchers, not build outputs.
for build in "$BUILT" "$HOME/Library/Developer/Xcode/DerivedData/Matchweek-cli/Build/Products/Debug/Matchweek.app"; do
  [[ -d "$build" ]] && "$LSREGISTER" -u "$build" || true
done
"$LSREGISTER" -f "$TARGET"
# The installed copy is the only one we need; drop the build output so Spotlight
# doesn't list Matchweek twice.
rm -rf "$BUILT"

open "$TARGET"
echo "Done. Matchweek is in /Applications."
