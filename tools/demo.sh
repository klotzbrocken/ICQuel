#!/bin/zsh
# Start an independent debug instance with a temporary profile, even when the real app is running.
set -euo pipefail
source "${0:A:h}/test.sh"
(
    demo_dir=$(mktemp -d /tmp/icquel-demo.XXXXXX)
    trap 'rm -rf -- "$demo_dir"' EXIT
    python3 "${0:A:h}/make_dummy_store.py" "$demo_dir"
    ICQ_XP_DEMO=1 ICQ_SAMPLE_PROFILE="$demo_dir/store.json" "$binary"
)
