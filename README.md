# Pulse Audio — Spotify-Style Flutter App (Audius + Spotify SDK)

Cross-platform Spotify-style music app targeting **Android (.apk)**, **Windows Desktop**, and **iOS (unsigned .ipa)** via GitHub Actions.

## Features
- **Dual Streaming Sources**: Free open streaming via **Audius API** plus **Spotify Web API + `spotify_sdk`** (`4.3.4`) for mainstream search & playback.
- **Spotify-Style Shell**: `Home`, `Search` (with Audius / Spotify toggle), `Your Library` (Queue, Liked Songs, Playlists), persistent Mini-Player, and Now Playing sheet.
- **Background & Lock-Screen Playback**: Configured with `audio_service`, `just_audio`, Android `RedirectUriReceiverActivity`, and iOS `pulseaudio://callback` + `UIBackgroundModes: audio`.

## Spotify Developer Dashboard Setup
1. Create an app at `developer.spotify.com` and copy your **Client ID**.
2. Add Redirect URI: `pulseaudio://callback` (and `http://127.0.0.1:8000/callback` for Desktop).
3. Add your Android package name + signing SHA-1 fingerprint and iOS Bundle ID.
4. Open the app, tap **Connect Spotify** on the Home tab, and enter your **Client ID**.
