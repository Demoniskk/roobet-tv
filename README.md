# Roobet TV

Full-screen Roobet app for Apple TV (tvOS 26), for personal sideloading. Not affiliated with Roobet.
It uses private Apple APIs, so it cannot go on the App Store. See [docs/FEASIBILITY.md](docs/FEASIBILITY.md).

## Remote

| Button | Action |
|---|---|
| Swipe | Move the cursor; push against a screen edge to scroll |
| Press the centre | Click; hold and swipe to drag |
| Ring up / down / left / right | Scroll |
| Back | Previous page, or leave the app when there is none |
| Play/Pause | Reload Page, Roobet Home, Picture Quality, Show Only the Game, and the measured frame rate |

## Build and install

Every push builds an unsigned IPA on a GitHub macOS machine and runs the simulator tests.

1. Open the latest run under **Actions** and download `RoobetTV-unsigned`.
2. Sign it on your own device with your `.p12` and a **tvOS** provisioning profile that contains your Apple TV's UDID.
3. Install it with your sideloading tool.

Never commit the certificate, profile or password.

## Where things are

| Folder | Purpose |
|---|---|
| `RoobetTV/Engine` | Private WebKit and touch code |
| `RoobetTV/Security` | Allowed hosts |
| `RoobetTV/Input` | Siri Remote and cursor |
| `RoobetTV/Session` | Login cookies in the Keychain |
| `RoobetTV/App` | Window, splash, loading and error screens |

Cursor speed is `cursorSpeed` in `RoobetTV/App/BrowserViewController.swift`; page size is `RTViewScale` in `RoobetTV/Engine/WebEngine.m`.
