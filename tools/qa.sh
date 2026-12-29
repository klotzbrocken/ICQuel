#!/bin/zsh
# Check each DebugHooks window in all five themes, or just one with e.g. tools/qa.sh xp.
# Set ICQ_DEBUG_APP to reuse an existing debug build.
# Keep each QA run for inspection. screenshots.sh uses --previews for just the two README images.
set -euo pipefail
if [[ ${1:-} == --previews && -d ${2:-} ]]; then
    out=${2:A}
    mode=previews
    shift 2
else
    mode=all
fi
selected=${1:-all}
if (( $# > 1 )) || [[ $selected != (classic|modern|platinum|aqua|xp|all) ]]; then
    echo "Choose one theme (classic, modern, platinum, aqua, xp) or omit it to render all five." >&2
    exit 2
fi
source "${0:A:h}/test.sh"
if [[ $mode == all ]]; then out=$(mktemp -d /tmp/icquel-qa.XXXXXX); fi
echo "Rendering windows in $out"
caffeinate -d -w "$$" &  # A sleeping display can produce blank snapshots.
if [[ $mode == all && $selected == all && ${ICQ_QA_SCALE:-1.05} == 1.05 ]]; then
    env -u ICQ_THEME ICQ_THEMELOOP=all "$binary"
fi
/usr/bin/python3 -u "${0:A:h}/check_snapshots.py" "$binary" "$out" "$mode" "$selected"
