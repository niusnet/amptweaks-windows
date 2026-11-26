# AGENTS.md

Windows port of [thesammykins/amptweaks](https://github.com/thesammykins/amptweaks). The CLI is `bin/amp-tweaks.ps1` (PowerShell 5.1 and 7); `addon.py` and the tweaks stay as close to upstream as possible so upstream changes merge cleanly, with Windows-only behaviour behind `WINDOWS` in `addon.py`.

Tweaks run inside Amp's web client (SvelteKit, Tailwind) loaded through a local proxy. Amp ships often, so tweaks have to expect its DOM to move.

## Building a tweak

- One folder per tweak: `tweaks/<name>/` (bundled) or `%APPDATA%\amp-tweaks\<name>\` (personal; `~/.amp-tweaks` on the Mac original), holding its `.js` and/or `.css`. A personal folder with the same name overrides the bundled one. Files are served as `<name>/<path>`.
- A folder with an `index.js` is an ES module tweak: only `index.js` loads (as `type=module`) and it imports the rest by relative path. Without one, every `.js` loads as a classic script in name order.
- Find Amp's elements by its `data-*` attributes (`data-sidebar-thread-id`, `data-thread-row-*`, `data-slot`), never by Tailwind classes.
- Style with Amp's tokens (`--color-*`, `--text-*`). To beat Amp's own `!important` rules, use `@layer amp-tweaks { … !important }`.
- Act through Amp, not around it. Clicks, navigation and menus go through Amp's own (hidden) rows. Space threads 500 if you follow their href, and Amp's buttons ignore synthetic `.click()`.
- For Amp's own data and commands (thread lineage, snooze, read state), call the SvelteKit remote functions Amp's UI calls, through `tweaks/focus-sidebar/amp/remote.js`: same origin, your session, and it finds a function's new hash after an Amp update. `/api/internal` needs a token a tweak doesn't have.
- Fail open. If a tweak can't find what it needs, leave Amp's UI visible.
- A tweak can import another tweak's modules by relative path (`../focus-sidebar/amp/nav.js`). Every tweak folder's files are served, on or off, and only enabled tweaks load.
- Amp can frame itself for the thread split (the proxy relaxes `frame-ancestors` and `X-Frame-Options` for same-origin frames only). Inside a frame only tweaks whose `tweak.json` has `"frames": true` load, and `<html>` has `data-amp-tweaks-frame`.
- Give a tweak a `tweak.json`: `title`, `summary`, optional `options` (`{key: {label, choices: [[value, label]…], default}}`, shown in the Tweaks menu and saved to `%APPDATA%\amp-tweaks\settings.json`; read them from `/__amp-tweaks/settings.json` and listen for the `amp-tweaks:settings` event), and `needs` (`"amp"` if it only uses Amp's web app and its API, `"this-mac"` (kept as the key; shown as "Uses this PC") if it needs the proxy's actions or the `amp` CLI, with `why`). The Tweaks menu groups and labels tweaks by it.
- Add a line to `changes.json` (newest first) when a tweak is added or changes in a way people would notice. It shows in the Tweaks menu's What's new.
- After restarting the proxy, quit and reopen Amp. While the proxy is down Amp opens a direct connection to ampcode.com, and later reloads can go over it without tweaks.

## When Amp changes under the hood

1. Run `amp-tweaks status` to see which layer broke: routing (WinINET can cache a failed PAC fetch and go direct with the setting still on; `amp-tweaks repair` fixes it), Amp not loading the tweaks (quit and reopen it), or Amp's markup (the sidebar line lists missing hooks from `AMP_HOOKS` in `tweaks/focus-sidebar/amp/dom.js`). Then check `%LOCALAPPDATA%\amp-tweaks\reports\errors.json`, `amp-tweaks logs` and `%LOCALAPPDATA%\amp-tweaks\logs\` (`amp-tweaks.err.log`, `watchdog.log`).
2. Add a temporary `zz-probe.js` that posts what it sees to `/__amp-tweaks/report?name=probe`, then read `%LOCALAPPDATA%\amp-tweaks\reports\probe.json`. Delete it when you're done.
3. Update the selectors in one place (in the focus sidebar, that's `tweaks/focus-sidebar/amp/`).
4. Prove it in the running app with a report or screenshot. This repo has no test suite, don't add one.

## Focus sidebar modules

Each file owns one job, so a change usually touches one file. Shared mutable state lives on `S` in `state.js`.

| To change | Edit |
| --- | --- |
| How Amp's sidebar is read (selectors, row signals) | `amp/dom.js` |
| Turning off Amp's own sidebar filters (time range, hide running, needs-you only) | `amp/view-state.js` |
| Opening a thread, warming it, and Amp's menu for it, through Amp's own row (thread-tabs uses it too) | `amp/nav.js` |
| Pin, retry, and Amp's snooze / read commands | `amp/actions.js` |
| Amp's thread lineage and snoozes (its sidebar's own queries) | `amp/list.js` |
| Calling Amp's remote functions (`/_app/remote/<hash>/<name>`, devalue, hash lookup) | `amp/remote.js` |
| What counts as working / needs you / done, grouping, search | `model.js` |
| Labels, kind order, timings, icons | `config.js` |
| A row's lines and hover buttons | `render/rows.js` |
| Sub-thread lines, colours, "N finished" | `render/tree.js` |
| Sections, ordering animation, header | `render/list.js` |
| Archive, undo, snooze, mark done, toasts | `actions.js` |
| Filter menu | `menu.js` |
| Swipes, keyboard, warming a thread before it opens | `input.js` |
| Refresh timing, Amp change detection | `live.js` |
| Saved prefs and caches | `store.js` |
| Thread data from the proxy and Amp's API | `data.js` |
| Look and feel | `focus-sidebar.css` |

## Demo pages and screenshots

`tweaks/focus-sidebar/_demo/` is a stand-in for Amp's sidebar with made-up threads (`threads.js`) that runs the real focus sidebar code, so you can try a change without the live app. Serve `tweaks/focus-sidebar` (`python3 -m http.server`) and open `/_demo/` (`?tweak=off` for Amp's own list, `?mode=project` or `?mode=day`). `node tweaks/focus-sidebar/_demo/shoot.mjs [name…]` re-renders the screenshots in `tweaks/focus-sidebar/images/` for the tweak's README. The `_` prefix keeps the loader from injecting the demo into Amp. `tweaks/_thread-demo/` does the same for Amp's thread pane and rail and runs the thread tweaks (`?tweaks=quick-replies,thread-outline`, or `?tweaks=off`). Serve the repo root and open `/tweaks/_thread-demo/`. `node tweaks/_thread-demo/shoot.mjs [tweak/shot…]` writes each tweak's `images/`, including GIFs of the animations. Both shooters share `tweaks/_shoot/chrome.mjs`. Never screenshot the live app for a README: it shows real threads.

## Useful endpoints

- `GET /__amp-tweaks/data/threads.json`: thread ids and updated times from the `amp` CLI.
- `POST /__amp-tweaks/act/archive?id=T-…[,T-…][&undo=1]`: archive or unarchive, in order per thread.
- `GET /__amp-tweaks/tweaks.json`: every tweak, whether it's on, and its `tweak.json`.
- `GET /__amp-tweaks/changes.json`: the changelog for What's new.
- `GET /__amp-tweaks/settings.json`: each tweak's options with the chosen (or default) value. `POST /__amp-tweaks/act/setting?tweak=&key=&value=` sets one, checked against its `tweak.json`.
- `POST /__amp-tweaks/act/tweak?name=X&on=0|1`: turns a tweak off or on (edits `%APPDATA%\amp-tweaks\disabled`, like the CLI).
- `POST /__amp-tweaks/act/refs` with `{root, runner: {id, hostname}, paths}` → `{local, paths}`: whether the thread ran on this PC (its host names, or a runner id from `amp runner list`), and which paths exist under your home folder, resolved against the thread's root. No paths unless it ran here.
- `GET /__amp-tweaks/runners.json`: this PC's runners and the folders each serves.
- `POST /__amp-tweaks/act/serve?runner=…&dir=…`: `amp runner dirs add` for one of this PC's runners and a folder under your home.
- `POST /__amp-tweaks/act/open?path=…[&reveal=1]` or `?url=<GitHub commit>`: opens a file in your editor (Zed, VS Code, Cursor, `AMP_TWEAKS_EDITOR` as a full `.exe` path, else Notepad), selects it in Explorer, or opens a commit. Files never open with their default app, so nothing can be launched this way.
- `POST /__amp-tweaks/report?name=X`: writes the body to `%LOCALAPPDATA%\amp-tweaks\reports\X.json`.
