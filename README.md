# amptweaks-windows

Load your own CSS and JS into the **Amp Windows app**, the same way you'd use a userscript in a browser. It ships with a handful of tweaks, each in its own folder so you can turn them off one at a time.

This is a Windows port of [thesammykins/amptweaks](https://github.com/thesammykins/amptweaks) (MIT), the Mac original by [thesammykins](https://github.com/thesammykins). The proxy addon, the loader and the tweaks are theirs and stay as close to upstream as possible; the installer, CLI, routing, certificate handling and the few Mac-specific bits were rewritten for Windows. It is an unofficial mod, not made or supported by Amp, and not supported by the original author.

> **Status: untested on real Windows.** It was ported and checked on Linux (PowerShell syntax and analyzer, the proxy and certificate end to end). See [Validation on Windows](#validation-on-windows) before relying on it.

## Install

In PowerShell (no admin rights needed, except that winget may ask once to install mitmproxy):

```powershell
irm https://raw.githubusercontent.com/niusnet/amptweaks-windows/main/install.ps1 | iex
```

Then quit Amp completely (including from the tray, if it's there) and reopen it. Run the same line again to update.

It needs git (`winget install -e --id Git.Git`). It installs mitmproxy with winget (`mitmproxy.mitmproxy`), or with `pip install --user mitmproxy` if winget isn't there, and Windows will show a security warning once when it trusts the local certificate: choose **Yes**.

## Uninstall

```powershell
irm https://raw.githubusercontent.com/niusnet/amptweaks-windows/main/uninstall.ps1 | iex
```

This puts your proxy script setting back the way it was, removes the certificate from your trusted roots, removes the scheduled task, and deletes the logs and app. Your own tweaks in `%APPDATA%\amp-tweaks` are left alone, and so is mitmproxy (`winget uninstall mitmproxy.mitmproxy`).

## How it works

Amp's Windows app is a shell around ampcode.com, so tweaks go in at the network rather than by patching the app.

- **Proxy**: mitmproxy (`mitmdump`) listens on `127.0.0.1:8787` with `addon.py`. A scheduled task, **amp-tweaks proxy**, starts it at logon for your user only, and restarts it if it exits.
- **Routing**: your Windows user proxy settings (`Settings > Network & internet > Proxy > Use setup script`, the WinINET `AutoConfigURL`) point at `http://127.0.0.1:8788/proxy.pac`, served by the same proxy. The script sends only `ampcode.com` through the proxy, with `DIRECT` as fallback; everything else goes direct. If you already had a setup script, it is remembered and put back on disable.
- **Certificate**: a local CA, created on your PC and restricted by X.509 name constraints to `ampcode.com`, so it cannot be used to intercept any other site. It is trusted in your **CurrentUser\Root** store only.
- **Injection**: the proxy adds one script tag to Amp's pages, and that script loads the tweaks.

If the proxy stops, Amp falls back to a direct connection and keeps working, just without tweaks.

Where things live:

| What | Where |
| --- | --- |
| The app (this repo) | `%LOCALAPPDATA%\amp-tweaks\app` |
| CA, previous proxy setting | `%LOCALAPPDATA%\amp-tweaks\ca`, `previous-proxy.json` |
| Logs | `%LOCALAPPDATA%\amp-tweaks\logs` (`amp-tweaks.log`, `amp-tweaks.err.log`, `watchdog.log`) |
| Reports from tweaks | `%LOCALAPPDATA%\amp-tweaks\reports` |
| Your tweaks, `disabled`, `settings.json` | `%APPDATA%\amp-tweaks` (the Mac version's `~/.amp-tweaks`) |

## Bundled tweaks

Each one is its own folder, so you can switch them separately. Most work in Amp alone; a few use this PC (the proxy or the `amp` CLI) and say so in the Tweaks menu. The screenshots come from demo pages with made-up threads.

### Tweaks menu (`tweak-settings`)

A button in Amp's left rail, above your profile, to turn each tweak on or off. A tweak with a script reloads Amp when you switch it; style-only ones switch in place. From the terminal, `amp-tweaks tweaks disable <name>` and `enable <name>` do the same: both write `%APPDATA%\amp-tweaks\disabled`, so the app and the CLI always agree.

What's new in the menu shows each change as a card, like Amp's own news card, with a button to turn that tweak on. The icon in its header says whether it works in Amp alone or uses this PC.

| Tweaks menu | What's new |
| --- | --- |
| <img src="tweaks/tweak-settings/images/menu.png" width="300" alt="The Tweaks menu, grouped into Works in Amp and Uses this Mac"> | <img src="tweaks/tweak-settings/images/news.gif" width="300" alt="The What's new card paging through changes and turning a tweak on"> |

### Puck (`puck`) — work in progress

**Partly broken and still changing. Don't rely on it yet.**

Amp's Call Puck button on every thread's message box shows your own Puck (copied from Amp's rail, so a custom character shows as Amp draws it), watching the pointer, with Amp's unread dot. Clicking it is Amp's own call. Hovering it shows Puck's latest line, with **Talk** (the call) and **Open Puck** (Amp's Puck window).

### Quick replies (`quick-replies`)

Amp's suggested replies fold into one chip. Hover or click it for the full list. When the agent is waiting on you, the chip shows a ? and the list starts with its question, which scrolls back to where it was asked. Picking a reply is a click on Amp's own reply button.

| Amp | Quick replies |
| --- | --- |
| <img src="tweaks/quick-replies/images/before.png" width="420" alt="Amp's suggested replies, cut off in a row"> | <img src="tweaks/quick-replies/images/open.gif" width="420" alt="One chip opening the agent's question and three replies"> |

### Thread outline (`thread-outline`)

What you asked, down the right of long threads, with the headings of the section you're reading. Beside images it tucks into a rail on the right edge; hover the rail to bring it back. It shows only when the window is wide enough.

<img src="tweaks/thread-outline/images/rail.gif" width="420" alt="The outline tucking into a rail beside images and sliding back">

### Clickable paths (`clickable-paths`)

In threads that ran on a runner on this PC, file paths Amp left as plain text (`C:\Users\…`, `src\app.ts`, or `/`-style) open in Zed, VS Code or Cursor (whichever you have; or set `AMP_TWEAKS_EDITOR` to an editor's full `.exe` path; Notepad otherwise), and commits open on GitHub in your default browser. Alt-click shows the file selected in Explorer. Amp's own file and commit links keep Amp's click; Alt-click shows the file in Explorer or opens the commit on GitHub. Orb threads and threads from other machines are left to Amp, which opens their files in its own tabs.

<img src="tweaks/clickable-paths/images/hover.png" width="420" alt="A file path in a reply, underlined under the pointer">

### Calm reading (`calm-reading`)

A little more space between lines, and inline code tinted instead of boxed.

| Amp | Calm reading |
| --- | --- |
| <img src="tweaks/calm-reading/images/before.png" width="420" alt="A reply with boxed inline code"> | <img src="tweaks/calm-reading/images/after.png" width="420" alt="The same reply with tinted inline code and more line spacing"> |

### Polish (`polish`)

Small fixes across Amp. For now: links to other threads and artifacts in a reply, which Amp cuts short, show their full title on hover.

### Runner folders (`runner-folders`)

When Amp can't resume a thread because this PC's runner doesn't serve its folder ("Runner does not serve directory …"), its message gets a button that serves that folder (`amp runner dirs add`). Only for runners on this PC and folders under your user profile; `amp runner dirs remove` undoes it.

<img src="tweaks/runner-folders/images/serve.png" width="520" alt="Amp's runner error with a button to serve the folder">

### Focus sidebar (`focus-sidebar`)

Swaps Amp's thread list for just the threads that need you and the ones still working. Screenshots: [tweaks/focus-sidebar](tweaks/focus-sidebar/README.md).

### Thread tabs (`thread-tabs`)

Middle-click a thread, in Amp's sidebar or the focus sidebar, to open it as a tab after the one you're in, without leaving it. The tabs sit in Amp's own tab row, beside Amp's tab for the thread you're in, and that one keeps its place when you switch. Opening a thread from the sidebar replaces the tab you're in, as in a browser. Middle-click or × closes a tab, and right-click opens Amp's menu for that thread. A thread that belongs to a Space opens in the Space, which has its own tabs. Each Amp window keeps its own tabs.

**Split with ⌥ (experimental)**, in the Tweaks menu: Alt-middle-click a thread, or Alt-click a tab, to open it beside the one you're in. The split is a second copy of Amp, so it uses more memory.

<img src="tweaks/thread-tabs/images/open.gif" width="500" alt="Two threads middle-clicked into tabs, one opened, another closed">

## Your own tweaks

Put `.css` and `.js` files in `%APPDATA%\amp-tweaks`, either loose or in a folder per tweak (`%APPDATA%\amp-tweaks\my-tweak\`). They load on every Amp page and reload when you save. Anything starting with `_` is skipped, and a folder with the same name as a bundled tweak replaces it. A folder with an `index.js` loads as an ES module, so it can split into files with `import`.

The installer adds `%LOCALAPPDATA%\amp-tweaks\app\bin` to your user PATH, so new terminals have `amp-tweaks` (`amp-tweaks.ps1` in PowerShell, `amp-tweaks.cmd` in cmd, or when PowerShell's execution policy blocks scripts).

```powershell
amp-tweaks tweaks                       # what's on
amp-tweaks tweaks disable focus-sidebar # turn a tweak off
amp-tweaks status                       # proxy, routing and certificate
amp-tweaks logs                         # follow the proxy log
amp-tweaks repair                       # make Windows re-read the proxy script
amp-tweaks disable                      # take everything out of the path (keeps the app)
```

Errors from tweaks are written to `%LOCALAPPDATA%\amp-tweaks\reports\errors.json`. [AGENTS.md](AGENTS.md) covers building tweaks and fixing them when Amp changes.

## If something's off

- No tweaks after installing: quit and reopen Amp, since connections it already had open skip the proxy.
- Tweaks stopped working: run `amp-tweaks status`. It says whether the proxy is up, whether Windows is still sending ampcode.com through it, whether the running Amp has loaded the tweaks, and whether an Amp update moved something the focus sidebar relies on. If routing says Windows is ignoring it, `amp-tweaks repair`, then quit and reopen Amp. The proxy also checks this every 5 minutes and fixes it itself.
- Amp looks broken: `amp-tweaks tweaks disable focus-sidebar` to rule the sidebar out, or `amp-tweaks disable` to take everything out of the path.
- Something else on 8787 or 8788: set `AMP_TWEAKS_PORT` / `AMP_TWEAKS_PAC_PORT` as user environment variables, then `amp-tweaks enable` again.
- A corporate proxy or a policy-managed proxy script: the installer replaces your user setup script while enabled. If your organization sets proxy settings by Group Policy, they may override it.

## Differences from the Mac version

- Keyboard shortcuts in the bundled tweaks still check the Mac keys (the focus sidebar's ⌃⌘A archive and ⌘Z undo use the Windows key as ⌘, which Windows often takes for itself). Mouse actions and Alt work the same.
- Puck's "Open Puck" uses the Mac app's native window and may do nothing on Windows.
- The demo pages and screenshot scripts (`tweaks/_demo`, `_thread-demo`, `_shoot`) are unchanged and look for Chrome at its macOS path; set `CHROME` to `chrome.exe` to use them.

## Requirements

Windows 10 or 11, the Amp Windows app, git, mitmproxy (installed for you with winget or pip) and the `amp` CLI for the focus sidebar's archive and thread list.

## Validation on Windows

Ported without a Windows machine. These need checking on Windows before relying on it:

1. `install.ps1` via `irm | iex` in Windows PowerShell 5.1 and in PowerShell 7: git clone, winget install of mitmproxy and that `mitmdump.exe` is then found (machine install in `C:\Program Files\mitmproxy\bin`), the pip fallback.
2. The CA is created (`ca/make_ca.py` inside the winget build's bundled Python), Windows' security prompt appears once, and `amp-tweaks status` reports `CA: trusted`. The Amp app (WebView2/Chromium) accepts a certificate from a name-constrained CA in CurrentUser\Root.
3. The scheduled task registers without admin rights, starts at logon with no visible window, and the proxy comes back after `Stop-Process -Name mitmdump`.
4. Setting `AutoConfigURL` plus the WinINET refresh makes the Amp app use the PAC without signing out; only ampcode.com goes through 127.0.0.1:8787 (other sites unaffected, e.g. check with a browser on Windows proxy settings).
5. `amp-tweaks status` shows `routing: on` (it relies on `Invoke-WebRequest` honouring the PAC; PowerShell 7's HttpClient may not, in which case it reports off-route wrongly), and `repair` actually clears a cached PAC failure.
6. Tweaks load in the Amp app, the Tweaks menu works, and `amp-tweaks tweaks disable/enable` and the in-app toggles agree.
7. clickable-paths on a thread from a local runner: `C:\...` and relative paths open in VS Code/Zed/Cursor, Alt-click selects the file in Explorer, commit links open in the browser. runner-folders: the "Serve … on this PC" button runs `amp runner dirs add` (check how the `amp` CLI is installed: `.exe` or npm `.cmd` shim).
8. The focus sidebar's thread list and archive via the `amp` CLI from the scheduled task's environment (PATH).
9. `amp-tweaks disable` restores a previously set proxy script (and clears it when there was none); `uninstall.ps1` removes the task, the certificate, the PATH entry and `%LOCALAPPDATA%\amp-tweaks`, keeping `%APPDATA%\amp-tweaks`.
10. Paths with spaces or non-ASCII characters in the user name.

## License

MIT, as the original. Copyright (c) 2026 thesammykins; Windows port (c) 2026 niusnet. See [LICENSE](LICENSE).
