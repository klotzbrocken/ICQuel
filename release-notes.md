## ICQuel 1.2

- **Windows XP theme.** Choose **Theme → Windows XP · MSN Messenger** for a compact contact list, display pictures and a conversation window inspired by MSN Messenger 7.5. Draw a message with Handwrite, attach a voice clip or play a local game of Tic-Tac-Toe. The profile stays local and needs no Microsoft account.
- **Drafts and delivery.** All five themes keep unsent text and attachments when a window closes or the theme changes. After a partial send, retry sends only the remaining parts. Drafts are cleared when you quit.
- **Private conversations.** ICQuel checks chat permissions before reading message content or downloading WhatsApp media. It asks for confirmation if two existing contacts could share the same recipient. A local AI request stops if the on-device model is unavailable.
- **Recovery and imports.** ICQuel can restore a damaged profile from a validated backup. Theme updates are checked before replacing an installed theme.

**After updating**, confirm cloud access again under **Preferences → Privacy** if you use cloud AI for iMessage. If an automatic reply has an uncertain result, check the conversation before choosing **Resume replies**.

Requires macOS 13 or later. The universal app runs on Apple silicon and Intel. See the [theme guide](https://github.com/klotzbrocken/ICQuel/blob/v1.2/THEMES.md) and [audit results](https://github.com/klotzbrocken/ICQuel/blob/v1.2/AUDIT.md).

## ICQuel 1.1

- **Preferences apply immediately** (no OK / Apply), and a new **Privacy** page explains every permission and every feature that sends text somewhere.
- **OpenAI support** next to Anthropic, with a model drop-down filled from the provider.
- **iMessage**: group chats (optional), pictures / GIFs / files shown in the chat and sent from it, delivered and read status.
- **Chat extras**: GIF search (Powered by GIPHY), Photos picker, Find, ActiveList, Forward, Request Chat, Random Chat, status messages, contact notes, `icquel://status/...` for Focus automations.
- **Away helpers** (all optional): auto-reply with guardrails, "What did I miss?" summary, drafts, Apple on-device model where available.
- **WhatsApp (experimental)**: off by default and unofficial (WhatsApp may block accounts that use unofficial clients; a second number is safer). Set up in Preferences > Bridge; the Node.js runtime is downloaded once when you switch it on.
- **Message Archive** is grouped by service (iMessage, WhatsApp, chatbots, ICQ).

## ICQuel 1.0

First release of ICQuel, a retro-styled chat companion for macOS.

- Just the feeling: pick any ID and nickname, a few fake friends write to you. No account, no server.
- Four looks: Windows classic, macOS classic, Aqua and modern. Themes are plain folders and can be imported.
- Optional AI chat (bring your own API key) and optional iMessage support (local, read-only, only the conversations you choose).
- Universal app for macOS 13+, signed and notarized. Updates come through Sparkle (Check for Updates in the app menu).

Fan project, not affiliated with ICQ or any messenger company. Part of the [Retro Family](https://myretromac.app/retro-family).
