# T3 Usage Card

An always-visible usage card at the bottom of the [T3 Code](https://github.com/pingdotgg/t3code) sidebar. It shows what you spent today and how much of your rate limits you've used, for every connected provider (Codex, Claude, Antigravity, and more), as small bars.

> **macOS and Windows** · Works with T3 Code Desktop (Nightly, Beta, and stable).

## Screenshots

| Detailed ($) | Detailed (Tok) | Compact |
| --- | --- | --- |
| ![Detailed card in dollar mode showing daily spend, cache savings, margin-hatched bars, run-out alerts on the provider lines, and per-bar reset timers](screenshots/detailed-used.png) | ![Detailed card in token mode showing cached tokens read, per-provider tokens, and the same limit bars](screenshots/detailed-tokens.png) | ![Compact card showing total daily spend and stacked margin-hatched bars per provider](screenshots/compact.png) |

## Features

- **Today's usage ($ or tokens) & prompt cache**: the total, today's prompt cache line (**`⚡`** — dollars saved in `$` mode, cached tokens read + hit % in `Tok` mode, with the other metric on hover), and per-provider breakdown, with a **`$ | Tok`** toggle right next to the headline figure (or click the total in compact view to switch). Hover the total or any provider row to see the other metric (dollars ↔ tokens). Providers without rate limits (such as free OpenCode) appear in the same layout with an **`∞`** bar scaled to the current token decade (`100K`, `1M`, `10M`, …).
- **Rate limits against the clock**: 5-hour, weekly, monthly and per-model limits (such as Claude's weekly Fable limit), with the next reset clock time on the provider line and a precise reset countdown next to every bar (`47m`, `3h20`, `6d 14h`). The solid bar shows what you've used (or what's left in Left mode), in the provider's color, with rounded ends. Inspired by [`claude-mods`](https://github.com/augiefra/claude-mods), lighter hatching in the same color after the bar in Used mode shows your margin against an even pace through the window. Running ahead of the clock draws nothing extra: if that pace would empty the limit before its reset, the run-out alert says when. Only the percentage turns red, from 90% used.
- **Run-out alerts & daily budget**: when a weekly or 5-hour limit's pace would hit 100% before its reset, the row's label turns amber or red (`⚠ 5h`) and the provider line says when you'd be blocked, every limit in the rows' order, in place of the reset clock: `blocked › 5h → 04:40 PM · 7d → Sat`. A clock time for 5-hour limits (after the window's first 30 minutes), a day for weekly ones; hover the bar for the estimated time. The card never grows taller for an alert. Otherwise, hovering a weekly bar shows the remaining daily budget until reset.
- **Used / Left toggle**: it's the same setting as T3 Code's own usage panel, so both stay in sync.
- **Compact view**: one line per provider with stacked bars, both 5-hour and weekly percentages (or the single window for other providers), and shortened reset countdowns in parentheses (`38m`, `~3h`, `~4d`). Hover a line for full percentages and exact reset times. The button next to the Usage icon switches views, and the card remembers your choice.
- **Provider colors**: Codex black in light themes and white in dark themes, Claude orange, and Antigravity blue. Other providers use the colors T3 Code gives them.
- **Light on your limits**: the card refreshes every 3 minutes and when you come back to the window, from the data T3 Code already has. It never forces a rate-limit check.
- **Follows T3 Code's language**: English, plus a French translation.

## How it works

T3 Code's desktop app can load a [custom frontend](https://github.com/pingdotgg/t3code/blob/main/docs/user/custom-frontends.md) instead of its built-in one. This repository holds a small patch to T3 Code's web app: one new component and two lines in the sidebar. You can read it in [`patches/usage-card.patch`](patches/usage-card.patch).

`install.sh` (macOS) or `install.ps1` (Windows) downloads the source of the exact T3 Code version you have installed, applies the patch, checks it, builds it, and puts the result in `~/.t3-usage-card/frontend` (`%USERPROFILE%\.t3-usage-card\frontend` on Windows). Your servers, agents and settings are untouched.

## Requirements

### macOS

- macOS with the T3 Code desktop app (Nightly, Beta, or stable). Your version needs a matching release tag in T3 Code's repository. Published builds have one, though a Nightly's tag can show up a little after the app update.
- git and python3, from the Xcode command line tools: `xcode-select --install`
- [Vite+](https://viteplus.dev/guide/): `curl -fsSL https://vite.plus | bash`

### Windows

- Windows 10 or 11 with the T3 Code desktop app (Nightly, Beta, or stable). The installer finds it through its Windows uninstall entry; for an unusual install, set `T3_APP` to its folder. As on macOS, the version needs a matching release tag.
- git: `winget install --id Git.Git -e`
- [Vite+](https://viteplus.dev/guide/): `irm https://vite.plus/ps1 | iex`

No Python needed: Windows PowerShell 5.1, built into Windows, is enough.

## Install

### macOS

```sh
git clone https://github.com/augiefra/t3-usage-card.git
cd t3-usage-card
./install.sh --auto-update
```

The first run takes about a minute. Then, once, in T3 Code: open **View → Use Custom Frontend…**, paste `~/.t3-usage-card/frontend` (the script prints the full path), and choose **Trust and Use**.

### Windows

In PowerShell or Command Prompt:

```bat
git clone https://github.com/augiefra/t3-usage-card.git
cd t3-usage-card
.\install.cmd -AutoUpdate
```

`install.cmd` runs `install.ps1` without changing PowerShell's execution policy. If you prefer, run `powershell -ExecutionPolicy Bypass -File .\install.ps1 -AutoUpdate` instead. Then, once, in T3 Code: open the command palette (**Ctrl+K**), choose **Custom frontend → Configure…**, paste `%USERPROFILE%\.t3-usage-card\frontend` (the script prints the full path), and choose **Trust and Use**.

## Updates

The custom frontend has to match your T3 Code version, and Nightly updates almost every day.

- With `--auto-update` (macOS), a small background agent rebuilds the card whenever T3 Code updates, and checks once an hour as a fallback. It copies `install.sh` and `patches/` into `~/.t3-usage-card`, so you can safely delete the cloned repository afterward. T3 Code reloads its window by itself when the new build lands, and you get a notification.
- With `-AutoUpdate` (Windows), a per-user scheduled task named **T3 usage card update** checks at sign-in and every 15 minutes, and rebuilds when T3 Code reports a new version. Like on macOS, it copies `install.ps1` and `patches/` into `%USERPROFILE%\.t3-usage-card`, and you get a notification when a new build lands.
- If the patch doesn't apply to a new version, or the checks or build fail, nothing is installed and T3 Code keeps the previous card. You get one notification for that version.
- Without automatic updates, run `./install.sh` (or `.\install.cmd` on Windows) after each T3 Code update.
- Log: `~/.t3-usage-card/update.log`

Note that an automatic update reloads the T3 Code window, even while you're typing.

## Uninstall

1. In T3 Code, choose **View → Restore Bundled Frontend** (on Windows: command palette → **Custom frontend → Restore bundled frontend**).
2. Run `./install.sh --remove-auto-update` (or `~/.t3-usage-card/install.sh --remove-auto-update`). On Windows: `.\install.cmd -RemoveAutoUpdate`.
3. Delete `~/.t3-usage-card` (`%USERPROFILE%\.t3-usage-card` on Windows).

## Safety

A custom frontend runs with your desktop app's permissions: it can read your conversations and run commands through T3 Code. Read the patch before you trust it, and only install from a copy of this repository you trust.

This project isn't affiliated with T3 Tools. It was last checked against T3 Code `0.1.17-nightly.20261218.6399`.

## License

MIT. T3 Code is © T3 Tools Inc., also under the MIT license.
