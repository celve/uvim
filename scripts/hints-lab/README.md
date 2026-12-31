# Measuring click discovery

On a dedicated Mac, run `scripts/hints-lab/run.sh` from the checkout. It needs Xcode, XcodeGen, Python 3, Accessibility access for the terminal and the apps listed in [windows.sh](windows.sh). It downloads a signed portable copy of VS Code into a temporary directory unless `LAB_CODE` names such a copy. It uses a new Chrome profile per page. To reserve the display during GUI work, append the command that should wrap the window script.

Leave the Mac idle until the table appears in `build/hints-lab.txt`. The run brings apps to the front, opens public pages in Safari and Chrome and activates accessibility in Electron until the app quits. It closes the windows it opened in Finder and Safari and requests termination of apps it started. It uses the current window in other running apps, so arrange them first. Safari can keep browsing history. Do not run on a personal desktop with unsaved work.

Use the Release product next to its frameworks after `make build SCHEME=uvim-scan CONFIG=Release SIGN=-`.

```sh
build/Build/Products/Release/uvim-scan --app com.apple.finder
build/Build/Products/Release/uvim-scan record --app com.apple.finder --out window.json
```

Each line after the scan trace gives the kind, window-relative hit point and screen-relative frame. Use `--pid` in place of `--app` for a particular instance. Recording walks all children, including off-screen nodes. It keeps a fixed vocabulary of roles, subroles and actions, replaces other roles with AXUnknown and omits titles, values and identifiers. Review geometry and every string before sharing. Recording can fail on windows that change as they are read.

Before sharing a recording, check whether the widths of text or controls could reveal private content. The committed Slack fixture rounds up text, link and text-sized control widths to multiples of 16 points. The Finder, Settings, Mail and Notes fixtures use the same rounding for sidebar account or folder labels and controls. This step applies to the fixtures only. The recorder preserves geometry. The original hand-labelled regions stay fixed.

## Reading the table

First means the first timed scan of a fresh process, a new window or an existing window. After up to five immediate retries for a missing page or exhausted budget, the tool allows 2.5 seconds for Electron handlers. Times include all 20 warm scans. The 10th and 19th sorted times are p50 and p95. Accuracy compares the last warm scan with the recorded layout. A different window size prints `resized` in place of a score. Page, window size, scroll position, sign-in state and occluding windows can change. Recheck the screen before interpreting a change as a regression.

Use `make test-clickables` to replay the frozen trees without Accessibility access. It exercises the full walk, while live Chromium scans can use search. Each entry in `Tests/ClickablesTests/Corpus/expected.json` is one independently checked clickable area in window-relative points, [x, y, width, height], or a list of such rectangles for one wrapped link. Only one hit counts per area. The smallest containing rectangle wins. `AllowedMisses.json` lists known missing indices (zero-based) and the maximum extra hit count per window. Keep those limits separate from the hand labels.

The table includes the first warm scan after the pause. The same pause applies to every app so the idle interval is comparable. Standalone recording also waits 2.5 seconds for late handlers. New processes and Safari pages get six seconds to load without priming accessibility by polling. Allow another second for window creation, activation or termination and one second to move and resize a native window. These waits happen outside timed scans. On failure the table retains completed rows. Missing or resized windows suppress the overall score.

Recordings store opaque window regions. A live scan can also hit-test uncertain regions such as a transparent window interior. Replay has no access to those hit tests and treats uncertain regions as clear.
