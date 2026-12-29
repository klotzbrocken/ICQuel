# wa-bridge

The headless Baileys helper uses JSON Lines on stdin and stdout. Logs use stderr. Run `node bridge.js <dataDir>` for a live session. Sessions live in `<dataDir>/auth` and approved media in `<dataDir>/media`.

For each incoming message the helper sends an `authorize` event with a request ID, message ID, JID, alternate JID, group flag and sender direction. It waits for the app to return `{"cmd":"authorize","request":"…","allow":true}` before processing the body or downloading files. Requests expire after 15 seconds. The helper also emits `qr`, `ready`, `closed`, `chats`, `message` and `sent` events. A successful `sent` event includes the WhatsApp message ID when available.

Other commands are `send`, `sendFile`, `chats`, `logout` and `quit`.

From the repository root, `NO_NODE=1 tools/build_wa_bridge.sh <outDir>` builds and tests the bundled script. `python3 tools/test_wa_helper.py <outDir>/bridge.js` repeats the offline handshake. The helper's `--selftest` mode expects a client to answer the simulated authorization requests.
