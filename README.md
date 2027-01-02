<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="uvim's icon: a V's arm behind a glass block cursor on a black tile">
</p>

<h1 align="center">uvim</h1>

<p align="center">
  <b>System-wide Vim mode for macOS.</b><br>
  Vim motions and editing commands in the text fields of your Mac.<br>
  A free, open-source menu-bar app for macOS 14 or later.
</p>

<p align="center">
  <a href="https://www.uvim.app/"><b>www.uvim.app</b></a> ·
  <a href="https://github.com/celve/uvim/releases/latest"><b>Download</b></a> ·
  <a href="docs/tutorial.md">Tutorial</a> ·
  <a href="#what-works">What works</a> ·
  <a href="#where-it-works">Where it works</a> ·
  <a href="#development">Development</a>
</p>

<p align="center">
  <img src="docs/images/demo.gif" width="760" alt="A screen recording of uvim in five apps, with each key shown as it is pressed. In Notes, dw deletes a word and . repeats it. In TextEdit, 2dd deletes two lines. In Chrome, on DeepL’s translator, F then 3 jumps back to “3pm”, ct, deletes up to the comma, and “noon” is typed into the gap. In Stickies, on a party checklist, o opens a line below “Book the venue” and “Send the invites” is typed into it. Back in Notes, Esc enters Normal mode, /teh ⏎ finds a typo, ciw deletes it, “the” is typed in its place and Esc returns to Normal mode, n finds the next typo, and . fixes it too. In TextEdit, 4~ turns “nasa” into “NASA”. In Safari, on DeepL’s translator, in “Meet me at the north door.”, C deletes from “north” to the end of the line and “main gate.” is typed in its place. In Notes, A moves to the end of “Pick up the cake” and “ before noon” is typed there. In Chrome, Stickies, Safari and this last Notes scene, Esc then returns to Normal mode. It ends on uvim’s name, www.uvim.app and the Homebrew command.">
</p>

<p align="center">
  <sub><b>Notes, TextEdit, Chrome, Stickies and Safari.</b> A screen recording of uvim, with each key shown as it is pressed.</sub>
</p>

## Features

- **System-wide Vim.** Normal and Insert mode, and Visual mode where uvim can read the field, in the text fields
  of native apps such as Notes and TextEdit, browsers such as Chrome and Dia, and Electron apps such as Linear
  and Notion ([Where it works](#where-it-works)). No plugin per app.
- **Vim's grammar, not only `hjkl`.** Operators with motions and word objects, counts, registers, marks, `/`
  search and `.` repeat ([What works](#what-works)).
- **Autolearn.** Where uvim cannot write a field, it presses keys and, where it can read the field, checks the
  result of each step: when one does not land as planned, uvim undoes it and tries another way where it can, and
  otherwise beeps and stops. It learns which edits work in each kind of field and remembers that until the app
  updates ([how](#browsers-and-electron-apps)).
- **Your Mac stays yours.** Fields start in Insert mode, apps keep every ⌘ and ⌥ shortcut, terminals and code
  editors start Off, and password fields are never touched.
- **Private.** One permission, Accessibility, and no networking code of its own: the only traffic is an update
  check that asks first ([Privacy](#privacy)).
- **One command to install.** `brew install --cask celve/tap/uvim`, signed, notarized and self-updating.

## Install

```sh
brew install --cask celve/tap/uvim
```

Or [download the latest release](https://github.com/celve/uvim/releases/latest), unzip it, and move `uvim.app`
to `/Applications` before you first open it, so it can update itself. Open uvim: its **uvim Help** window walks
you through switching it on under **Accessibility**, and opens again from **uvim Help…** in its menu or when you
open uvim again. The **!** leaves its menu-bar icon within seconds; if it stays, see [Privacy](#privacy). Releases are signed, notarized
and update themselves, and `brew upgrade` updates a Homebrew install. New to Vim? Try the
[tutorial](docs/tutorial.md).

<details>
<summary><h3>Uninstalling</h3></summary>

To uninstall, switch **Start at Login** off, quit and delete the app, remove it from Accessibility in System
Settings → Privacy & Security, and from Input Monitoring if it is listed there, run
`defaults delete io.github.celve.uvim`, and delete `~/Library/Application Support/uvim`. For a Homebrew
install, `brew uninstall --zap --cask uvim` stands in for the quitting, the app, the settings and the folder;
**Start at Login** and the permission are still yours to clear.

</details>

<details>
<summary><h3>Upgrading from mvim</h3></summary>

The app was named mvim through version 1.0.0. Its identifier changed with the name, to
`io.github.celve.uvim` from `io.github.celve.mvim`, or from `com.loom.mvim` in older builds from
source, and to macOS those are different apps: the permissions, the settings, the beliefs file and
the login item stay with the old one. mvim 1.0.0 offers uvim as an update and then fails to install
it, because Sparkle looks in an update for an app with mvim's file name or identifier. So move over
by hand, once. This prints the identifier of the mvim you have, the old identifier below:

```sh
defaults read /Applications/mvim.app/Contents/Info CFBundleIdentifier
```

1. In mvim, switch **Start at Login** off, and wait until its checkmark clears: it switches in the
   background.
2. Quit mvim. If the old identifier is `com.loom.mvim` and you run Vibe, quit Vibe too (step 7 says
   why).
3. Remove mvim from Accessibility and Input Monitoring in System Settings → Privacy & Security.
4. Carry the settings and the beliefs file over before you open uvim for the first time, with the
   old identifier in place of `io.github.celve.mvim`:

   ```sh
   defaults export io.github.celve.mvim - | defaults import io.github.celve.uvim -
   ditto ~/Library/Application\ Support/mvim ~/Library/Application\ Support/uvim
   ```

   Text recording does not carry over: its setting is now `recordText` ([Diagnostics](#diagnostics)).
5. Install uvim as above, or [build it from source](#building-from-source), and grant
   Accessibility as on a first install. **Start at Login** can go back on.
6. Delete `mvim.app` and `~/Library/Application Support/mvim`, and run `defaults delete` with the old
   identifier.
7. If the old identifier was `com.loom.mvim` and you run Vibe, rebuild Vibe from a checkout whose
   `SynthTag.magic` is `0x4345_4C56`, as uvim's is ([Synthesized events](#synthesized-events)),
   before opening it again. A uvim and a Vibe with different tags each take the other's typing for
   yours, so Normal mode would run a dictated transcript as commands.

In a checkout cloned before the rename, `git remote set-url origin https://github.com/celve/uvim.git`
follows the repository to its new address, and `rm -rf mvim.xcodeproj .release/mvim.app` removes
what the old name's builds left.

</details>

<details>
<summary><h3>Building from source</h3></summary>

To build from source, you need Xcode 26 or later (the full app, not only its command-line tools),
[XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.45.1 or later (`brew install xcodegen`), and an
**Apple Development** signing certificate, which Xcode → Settings → Accounts → Manage Certificates…
creates.

1. Clone this repository and find your certificate's full name, the quoted text this prints. macOS
   keeps uvim's permissions only while its signature stays the same, and an ad-hoc signature changes
   with every build ([Signing](#signing)).

   ```sh
   security find-identity -v -p codesigning
   ```

2. Build it under that name, as `make release` alone asks for the Developer ID certificate that
   releases carry. Then copy it to where it will live, since [Start at Login](#start-at-login)
   remembers the path:

   ```sh
   make release SIGN="Apple Development: Your Name (XXXXXXXXXX)"
   rm -rf /Applications/uvim.app && ditto .release/uvim.app /Applications/uvim.app
   open /Applications/uvim.app
   ```

3. Grant the permissions and open uvim again, as in steps 2 and 3 above.

To update a build from source, quit uvim, run `git pull --autostash` and the same `make release`,
and copy the app again; the permissions carry over while the same identity signs it.

</details>

## Using it

Press **Esc** for Normal mode and `i`, `a` or `o` to type again. In Normal mode with nothing half-typed, Esc
still reaches the app, so press it twice to close a dialog; **⌃[** works like Esc, and it or **jk** can take
Esc's place under **Normal Mode Key**. The menu-bar icon shows the mode, and **Vim in _App_** sets each app to **Auto**, **Off**
or **Force**.

<details>
<summary><b>Menu-bar icons</b></summary>

| Menu-bar icon | Meaning |
|---|---|
| Outlined **i** or **r** | Insert or Replace mode: keys type |
| Filled **n** or **v** | Normal or Visual mode: keys are commands |
| Dashed square | uvim is not working in a field |
| Slashed square | **Vim Mode** is off |
| **!** | Accessibility is not granted, or the input tap is not running |

</details>

<details>
<summary><b>Keys, input methods and the menu in full</b></summary>

A field starts in Insert mode. Moving between the blocks of one document, as in Notion, keeps the mode you
were in.

**Esc** enters Normal mode, leaves Visual mode and cancels a half-typed command. In Normal mode with nothing
half-typed it still goes to the app: press Esc twice to close a dialog, a popup or Spotlight from a field.

**⌃[** does the same, except that uvim keeps it in Normal mode too. It is Control and the key to the right of
P, whatever the keyboard layout, and it works whichever key you choose. To leave Esc to the apps, for their own
cancels and dialogs, choose **⌃[** or **jk** under **Normal Mode Key**.

**jk** enters Normal mode once you choose it under **Normal Mode Key**: type `j`, then `k` within 200 ms, in Insert or
Replace mode. Neither letter reaches the app, and Esc is left to the apps. Press ⌃[ where `jk` does not work: to leave
Visual mode, to cancel a half-typed command, and while an input method is selected. To tell `jk` from a word, uvim holds each `j` back until your next
key, or for 200 ms, so a `j` shows up that much later. It gives the `j` back at once before any other key, a click or
a change of app.

- To type the letters `jk` themselves, as in Dutch *gelijk*, pause after the `j`.
- It is off while an input method is selected, whose syllables can begin with `j`, and in apps where Vim is **Off**. In an
  app set to **Force** it works in the whole window, as ⌃[ does there.
- A text expander or another app that watches your keys does not see a `j` that you paused after, or that ⌃[
  followed.

**With an input method** such as Shuangpin, letters still underlined with candidates are the input method's:
Esc goes to it, which cancels them, and you stay in Insert mode; a second Esc enters Normal mode if it is your
**Normal Mode Key**. ⌃[ keeps the letters as typed and enters Normal mode at once. While letters are pending,
Normal-mode commands beep, except `i`, and `.` does not repeat an insert typed with an input method. This was
measured with Apple's Shuangpin in Chrome and in native fields, and native fields work the same with any input method that marks its
letters, as Apple's do. Elsewhere, such as Sogou, WeType or Rime in Chrome, Dia or an Electron app, Esc and ⌃[
work as they do without an input method.

The menu-bar icon shows the mode as a letter in a square:

| Icon | Meaning |
|---|---|
| Outlined **i** or **r** | Insert or Replace mode: keys type |
| Filled **n** or **v** | Normal or Visual mode: keys are commands |
| Dashed square | uvim is not working in a field |
| Slashed square | **Vim Mode** is off |
| **!** | Accessibility is not granted, or the input tap is not running |

Where uvim can set the selection, Normal mode also draws a block cursor. Nothing shows a half-typed command,
or a `/` search as you type it. A click cancels either, and so does a key the app keeps. A command's keys go
only to its own app, and a click, or another app coming to the front, while it runs stops it there.

In Insert mode uvim takes only ⌃[ and the **Normal Mode Key** you chose. In Normal and Visual mode apps still
keep every ⌘ and ⌥ combination, Esc unless it is your Normal Mode Key, Home, End, Page Up and Page Down, the function keys, and
every ⌃ combination but ⌃[, ⌃R and ⌃V, and ⌃F and ⌃B while
[the app's own page keys](#native-word-paragraph-and-page-keys) are on. So ⌃A, ⌃E and ⌃K work
as in any Mac text field, and a key uvim does not know beeps instead of typing.

The menu is uvim's whole interface:

- **Vim Mode** turns uvim off everywhere until you turn it back on or uvim starts again.
- **Normal Mode Key** is Esc until you choose ⌃[ or `jk`, and applies to every app. ⌃[ works whichever you choose.
- **Vim in _App_** chooses, per app:
  - **Auto**: uvim works in text fields, text areas and combo boxes, but never in password fields.
  - **Off**: uvim leaves the app alone. Terminals and code editors start Off: Terminal, iTerm2, kitty,
    Alacritty, WezTerm, Ghostty, Warp, Visual Studio Code, Cursor, Xcode, Zed, VimR, Neovide and the
    JetBrains IDEs.
  - **Force**: for apps that expose no text field to Accessibility. uvim drives the front window without
    reading it, with arrow keys and ⌘Z, ⌘X, ⌘C and ⌘V, and a click returns to Insert mode.
- **Keyboard Navigation (beta)** turns on [click labels and scroll keys](#keyboard-navigation-beta), and
  **Navigation in _App_** then says whether the front app has them, whatever Vim does there.
- **Capabilities in _App_** shows what uvim can do in the current field, starting with what it learned to
  switch off in fields like it, and lets you override it; a badge on it counts what is off here.
- The status rows report the input tap and Accessibility. Until Accessibility is granted its row opens the Help
  window's Get Started, and after that its System Settings pane. An **Input Monitoring** row joins them only where macOS refuses uvim its tap
  ([Accessibility and the keyboard tap](#accessibility-and-the-keyboard-tap)).
- [**Start at Login**](#start-at-login) and, below it, **Open Beliefs File**, which opens the
  file that keeps your choices and what uvim has learned.
- **Check for Updates…** checks for a newer release now; while one that a daily check found is waiting,
  it reads **Update to uvim _X_…** instead. **Check for Updates Automatically** switches the daily check
  on or off, and **Receive Beta Updates** offers betas as well as releases. A Debug build has none of
  these rows ([Updates](#updates)).
- **uvim Help…** opens the Help window: **Get Started** checks off Accessibility and your
  first command, with a practice text to try it in, **Keys** and **Icons** are a cheat sheet, and each links the
  [tutorial](docs/tutorial.md). It opens by itself only at a launch without Accessibility, and on Get Started until
  setup is done. Opening uvim while it runs, from Finder, Spotlight or Launchpad, shows it too, in case the menu
  bar hides uvim's icon. The practice text is the only field of uvim's own windows that uvim works in.

uvim also stands aside while macOS has Secure Event Input on, as it does in a password field.

</details>

## Keyboard navigation (beta)

Click and scroll with the keyboard. It is off until you choose **Keyboard Navigation (beta)** in the menu, and **Navigation in _App_** below it turns it off or on for one app.

| Key | What it does |
|---|---|
| `f` | Puts a short label on what uvim finds to click in the front window; type a label to click there |
| `F` | The same with a ⌘-click, which opens a link in a new tab |
| `r` `D` | The same with a right click, or a double click |
| ⌃\ | Starts [NAV](#nav), where all these keys work inside a text field too |
| `s` | Labels the panes uvim can scroll, a web page's lists, editors and sidebars too. Type a label to choose one for all the scroll keys |
| `j` `k` `h` `l` | Scroll down, up, left and right |
| `d` `u` | Scroll half a page down and up |
| `gg` `G` | Scroll to the top and to the bottom |
| Esc, ⌫ | While labels are up: put them away, take back a letter |

The letters are uvim's only while nothing you could type into has the focus; in a text field they type, or are
Vim's. A click puts the pointer back where it was. uvim beeps when it finds nothing to click or scroll, or cannot reach a target.

Scroll keys act on the pane under the pointer, or else on the window's largest visible scrolling area.
Press `s` to choose a pane instead. If a complete scan finds just one, uvim chooses it at once. A yellow outline briefly shows
your choice. Press `s` again to choose another, or `s` then Esc to go back to following the pointer when labels appear.
Switching windows or apps, clicking the mouse or leaving NAV clears the choice. Scrolling by hand keeps it.

### NAV

Press ⌃\ inside a text field or anywhere else: Control and the key above Return on a U.S. keyboard, whatever your layout
writes with it. Until you leave, all the keys above work and nothing is typed; the caret stays in the field. uvim's icon
in the menu bar turns into a filled **f** for as long as it lasts.

- `i` goes back to the field in Insert mode, and Esc in the mode Vim was in. While labels are up, Esc puts them away first.
  Where a label clicked something that takes the focus, as a click of the mouse there would, your keys go to that instead.
- It also ends when you click the mouse, switch apps, choose the label of a text field, enter a password field or
  open uvim's menu. Clicks and scrolls that uvim makes for you do not end it, nor does a focus that moves by itself.
- Shortcuts with ⌘ still reach the app, and one that puts you in another text field, as ⌘F does, ends NAV so that you can type there.
- ⌃ with an arrow still switches Spaces. Any other key beeps and does nothing. A menu that you opened by its label gets your
  keys while it is open.
- A Vim command that you had half typed is dropped, as Vim's own ⌃\ ⌃N does. Letters that an input method holds stay as they are.

<details>
<summary><b>Where letters do not work, and other limits</b></summary>

- When uvim cannot tell what has the focus it leaves letters to the app, and labels need ⌃\ before `f`: in a
  native window with nothing selected, such as Calculator's; on a button in a Chromium or Electron page whose
  caret is still in a text field; and for a quarter of a second after a click, an app switch or a key the app got.
- Terminals and code editors start with navigation off, as do canvas apps such as Figma, whose letters pick tools.
- Labels go away when you click or scroll, press a key they do not use, or when the window or the focus changes.
- A yellow outline briefly shows what you clicked or chose. With macOS's Reduce Motion on, or more than 200 labels up,
  there is no outline and labels do not fade.
- **partial** under the labels means that the app answered too slowly for uvim to find everything.
- A clickable part of a page that does not tell Accessibility so gets no label, and while Chrome's find bar is
  open only the browser's own buttons do.
- Where uvim finds that another window, or a card or menu of the page itself, covers a target, it does not
  click the cover: `f` works there in Safari and most native apps, and does nothing in Chromium pages. It can miss a
  cover drawn inside a native window, or one that a slow page has only just drawn.
- In a web page or web app, `s` labels frames, and also the lists, trees, tables, code editors and focusable groups that are
  at least 120 by 90 points and narrower than the page, the outer one of two. No attribute says which of these scroll: keys on one that
  does not scroll the page around it, or nothing. A section of another kind, VS Code's terminal among them, gets no label.
- Without a choice, a section can take a scroll meant for the page around it, and there `d` and `u` move by half the page. The same goes
  for the page chosen by its label where sections fill it.
- Safari gives a list the size of all it holds and leaves plain boxes out. There a label can stand beside a list that is wider than its
  pane, a message list drawn as Slack's is moved by the page's label, and a chosen list that scrolls out of its pane gives up the choice.
- In Chrome and Electron, a chosen list can scroll out of view with the pane around it, as the first of a sidebar's lists does at `G`.
  The scroll keys then only beep, `gg` too, until it shows again or you choose with `s`.
- A pane that panes inside it cover completely gets no label. If they, or another app's window, come to cover the pane you chose,
  uvim beeps and keeps your choice until some of it shows again.
- In a web page, keys on a chosen pane that follow one another quickly act as one trackpad gesture, so a frame that passes does
  not catch them. A page can then bounce at its ends, and a `k` typed in the bounce can do little. `G`, `gg` and a turn between up or
  down and sideways wait for the gesture to come to rest, and a key after `G` or `gg` for the page, up to a quarter of a second. A gesture
  that begins on a frame that moves by itself can scroll that frame, and your own wheel or trackpad, used while you hold a key,
  can scroll the wrong pane.
- When the pane you chose is a frame of a web page and is at its end, as after `G`, another `j` scrolls the page around it, as a
  trackpad does there.
- In native apps, the first scroll key after a trackpad swipe can do nothing if nothing glided on when your fingers lifted, and a
  second key soon after it too. Press it again. We have seen this with simulated swipes only.
- The menu that `r` opens in some Electron apps, such as VS Code, appears at the pointer instead of the target.
- In a web page with Vim in Normal mode, a page that moves the focus out of a text field by itself, on its own shortcut or
  not, can lose it to that field again. Press `i` first. Your clicks, labels and ⇧Tab keep the focus. After a click that
  leaves it in the field, as on a toolbar button, the block cursor is a thin caret until the next key.
- For 0.4 seconds after a ⌘ shortcut in NAV, until uvim sees the focus in another text field, a letter beeps and is
  dropped, the first of a fast search too. Where the app is slower to tell Accessibility, the next letters are commands,
  and where it takes over a second or never tells, NAV goes on; press `i` to type there.
- In a full-screen app that hides the menu bar, nothing shows that NAV is on.
- While navigation is on, uvim takes ⌃\ before an app that has it as a shortcut of its own.
- In a Chromium browser or an Electron app set to **Off** for Vim, navigation switches on its accessibility tree, until it quits.

</details>

## What works

A subset of Vim, in fields uvim can read and write, as in most native Mac apps:

| | |
|---|---|
| **Move** | `h` `j` `k` `l` and the arrow keys, `w` `W` `e` `E` `b` `B`, `0` `^` `$` `g_`, `gg` `G`, `+` `-` ⏎, `f` `F` `t` `T` `;` `,` |
| **Search** | `/` or `?`, the text, ⏎; then `n` `N`. Literal text, case-sensitive, wrapping around the end |
| **Marks** | `m` and a letter; then `'` or `` ` `` and the letter to jump back, in the same field, until its text is edited |
| **Operators** | `d` `c` `y` `g~` `gu` `gU` with a motion, `iw` `aw` `iW` `aW`, or doubled (`dd` `cc` `yy` `g~~` `guu` `gUU`), but not yet with `gg`, `g_` or a search as the motion |
| **Edit** | `x` `X` `s` `S` `r` `C` `D` `Y` `J` `gJ` `~` `p` `P` `.`, and `u` and ⌃R, which press the app's own ⌘Z and ⇧⌘Z; after `u` puts lines back, the cursor goes to the first of them, as in Vim |
| **Insert** | `i` `a` `I` `A` `o` `O` `gi` |
| **Visual** | `v`, motions or `iw` `aw`, then `d` `c` `y` `~` `u` `U` `>` `<`. A selection can end one character short of Vim's, and `V` and ⌃V select characters, not lines or blocks |
| **Counts** | Most commands take one, up to 999,999,999 as in Vim. `gg` `G` `C` `D`, the Insert commands, `u` and ⌃R ignore it, and `r` `p` `P` beep above 1,000 |
| **Registers** | `"a`–`"z` (`"A`–`"Z` append), `"0`–`"9`, `"-`, `"_`, `".`, `"/`, kept until uvim quits. `"+p` and `"*p` paste the Mac clipboard, but a yank does not copy to it |

`:` commands, macros, `z` commands and text objects other than words beep instead.

<details>
<summary><b>Everything that beeps</b></summary>

These beep instead: `:` and `q`, after which the keys you type run as Normal-mode commands; `@`; `z`
commands; the operators `=` `!` `gq` `gw`; text objects other than words (`ip` `i(` `i"` `it` …); the
motions `ge` `%` `(` `)` `H` `M` `L` `*` `#` `[[` `]]`; and `g-` `g+` `&` `gR` `Q`. So do `{` `}` `gj`
`gk`, unless [the app's own keys](#native-word-paragraph-and-page-keys) are on.

</details>

## Where it works

| Where | What uvim does there |
|---|---|
| Most native Mac apps, such as Notes and TextEdit | Reads and writes the field, with a block cursor in Normal mode |
| Chromium browsers and Electron apps, such as Chrome, Dia, Linear and Notion | Reads most fields and writes them where it can; elsewhere it presses keys and [learns](#browsers-and-electron-apps). In a field it cannot read, moves are approximate and some commands beep |
| Terminals and code editors | Off by default, so their keys stay theirs; choose **Auto** in the menu to change that |
| Apps that expose no text field | Off until you choose **Force**, which drives the window with arrow keys and ⌘Z, ⌘X, ⌘C and ⌘V |
| Password fields | Never |

Guides: [Apple Notes](https://www.uvim.app/guides/apple-notes) · [Compared with kindaVim](https://www.uvim.app/kindavim-alternative)

## Browsers and Electron apps

Where a field takes no writes, or uvim has learned that they fail, uvim presses keys instead (arrows, ⌃A and ⌃E,
⌘↑ and ⌘↓) with no block cursor, and checks each step where it can read the field. A write or app key that
fails its check three commands in a row is switched off for fields like that one until the app updates; the
app's own word and paragraph keys, and a text write the field accepts and then ignores, go off after one
failure. Failures under **Force**, on a capability you set yourself, and a few others such as a Backspace the
field ignores only stop the command. **Capabilities** in the menu lists what was learned, **Try Again** forgets
it, and **On …** and **Off …** override it, kept in [a file you can edit](#the-beliefs-file).

<details>
<summary><b>What else differs there</b></summary>

- `o` and `O` paste their new line, because ⏎ could send a message.
- Where each block of a page is a field of its own, as in **Notion**, `j` and `k` move by the rows you see and
  the mode stays from block to block.
- In a field uvim cannot read at all, and under **Force**, moves are approximate, deletes and yanks go through
  the clipboard, and search, marks and Visual mode beep.
- `j` and `k` count the lines Linear shows: a list's markers and to-do boxes are not lines, and a table's cells
  are lines in reading order.
- In a popup list such as Linear's ⌘K menu, pick the row from Insert mode.
- These apps keep their pages from Accessibility until something asks. uvim asks when you come to the app, if
  Vim or navigation is on there, and the app's accessibility support then stays on until it quits.

[How uvim presses keys there](#native-keys) is under Development.

</details>

<details>
<summary><b>The full account</b></summary>

Chromium browsers and Electron apps, such as Chrome, Dia and Linear, let uvim read a field, and some,
such as Linear in Dia, let it set the selection too, so uvim moves and selects there by writing it.
Where a field takes no writes, or uvim has learned that they fail, uvim runs the same Normal-mode
commands by pressing keys (arrows, ⌃A and ⌃E, ⌘↑ and ⌘↓) with no block cursor, and checks the field
after each step: when the field does not answer as planned, it beeps and stops rather than edit the
wrong text. In these apps `o` and `O` paste their
new line, because ⏎ could send a message. Blank lines are lines there as in Vim, except in a document
of more than about 250 paragraphs, a list's markers, to-do boxes and a code block's language label are
not, and a mention chip is one character on its paragraph's line, so `j` and `k` count the lines Linear
shows, and columns start after a list item's `• ` or `1. `. In a field uvim cannot read at all, and
under **Force**, moves are
approximate, deletes and yanks go through ⌘X and ⌘C so the clipboard is the register, and
search, marks and Visual mode beep. So does a count above 1,000 on a key uvim would repeat there:
no text stops it sooner.

Some editors make each block of a page a field of its own inside one editable page, as **Notion**
does. uvim reads that from the page, in a browser or an Electron app, with no list of sites: such a
field names a bigger editable field around itself. There `j` and `k` press ↓ and ↑, so they move by
the rows you see and cross from block to block, `gg` and `G` press ⌘↑ and ⌘↓, the mode stays as the
caret changes block, and what needs the whole text, such as `J`, a search or `gi`, beeps. After Esc
in Notion selects a block, `j` and `k` move that selection. An editor whose blocks are separate
fields with nothing editable around them gives uvim nothing to read, so there turn **Text covers
whole document** and **New field starts a session** off for the site yourself. uvim draws no block
cursor in a field it reads as one block: the cursor is a selection it would have to collapse before
each ↓ or ↑, in Notion a key pressed right behind that often does not move, and Notion shows its
formatting toolbar over any selection.

An input or a plain text area keeps uvim while a row of its popup list is highlighted, as in Linear's
⌘K menu or a search box's suggestions, though Chromium then calls that row, not the field, the focused
element. Pick the row from Insert mode: in Normal mode the arrow keys and ⏎ are Vim's motions. A
rich-text editor with anything in it still loses uvim while such a row is highlighted, because
nothing there tells uvim whether the editor has the focus. An empty one is a known limit: uvim cannot
tell it from an empty text area, so it keeps uvim, even if the page has moved the focus onto a row of
its list. uvim then stays in its mode, and in Normal mode it takes the keys meant for that row until
you press `i`.

uvim also learns. When one of the field's writes, or one of the app's keys uvim relies on, fails its
check (it lands wrong, or not within a quarter of a second) three commands in a row, uvim switches that
capability off for fields like the one it failed in until the app updates. A command where it works
starts the count over, and so does relaunching uvim; the app's own word and paragraph keys go off after
one failure. A text write, which is how uvim deletes and replaces text where the field lets it, goes off
after one failure too when the write returned no error and the check after it read exactly what the check
before it read: uvim takes that as a field that ignores text writes, so the first `dd`, `x` or `ciw` that
fails there is the last, and the next one presses Backspace. **Capabilities** then lists it first, under
**Learned for …** with the day it failed, and **Try Again** forgets it so uvim tries it afresh.
Some failures only stop the command: a key landing elsewhere in Chromium's rich text (other than a
key that was to select and left only a caret), a word key doing nothing in web content, a Backspace
the field ignores, anything under **Force**, and any capability you set yourself. uvim
also learns how a field counts caret positions: where the field's reads stop agreeing with it, it
stops trusting the caret (**Read caret** shows under **Learned for …** as Off) and treats the field
as one it cannot read, and a capability switched off while uvim misread a field comes back once it
counts that field anew, reading **Trying again here** in the menu.
**On …** and **Off …** override what uvim detected or learned, for one field, fields like it, a site
or the whole app. Those choices and what uvim learned are kept in a file you can edit as well:
**Open Beliefs File** opens it (see [The beliefs file](#the-beliefs-file)). **App's word,
paragraph & page keys**, off by default, hands `w` `e` `b` `iw` `{` `}` `gj` `gk` ⌃F ⌃B to the
app's own keys: see [Native word, paragraph and page keys](#native-word-paragraph-and-page-keys).

</details>

## Privacy

uvim needs one permission, **Accessibility**, under which it reads and edits the focused field, posts keys and
runs its keyboard tap. The tap sees every key you press, but uvim acts only on keys typed into a field it is
working in, and on [keyboard navigation](#keyboard-navigation-beta)'s while that is on. It never asks for **Input Monitoring**, but where that is switched off for uvim, macOS refuses the
tap: switch it on in the list the menu's **Input Monitoring** row opens, then quit and reopen uvim
([why](#accessibility-and-the-keyboard-tap)).

- **Network.** uvim has no microphone, keychain or networking code of its own; a release build's only traffic
  is [Sparkle](#updates)'s update check, which asks first.
- **What it records.** Its settings, its beliefs file and its log name the apps and websites you use. The log
  also records the Normal-mode commands you type, but never the text you insert or a command's operand, count
  or register (a unit test holds it to that), unless you turn on
  [text recording](#diagnostics); if uvim ever mistook the mode, some of your words could
  reach it as commands.
- **Clipboard.** uvim pastes through the clipboard into fields it cannot write, and restores the clipboard
  afterwards; in fields it cannot read, cut and copy use the clipboard itself.

## Reporting a bug

Open an [issue](https://github.com/celve/uvim/issues) with your macOS version, uvim's version (Finder's Get
Info, or `git rev-parse --short HEAD` for a build from source), the app (and site), the keys you typed, what
happened and what you expected, and a screenshot of the **Capabilities** menu. Attach the last hour of uvim's
log, after reading it, since it names apps and sites:

```sh
log show --predicate 'subsystem == "io.github.celve.uvim"' --last 1h --info --debug > uvim.log
```

Never post a `log collect` archive: it holds your whole system log. [Diagnostics](#diagnostics) explains how
to log the commands that succeed as well.

## Development

uvim builds with Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen), and `make test` runs
the engine's tests with no Xcode project and no permissions. Each section below opens in place;
[Building from source](#building-from-source) is under Install.

**Build and release**

<details>
<summary><h3>Make targets</h3></summary>

The Xcode project is generated from [`project.yml`](project.yml) by XcodeGen and built with
`xcodebuild`. `uvim.xcodeproj` is git-ignored: edit `project.yml`, then regenerate.

| Command          | Description                                                          |
| ---------------- | -------------------------------------------------------------------- |
| `make gen`       | Generate `uvim.xcodeproj` from `project.yml`                         |
| `make build`     | Generate, then build Debug to `build/Build/Products/Debug/uvim.app`  |
| `make run`       | Build, then launch the Debug `uvim.app`                              |
| `make test`      | Run the pure engine's tests: no Xcode project, no permissions        |
| `make test-clickables` | Run the pure Clickables tests with no Xcode project or permissions |
| `make test-nav` | Run the tests of navigation's keys, labels, scroll areas and click points, with no window: no permissions |
| `make test-hub` | Run the tests of which handler sees a key, what ends an exclusive grab and how a held key is given back, with no tap: no permissions |
| `make test-pointer` | Run the tests of a synthesized click's events and its fallback, which post none: no permissions |
| `make test-overlay` | Run the tests of where labels go on screens of any arrangement, and of how they fade: no permissions |
| `make test-pasteboard` | Run the pasteboard loan's tests on a private pasteboard: no permissions |
| `make test-beliefs` | Run the beliefs file's tests in a temporary directory: no permissions |
| `make test-prefs` | Run the Normal Mode Key's, update channels' and first command's tests, which store nothing: no permissions |
| `make test-press` | Run the tests of how long a mouse press is held, which post none: no permissions |
| `make test-tap` | Run the tests of when the keyboard tap may be created, which create none: no permissions |
| `make test-help` | Run the tests of the Help window's Get Started steps and when it opens, with no window: no permissions |
| `make test-keys` | Run the tests of the tapped keys' text under the current keyboard layout: no permissions |
| `make test-appcast` | Run the tests of the release script's merge of an update into the Sparkle feed: no permissions |
| `make release`   | Build Release, copy it to `.release/uvim.app`                        |
| `make dist`      | `release`, then notarize it and stage its update in `dist/`          |
| `make publish`   | `release`, then notarize it, stage its update and release it on GitHub |
| `make clean`     | Remove `build/`, `dist/` and the `.xcodeproj`                        |
| `make distclean` | `clean`, plus remove `.release/`                                     |

`make release` launches and installs nothing. `make clean` leaves `.release/` alone (see
[Start at login](#start-at-login)); `make distclean` removes it too. The Release build number is the
commit count, which is how [updates](#updates) are ordered. `make dist` and `make publish` need the
GitHub CLI, `gh`, and the certificate and credentials of
[Publishing an update](#publishing-an-update).

By hand:

```sh
xcodegen generate
xcodebuild -project uvim.xcodeproj -scheme uvim -configuration Debug \
  -derivedDataPath build build
```

</details>

<details>
<summary><h3>Project layout</h3></summary>

```
uvim/
├── project.yml                 # XcodeGen spec — 5 framework targets + the app
├── Makefile                    # gen / build / run / test / release / dist / publish / clean / …
├── Info.plist                  # Sparkle's feed and key, merged into the generated plist
├── uvim.entitlements           # intentionally empty — uvim runs non-sandboxed
├── LICENSE                     # GPL-3.0
├── .github/workflows/          # release.yml: a release from GitHub's runners; release-rehearsal.yml
│                               #   rehearses it on pull requests, short of notarizing
├── docs/
│   ├── images/                 # the README's icon and demo
│   └── release-notes/          # <version>.md: what that version's release notes open with
├── scripts/
│   ├── appcast/                # the Sparkle feed's reader and merger sparkle-release.sh builds
│   ├── beta-version.sh         # the next beta's version, for CHANNEL=beta
│   ├── cask.rb                 # the Homebrew cask each release fills in
│   ├── release-runner.sh       # the release workflows' Xcode, XcodeGen, keychain and keys
│   └── sparkle-release.sh      # notarizes, stages and publishes updates (make dist / publish)
├── Sources/
│   ├── Core/                   # Core framework — what the engine stands on: InputHub
│   │                           #   (one shared CGEventTap) and TapStanding (when it may be
│   │                           #   created), HelpGuide (the Help window's steps), KeyEvent/Mods, KeyVerdict (what a
│   │                           #   handler says of a key, and the key one holds), field reads
│   │                           #   (AX, MarkerText, WebAreaWalk), Synth (posted keys), Pointer (posted clicks and scrolls), Prefs,
│   │                           #   capability config (Surface, CapabilityConfig,
│   │                           #   CapabilitySeeds), SecureInput, LoginItem, Log.
│   │                           #   NO Keychain in uvim's copy.
│   ├── Clickables/             # Clickables framework (→ Core) — a window's visible click
│   │                           #   targets, scroll areas and pages' sections, from a tree of AX nodes (pure)
│   │   └── Runtime/            #   ClickableScanner: scans an app's focused window off the main thread
│   ├── Overlay/                # Overlay framework (AppKit only) — short labels over every app's
│   │                           #   windows; LabelLayout and LabelMotion say where and how (pure)
│   │   └── Runtime/            #   LabelOverlay: a click-through panel for each screen
│   ├── Nav/                    # Nav framework (→ Core, Clickables, Overlay) — keyboard navigation: what a key
│   │                           #   does, the labels' letters, where to scroll and click (pure)
│   │   └── Runtime/            #   NavController: joins the tap, the scans, the labels and the pointer
│   ├── Vim/                    # Vim framework (→ Core) — modal editing:
│   │   ├── Key,Model,Raw,      #   pure engine (no AppKit/AX; `make test` compiles this):
│   │   │   Logical,Physical,   #   the keystroke gate, vocabulary, parsing + key
│   │   │   State,Text,Loop,    #   assembly, planners, state + reducer, text math, the
│   │   │   Sim,Learn,Field,    #   command loop and step runner the runtime and the Sim
│   │   │   Utils               #   share, simulated host, the learner's beliefs, the
│   │   │                       #   field's reads, snapshot and capabilities, and what no
│   │   │                       #   folder fits: an input method's pending letters, where
│   │   │                       #   a command's keys go, the field typing reaches, uvim's
│   │   │                       #   own windows
│   │   └── Runtime/            #   tap routing, AX execution, Controller, Diag, PasteboardLoan,
│   │                           #   Beliefs (the beliefs file)
│   └── App/                    # uvim app — composition root: UvimApp (the menu-bar
│                               #   menu), HelpWindow (Get Started, Keys, Icons) and its
│                               #   PracticeField, AppModel, and Updater (Sparkle)
├── Tests/
│   ├── VimEngineTests/         # `make test`: the engine driven through Sim, as preconditions
│   ├── ClickablesTests/        # `make test-clickables`: the walk and its rules on made-up windows (Fixtures/)
│   ├── NavTests/               # `make test-nav`: navigation's keys, labels, scroll areas and click points
│   ├── KeyHandlersTests/       # `make test-hub`: which handler sees a key, what ends a grab, and where a held key goes
│   ├── PointerTests/           # `make test-pointer`: a click's events, and when an accessibility action stands in
│   ├── OverlayTests/           # `make test-overlay`: where labels go, across screens and over each other, and their fades
│   ├── PasteboardTests/        # `make test-pasteboard`: the paste's loan on a private pasteboard
│   ├── BeliefsTests/           # `make test-beliefs`: the beliefs file in a temporary directory
│   ├── PrefsTests/             # `make test-prefs`: the Normal Mode Key, update channels and first command
│   ├── PressHoldTests/         # `make test-press`: how long a mouse press is held
│   ├── TapStandingTests/       # `make test-tap`: when the keyboard tap may be attempted
│   ├── HelpGuideTests/         # `make test-help`: the Help window's steps, and when and where it opens
│   ├── KeyEventTests/          # `make test-keys`: a key's text under its own modifiers
│   └── AppcastTests/           # `make test-appcast`: a new update merged into the live feed
└── Resources/
    ├── AppIcon.icon/           # App icon: an Icon Composer document, edited in Icon Composer
    └── Assets.xcassets         # Accent color (still empty)
```

</details>

<details>
<summary><h3>Modules</h3></summary>

`uvim (app) → Vim → Core` and `uvim (app) → Nav → Clickables → Core`, one-way and compiler-enforced; the app also
imports Core directly, and Nav and Vim know nothing of each other. `InputHub` hands each key to both, and each answers
that the app gets it, that uvim keeps it, or that it is held until the next key or a time limit, as `KeyMap` in Vim has
the `j` of `jk` held. The hub then gives a held key back to its app, or drops it. Vim's
pure engine (everything under `Sources/Vim` except `Runtime/`) has no AppKit/AX dependency and is
unit-tested standalone via `make test`, with the pure Core files the Makefile lists. Only the app
links [Sparkle](https://sparkle-project.org), pinned to an exact version in `project.yml`.

`make test-clickables` compiles the pure files under `Sources/Clickables` (excluding `Runtime/`)
along with Core's scan deadline checks, and scans the windows in `Tests/ClickablesTests/Fixtures`,
one JSON file each, in the format `Fixture.swift` describes. `ClickableScanner`, in `Runtime/`, runs the
same walk on live AX reads and logs one line of counts and timings per scan under the `clickables` category.
`FocusTracker` has by then switched on the accessibility tree of a Chromium browser or an Electron app, which stays on
until the app quits; the first scan asks an Electron app for its full tree too. A scan asks their pages for
what a click could reach rather than reading every element.

`Overlay` depends on none of the others. `LabelOverlay`
draws a short text on each rectangle it is given, in Accessibility's screen coordinates, on one transparent
panel per screen that takes no click, key or focus. `LabelLayout` says where the texts go and `LabelMotion` how they
come and go; `make test-overlay` runs both, on real panels too.

`Nav` joins them. `NavReducer` says what a key does, and `NavController`, in `Runtime/`, does it: it exists only
while Keyboard Navigation is on, holds `InputHub`'s exclusive grab from the trigger key until the labels go away
or NAV ends, and logs counts and timings under the `navigation` category. The app tells it what has the focus, which Vim's
`FocusTracker` follows.

</details>

<details>
<summary><h3>Signing</h3></summary>

`project.yml` signs the two configurations differently, both under the team it names:

- **Debug** (`make build`, `make run`) signs with a stable **Apple Development** identity
  (`CODE_SIGN_STYLE: Automatic`) so the Accessibility grant persists across rebuilds — an ad-hoc
  signature would change every build and macOS would revoke the grant each time.
- **Release** (`make release`, `make dist`, `make publish`) signs with the team's **Developer ID
  Application** certificate, which is what Apple's notary service takes: under the hardened runtime,
  with a secure timestamp, and without `get-task-allow`, the entitlement that lets other processes
  attach a debugger. That holds for the app, its embedded frameworks and Sparkle's helpers. The style is
  `Manual` because Xcode's automatic signing cannot use Developer ID.

[`uvim.entitlements`](uvim.entitlements) stays empty under the hardened runtime too: Accessibility is a
grant, not an entitlement. The two configurations share one bundle identifier and differ in signature,
so going from a Debug build to a Release one on the same Mac, or back, costs the grant each time.

To build under a different team, change `DEVELOPMENT_TEAM` in `project.yml`: every `make build` and
`make release` regenerates the Xcode project from it, so a team picked in Xcode does not stick. Keep
that change out of pull requests.

Without those certificates, `SIGN` signs one `make build`, `make run` or `make release` another way,
leaving `project.yml` alone. `make run SIGN=-` signs ad-hoc: it builds anywhere, but macOS revokes
the grant at every build. `SIGN="<name>"` signs with another code-signing identity in the keychain,
such as your own Apple Development certificate or a self-signed one, named in full as
`security find-identity -v -p codesigning` prints it; switching to or from it costs the grant once,
and it persists across its builds. A `SIGN` build is not hardened: the hardened runtime loads an
app's frameworks only when they carry its team, and an ad-hoc or self-signed signature has none.
`make dist` and `make publish` refuse `SIGN`, since only `project.yml`'s Developer ID signature can be
notarized, and installs keep their grant only while updates keep it.

</details>

<details>
<summary><h3>Start at login</h3></summary>

The menu's **Start at Login** toggle registers uvim with `SMAppService.mainApp`, the API that
replaced `SMLoginItemSetEnabled`. The system owns the bit — nothing is mirrored into `Prefs`.
Three consequences worth knowing:

- **It needs a real signature.** `SMAppService` fails with `kSMErrorInvalidSignature` on a bundle
  that is not properly code-signed, so the toggle needs a build made with an Apple Development
  or Developer ID identity — see [Signing](#signing).
- **Registration records the bundle's path.** Move the app afterwards and the item still points at
  the old location; `make clean` strands one registered from `build/`, and `make distclean` or
  deleting the clone one registered from `.release/`. Register from wherever uvim will actually
  live, such as `/Applications`.
- **A denial in System Settings is one-way from uvim's side.** Switching the item off under System
  Settings → General → Login Items leaves the status at `requiresApproval` — registered but denied —
  and `register()` cannot clear it. The menu shows the toggle unchecked and grows an **Approve uvim
  in Login Items Settings** row.

A login-launched uvim keeps its Accessibility grant: same bundle, same signature.

</details>

<details>
<summary><h3>Updates</h3></summary>

Every build embeds [Sparkle](https://sparkle-project.org), but a build has update items only when
its Info.plist names both a feed and a public key. `project.yml` gives both to Release builds
alone, so a Debug build never updates. Release builds update themselves from this repository's
GitHub releases: the feed is the `appcast.xml` attached to the latest one.

- **Sparkle asks first.** On uvim's second launch it asks whether to check once a day, and
  whether to install what it finds without asking. **Check for Updates Automatically** in the
  menu changes the first answer; the checkbox in the update window changes the second.
- **Check for Updates…** checks now. When a daily check finds an update later than right after
  launch, the item reads **Update to uvim X…** instead: a menu-bar app has no window to bring
  forward, so Sparkle would otherwise open its window behind your work.
- **Betas are opt-in.** **Receive Beta Updates** in the menu has Sparkle offer the newest beta as well
  as the newest release, whichever is later, and checks at once. A uvim that never turns it on, and
  every uvim older than the item, sees releases alone. Turning it off leaves a beta installed until a release
  later than it comes out; uvim never offers an older version. The item is dimmed while Sparkle is
  checking, offering or installing an update, and from when Sparkle has downloaded one until uvim quits:
  Sparkle offers what it already has before it reads the feed again, so the change would not reach it.
- **Grants survive an update** because TCC holds them against the app's designated requirement,
  and `make publish` refuses a build that fails the current release's — see below.
- **An update is notarized like a download.** Sparkle removes the quarantine mark from what it
  installs, so Gatekeeper never checks an update; `make dist` and `make publish` check it instead,
  and stage nothing else.
- **Sparkle updates only a copy it can replace.** One run from Downloads or from a disk image it
  cannot, and by default it does not say so: keep uvim in `/Applications` ([Install](#install)).
- **Homebrew updates its own install too.** `brew upgrade` installs the release its cask names when
  the uvim it finds is older, quitting uvim and opening it again, and leaves alone a uvim that
  Sparkle has already updated. Both install the same notarized app. Homebrew never installs a beta.
- **What goes out:** a request to github.com for the feed, and the download when you install.
  Sparkle's anonymous system profiling stays off.

</details>

<details>
<summary><h3>Publishing an update</h3></summary>

Once, on the Mac you will publish from:

1. Check at [developer.apple.com](https://developer.apple.com/account) → Membership that the Apple
   Developer Program membership of the team in `project.yml` is active. Without it there is no
   Developer ID certificate and no notarizing.
2. Create the team's **Developer ID Application** certificate at
   [developer.apple.com](https://developer.apple.com/account/resources/certificates/add), choosing
   **G2 Sub-CA**: a certificate from Apple's original Developer ID authority, which Xcode's Manage
   Certificates may still issue, signs nothing after 2027-02-01. Keychain Access → Certificate
   Assistant → Request a Certificate From a Certificate Authority, saved to disk, makes the request it
   asks for; open the certificate it returns to put it beside its private key in this Mac's keychain.
   Only the team's Account Holder can, and a G2 certificate lasts a year.
3. Store credentials for Apple's notary service in the keychain, under a profile name you choose:

   ```sh
   xcrun notarytool store-credentials uvim-notary --apple-id <your Apple ID> --team-id <your team ID>
   ```

   It asks for an app-specific password: [account.apple.com](https://account.apple.com) → Sign-In
   and Security → App-Specific Passwords makes one. `make dist` and `make publish` take the
   profile's name from `NOTARY_PROFILE`.
4. Get the Sparkle key into the login keychain. `SPARKLE_PUBLIC_KEY` in `project.yml` already holds
   its public half, so on another Mac import the private half: run `make release`, which resolves
   Sparkle, then `build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -f <backup>`. A
   fork makes a pair of its own with `generate_keys` alone and commits the public key it prints.
5. Back the private key up — `generate_keys -x <file>`, then store the file somewhere safe.
   Installed copies check every update against that key, and `make publish` releases under no other.
6. `gh auth login`: the release is created with the GitHub CLI.
7. Check that the same login can push to the Homebrew tap, the repository `TAP` names in the
   `Makefile`: `make publish` writes each release's cask there as `Casks/uvim.rb`, filled in from
   `scripts/cask.rb`, and that file is never edited in the tap. A fork names a tap of its own and
   edits `scripts/cask.rb`, which names this repository, or empties `TAP` to publish no cask.

For each release, from a clean checkout of `main` on that Mac:

1. Bump `MARKETING_VERSION` in `project.yml` and merge it.
2. `NOTARY_PROFILE=uvim-notary make dist` builds the app, sends it to the notary service and waits
   for the answer, which Apple says typically comes within an hour, staples the ticket to
   `.release/uvim.app`, and stages `dist/uvim-<version>.zip`, its notes (GitHub's, from the merged
   pull requests, below `docs/release-notes/<version>.md` when that file exists), `appcast.xml` and
   `uvim.rb`, the cask naming that zip's checksum, without publishing anything. Allow the keychain
   prompts the first time.
3. `NOTARY_PROFILE=uvim-notary make publish` does all of that again, then creates release
   `v<version>` holding the zip and the appcast, and writes the cask to the tap. Installed copies
   find the release at their next check, and Homebrew at its next `brew update`.

Both notarize the app as a zip, staple the ticket to the app, which a zip cannot carry, and zip it
again, so Sparkle signs the archive that ships. `make dist` and `make publish` both stop when:

- `gh` is missing, no notary credentials are given, `SUPublicEDKey` is empty, or the feed is not a
  GitHub latest-release asset;
- the app is not signed with a Developer ID Application certificate, which a `SIGN` build and a
  Debug build are not;
- GitHub can write no release notes for `HEAD` because it is not pushed;
- the notary service does not answer that it accepted the app: a rejection prints the service's log,
  which names each file it objects to;
- the ticket cannot be stapled, or the app unpacked from the finished zip lacks its ticket or does
  not pass Gatekeeper as a notarized Developer ID app: the zip reaches `dist/` only after that;
- the appcast item came out unsigned because the key is not the one `SUPublicEDKey` names;
- `scripts/cask.rb` has lost the `@VERSION@` or the `@SHA256@` that a release fills in.

`make publish` also refuses to release when:

- the app does not satisfy the designated requirement of the latest release's app — TCC holds
  the Accessibility grant against that requirement, so every install would lose it. A
  Developer ID requirement names the team, not the certificate, so any Developer ID Application
  certificate of the same team satisfies it; for a deliberate change, such as moving to another
  team or a new identifier, `SPARKLE_NEW_IDENTITY=1 make publish` publishes anyway. Under a new
  file name and identifier, installs are still offered the update and cannot install it, since
  Sparkle looks in an update for the installed app's file name or identifier;
- `SUPublicEDKey` is not the latest release's. Installs check an update against the key they shipped
  with, and Sparkle takes a new key only from an update that keeps the Developer ID signature, never
  both changed at once; the script holds the key fixed, with no override. On a new Mac, import the
  original key with `generate_keys -f <backup>`; never paste a freshly generated one into
  `project.yml`;
- the tree has uncommitted changes, `HEAD` is not on `main`, `v<version>` exists, or the build
  number does not exceed the one the latest release's feed offers the installs it is for, which would
  ignore it: a release's the release it offers, a beta's every item;
- `gh` cannot push to the tap, asked before anything is notarized: once the release exists, a cask
  that cannot be written leaves Homebrew offering the version before it;
- GitHub cannot answer any of those questions: a failed read refuses rather than guesses.

The first release skips the checks against the latest release.

**Betas.** `CHANNEL=beta` makes `make release`, `make dist` and `make publish` work on a beta of the
version in `project.yml`, so bump `MARKETING_VERSION` to the coming release first. The build's version is
that version with `-beta.N` added, N one past the highest of its betas tagged on GitHub, and it is refused
once the release itself is tagged. A beta is notarized and signed as a release is, with the same
certificate and Sparkle key, and `make publish CHANNEL=beta`:

1. creates `v<version>-beta.N` holding the zip as a GitHub prerelease, never marked latest, so the feed
   stays on the latest release;
2. replaces that release's `appcast.xml` with one holding its release and this beta, the beta's item
   tagged `<sparkle:channel>beta</sparkle:channel>`. Sparkle offers a tagged item only to a uvim with
   **Receive Beta Updates** on; `gh release upload --clobber` deletes the old file just before it
   uploads the new one, so the feed is missing for that moment;
3. writes no cask: the cask's `livecheck` reads the item with no channel.

Homebrew's livecheck reads the same feed and, left alone, takes the newest item whatever its channel, so
`make publish CHANNEL=beta` first checks that the cask in the feed owner's `homebrew-tap`, whatever `TAP`
names, is one that skips the beta; a repository with no such cask has nothing to check. Only a release
published with this channel support writes that cask, and only such a release has the menu item, so the
first beta follows one. A beta also stops when the repository has no release yet, since the feed is the
latest release's.

A release keeps the feed's beta only while that beta's build is the later one, so the first release after
its betas drops them. Both keep one item per channel. A beta install moves to a release only when the
release's build is the higher, so release from a commit after the last beta's, such as the one adding
`docs/release-notes/<version>.md`: a release of the beta's own commit reaches every other install but
not that beta's.

If the upload fails after the prerelease exists, `make publish` says so and exits 1: run the
`gh release upload` it prints. In GitHub Actions a failed publish keeps `dist/` as the run's `dist`
artifact, so download its `appcast.xml` with `gh run download <run> -n dist` and upload that.

The cask is written last, after the release exists, so Homebrew never names a zip that is not there
yet. If that write fails, `make publish` says so and exits 1 with the release already made: commit
`dist/uvim.rb` to the tap as `Casks/uvim.rb` by hand.

`SPARKLE_KEY_FILE=<file>` signs with a key file instead of the keychain. `NOTARY_KEY=<.p8 file>` with
`NOTARY_KEY_ID`, and `NOTARY_ISSUER` for a team key, notarizes with an App Store Connect API key instead
of a keychain profile, and `NOTARY_APPLE_ID` with `NOTARY_PASSWORD` and `NOTARY_TEAM_ID` with an Apple
ID; the first of the three given wins. `TAP_TOKEN` writes the cask with a token of its own.

The zip holds the app with its ticket stapled, so Gatekeeper needs no network to check a copy
downloaded in a browser, and macOS opens it after its one confirmation for an app from the Internet.

**From GitHub Actions.** [`release.yml`](.github/workflows/release.yml) runs the same `make dist` or
`make publish` on one of GitHub's macOS runners, for `main` alone, once a reviewer of the repository's
`release` environment approves the run; only then can the job read the environment's secrets. Once:

1. Under Settings → Environments, create `release` before adding any secret: a run that names an
   environment the repository lacks creates it unprotected. Name yourself its required reviewer,
   allow deployments from `main` alone, and turn off the administrators' bypass. Leave **Prevent
   self-review** off while the account that starts runs is the one that approves them.
2. Make a Developer ID Application certificate for the workflow alone, as in step 2 above, so that
   revoking it after a leak stops only the releases it signed, and export it with its private key
   from Keychain Access as a `.p12`.
3. Add these secrets to the environment:

   | Secret | Holds |
   | --- | --- |
   | `DEVELOPER_ID_P12` | that `.p12` in base64, which `base64 -i <file>.p12` prints |
   | `DEVELOPER_ID_P12_PASSWORD` | its export password |
   | `SPARKLE_PRIVATE_KEY` | the backup of step 5 |
   | `NOTARY_API_KEY`, `NOTARY_KEY_ID`, `NOTARY_ISSUER` | an App Store Connect team API key with the Developer role: the `.p8` file's text, its key ID and the issuer ID, from Users and Access → Integrations once Apple has granted the team API access |
   | `NOTARY_APPLE_ID`, `NOTARY_PASSWORD` | or an Apple ID and an app-specific password made for the workflow alone |
   | `TAP_TOKEN` | a fine-grained token for the tap alone, with Contents read and write |

Then, with `MARKETING_VERSION` bumped on `main`, `gh workflow run release.yml` stages the release as
the run's `dist` artifact and `gh workflow run release.yml -f mode=publish` publishes it, each once
approved on the run's page; `-f channel=beta` does either for a beta instead. The build has the certificate in its keychain but no other secret, and
each later step holds only those it needs; the job deletes its keychain and key files when it ends and
stops after an hour, and a run that stops before the release is created publishes nothing.
[`release-rehearsal.yml`](.github/workflows/release-rehearsal.yml) runs the same steps short of
notarizing, with a throwaway identity and no secrets, on pull requests that change them.

</details>

**How it works**

<details>
<summary><h3>Accessibility and the keyboard tap</h3></summary>

Everything uvim does runs under Accessibility: reading and editing the focused field, posting keys,
and the tap that takes them. macOS decides once per process whether it may have such a tap, the first
time it looks while uvim is listed under Accessibility: at an attempt to create the tap, at a launch
that finds uvim listed and switched off, or when a process listed as off starts watching clicks. A
process turned down then gets no tap for as long as it runs, whatever is granted later; one launched
with Input Monitoring switched on for uvim is not turned down. Measured on macOS 14, 15 and 26, that
is why uvim behaves as it does:

- **At every launch without the grant, uvim opens its Help window** on Get Started, whose **Open
  Accessibility Settings** asks with macOS's own prompt, which lists uvim there, and opens the pane. Left to
  itself macOS asks only the first time an app ever uses Accessibility.
- **Until the grant, uvim does nothing else.** It makes no tap attempt and tracks no focus, and its
  icon shows **!**.
- **When the grant arrives**, which a 2 s poll sees, uvim attempts its tap. On its first launch ever,
  when macOS had no entry for it as it started, the tap comes in place, and so it does with Input
  Monitoring on. On any other launch that process was already turned down, so uvim starts a new uvim
  and quits. This handover takes a second or two and happens once: the new uvim never hands over
  again. It keeps **Vim Mode** as you left it, and a release asks its question about checking for
  updates again if you left it unanswered, as every launch does. Where uvim cannot start the new one,
  the menu reads **Input tap: not installed — quit and reopen uvim**.
- **A uvim that had the grant at launch and is still refused** has Input Monitoring switched off for
  it, which overrides Accessibility for a tap. Only then does the menu show the **Input Monitoring**
  row. Switching uvim on there counts from the next launch, which is yours to make.

</details>

<details>
<summary><h3>Diagnostics</h3></summary>

uvim records one line per **command decision** to `os_log`, under subsystem
`io.github.celve.uvim`. The unit is the decision, not the keystroke: what a reader wants back is
*"the engine believed X about this field, and X was false"*.

```sh
log show --predicate 'subsystem == "io.github.celve.uvim"' --last 1h --info --debug
log collect --last 2h --output uvim.logarchive     # the whole system log: share it privately
```

A command that did **not** fully succeed logs at `.default` and is persisted to disk for
free, surviving the quit a stranded user is about to perform. A clean command logs at
`.debug`, which is off until asked for:

```sh
sudo log config --subsystem io.github.celve.uvim --mode "level:debug,persist:debug"
sudo log config --subsystem io.github.celve.uvim --mode "level:default"    # off again — it is sticky
```

The renderers live on the engine types themselves, under a `// MARK: - Recorder` banner in
each type's file; `grep -rn '// MARK: - Recorder' Sources` is the index.

Six categories: `bind` (a field became vim's, with its whole capability resolution),
`cmd` (the anchor event), `settle` (a prediction the field did not meet, and what it
answered instead), `learn` (the evidence a command gave, a [belief](#learned-beliefs) that
changed, or the reason nothing was learned), `gate` (an
element that did not become a binding, and a web field's walk to its site) and `system` (the
tap or the login item failing). Every engine line carries `e<epoch>.c<seq>` — the binding
and the command — so `grep -E 'e12\b'` is the whole join. A bind line is `e12 …` and a
command line `e12.c47 …`; the word boundary catches both and keeps `e120` out.

Reading a `cmd` line, `steps=` is the ordered, payload-free plan, one character per step:

```
W setSelection   R replaceSelection   P press (P3 = three times)   T typeText
X clipboardCut   Y clipboardCopy      V clipboardInsert            G captureSelectedText
! settle         ? softSettle         C commit                     B bell
```

Order is the diagnostic — a `!` directly after a counted arrow `P` is a hard settle verifying
a blind keypress, which can never name the capability it failed, so it rings without teaching
the learner anything. The exception is `WP!`: Chromium lands a write at a paragraph's end on the
next paragraph, so uvim brings the selection back with ⇧← (or a caret with ⇧← ←), and that `!`
checks the write, which a failure blames (`fail=writeSelection`), except in a field whose plan
leaves out text no caret reaches, such as Linear's list markers and chips, where the keys after a
write work around the app's own lines. A `!` after a native key names that key, and a failure blames it
(`fail=lineStartKey`) when a caret key left a selection, when a key that was to select left only a
caret, when the field still reads as it did before the key although the key had somewhere to go,
or when the key landed somewhere else. In Chromium's rich text a landing somewhere else aborts
without learning when it is what the key leaves anyway, a caret for a caret key or a selection for a
selecting one. A `?` after ⌫ (`P?`, where the field takes no text writes) that still reads the
selection ⌫ was to delete, at the length the field had before it, means the field ignored the key: it
rings and stops the command as a `!` would, and blames nothing, since nothing else deletes there. Where a key's lane exempts a
failure from blame, a `learn` line says so: `evidence q=lineStartKey neutral why=paragraph-lines
seen=settle@1` (a line key off target in Chromium's rich text), `why=empty-paragraph` (a key from a
caret in an empty paragraph uvim could not give a line) or `why=web-content` (a word or paragraph key that stayed put in web
content).

Before an edit deletes or types over a selection, it checks the selected text: `ciw` is
`W!!R!CCC` with AX selection writes and `P2P5!!P?CCC` without, where the second `!` waits for
`AXSelectedText` to equal the text the plan selected from `AXValue`, not counting the U+FFFC
Chromium writes into it for each icon or other element with no text. A misread caret puts keys
and exact writes alike on other text while every offset reads back as planned. A failed check
presses ← to drop that selection, leaves uvim in Normal mode, and tells the
[offsets belief](#learned-beliefs) that its answer does not fit. Its `settle` line adds `text=(N)`,
a length and never the text, on both sides (the text itself only with text recording on); a
`FAIL` whose `sel` and `len` agree failed on the text.

`abort@N` names the step that ended the run, and the `C`s behind it did **not** all die with
it: a commit carrying residency still lands (`VimEffect.survivesAbort`), which is why an
aborted line can read `ok=0` and `mode=normal→insert` together.

With an input method selected, Esc or ⌃[ in Insert mode logs what uvim read of pending letters and
what it did: `e12 ime key=<C-[> method=com.apple.inputmethod.SCIM.Shuangpin read=pending,clear
do=normal ms=15`. `read=` is `pending`, `clear` or `unknown`, read again after ⌃[ sent F13 to commit
them, and `do=` is `pass` (the key went to the input method), `normal`, or `refuse` (nothing read the
letters as committed after F13, so uvim stayed in Insert mode). A command refused while letters are
pending logs `drop=composing`.

A Chromium rich-text field (a contenteditable in Chrome, Dia or an Electron app; its bind
line says `chromium=1 offsets=textContent/…`) names its selection in text content: `AXValue`
without the `\n` Chromium generates where a paragraph starts. uvim plans in `AXValue` offsets and
converts at the field's edge, so a `settle` line's `want` and `got` are the field's own offsets,
behind the planner's by the paragraph breaks before them. Where one field offset is both a
paragraph's end and the next one's start, `edge=end` or `edge=start` says which the settle waited
for. `AXValue` leaves out an empty paragraph that sits between two others; uvim finds those in the
accessibility tree and plans with each as a line of its own, while a settle's `len` stays
`AXValue`'s, and `empty=N` on a `cmd` line is how many lines the plan had that `AXValue` lacks.
The reverse holds for the text `AXValue` gives that no caret reaches, such as a list marker, a
to-do's checkbox or a mention chip past its first character: the plan leaves it out, so the field's
offsets run ahead of the plan's by what it left out before them, and `folded=N` is how many units of
`AXValue` it took.

A web field finds its site by walking up to the page that contains it. When the walk names no
site, the field keys at the app rung alongside the app's own chrome, and a `gate` line says
why:

```
e12 surface origin=nil web=1 role=AXTextArea stop=orphan@9 axerror=-25204 ms=151
```

`stop=` is where the walk ended and `@` the element it stopped at, 0 being the field itself:
`noURL` (the page exposed no `AXURL`), `hostless` (its URL names no site; `scheme=` says which,
such as `file`), `window` or `application` (no page above the field at all), `orphan` (no
parent to follow; `axerror=` is the read's `AXError`, `-25204` when the app did not answer in
time or at all, `nil` when it answered with no parent), `hopCap` (the element cap reached
without a page), `budget` (the walk's time budget ran out). For those last two, `@` is
the first element the walk did not read. A walk that found its site logs `stop=site@N` at
`.debug`.

A bind line's `caps=` gives each capability a code, `+` or `-`, and where the answer came from:
`p` read from the field, `s` a shipped default, `u` your choice, `l` learned. A field in web
content can be one block of a bigger document, as each block of a Notion page is: it then names
another editable field as its outermost one (`AXHighestEditableAncestor`), and its bind line says
`enclosed=1`. `drawCursor`, `wholeDocument` and `fieldIsSession` resolve off for it,
`DC-p WD-p FS-p`, unless your choice answers first. Focus moving between two fields that name the same
outermost one, or between a field and the one it names, binds as `sameDocument` and keeps the
mode. A native field, and a web field with nothing editable around it, names none.

**Text is not recorded**, and that is a unit test rather than a convention. `keys=` shows
what you typed only where it is provably free of variable, data-bearing input — no operand,
no register, no digit; otherwise it shows the command's shape and a length. (`ciw` is
user-supplied too; what makes it safe is that it comes from a finite grammar.) `d/needle<CR>`
becomes `op(delete,search)…(12)`, `3dd` becomes `op(delete,line)…(3)`, and even `0` becomes
`motion(lineStart)…(1)`, because the digit test scans the string being written rather than
the parse — which is lossy and drops a count outright when the command is still incomplete.

The rule is not "syntax is safe, content is not". It is that when uvim's mode tracking is
wrong — the bug this exists to find — you believe you are typing and every keystroke parses
as a Normal-mode command, so an operand or a count *is* a letter of your prose. `4111…w` is
a card number with a `w` on the end. The opt-in for recording content, which the menu does
not offer and every `bind` line announces while it is on:

```sh
defaults write io.github.celve.uvim recordText -bool YES
defaults delete io.github.celve.uvim recordText
```

**Both edges need a relaunch.** The flag is read once per process, deliberately — re-reading
it per line would put a `UserDefaults` lookup on the command path — so `defaults delete`
does not stop a uvim that is already running.

</details>

<details>
<summary><h3>Native keys</h3></summary>

When a field can be read but not written, uvim moves by line and document with the standard
Cocoa bindings instead of counting arrow presses: ⌃A/⌃E to the start and end of the caret's
paragraph, which is uvim's line, ⇧⌃A/⇧⌃E to select there, and ⌘↑/⌘↓ (⇧ to select) for the
document. `dd` is ⌃A, ⇧⌃E, ⇧→, and on the last line a second ⌫ after the delete takes the line
break above it, as Vim does; `j` is ⌃E, → and then the column counted on the new line; `0`,
`$`, `gg`, `G`, `D`, `C`, `cc`, `yy`, `o`, `O`, `J` and linewise puts follow the same pattern.
`x` and `X` still select one character and check it before deleting, because ⌦ and ⌫ would
delete first and join lines at a line end. Where a field is written but a write cannot land a line's
start or end alone, as beside Linear's list markers and chips, uvim presses ⌃A or ⌃E instead, and a
selection it wrote reaches a line's end by ⇧⌃E where no chip is in the way.

Where uvim still counts arrows, it takes the way with fewer presses. `j` and `k` count the column from
the nearer end of the new line: `j` adds a ⌃E to start from its end, and `k`'s last ← already lands
there. A move within a line goes by ⌃A or ⌃E and arrows back when that is fewer keys than counting
from the caret, a selection from the caret by ⇧⌃A or ⇧⌃E and ⇧ arrows back, and a selection that ends
at the caret by ⇧← from it. Each of these is an optional route: counting from the caret reaches the same
place without it. So the first time a route's settle fails, uvim plans without that route in fields like
that one and counts again, until uvim is relaunched or the app updates. The failed settle names the
route in its `want` (`route=line-start`, `route=line-end` or `route=select-back`), and the key itself
is not blamed. Arrows, ⌃A and ⌃E are posted with no pause between key down and key up; every other key
keeps 2 ms.

A count is at most 999,999,999, as in Vim, and digits typed past that change nothing. Where uvim reads
the text, a count costs no more than the text: `5000w` stops at the last word. Where a count would only
repeat a key, it repeats it at most 1,000 times: above that the native keys here and
[the app's own](#native-word-paragraph-and-page-keys) give way to arrows counted over the text, and
where only keys can make the move the command beeps: in a field uvim cannot read, from block to block
of a page like Notion's, for `{` `}` `gj` `gk` ⌃F ⌃B, and for a Visual-mode move where uvim cannot
write the selection. `r` and a put beep above 1,000 in every field, since each repeats text by the
count alone. A half-typed command, a `/` search included, holds up to 256 characters: a key past
that is dropped unless it completes or cancels the command.

In Linear, → or ↓ from the last line of a list, a code block or a quote stops once before another of
the three that follows it directly, and so does ↑ coming back; next to a paragraph or a heading there is
no stop. uvim marks the first line after each stop, so `j`, `w`, a counted `$` and the like press through
it: ⇧→ →, or → → into a to-do, which ⇧→ will not extend into. Two quotes side by side show nothing in
the text, so in a ProseMirror editor uvim reads the document's blocks whenever the text has more than one
line, and again when a block changes kind, and marks a stop only between blocks that carry Linear's own
classes: any other editor's quote or list gets no stop it did not get before. A table and a collapsible
section have the stop too, as do two blocks side by side inside a quote or an open section; below a
collapsed section only ↑ stops. In a table uvim goes from cell to cell with ⌥→, since → leaves a table's
last row, and `k` from the line below a table presses ↑, since ← skips the whole table. A horizontal rule
among them takes one more arrow either way, and two side by side one more again for the stop between them.

Each key is a row in the Capabilities menu — **Line start key (⌃A)**, **Line end key (⌃E)**,
**Document start key (⌘↑)**, **Document end key (⌘↓)** — claimed for every field whose text
and caret uvim can read. A key that lands anywhere but where it
should, including a caret key that leaves a selection (as a select-all binding would), a key that was to
select and leaves only a caret (as an editor that takes ⇧⌃E for ⌃E does) or a key that does
nothing where it had somewhere to go, is learned off for that surface after three such misses in a row,
like a write that lies, and uvim counts arrows there again; **Try Again** in the menu lets it try the key afresh. In Chromium's rich
text a key that lands somewhere else, but not a selecting key that leaves only a caret, only aborts
the command, because one paragraph can be several
`AXValue` lines there (a mention chip) and a working key lands off the model's line; its `learn` line
says `why=paragraph-lines`, and you can turn such a key off from the menu.

Chromium's rich text (Dia, Chrome, Electron apps such as Linear) reports the caret without the
paragraph breaks before it; uvim reads it through text markers and puts the breaks back,
and where that fails the caret is unknown and the command goes blind. Which fields count this
way is a [belief](#learned-beliefs), checked on every snapshot. Keys are pressed
even where a command has nothing to select or `j`/`k` stays on its line, so a settle still checks
the caret the command starts from. An empty paragraph can be missing from `AXValue`, with a caret
in it reading as the end of the line above, so uvim looks for these in the accessibility tree once
per text and gives each a line. Where it cannot, in a field of more than about 250 blocks
or when a read fails, a key pressed from a caret whose marker sits on an empty paragraph is not
blamed for seeming to do nothing. In such a field a yank within one line takes its register from
the text the field selected. A list item's marker (`•`, `1.`) is a line of its own in Linear's
`AXValue`, and so is each icon, checkbox or heading menu that is a block, and the language label above
a code block's code; no caret stands on any of them, so uvim leaves them out of its lines. The label of
a code block inside a list item or a quote stays a line, and `j` or `k` across it beeps. A page's own
list (`<li>`) starts each item's line with
its marker and a space, which no caret stands in either, so uvim leaves those out too. A mention
chip is a line of its own in Linear's `AXValue` too, though it sits inside its paragraph, and the
caret crosses it in one step: uvim gives it its paragraph's line back and counts it as one
character, whose register text is the chip's label. uvim tells markers
and chips from text in the accessibility tree, once per text; where it cannot, in a field of more
than about a hundred list items and chips or when a read fails, they stay lines and `j` or `k` into
one beeps. Edits across list items run without checking the length, since a list renumbers and
items gain or lose their markers, and nothing types over a chip, since typed text cannot rebuild
one. A chip that ends its paragraph is followed by a `<br>` the caret reads as already past, and
beside a chip Linear gives the caret an `AXValue` line of its own for as long as it stays there, so
in a document with chips the settles do not check the length. Where uvim can set the selection, it
never sets the caret at a chip's start, after which the next arrow does nothing; it sets it at the
chip's end and presses ←.

A register pasted where the field takes no AX insertion borrows the pasteboard. uvim saves every
item in every type it holds, puts the text up for one ⌘V (marked `org.nspasteboard.TransientType`,
so clipboard histories that honour it skip it), and puts the rest back once a settle sees the caret
land after the paste. Nothing else says when the app has read it, so a paste no caret confirms
stays up for a second: one where uvim cannot read the field, or one carrying a newline in Chromium
rich text, whose settles check the length alone, as `o` and `O` below do. Your own ⌘V,
and a paste of `+`, `*` or a blind cut's register, gets your contents back first; if the app has
not read uvim's paste by then, that paste gets your contents too. A copy or cut made meanwhile is
newer and is kept.

`o` and `O` paste their newline in web content: typed, it makes no paragraph in Chromium's rich
text, and ⏎ would send a chat message. Chromium leaves the new empty paragraph out of `AXValue`
until it holds text, so the settles after it do not check the length. In a field where uvim found
empty paragraphs, an edit that empties a line or types into an empty one changes which of them
`AXValue` shows, so the settles after it check neither the length nor the paragraph side.

</details>

<details>
<summary><h3>Learned beliefs</h3></summary>

uvim learns three kinds of answer about each kind of field — every field of one role on one site,
or in one app natively — and keeps them in the [beliefs file](#the-beliefs-file):

- **Writes** (`writeSelection`, `insertText`) and **native keys**: the probe claims them, and three
  settle failures in a row blamed on one set it off for that kind of field until the app updates. A
  pass in between starts the count over, as do a new offsets answer and a new app version, and the
  count lasts only while uvim runs. The app's word and paragraph keys (`wordKeys`, `paragraphKeys`)
  still go off after one, and so does `insertText` when the write returned no error and the settle
  after it read the same selection and length as the passing settle straight before it
  (`why=unchanged`).
- **Offsets**: how the field counts caret and selection offsets. `value` is `AXValue`'s count,
  `textContent` is Chromium's without the paragraph breaks it generates (the text-marker path),
  and `untrusted` withholds the caret, so commands take the blind lane (`ciw` is ⌥← ⇧⌥→ ⌘X
  there, and Visual mode rings). A Chromium field with children starts at `textContent` and any
  other field at `value`; a field with no children (a `<textarea>`, an `<input>`) has no generated
  breaks, so it always counts as `AXValue` does and teaches nothing. Every snapshot compares the
  plain `AXSelectedTextRange` with the text markers, and a selection's `AXSelectedText` with what
  each answer predicts. One observation moves the answer toward `textContent` or `untrusted`, on
  the snapshot it was made on; evidence for `value` moves it back only when the web engine changed
  (an Electron app's framework, else the app), and otherwise to `untrusted`. Under `value` the
  markers are read only where they could tell something, a newline at or before the plain caret,
  and a binding stops after three such reads say nothing.

A write or key answer records the offsets answer it was judged under and holds only while that
answer does: a demotion made while uvim misread the field's offsets reopens once the offsets answer
changes. It also records the revision of uvim's field model, how uvim reads a field's structure,
and a build with a new model tries every demotion again once. Demotions from before beliefs carry
over as judged under `value`, and like every demotion from before the revision they are tried again.

Each piece of evidence is one `learn` line, `evidence q=<question> <outcome> why=<reason> seen=<where>`:
the outcome is `supports`, `refutes` or `neutral`, and `seen` is `snapshot` or `settle@N`, the plan
step. A failed settle's line is logged; passes and snapshot reads only at debug level. A struck
write says why: `unanswered`, `length`, `moved` (the selection read back elsewhere), `edge` (the
offsets held but not the paragraph side) or `unchanged` (above). A struck key says `unmoved`,
`left-selection`, `left-caret` (a key that was to select left only a caret), `too-long` or
`off-target`, and the `commit` line that sets it off repeats the reason; a failure short of the third
logs `strike <n>/3 q=<question> why=<reason> rung=<rung>` instead.

The bind line shows the read model as `offsets=<answer>/<source>`, where the source is `start`
(the rule above), `learned`, `user` or `plain` (no children), followed by one `belief` line per
stored answer that touched the field, with its provenance and whether it is `in-force`, `reopened`,
`stale` (another engine's), `not-this-field` (a field with no children) or only `dates-engine`. In
the menu, **Capabilities** opens on what a belief switched off in the field, a demotion or **Read
caret** while it is `untrusted`, with the day and until when it holds, and on verdicts reopened in
this field, which read **Trying again here** and are not counted in the badge. **Try Again**, or
**Forget** for a reopened verdict, removes those beliefs and makes no choice; a verdict two websites
taught about one editor reads **Learned … in Quill editors**, and Try Again forgets it in every
app with that editor. A learned `value` or
`textContent` only shows under **Read caret**: forgetting it would restart the field at an answer
its reads already moved it off. Choosing On or Off for a row retires what fields like this one,
and their editor, learned about it.

</details>

<details>
<summary><h3>The beliefs file</h3></summary>

`~/Library/Application Support/uvim/beliefs.json` keeps the choices made with **On …** and **Off …**
and the [learned beliefs](#learned-beliefs). It is JSON for you to read and edit, and **Open Beliefs
File** in the menu opens it:

```json
{
  "beliefs" : [
    {
      "answer" : "broken",
      "appVersion" : "153.0.6943.98",
      "fieldModel" : 1,
      "judgedUnder" : "textContent",
      "provenance" : {
        "build" : "1.0.0 (812)",
        "learnedAt" : "2026-09-28T07:00:00Z",
        "tag" : "e3.c7"
      },
      "question" : "insertText",
      "rung" : "com.google.Chrome|linear.app|role:AXTextArea"
    }
  ],
  "overrides" : {
    "com.tinyspeck.slackmacgap" : {
      "nativeMotions" : "on"
    }
  },
  "schema" : 3
}
```

- `overrides` maps a rung, then a capability, to `on` or `off`, as the menu's On and Off write them.
  A rung is `<bundle ID>` for an app, `<bundle ID>|<site>` for a site in it, `…|role:<role>` for
  fields like one (natively `<bundle ID>|role:<role>`) and `…|id:<identifier>` for one field; the
  bind line's `rung=` prints a field's role rung. Past the app come `editor:<editor>`, every field
  of one editor library in any app (`quill` or `prosemirror`, read from the field's DOM classes and
  printed as the bind line's `editor=`), and `engine:<engine>`, every field of one engine
  (`chromium`, `webkit`, or `appkit` for any field outside web content). The menu writes neither,
  but one you write applies wherever the field matches, and a narrower choice beats it.
- The capabilities, by menu row: `readText`, `readLength`, `readCaret`, `readSelectedText` (the
  Read rows), `writeSelection` (Set selection), `insertText` (Replace text), `drawCursor`,
  `wholeDocument`, `fieldIsSession` (New field starts a session), `lineStartKey`, `lineEndKey`,
  `documentStartKey`, `documentEndKey`, `nativeMotions` (App's word, paragraph & page keys),
  `wordKeys` and `paragraphKeys`.
- Each of `beliefs` is one learned answer. `question` is a write (`writeSelection`, `insertText`), a
  key (`lineStartKey`, `lineEndKey`, `documentStartKey`, `documentEndKey`, `wordKeys`,
  `paragraphKeys`) or `offsets`, and `answer` is `broken` for a write or key, or `value`,
  `textContent` or `untrusted` for `offsets`. A write or key answer holds only at `appVersion` and
  at this build's `fieldModel` (0 when absent), and only while the field's offsets answer is
  `judgedUnder` (`value` when absent). An offsets answer holds only at `engineVersion`, an Electron
  app's framework version, else at `appVersion`, and not while `anchor` is true. `provenance`
  (uvim's build, when, and by which command) and `tally` (the evidence counted) are for reading; an
  entry needs `provenance`, even as `{}`. `editor` names the editor library of the field a verdict
  judged: once a field on another website (another host, not the same one in another app) in the
  same editor agrees on the same verdict, uvim records it at `editor:<editor>` too, where it holds
  in every app regardless of `appVersion`, until the `fieldModel` changes or you choose Try Again.

uvim rereads the file whenever it binds a field, so an edit applies when you next focus one. An
override you write lasts, as one chosen in the menu does, and beats a belief. A belief you write is
treated as learned: evidence can move an offsets answer, and an app update or a new field model
reopens a verdict, so write `fieldModel` with one. uvim writes the file for the menu and for what
it learns, but only over the version it read: an edit you save in between is read back, and the
change is made to it instead.

A file uvim cannot use is never written over: bad JSON, a missing key, another `schema`, an answer
its question cannot take, or an override other than `on` or `off`. uvim goes on applying the last
version that read, across relaunches too: the menu shows its choices, and the **Open Beliefs File**
row reads **Open Beliefs File — unreadable, last good version in use**. Each bind logs a
`beliefs-file` line in `learn` with the
reason, and neither lessons nor menu choices are saved until the file reads again. A question or
capability name uvim does not know is kept and ignored. Builds before the file kept overrides and
beliefs in the `capabilityOverrides` and `fieldBeliefs` defaults, which move to the file on first
launch and are dropped once a file reads. To forget one lesson, choose **Try Again** in its row, or
**Forget** for one on trial; to forget everything uvim learned, empty `beliefs`. Deleting the file
drops your choices as well:

```sh
rm ~/Library/Application\ Support/uvim/beliefs.json
```

</details>

<details>
<summary><h3>Native word, paragraph and page keys</h3></summary>

Off by default. **Capabilities in _App_ › App's word, paragraph & page keys** turns it on for one
field, fields like it, a site or the whole app. With it on, uvim presses the app's own keys
instead of counting arrows or ringing, and the app decides where they land:

| Vim | Keys |
|---|---|
| `w` `e` / `b` | ⌥→ / ⌥← |
| `iw` (`ciw` `diw` `yiw` `viw`) | ⌥→ ⌥← to the word's start, then ⌥→ ⇧⌥← over it, then ⌘X or ⌘C |
| `dw` `de` `cw` `ce` `yw` / `db` `cb` `yb` | ⇧⌥→ / ⇧⌥←, then ⌘X or ⌘C. From a word's edge, and in scripts written without spaces (Chinese, Japanese, Thai, Lao, Myanmar, Khmer), ⌥→ and ⌥← go out and back first |
| `{` `}` | ⌥↑ / ⌥↓ |
| `gj` `gk` | ↓ / ↑ |
| `j` `k` | ↓ / ↑, only where ⌃E/⌃A are demoted and uvim cannot land them on a line |
| `^F` `^B` | ⌥PgDn / ⌥PgUp. Without the option, ⌃F and ⌃B stay the app's |

- **Where it applies.** Words switch only in fields uvim can read but not select in, such as
  Chromium and Electron editors, and `iw` also in fields it cannot read. A field that sets its
  selection exactly keeps vim's words; the paragraph, row and page keys work in every field.
- **`j` and `k`** keep moving by line wherever uvim can land them on one: exact writes, or the
  ⌃E/⌃A hops in a field it reads but cannot select in. Only where those keys are demoted do they
  move by screen row.
- **What changes.** The semantics are the app's, not vim's:
  - words skip runs of punctuation and split Chinese and Japanese by dictionary;
  - ⌥→ stops at a word's end, so `w` lands where `e` does, and `dw` leaves the blank after the word;
  - ⌥↑ and ⌥↓ go to a paragraph's start and end, not to blank lines;
  - `ciw` on a blank selects the word before it, and rings where no word ends there.
- **What stays vim's.** `aw`, counted `iw`, `W` `B` `E` `ge`, and `{` `}` `gj` `^F` as operator
  targets or in Visual mode are unchanged.
- **Checks.** Where uvim can read the caret, each landing is checked against the caret the key
  started from. A word selection must be exactly what ⌥← and ⌥→ delimited or, mid-word, what the
  text says is left of the word; where neither can be known, as inside `foo,bar`, the command
  rings. If a key leaves the field unmoved when it should have moved, or selects more than that,
  it is demoted on that surface: **Word keys (⌥← ⌥→)** or **Paragraph keys (⌥↑ ⌥↓)** then shows
  under **Learned for …**. In web content, where reads cannot tell a key that did nothing, only a
  move that leaves a selection behind is demoted. Words go back to counting and paragraphs to
  ringing until you choose Try Again or override it, or the app updates.

</details>

<details>
<summary><h3>Synthesized events</h3></summary>

uvim tags every event it posts with `SynthTag.magic` (`0x4345_4C56`, in `Sources/Core/Synth.swift`),
and its tap passes tagged events through before any handler runs. **The magic is a cross-app ABI:**
Vibe, the author's dictation app, tags its typing with the same value, so Normal mode never runs a
transcript as commands. Never change the magic in one app without the other.

A running command posts its keys to its field's process (`CGEvent.postToPid`), not to the front app, so a
focus change mid-command cannot hand them to another app.

</details>

## License

Copyright © 2026 Linyu Wu

uvim is free software: you can redistribute it and/or modify it under the terms of the GNU General
Public License as published by the Free Software Foundation, either version 3 of the License, or (at
your option) any later version. It is distributed WITHOUT ANY WARRANTY; see [LICENSE](LICENSE) for
the full terms.

Builds embed [Sparkle](https://sparkle-project.org), which carries its own MIT license.
