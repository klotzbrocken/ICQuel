#!/bin/zsh
# Render and check all five themes, or pass one name (e.g. tools/screenshots.sh xp).
# Set ICQ_DEBUG_APP to reuse an existing debug build. Other files in screenshots/ are untouched.
set -euo pipefail
staging=$(mktemp -d /tmp/icquel-previews.XXXXXX)
trap 'rm -rf -- "$staging"' EXIT
"${0:A:h}/qa.sh" --previews "$staging" "$@"

out="${0:A:h:h}/screenshots"
mkdir -p "$out"
publish_previews() {
    local theme=$1 tag=$2
    [[ -d "$staging/$theme" ]] || return 0
    mv -f "$staging/$theme/main-main.png" "$out/$tag-main.png"
    mv -f "$staging/$theme"/incoming-*.png "$out/$tag-message.png"
}
publish_previews classic windows-classic
publish_previews xp windows-xp
publish_previews platinum macos-classic
publish_previews aqua aqua
publish_previews modern modern
echo "Updated screenshots in $out"
