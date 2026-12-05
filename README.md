# WebBlocker

A macOS menu bar app that blocks distracting websites in **every browser** so you can focus.
It is written entirely in Swift and builds with the **Xcode Command Line Tools only** — no Xcode project, no third-party dependencies.

- **Block any site, system-wide.** Safari, Chrome, Firefox, Edge, Arc… all of them.
- **A block message.** Plain HTTP requests get a "This site is blocked" page. HTTPS sites cannot show a page without a trusted certificate, so the browser shows a connection error *and* WebBlocker shows a floating notice: "youtube.com is blocked".
- **Add whenever you want, change only at planned times.** Sites can be added at any moment, but editing or removing them is only possible during the *edit windows* you choose (for example "weekends, 10:00–11:00").
- **Hard to switch off on impulse.** Turning blocking off, or quitting the app while blocking is on, requires an administrator password.
- **Keeps blocking no matter what.** The block is enforced by a root helper, so it survives quitting or force-quitting the app and restarting the Mac. Manual edits to `/etc/hosts` are reverted within seconds.

## Requirements

- macOS 13 Ventura or later.
- Xcode Command Line Tools with Swift 6 or later: `xcode-select --install`. (A full Xcode installation works too.)

## Build and install

```bash
make            # builds build/WebBlocker.app (release, ad-hoc signed)
make test       # runs the unit tests
make install    # copies the app to /Applications, installs the helper (asks for your password) and opens it
```

You can also build with `make` and simply open `build/WebBlocker.app`: on first launch it offers to install the helper and asks for an administrator password. Install the app in its final location (for example `/Applications`) before installing the helper, because the login item points to that copy.

Upgrading from FocusBlocker (the former name of this app)? Installing WebBlocker takes over its helper and keeps the block list, the edit windows and the on/off state. Afterwards, move the old `/Applications/FocusBlocker.app` to the Trash.

Optional build settings:

| Variable | Example | Meaning |
| --- | --- | --- |
| `ARCHS` | `ARCHS="arm64 x86_64" make` | Universal binary |
| `SIGN_IDENTITY` | `SIGN_IDENTITY="Developer ID Application: …" make` | Sign with your certificate (hardened runtime) instead of ad-hoc |
| `CONFIGURATION` | `CONFIGURATION=debug ./Scripts/build-app.sh` | Debug build |

## Using WebBlocker

1. Open WebBlocker from the menu bar (shield icon) → **Open WebBlocker…**
2. Type a domain or paste a URL (`youtube.com`, `https://www.reddit.com/r/all`…) and press **Add**.
   The whole domain is blocked, including its `www.`, `m.` and `mobile.` versions; paths are ignored.
3. Click **Turn On**. New connections to those sites now fail in every browser.
4. Under **Edit windows**, choose when the list may be changed (for example weekends 10:00–11:00).

### The rules

| Action | When it is allowed |
| --- | --- |
| Add a site | Always |
| Edit or remove a site | Only inside an edit window (or while no edit windows exist) |
| Turn blocking on | Always |
| Turn blocking off | Administrator password required |
| Quit the app while blocking is on | Administrator password required (quitting turns blocking off) |
| Change the edit windows | Inside an edit window, otherwise administrator password required |

Notes:

- While no edit windows are configured, the list can be edited at any time — add windows to protect it.
- Windows repeat every week. An end time earlier than the start time means the window ends the next day; equal start and end times mean 24 hours.
- Quitting while blocking is off needs no password. Logging out, restarting or shutting down is never blocked; blocking simply continues after the restart.
- If the app is force quit, the helper keeps blocking and launchd starts the app again. (If you launched the app yourself right before installing the helper, this protection starts with the next launch at login.)
- For a stronger commitment, use a standard (non-administrator) macOS account and let someone else keep the administrator password.

## How it works

```
WebBlocker.app  (runs as you)                       com.webblocker.daemon  (runs as root, LaunchDaemon)
┌───────────────────────────────┐   JSON lines over  ┌─────────────────────────────────────────────────┐
│ menu bar icon + window        │ ── Unix socket ──▶ │ rules (edit windows, admin checks)              │
│ administrator prompts         │                    │ state.json in a root-only folder                │
│ floating "site is blocked"    │ ◀─ notify(3) ───── │ managed block in /etc/hosts (re-applied / 10 s) │
│ notice                        │   change signals   │ lo0 alias 127.0.0.234                           │
└───────────────────────────────┘                    │ :80 block page · :443 TLS SNI listener          │
                                                    └─────────────────────────────────────────────────┘
```

- **Blocking.** The helper writes a marked block to `/etc/hosts` that points every blocked host name (plus `www.`, `m.` and `mobile.`) to `127.0.0.234` and `::1`, then flushes the DNS cache. Everything outside the markers is preserved.
- **QUIC is blocked while blocking is on.** Browsers can reuse a QUIC (HTTP/3) connection to one host for another without any name lookup: Google announces `www.youtube.com` on the connection of `www.google.com`, so Chromium browsers would skip `/etc/hosts`. The helper therefore blocks outgoing UDP port 443 with the macOS packet filter (anchor `com.apple/250.WebBlocker`; no system file is edited) and browsers fall back to TCP. Turning blocking off removes the rule.
- **Block message.** `127.0.0.234` is an extra loopback address, so the block servers never collide with your local development servers on `127.0.0.1`. They claim ports 80 and 443 on that address only: other programs can still listen on those ports on all addresses (`0.0.0.0`, `::`) without administrator rights, while connections to `127.0.0.234` keep reaching WebBlocker. Port 80 answers with the block page. Port 443 reads the TLS ClientHello to learn the requested site (SNI), records the attempt and closes the connection; the app then shows its notice.
- **Rules are enforced by the helper**, not the app. The block list lives in `/Library/Application Support/WebBlocker/state.json`, which only root can write, and every request is checked against the edit windows by the helper itself.
- **Administrator checks** use Authorization Services. The app shows the standard macOS password dialog for the right `com.webblocker.admin` and passes the resulting authorization to the helper, which verifies it. The right requires an administrator, is never shared with other processes and is single-use. Commands run as root through `sudo` are trusted as well.

### Installed files

| Path | Purpose |
| --- | --- |
| `/Library/PrivilegedHelperTools/com.webblocker.daemon` | Helper (daemon, installer and command line tool) |
| `/Library/LaunchDaemons/com.webblocker.daemon.plist` | Starts the helper at boot and keeps it running |
| `/Library/LaunchAgents/com.webblocker.agent.plist` | Starts the app at login and relaunches it if it is force quit |
| `/Library/Application Support/WebBlocker/state.json` | Block list, edit windows, on/off state |
| `/Library/Logs/WebBlocker/daemon.log` | Helper log |
| `/var/run/com.webblocker.daemon.sock` | Socket the app talks to |

## Command line

The helper doubles as a command line tool:

```bash
/Library/PrivilegedHelperTools/com.webblocker.daemon status
```

```bash
/Library/PrivilegedHelperTools/com.webblocker.daemon add youtube.com reddit.com
```

```bash
sudo /Library/PrivilegedHelperTools/com.webblocker.daemon deactivate
```

Other commands: `remove <domain>`, `activate`, `events`, `install`, `uninstall`, `help`.

## Uninstall

From the app: **Helper → Uninstall…**, or from Terminal:

```bash
make uninstall
```

This stops the helper, removes its files, the login item, the authorization right and every WebBlocker entry from `/etc/hosts`. The block list is kept in `/Library/Application Support/WebBlocker`; pass `--purge` to the helper's `uninstall` command to delete it as well.

## Limitations

- **HTTPS sites show a browser error, not a page.** Showing a page would require installing a trusted root certificate, which WebBlocker deliberately does not do. The floating notice explains the error instead.
- **Domains, not paths.** `youtube.com/shorts` blocks all of `youtube.com`. Subdomains other than `www.`, `m.` and `mobile.` (for example `old.reddit.com`) must be added explicitly.
- **Open connections.** Tabs that are already open may keep working for a short while, because browsers reuse existing connections and cache DNS answers for about a minute. Reload or reopen them.
- **All QUIC traffic is affected while blocking is on.** Websites work normally over TCP, but software that needs UDP port 443 (some VPNs) may not connect.
- **Other servers on ports 80 and 443.** If another program listens on port 80 or 443 on all IPv6 addresses (`::`), browsers can reach it for a blocked site through the IPv6 entry (`::1`) and show its answer, or a certificate error, instead of the block page or notice. The site itself stays blocked.
- **Resolvers that bypass `/etc/hosts`.** Browsers normally consult `/etc/hosts`, even with secure DNS enabled, but proxies, some VPNs or a browser configured to resolve names elsewhere can bypass it.
- **Administrators can always undo it** (for example with `sudo` or by uninstalling). WebBlocker adds friction; it is not a parental-control product.
- Blocking applies to every user account on the Mac.

## Development

```bash
make test        # unit tests (Swift Testing)
make snapshots   # renders the main screens with sample data into build/snapshots
make dev-daemon  # helper without root: manages build/dev/hosts, block pages on ports 8080/8443
make dev-app     # (another terminal) the app connected to that development helper
make verify-ports  # helper installed, blocking on: checks that other programs can still listen on ports 80/443
```

The app icon is drawn in `Resources/AppIcon.svg`. After editing it, run `make icon` to rebuild `Resources/AppIcon.icns` (needs `brew install librsvg`).

Debug builds of the app also save PNGs of their own windows when `WEBBLOCKER_CAPTURE_DIR` is set and the process receives `SIGUSR1`.

Project layout:

```
Package.swift
Sources/WebBlockerCore/     shared models, rules, IPC protocol, hosts file, TLS/HTTP parsing
Sources/WebBlockerDaemon/   root helper: IPC server, enforcement, block servers, installer, CLI
Sources/WebBlockerApp/      menu bar app (AppKit + SwiftUI)
Tests/WebBlockerCoreTests/  unit tests
Resources/                    Info.plist, app icon (AppIcon.svg is the source of AppIcon.icns)
Scripts/                      build-app.sh, generate-icon.sh, verify-port-sharing.py
```

To use your own identifiers, change the reverse-DNS names in `Sources/WebBlockerCore/Identifiers.swift`, `Resources/Info.plist` and `Scripts/build-app.sh`.
