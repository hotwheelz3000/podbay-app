# Podbay for iPhone (Unofficial)

An unofficial iPhone app for [podbay.fm](https://podbay.fm). It isn't made by or affiliated with Podbay.

The app shows the Podbay site, set up to feel like a real app:

- **Native tab bar** at the bottom. Tabs change pages the way the site does, so an episode keeps playing. It uses the links from Podbay's own nav bar (that bar is hidden in the app), plus **Back** and **Forward**. If there are more than 3 links, the extras are under **More**. Tapping the tab you're already on scrolls to the top.
- **No pull-to-refresh, no bounce, no pinch-zoom,** no text selection (except in text fields), no long-press link previews.
- **Swipe from the left edge** to go back.
- **Keeps playing** in the background and with the screen locked, with lock-screen controls.
- **Starts fresh:** every launch, and every return to the app, shows the launch screen and loads Podbay's Home page fresh from the network. It skips this while an episode is playing, so it never cuts one off. After an app update it also clears the site's cached files so the new build starts clean. Your sign-in and settings are kept.
- **Episodes don't restart:** the app remembers where the playing episode is, and if a page reload starts it again from 0:00, it jumps back to where you were.
- **Links to other sites** open in a sheet inside the app.
- A launch screen with Podbay's icon instead of a white flash, and a "Try Again" screen when you're offline.

The app icon is Podbay's own icon, downloaded from podbay.fm during each build (`scripts/fetch-site-icon.py`). If the site can't be reached, the icon committed in `Sources/Podbay/Resources/AppIcon.png` is used.

## Download

Every push to `main` builds an unsigned IPA and publishes it as the `latest` release. The release notes have the direct link. Sign it when installing (Signulous, Sideloadly, AltStore).

Source feed for sideloading apps that support sources:

```
https://github.com/hotwheelz3000/podbay-app/releases/download/latest/source.json
```

## How it's built

- `Sources/Podbay/WebModel.swift`: the web view, its settings, link handling and the tab state.
- `Sources/Podbay/InjectedScripts.swift`: the JavaScript added to each page (app feel, reading the site's nav bar).
- `Sources/Podbay/ContentView.swift`: the tab bar, launch and offline screens.
- `Sources/Podbay/NavTab.swift`: the tabs and their icons.

Built with [xtool](https://xtool.sh) from [my-ios-app-template](https://github.com/hotwheelz3000/my-ios-app-template). See the template's notes for versions, build numbers and the build workflow.
