# Klipboard for macOS

**Klipboard** is a fast, lightweight native macOS clipboard manager built with Swift and AppKit/SwiftUI. It lives in your menu bar, remembers text, rich text, links, images, screenshots, files and colors, and opens from anywhere in a Spotlight-style panel. It runs on Apple Silicon and Intel Macs with macOS 14 or later.

## See how it works

<p align="center"><a href="https://klipboard-beryl.vercel.app/#demo"><img src="docs/images/demo-poster.jpg" alt="Watch the Klipboard demo video" width="650"></a></p>

<p align="center"><a href="https://klipboard-beryl.vercel.app/#demo"><b>▶ Watch the 2-minute demo</b></a> (animated, with an AI voice and captions)</p>

## Screenshots

<p align="center"><img src="docs/images/screenshot-panel.png" alt="Klipboard panel showing clipboard history" width="650"></p>

<p align="center"><img src="docs/images/screenshot-menu.png" alt="Klipboard menu bar menu" width="320"></p>

## Features

### Find and paste
- **Open from anywhere** with **`⌥V`** (or any shortcut you record in Settings). Klipboard pastes the chosen item straight into the app you were using.
- **Search** text, file names, custom names, notes and source apps as you type.
- **Search text inside images**: find a screenshot by the words in it, or right-click → *Copy Text from Image*. Text is read on your Mac; turn it off in Settings and the saved text is removed.
- **Filter by type** with chips under the search box: All · Text · Links · Images · Files · Colors · Notes · Snippets (`⌘←` / `⌘→` to switch).
- **Quick paste** the first nine items with **`⌘1`-`⌘9`** (modifier can be changed).
- **Paste as plain text** with **`⇧↩`** or **`⇧`-click** to drop fonts and colors, or turn on *Always paste as plain text*.
- **Copy without pasting** with **`⌘C`**, or right-click → *Copy*.
- **Instant preview** side by side: full text, full-size images, Quick Look for files, notes, and hex/RGB for colors. Updates immediately as you select or hover items.
- **Resizable panel**: Drag any edge to resize the panel. Klipboard remembers your preferred size across launches.

### AI on your Mac
This AI runs on your Mac and sends your clipboard nowhere. AI can make mistakes, so you always see the result before you paste it, and the original is never changed.
- **AI actions**: right-click text, or an image with text in it → *AI* → *Fix Grammar*, *Make Professional*, *Shorten*, *Summarize*, or *Custom…* for your own request. Press **`↩`** to paste the result, **`⌘C`** to copy it or **`Esc`** to go back.
- **Translate**: right-click → *Translate*. macOS may ask to download a language the first time.
- **Automatic titles**: long text and images get a short title. On by default for your newest 200 items; paused in Low Power Mode.
- **Search by meaning**: when nothing matches exactly, Klipboard shows related items. Try "that invoice from last week". Time phrases work in English.

AI actions and automatic titles need macOS 26 or later on Apple silicon, with Apple Intelligence turned on. Translate needs macOS 15 or later. Search by meaning works on every Mac, but finds more with automatic titles on.

### Notes from the web
Save text from web pages with your own note, the page title and the link. Works in **Firefox**, **Chrome** and **Brave**.
1. Open **Settings → Connect** and turn on **Save notes from browsers**.
2. **Firefox** (142 or later): [add the extension](https://addons.mozilla.org/firefox/addon/klipboard/), then go to step 5.
3. **Chrome and Brave:** download the [extension](https://klipboard-beryl.vercel.app/downloads/klipboard-extension.zip), open the zip and keep the **Klipboard Extension** folder somewhere safe.
4. Open `chrome://extensions` or `brave://extensions`, turn on **Developer mode**, click **Load unpacked** and choose that folder (the folder, not a file inside it).
5. Select text on a page and press **`⌥⇧K`**, or right-click → *Save to Klipboard*.

The extension (0.7.1 or later) also works without the app: it keeps your notes in the browser, and moves them to Klipboard once you connect it.

Web notes have their own **Notes** tab. History limits, auto-delete and Clear History never remove them.

### Connect your AI
Let AI apps on your Mac search your notes through a local [MCP](https://modelcontextprotocol.io) server. Nothing is hosted online.
1. In **Settings → Connect**, turn on **Let AI apps read my notes** and connect your app.
2. Quit the AI app with **`⌘Q`**, open it again and ask: *What did I save in Klipboard about pricing?*

Tested with the **Claude app**, **Claude Code**, **Codex** (also inside the ChatGPT app, but not in normal ChatGPT chats) and **Antigravity**.
- **Off by default.** Reading notes, reading clipboard history and adding notes each have their own switch. What an AI app reads goes to the company behind it.
- **Passwords:** Klipboard hides single words and anything that looks like a password, code or key from AI apps. No filter catches every password, so keep clipboard history off if you copy sensitive text.
- AI apps can't change or delete anything.

### What it remembers
- Plain text, rich text (including formatting copied from web pages), links, images, colors, and **files & folders**. Copying several files keeps them together as one item.
- **Screenshots** saved as files (`⌘⇧3`, `⌘⇧4`, `⌘⇧5`) are added automatically (can be turned off).
- **Full-quality images** up to 7680 px (can be changed in Settings).
- **Move to top on copy**: Copying something already in your history moves it back to the top.
- **Copied files keep working** after the original is moved or deleted: Klipboard saves its own copy (up to a size you choose; on APFS the copy takes no extra space).
- **Rename & notes**: Right-click any item to **Rename…** or **Edit Note…**, both are searchable and shown in previews.
- **Snippets**: save text you reuse, like your address or a reply template. Add them in Settings or right-click an item → *Save as Snippet*; find them in the Snippets tab or by searching their name.
- **Pin** and **favorite** important items so they're never removed.

### Paste stack
Turn on **Paste Stack** from the menu bar, copy several things, then press **`⌃⌥V`** to paste them one after another in the order you copied them. The menu-bar icon shows how many are left.

### Privacy and control
- **Pause Klipboard** from the menu bar or a shortcut; anything copied while paused is never saved.
- **Ignore apps** you choose, and skip passwords from 1Password, Bitwarden, Keychain and other password managers ([nspasteboard.org](http://nspasteboard.org) markers).
- **History size** (any number or unlimited) and **auto-delete** after 1, 7, 30 or a custom number of days.
- **Backup & restore**: Export your history, snippets and saved files to a `.klipboard` archive or import one in **Settings → General → Backup**.
- **Undo a delete** with **`⌘Z`** until you close the panel.
- **Clear History** from the menu bar, optionally keeping pinned and favorite items.
- **Damaged history is kept**: if the saved history can't be read, it is set aside with its images and files instead of being overwritten.
- **Your clipboard stays on your Mac unless you connect an AI app and let it read.** It is kept in `~/Library/Application Support/Klipboard/`. No accounts or telemetry. Klipboard goes online only to check for updates, and macOS may download a language for Translate.

### Always there, barely noticeable
Starts at login, stays out of the Dock, tells you when there is an update, and keeps your history across restarts. Uses about 40 MB of memory and close to 0% CPU while idle.

### Nothing hardcoded
Every limit and shortcut is in **Settings** (menu-bar icon → **Settings** or `⌘,`):

| Tab | Settings |
| :--- | :--- |
| **General** | History size, auto-delete, save screenshots, search text in images, keep copies of copied files (size limit), always paste plain text, plain-text and quick-paste modifier keys, automatic updates, backup export/import (.klipboard), permissions setup |
| **Shortcuts** | Open Klipboard, Paste Next from Stack, Start/Stop Paste Stack, Pause/Resume Klipboard. Record any key combination |
| **Privacy** | Password-manager skipping, ignored apps, longest text, largest image, largest item, how often the clipboard is checked |
| **AI** | AI actions, automatic titles |
| **Connect** | Browser notes, what AI apps may read, connecting AI apps |
| **Snippets** | Add, edit and delete snippets |

## Installation

Klipboard tells you when there is a new version, and one click installs it. To install updates without asking, turn that on in **Settings → General**.

### Option 1: Homebrew Cask

```bash
brew trust akai-49/klipboard && brew install --cask akai-49/klipboard/klipboard
```

### Option 2: 1-Line Terminal Installer (No Gatekeeper Popup)

Downloads the DMG, installs `Klipboard.app` to `/Applications`, clears the macOS quarantine attribute automatically, and launches Klipboard:

```bash
curl -fsSL https://klipboard-beryl.vercel.app/install.sh | bash
```

### Option 3: Drag-and-Drop DMG Installer

1. Download **`Klipboard.dmg`** from [**klipboard-beryl.vercel.app**](https://klipboard-beryl.vercel.app/Klipboard.dmg) or [**GitHub Releases**](https://github.com/akai-49/Klipboard/releases/latest).
2. Double-click **`Klipboard.dmg`** to mount the installer volume.
3. Drag **`Klipboard.app`** onto the **`Applications`** folder shortcut.
4. **If macOS shows `"Klipboard" Not Opened`** (because this open-source build isn't notarized with a paid Apple Developer ID):
   - **Fastest fix (Terminal)**:
     ```bash
     xattr -cr /Applications/Klipboard.app && open /Applications/Klipboard.app
     ```
   - **No-Terminal fix (System Settings)**:
     1. Click **Done** on the popup (do **not** click *Move to Trash*).
     2. Open **System Settings → Privacy & Security**, scroll down to the **Security** section, and click **Open Anyway** next to *"Klipboard" was blocked to protect your Mac*.
5. Grant permission when prompted (see [Permissions](#permissions)). macOS may also ask once to let Klipboard see your Desktop. Allow it so screenshots are saved.

### Option 4: Build from Source

Requires Xcode 26 or later, or its Command Line Tools (`xcode-select --install`).

```bash
./build-release.sh
```

The version comes from `MARKETING_VERSION` in [`project.yml`](project.yml), and the app is built universal (Apple Silicon + Intel). Everything can be overridden with environment variables:

```bash
VERSION=0.4.0 BUNDLE_ID=com.abhishek.Klipboard ARCHS=arm64 MIN_MACOS=14.0 ./build-release.sh
```

**Sign with a real certificate** so the Accessibility permission survives rebuilds (ad-hoc builds lose it every time):

```bash
SIGN_IDENTITY="Apple Development" ./build-release.sh
```

A free Apple ID is enough: Xcode → Settings → Accounts → Manage Certificates → **+** → Apple Development. If signing fails with `errSecInternalComponent`, install Apple's [WWDR G3 intermediate certificate](https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer).

## Permissions

Klipboard needs **Accessibility** permission (shown as **Device Control and Data Access** on newer macOS) to paste directly into the active app. Without it, clicking an item still copies it; just press `⌘V` yourself.

On first launch, Klipboard presents a welcome window that asks for Accessibility permission and lets you enable launch at login. The permission status is detected live without restarting the app. If permission is ever missing when you paste, the window reappears. You can also open it anytime from the menu bar under **Permissions** or in **Settings → General → Permissions**.

To grant manually:
1. Turn on **Klipboard** in **System Settings → Privacy & Security → Accessibility** (or **Device Control and Data Access**).
2. Klipboard detects the grant immediately.

**Prompt keeps coming back even though Klipboard is switched on?** macOS ties the permission to the app's code signature, so a rebuilt or updated app can stop matching the old entry. Reset it and grant again:

```bash
tccutil reset All com.abhishek.Klipboard
```

## Menu Bar

| Item | Action |
| :--- | :--- |
| **Open Clipboard History** | Show the panel |
| **Start / Stop Paste Stack** | Collect copies to paste in order; **Paste Next** appears while it's on |
| **Pause / Resume Klipboard** | Stop saving copies for a while (the icon changes to ⏸) |
| **Clear History** | Delete history, optionally keeping pinned and favorite items |
| **Check for Updates** | Check for newer releases via Sparkle |
| **Settings** | All options (`⌘,`) |
| **Permissions** | Reopen the welcome and accessibility permission window |
| **Launch at Login** | Start Klipboard automatically when you log in (on by default) |
| **Quit Klipboard** | Stop Klipboard until you open it again or next login |

## Keyboard Shortcuts

Global shortcuts can be changed in **Settings → Shortcuts**; the modifiers for quick paste and plain text in **Settings → General**.

| Shortcut | Action |
| :--- | :--- |
| **`⌥V`** | Open / close Klipboard |
| **`⌃⌥V`** | Paste next item from the paste stack |
| **`↑` / `↓`** | Move through the list |
| **`↩`** or click | Paste the selected item |
| **`⇧↩`** or **`⇧`-click** | Paste as plain text |
| **`⌘1`-`⌘9`** | Paste item 1-9 |
| **`⌘←` / `⌘→`** | Previous / next filter |
| **`⌘C`** | Copy the selected item without pasting |
| **`⌘⌫`** | Delete the selected item |
| **`⌘Z`** | Undo the last delete |
| **`Esc`** | Close the panel |
| Right-click | Copy, paste as plain text, copy text from an image, pin, favorite, rename, edit note, save as snippet, reveal in Finder, delete |

## Automated Hosting & Releases

- **GitHub Releases ([`.github/workflows/release.yml`](.github/workflows/release.yml))**: Every push to `main` builds the universal DMG on macOS and publishes it to the release for the version in `project.yml` (e.g. `v0.4.0`), as both `Klipboard-<version>.dmg` and `Klipboard.dmg`. To release a new version, bump `MARKETING_VERSION` and push.
- **Website ([`docs/`](docs/))**: Served by Vercel at [klipboard-beryl.vercel.app](https://klipboard-beryl.vercel.app), with `/Klipboard.dmg` redirecting to the latest GitHub release and the installer at `/install.sh`.
- **Homebrew Cask ([`Casks/klipboard.rb`](Casks/klipboard.rb))**: The template for the [akai-49/homebrew-klipboard](https://github.com/akai-49/homebrew-klipboard) tap. CI fills in the version and checksum after each release. Newer Homebrew asks you to trust third-party taps first, hence `brew trust akai-49/klipboard`.

## Help and feedback

[Report a problem, suggest a feature or give feedback](https://klipboard-beryl.vercel.app/#help) on the website, without an account. You can also [open an issue](https://github.com/akai-49/Klipboard/issues/new/choose), but issues are public, so leave out passwords and private text. Please report security problems [privately](.github/SECURITY.md).

[Privacy policy](https://klipboard-beryl.vercel.app/privacy.html) · [Terms of use](https://klipboard-beryl.vercel.app/terms.html)

## License

Released under the [MIT License](LICENSE). Copyright © 2026 Abhishek Hiremath.
