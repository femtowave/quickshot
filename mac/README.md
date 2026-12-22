# QuickShot for macOS

A native Swift version of QuickShot 2.0 for macOS 14 Sonoma or later, on Apple silicon and Intel. It follows the Windows app: press **⌥S** (Option + S), drag a rectangle, then press **Enter** to copy or **R** to record. [繁體中文](#繁體中文)

## Install

1. Open **QuickShot-macOS.dmg** and drag **QuickShot** to **Applications**.
2. The build is not notarized by Apple, so macOS blocks the first launch. Open it once, then choose **System Settings → Privacy & Security → Open Anyway**.
3. Press **⌥S**. Allow QuickShot under **Privacy & Security → Screen & System Audio Recording**, then quit and reopen it.

Unsigned builds change identity with every version. If captures stop working after an update, remove QuickShot from that list and add it again. macOS may also ask from time to time whether QuickShot can keep recording the screen.

## Controls

| Control | Action |
| --- | --- |
| ⌥S | Select a region, cancel selection, or stop recording |
| Drag inside / drag an edge | Move / resize the selection |
| Arrow keys / Shift + arrows | Move by 1 / 10 pixels |
| ⌘A | Select the screen under the pointer |
| Enter / ⌘C | Copy the screenshot. No file is created. |
| ⌘S / Shift + Enter | Save a PNG without changing the clipboard |
| Arrow · Box · Mask, ⌘Z | Mark up the screenshot, undo the last mark |
| R | Record the region to MP4 |
| ⌥P | Pause or resume |
| Esc / right-click | Cancel selection |

The menu bar icon has the folder, audio source, shortcut, language and login settings. By default, screenshots go to **Pictures/QuickShot** and recordings to **Movies/QuickShot**.

## Differences from Windows

- A selection stays on one display. macOS does not let a window span displays by default.
- Clicking the menu bar icon always opens the menu.
- **Open at login** is off until you turn it on.
- If macOS stops the capture or the microphone is unplugged, QuickShot saves what it recorded so far.

## Build and test

You need Xcode 15.3 or later, or its command line tools.

~~~sh
mac/build.sh test
mac/build.sh
~~~

The second command creates **build/mac/QuickShot.app** and **QuickShot-macOS.dmg**. Set `SIGN_IDENTITY` to a Developer ID Application certificate to sign for distribution. Notarize the disk image separately. Capture and recording tests are skipped when the terminal has no screen recording permission.

## 繁體中文

支援 macOS 14 以上，Apple 晶片與 Intel 皆可。

1. 打開 **QuickShot-macOS.dmg**，把 **QuickShot** 拖到「應用程式」。
2. 這個版本沒有 Apple 公證，第一次開啟會被擋下。請到「系統設定」→「隱私權與安全性」，按「強制打開」。
3. 按 **⌥S**（Option + S），在「隱私權與安全性」→「螢幕與系統錄音」允許 QuickShot，然後結束並重新開啟。

操作與 Windows 版相同：拖曳框選後，按 **Enter** 或 **⌘C** 複製、**⌘S** 存成 PNG、**R** 錄影，再按一次 **⌥S** 停止。**⌥P** 暫停或繼續。資料夾、錄音來源、快捷鍵和語言都在選單列圖示裡。

更新版本後如果無法截圖，請在「螢幕與系統錄音」清單移除 QuickShot，再重新加入。
