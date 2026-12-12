# Roobet TV: feasibility report

Written 2026-12-12 and updated the same day with results from the tvOS 26.5 simulator.
Items marked **unproven** still need a check on the Apple TV.

## 1. Verdict

Feasible as a sideloaded app. Not possible on the App Store (private APIs).

tvOS ships WebKit but Apple gives no public headers for it. An app can load the framework at runtime and
create a `WKWebView`. Orbrisa does this today and its users report it running on tvOS 27.

Expected limits:

| Area | Expectation | Why |
|---|---|---|
| Lobby, account, search | Should work | Ordinary web page, API on the same origin (`roobet.com/_api`) |
| Canvas/WebGL games in iframes | Clicks work in a test frame; real games **unproven** | Uses real touches, see section 3 |
| Live-dealer video | Works, with sound | Reported by the user on the real Apple TV, although Media Source and WebRTC are missing in the simulator |
| Slot frame rate | **About 20 fps (Sharp) to 30 fps (Fast)** | Measured on the real Apple TV. WebKit's build script leaves the JIT entitlement out of the tvOS web process, so game code most likely runs interpreted; an app cannot change that |
| Cloudflare check | **Unproven** | Your own press is passed on as a touch. If Cloudflare still refuses, the app does not work around it |
| Google/Steam/wallet login, external payment pages | Blocked | Required by the lockdown. Use email and password |
| Date pickers and `<select>` menus | **Unproven** | Do sign-up and ID checks on a phone |
| Regions where Roobet is unavailable | Unavailable | The app does not touch geographic restrictions |

## 2. Can Orbrisa be reused?

**Not its code.** Orbrisa, jvanakker/tvOSBrowser and steventroughtonsmith/tvOSBrowser have no licence, so
all rights are reserved. This project uses the same publicly known technique in newly written code.

Its click method would also not be good enough. Orbrisa clicks by running JavaScript in the main document,
which cannot reach cross-origin iframes (Orbrisa issue #8). Casino games normally run in such iframes.

Lessons taken from its issue tracker: WebKit can steal remote focus (#7), and typed login text gets lost (#9).

## 3. WebKit strategy

All private API use is in `RoobetTV/Engine`.

- **Loading:** `dlopen` WebKit, look classes up by name, call them through declared protocols.
- **Clicks:** each Select press becomes a real `UITouch` at the cursor. WebKit's simpler "synthetic click"
  was rejected: `Element.cpp` skips `pointerdown` for it, and it contains an assertion that can crash the app.
  On tvOS, WebKit's recognizers refuse finger touches until their allowed touch and press types are changed.
- **Text:** `_inputDelegate` reports the focused field, a native tvOS prompt collects the text,
  `_retainActiveFocusedState` keeps the field focused, and `insertText:` types it in.
- **Lockdown:** the main frame may only open `https://roobet.com` and `https://www.roobet.com`
  (the latter redirects to the former). Iframes may load any `https` page because games, Cloudflare and
  payment widgets need it. Every other scheme and every new window is blocked.
- **Sessions:** cookies are saved in the Keychain. Other site data goes to the app's Caches folder, the only
  large writable place on tvOS. tvOS may clear it when storage runs low.

## 4. tvOS 26 compatibility

The private methods used were checked in WebKit's `safari-7622` (26.0) and `safari-7624` (later 26.x) branches.
Apps built with the tvOS 26 SDK must also declare a scene manifest or they close at launch; this one does.

A tvOS update can break private APIs at any time. The app then shows its error screen where it can.

## 5. Building from Windows

Xcode is required and only runs on macOS, so **the app cannot be built on Windows**. GitHub Actions builds it
on a macOS machine, runs the tests in an Apple TV 4K (3rd generation) tvOS 26 simulator, and produces an
unsigned IPA to download.

## 6. Signing and installing

Signing happens on your own devices. The certificate and password never go to GitHub or into this project.

You need three things:

1. Your `.p12` certificate.
2. A provisioning profile **for the tvOS platform** that contains your Apple TV's UDID. An iOS profile does
   not work, and many purchased certificates only cover iPhone and iPad. Check this first.
3. A signing tool that supports tvOS apps, such as Sideloadly on Windows, or your iPhone tool if it supports tvOS.
