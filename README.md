<div align="center">

<img src="docs/logo.svg" width="112" alt="MacSciriat">

# MacSciriat

**Find out what's filling up your Mac and free space safely.**

A native macOS app written in SwiftUI: fast, lightweight, no dependencies.
Available in 🇬🇧 English and 🇮🇹 Italian.

🇬🇧 English · **🇮🇹 [Leggi in italiano](README.it.md)**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)
[![MIT License](https://img.shields.io/badge/license-MIT-yellow)](LICENSE)

[Features](#-features) · [Screenshots](#-screenshots) · [Installation](#-installation) · [Safety](#%EF%B8%8F-safety-first) · [Permissions](#-permissions) · [License](#-license)

<br>

<img src="docs/demo.gif" alt="MacSciriat demo: treemap, Guided Cleanup, Homebrew, LLM models, Docker and Xcode simulators" width="900">

</div>

---

## ✨ Features

<table>
<tr>
<td width="50%" valign="top">

### 🗺️ Explore
Scan your Home folder, the whole disk or any folder. A treemap and a table sorted by size, with breadcrumb navigation (double-click to open a folder).

- **Live updates** via FSEvents: the tree updates by itself when files change outside the app.
- **Hard links counted once** (Safari, uv, pnpm…), so sizes are realistic.

</td>
<td width="50%" valign="top">

### 📦 Largest Files
Every file of 50 MB or more found by the scan, always in sync with the disk: deleted files disappear from the list right away.

</td>
</tr>
<tr>
<td valign="top">

### 🧹 Guided Cleanup
- Trash, app caches, logs, Xcode DerivedData, Archives and DeviceSupport, Downloads (to review by hand).
- **Browser caches**: Chrome, Brave, Edge, Arc, Vivaldi, Opera, Firefox, Zen, Safari… Only regenerable data: cookies, history, passwords and extensions stay where they are.
- **Developer caches**: uv, pip, Poetry, conda, npm, pnpm, Yarn, Bun, Deno, Playwright, Cargo, Go, Gradle, Maven, pub, CocoaPods, SwiftPM, NuGet, Composer, Homebrew and everything in `~/.cache`.

</td>
<td valign="top">

### 🐳 Docker
Space used by images, containers, volumes and build cache. Delete unused images or run targeted `docker … prune` commands.

### 🍺 Homebrew
Every installed formula and cask with its real size, who depends on it and whether an update is available. Clean up old versions and cached downloads (`brew cleanup`), remove dependencies no longer needed (`brew autoremove`) or uninstall packages.

### 🤖 LLM Models
Ollama (real disk usage with shared layers and orphaned blobs), Hugging Face, LM Studio, GPT4All, Jan, Docker Model Runner, whisper, llama.cpp, torch and MLX caches, and stray `.gguf` and `.safetensors` files.

</td>
</tr>
<tr>
<td valign="top">

### 📱 Xcode Simulators
Installed runtimes (`simctl runtime delete`), simulated devices to erase or delete, and simulators that are no longer available.

</td>
<td valign="top">

### ⏳ Time Machine & Backups
Local APFS snapshots (delete them or run `thinlocalsnapshots`), backup destinations and images, iPhone and iPad backups, and the space macOS can free on its own.

</td>
</tr>
</table>

## 📸 Screenshots

<table>
<tr>
<td align="center"><img src="docs/screenshots/en/cleanup.png" alt="Guided Cleanup"><br><sub><b>Guided Cleanup</b></sub></td>
<td align="center"><img src="docs/screenshots/en/docker.png" alt="Docker"><br><sub><b>Docker</b></sub></td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/en/llm.png" alt="LLM Models"><br><sub><b>LLM Models</b></sub></td>
<td align="center"><img src="docs/screenshots/en/simulators.png" alt="Xcode Simulators"><br><sub><b>Xcode Simulators</b></sub></td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/en/largest-files.png" alt="Largest Files"><br><sub><b>Largest Files</b></sub></td>
<td align="center"><img src="docs/screenshots/en/time-machine.png" alt="Time Machine & Backups"><br><sub><b>Time Machine & Backups</b></sub></td>
</tr>
<tr>
<td align="center" colspan="2"><img src="docs/screenshots/en/homebrew.png" alt="Homebrew" width="50%"><br><sub><b>Homebrew</b></sub></td>
</tr>
</table>

## 🚀 Installation

### Download the app

1. Download `MacSciriat-…-universal.zip` from the [latest release](https://github.com/cascarpato/MacSciriat/releases/latest) (Apple Silicon and Intel, macOS 14+).
2. Open the zip and drag **MacSciriat** to *Applications*.
3. The first time, **right-click → Open** and confirm. The app is not signed with an Apple Developer certificate, so macOS blocks a normal double-click. Alternatively:
   ```sh
   xattr -dr com.apple.quarantine /Applications/MacSciriat.app
   ```

### Build from source

You need macOS 14 or later and Xcode (or the Swift 5.9+ toolchain).

```sh
git clone https://github.com/cascarpato/MacSciriat.git
cd MacSciriat
./build-app.sh                 # creates build/MacSciriat.app
open build/MacSciriat.app
```

For development:

```sh
swift build && swift run         # run the app
swift test                       # run the tests
./scripts/check-localization.sh  # check that every string has an English translation
```

<details>
<summary><b>Launch options</b> (handy for demos and screenshots)</summary>

<br>

```sh
open build/MacSciriat.app --args -section docker -windowSize 1400x960
open build/MacSciriat.app --args -scanPath ~/Projects
```

| Option | Effect |
|---|---|
| `-section <name>` | Opens a section directly: `browser`, `largeFiles`, `cleanup`, `docker`, `homebrew`, `llm`, `simulators`, `timeMachine` |
| `-scanPath <folder>` | Starts scanning the given folder right away |
| `-windowSize <W>x<H>` | Sets the window size |

</details>

## 🌍 Languages

The app follows the system language: English or Italian. To pick a language just for MacSciriat, open
*System Settings → General → Language & Region → Applications*.

Strings are written in Italian in the source code; the English translation lives in `Resources/en.lproj/Localizable.strings`.
Translations are bundled by `./build-app.sh`: with `swift run` the app is always in Italian.

## 🛡️ Safety first

- **Every deletion asks for confirmation** and explains what will be affected.
- Whenever possible, files go **to the Trash**, so you can get them back.
- Permanent commands (`docker rmi`, `ollama rm`, `brew cleanup`, snapshot deletion…) **say so in the confirmation**.
- Browser caches are cleaned **only while the browser is closed**; the app can quit it for you normally, saving tabs and session.
- Operations that need privileges use the **standard macOS password dialog**.

## 🔐 Permissions

To measure every folder, grant MacSciriat **Full Disk Access** in
*System Settings → Privacy & Security → Full Disk Access*.
Without it, some folders (Safari's, for example) can't be read and are marked with a lock 🔒.

## 📄 License

Released under the [MIT](LICENSE) license.
