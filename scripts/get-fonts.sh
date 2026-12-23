#!/bin/bash
# Downloads Boska and Switzer into Resources/Fonts. Their licence (ITF Free Font License) allows using them inside
# an app, but not publishing the font files, so they stay out of Git. Without them, Vox uses Geist.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
for name in Boska Switzer; do
  target="Resources/Fonts/$name-Variable.ttf"
  [ -f "$target" ] && continue
  slug="$(tr '[:upper:]' '[:lower:]' <<< "$name")"
  curl -fsSL --max-time 60 -o "$work/$slug.zip" "https://api.fontshare.com/v2/fonts/download/$slug"
  unzip -qo "$work/$slug.zip" -d "$work"
  cp "$work/${name}_Complete/License/FFL.txt" "Resources/Fonts/$name-LICENSE.txt"
  cp "$work/${name}_Complete/Fonts/TTF/$name-Variable.ttf" "$target"
done
