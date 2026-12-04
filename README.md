# VGRAM — Telegram mod for iPhone

**English** · [Русский](README.ru.md)

VGRAM is an unofficial, open-source Telegram client for iPhone (iOS). It is built on [Swiftgram](https://github.com/Swiftgram/Telegram-iOS), which is based on [Telegram for iOS](https://github.com/TelegramMessenger/Telegram-iOS), and adds ghost mode, saved deleted and edited messages, hidden chats, a music player with synced lyrics and many interface settings. It installs next to the official Telegram app.

- Telegram version: 13.5 (Swiftgram base)
- Bundle id: `app.vadrop.vgram`
- Download: [latest release](https://github.com/vadrop/VGRAM/releases/latest)
- News: [t.me/VGRAM_iOS](https://t.me/VGRAM_iOS)

## Features

- **Ghost mode** — don't send read receipts, online status, "typing…", "recording…" and "uploading…", don't mark voice and round messages as listened, view stories secretly. Each switch works on its own, with a ghost button in the chat list and per-chat exceptions.
- **Deleted and edited messages** — messages other people delete stay on your phone with a mark, together with photos, videos, voice and round messages. Choose where to keep them: private chats, groups, channels, bots. Edits keep the old text. Everything is in the "Deleted and edited" journal, which works like a list of chats and can be saved to a file.
- **Hidden chats** — hide any chat from the chat list and folders; it opens only from the ≡ menu after Face ID or the passcode.
- **Chat lock** — Face ID or the passcode before a chosen chat opens.
- **Protected content** — save and forward from restricted chats, screenshots in protected and secret chats, keep view-once and expired media.
- **Music like Apple Music** — a full-screen player with a living background in the cover's colours and lyrics synced to the song (the sung words light up); a song with no lyrics in the library simply shows none. Vibration to the beat, a Music tab, playlists (also imported by a link from Yandex Music, Apple Music, Spotify and others, filling up in the background), custom covers, your own songs from the Files app, voice messages in playlists, search through an inline music bot, and Downloaded — songs offline together with their lyrics, cover and beat.
- **Messages** — exact view counters, original date of forwards, default text style, local edits, message screenshots, bookmarks, notes, double tap to copy, triple tap to delete, delete without a trace, stop words with regular expressions.
- **Calls and round videos** — call recording, round videos at 60 FPS and in high quality, round videos from the gallery, a 3-2-1 countdown.
- **Profile** — data centre, registration date and IDs, gifts in eleven shell styles around the avatar, profile effects.
- **Look** — VGRAM themes, bubble shapes, gradients and glow, avatar glow, fonts, seasonal effects, a compact chat list, tab bar settings.
- **Network** — VLESS profiles through a built-in Xray core, proxy settings, faster uploads and downloads, a connection check.
- **Settings** — every feature has a short "More" explanation, a search, backup and restore of settings, and a reset.

## What leaves the phone

VGRAM talks to Telegram like the official app. Besides that:

- **Update check** (can be turned off): a request to the GitHub releases of this repository. Nothing about you is sent.
- **Lyrics**: the song's title, artist and length go to [LRCLIB](https://lrclib.net), a free public lyrics library. Beat detection runs on the phone.
- **Bot search**: your query goes to the Telegram music bot you choose, as in a normal inline search.
- **VLESS**: only to the server in the profile you add.
- **AI assistant** (only when you use it): your request goes to the provider you choose (Gemini, Groq or OpenRouter), with your own key.

There is no VGRAM server: no statistics, no account data, no notification relay.

## Install

The app is built by GitHub Actions as an IPA. Install it with your own Apple ID or certificate using [Sideloadly](https://sideloadly.io), AltStore, SideStore, ESign or Feather.

1. Download the IPA from the [latest release](https://github.com/vadrop/VGRAM/releases/latest).
2. Open it in Sideloadly (or another signer) and install it on the iPhone.
3. Sign in with your Telegram account. The official Telegram app stays as it is.

## Building

1. Fork this repository.
2. In **Settings → Secrets and variables → Actions**, add your own `TELEGRAM_API_ID` and `TELEGRAM_API_HASH` from [my.telegram.org](https://my.telegram.org).
3. Push to the `port-13.5` branch or run the **Build VGRAM IPA** workflow by hand; the IPA is attached to the build's release.

## FAQ

**Is VGRAM a Telegram mod for iPhone without jailbreak?** Yes. It is a separate app installed by sideloading; no jailbreak is needed.

**How is it related to AyuGram and Swiftgram?** VGRAM is built on Swiftgram and has its own features. Some ideas and code come from AyuGram iOS, BananaGram and other open mods; they are credited in the source.

**Can my account be banned?** VGRAM uses the official Telegram API like other third-party clients. As with any unofficial client, use it at your own risk.

## License

GPL-2.0, the same as Telegram for iOS and Swiftgram. See [LICENSE](LICENSE).

## Disclaimer

VGRAM is not affiliated with Telegram or Swiftgram. The Telegram name and logo belong to their owners.
