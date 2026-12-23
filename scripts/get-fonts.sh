#!/bin/bash
# Downloads Boska into Resources/Fonts. Its licence (ITF Free Font License) allows using it inside an app,
# but not publishing the font files, so they stay out of Git. Without it, Vox uses Geist for headings.
set -euo pipefail
cd "$(dirname "$0")/.."
target="Resources/Fonts/Boska-Variable.ttf"
[ -f "$target" ] && exit 0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsSL --max-time 60 -o "$work/boska.zip" "https://api.fontshare.com/v2/fonts/download/boska"
unzip -qo "$work/boska.zip" -d "$work"
cp "$work/Boska_Complete/Fonts/TTF/Boska-Variable.ttf" "$target"
cp "$work/Boska_Complete/License/FFL.txt" Resources/Fonts/Boska-LICENSE.txt
