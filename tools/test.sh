#!/bin/zsh
# Run the built-in checks. qa.sh sources the same setup to get an isolated debug app.
# ICQ_DEBUG_APP=/tmp/test.app reuses a debug build. ICQ_REQUIRE_WA=1 also requires the bundled helper.
set -euo pipefail
if [[ -n ${ICQ_DEBUG_APP:-} ]]; then
    ICQ_DEBUG_APP=${ICQ_DEBUG_APP:A}
else
    build_dir=$(mktemp -d /tmp/icquel-debug.XXXXXX)
    trap 'rm -rf -- "$build_dir"' EXIT
    ICQ_DEBUG_APP="$build_dir/ICQuel.app"
    DEBUG_BUILD=1 APP_OUT="$ICQ_DEBUG_APP" "${0:A:h}/../build.sh"
fi

binary="$ICQ_DEBUG_APP/Contents/MacOS/ICQuel"
if [[ ! -x "$binary" || $(plutil -extract CFBundleIdentifier raw -o - "$ICQ_DEBUG_APP/Contents/Info.plist") != local.icquel.debug ]]; then
    echo "Expected an ICQuel app built with DEBUG_BUILD=1 at $ICQ_DEBUG_APP" >&2
    exit 1
fi
if [[ $ZSH_EVAL_CONTEXT == *:file ]]; then return 0; fi

if [[ ${ICQ_REQUIRE_WA:-0} == 1 ]]; then
    unset ICQ_WA_SCRIPT
    export ICQ_WA_NODE=${ICQ_WA_NODE:-$(command -v node || true)}
    if [[ ! -x "$ICQ_WA_NODE" || ! -s "$ICQ_DEBUG_APP/Contents/Resources/wa/bridge.js" ]]; then
        echo "The WhatsApp integration test requires Node.js and the bundled bridge.js." >&2
        exit 1
    fi
fi
ICQ_SELFTEST=1 "$binary" 2>&1 | sed '/sandbox_extension/d'
