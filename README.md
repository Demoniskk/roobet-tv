# Roobet TV (unofficial)

> [!WARNING]
> **Use this at your own risk.**
>
> - This is an **unofficial** hobby project. It is not made, approved or supported by Roobet or Apple. "Roobet" is the property of its owner.
> - There is **no promise that it works** on your Apple TV, that it keeps working, or that anyone will fix it. A tvOS or Roobet update can break it at any time.
> - You are responsible for your account, your money and your bets. A crash, freeze or wrong click can happen in the middle of a round. Nobody here covers losses, bans or any other damage.
> - Check that Roobet's terms and your local law allow you to use it. The app does **not** bypass region blocks, identity checks or CAPTCHAs.
> - **Adults only.** Gamble only what you can afford to lose. If it stops being fun, get free help at [gamblingtherapy.org](https://www.gamblingtherapy.org).

A full-screen app that opens [roobet.com](https://roobet.com) on an Apple TV and lets you use it with the Siri Remote.

## What it does

- Shows only Roobet: no address bar or tabs, and links to other sites are blocked
- Moves a cursor with the Siri Remote, with clicking, dragging and scrolling
- Opens the Apple TV keyboard for text fields
- Plays sound in slots and live games
- Saves your login cookies in the Apple TV's Keychain
- Lets you lower the picture quality for smoother games

## What to expect

Tested on one Apple TV 4K (3rd generation) with tvOS 26. Other models are untested.

| | |
|---|---|
| Slots, demo games and live games | Work |
| Slot animations | **Not fully smooth:** about 20 frames per second on Sharp and 30 on Fast in the slot we measured |
| Google, Steam and wallet login, external payment pages | Blocked; use email and password |
| Date pickers and drop-down menus | Untested; sign up and verify your identity on a phone or computer |

## Install

You need a signing certificate (`.p12`), a **tvOS** provisioning profile that contains your Apple TV's UDID, and a
signing tool that supports tvOS. An iPhone-only profile will not work.

1. Download `RoobetTV-unsigned.ipa` from the [latest release](../../releases/latest).
2. Sign it with your own certificate and profile.
3. Install it on your Apple TV with your sideloading tool.

The app is not on the App Store and cannot be, because it uses private Apple APIs.

## Remote

| Button | Action |
|---|---|
| Swipe | Move the cursor; push against a screen edge to scroll |
| Press the centre | Click; hold and swipe to drag |
| Ring up / down / left / right | Scroll |
| Back | Previous page, or leave the app when there is none |
| Play/Pause | Open the menu |

The menu shows the current frames per second and has these options:

- **Reload Page** and **Roobet Home**. Reload is selected when the menu opens, so be careful during a round.
- **Picture Quality:** Sharp, Balanced or Fast. Changing it reloads the page.
- **Show Only the Game:** hides Roobet's page around an open game, which may make it smoother. It also hides the site's
  own buttons, your balance and possibly some messages. It turns off when you restart the app.

## Build it yourself

The app needs Xcode, so it can only be built on a Mac. You can also fork this repository and let GitHub Actions build it:
every push runs the simulator tests and saves an unsigned IPA under **Actions**.

On a Mac with Xcode 26:

```sh
brew install xcodegen
xcodegen
open RoobetTV.xcodeproj
```

Never commit your certificate, profile or password.

| Folder | Purpose |
|---|---|
| `RoobetTV/Engine` | Private WebKit and touch code |
| `RoobetTV/Security` | Allowed hosts |
| `RoobetTV/Input` | Siri Remote and cursor |
| `RoobetTV/Session` | Login cookies |
| `RoobetTV/App` | Window, menu, splash, loading and error screens |

Cursor speed is `cursorSpeed` in `RoobetTV/App/BrowserViewController.swift`.
How it works and why: [docs/FEASIBILITY.md](docs/FEASIBILITY.md).

## License

GPL-3.0. See [LICENSE](LICENSE).
