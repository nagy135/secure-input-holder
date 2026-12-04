# Secure Input Holder

A tiny macOS app that shows which app is holding **Secure Input**, the macOS mode that
silently blocks Raycast, Alfred, Karabiner, Keyboard Maestro and other global hotkeys,
and lets you quit that app from the window.

Open it, see who's holding Secure Input, then click **Quit**.

| | |
|---|---|
| ![Off](docs/off.png) | ![Held](docs/held.png) |

## What it shows

- **Secure Input is off.** Your hotkeys should work.
- **An app is holding Secure Input.** The window shows that app's icon, name, PID, path and
  start time. **Focus** brings the holding app to the front. **Quit** (like ⌘Q), **Force Quit…**
  and **Lock Screen** are there to release it.
  A helper process (e.g. `Google Chrome Helper`) is resolved to the app it belongs to.
- **Secure Input is on with no holder named.** Lock and unlock the screen.
- **Also running.** The window lists running password managers (Bitwarden, 1Password, KeePassXC, …),
  plus Terminal when Secure Keyboard Entry is on, each with its own Quit button.

The window refreshes when macOS reports a console security change and also checks every
second. If the notification is unavailable, the window checks every 250 milliseconds.
**⌘R** refreshes it right away.
With the window focused, **Q** closes Secure Input Holder, **K** or **Return** asks the holding app
to quit, and **F** brings the holding app to the front. Click **Force Quit…** to open its confirmation.

### Why the named app is sometimes wrong

macOS keeps the holder's PID in `kCGSSessionSecureInputPID` (`ioreg -l -w 0 | grep SecureInput`).
When a **background** process turns Secure Input on, macOS records the app that was in
front at the time instead ([rdar://48953777](https://openradar.appspot.com/48953777)).
If quitting the named app doesn't help, quit one of the apps under **Also running**, or lock
and unlock the screen (⌃⌘Q), which always resets Secure Input.

## Build

Requires Xcode / Swift 6 on macOS 14 or later.

```sh
./scripts/build.sh            # → build/Secure Input Holder.app
./scripts/build.sh --install  # also copies it to /Applications
```

The app is ad-hoc signed and not sandboxed, because it has to read other processes and quit them.

## License

MIT
