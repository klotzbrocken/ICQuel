# QA

## Offline regression suite

Run from the repository root on macOS with the command line tools, Pillow for /usr/bin/python3 and Node.js. Install the locked helper dependencies once with `npm ci --prefix tools/wa-bridge --no-audit --no-fund --ignore-scripts`.

```sh
export ICQ_DEBUG_APP="$(mktemp -d)/ICQuel.app"
ICQ_REQUIRE_WA=1 DEBUG_BUILD=1 APP_OUT="$ICQ_DEBUG_APP" ./build.sh
ICQ_REQUIRE_WA=1 tools/test.sh
/usr/bin/python3 -B tools/test_qa.py
tools/qa.sh
ICQ_QA_SCALE=1.35 ICQ_QA_DARK=1 tools/qa.sh
```

- The debug app has its own bundle identifier. Automated runs use a fresh temporary profile with synthetic messages and GIFs. The WhatsApp helper runs only with its offline self-test protocol. The separate `ICQ_SELFTEST_NET=1` option explicitly tests downloading Node.js.
- The logic suite includes filtering before reading bodies or fetching media, provider changes, failed local models, auto-reply revocation, contact collisions, reply and forwarding retries, history merging, corrupt stores, folder and ZIP theme updates and long conversations.
- `tools/test_qa.py` simulates a failed build without a compiler error string, a missing chat despite more than 20 images, a blank PNG and a malformed file.
- The default run visits each of the 20 directed theme changes. It requires a single rebuild per change, both windows to reopen and an unsent draft to survive. The test waits for both windows and the preferences transition to finish. The second pass enlarges the custom controls and puts Modern Mac in dark mode. Let the runs finish one after the other so they do not steal focus from each other.
- Each pass checks the five real window layouts and the nine preferences pages in each theme. XP also includes the local sign-in view, handwriting, a local board game and a contact changing presence. It exercises failed sends, reopening, resizing, retrying with a file, background messages, closing all windows and reaching message 501. Inspect the rendered windows in the reported `/tmp/icquel-qa.XXXXXX` directory. The automated checks verify filenames, dimensions, decodability and visible color variation. They cannot certify pixel identity or the absence of clipping.
- `tools/qa.sh xp` targets one theme. `tools/screenshots.sh xp` refreshes its two README pictures. Omit `ICQ_DEBUG_APP` to build a temporary debug app automatically. Both notarization and the release script require a successful offline helper test.

## Messenger checks

```sh
DEBUG_BUILD=1 APP_OUT=/tmp/ICQuel-QA.app ./build.sh
ICQ_THEMELOOP=xp /tmp/ICQuel-QA.app/Contents/MacOS/ICQuel
ICQ_THEMELOOP=classic /tmp/ICQuel-QA.app/Contents/MacOS/ICQuel
ICQ_XP_DEMO=1 ICQ_THEME=xp /tmp/ICQuel-QA.app/Contents/MacOS/ICQuel
```

The two switch checks require exactly one rebuild and both preferences and contact list to reopen. The demo uses a temporary store. Keep live integrations off during UI checks.

- [ ] Change presence. Check the tray icon, selected status and sign-out view. Compare `presence-main.png` against `main-main.png`. PixelPanda should move to Offline with an orange icon.
- [ ] Collapse and expand groups, filter by name, open with Enter, double-click another contact and verify that each keeps a separate conversation.
- [ ] Type two lines with Shift+Enter, use an emoticon, send with Enter, and check the local reply. Go offline and verify that a failed attempt keeps the draft after reopening.
- [ ] Try the picture, background and font menus, nudge, history, sample attachments, maximize, restore, resize, minimize and close. Check both small and enlarged UI scales.

## Verify a local macOS build

When working in a synced directory, Finder metadata can interfere with strict signature checks. After `./build.sh`, package the universal app without extended attributes and check a fresh copy outside the synced directory.

```sh
mkdir -p release
ditto -c -k --norsrc --noextattr --keepParent ICQuel.app release/ICQuel-XP-macOS.zip
verify_dir=$(mktemp -d)
ditto -x -k release/ICQuel-XP-macOS.zip "$verify_dir"
codesign --verify --deep --strict --verbose "$verify_dir/ICQuel.app"
lipo -archs "$verify_dir/ICQuel.app/Contents/MacOS/ICQuel"
```

Look for both `x86_64` and `arm64`. A successful check confirms the local signature. Public distribution still needs Developer ID signing and notarization.

## Integration tests

Use dedicated test accounts on a Mac for these optional live checks.
- [ ] Preferences: change a checkbox, a text field and the theme: each takes effect about a second later, "Restore Defaults" does not get undone by closing the window.
- [ ] Privacy page: Full Disk Access status, "Allow Messages control", both AI services (key accepted, model list loads, a chatbot answers), draft / summary / auto-reply switches show their confirmation.
- [ ] iMessage: send text, a GIF, a Photos picture and a file to yourself; attachments from other people show inline; a group chat (switch "Show group chats" on, import it, send and receive); a receipt appears only for an imported message with a matching ID and recipient. A direct AppleScript handoff has no receipt.
- [ ] Auto-reply: switch it on, mark one contact, set Away, write from another device: exactly one reply within 6 hours, none to unmarked contacts or groups.
- [ ] Focus: Shortcuts automation "Open URL icquel://status/dnd" changes the status.
- [ ] WhatsApp (use a second number): enable, download, scan the QR code, import a chat, receive, send text / picture / GIF, unlink.
- [ ] Update from the previous release through Sparkle.
