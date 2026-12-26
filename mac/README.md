# QuickShot 2.2.0 for macOS

Click the size badge or press **D**. Change **Output** to resize the entire screenshot without changing the selection. Choose Original, 720p, 1080p, 2K (2560 × 1440), 4K or Custom. Lock aspect ratio fits the image inside the target and rotates preset bounds for portrait captures. Unlock to stretch to exact dimensions. Check the PNG size before applying. This affects Copy and Save for this capture only.

Press **⌥S** to start. **F2** recalls the last area, **W** selects a window and **D** or the size badge sets pixel dimensions. Use **T** for text, **N** for numbers and **Delete** to clear marks. **P** pins a still image. Drag to move, scroll to zoom and right-click to close. **O** runs Apple Vision locally. Review the editable result before copying.

**M** or **•••** opens effects, colors, widths, folder selection, a three-second recording countdown and click indicators (macOS 15+). Click the audio badge to change the input. The recording bar estimates minutes remaining using available space and target bit rate. Masks only cover still images. Use opaque masks for private information.

**L** starts experimental scrolling capture. Select just the document, avoid sticky headers, choose Continue, scroll half a page and press **⌥S** again. Repeat or choose Copy. The join requires unique exact overlap of at least 20% and 16 rows. Check the result before sharing. The cap is 32 million pixels and 32,000 pixels in height.

## 2.2.0 新功能

點選框選區左上角的尺寸或按 **D**。只改「輸出解析度」就能保留完整畫面。選擇原始、720p、1080p、2K（2560 × 1440）、4K 或自訂。鎖定比例時會等比縮放到指定範圍內，直圖的預設尺寸會自動轉向。取消鎖定會拉伸至指定寬高。下方會預覽實際像素。只套用於這次複製或儲存的截圖。

按 **⌥S** 框選，**F2** 叫回上次選區，**W** 選取視窗，**D** 調整截圖尺寸。**T** 文字、**N** 編號、**Delete** 清空標記。**P** 釘選，拖動移動、滾輪縮放、右鍵關閉。**O** 使用本機 Apple Vision 辨識，可先校對再複製。**M** 或 **•••** 可選擇馬賽克、模糊、顏色、粗細、資料夾、錄影倒數與點擊提示（需 macOS 15 以上）。點錄音標籤切換來源。錄影不含截圖遮罩。錄影列的剩餘分鐘數為估計值。

**L** 啟動實驗性長截圖。避開固定頁首與動畫，選繼續，往下捲動半頁，停穩後再按 **⌥S**。逐頁重複，最後選複製。無法唯一對齊時會跳過當頁，請檢查接縫。
## Requirements

A native Swift version of QuickShot 2 for macOS 14 Sonoma or later, on Apple silicon and Intel. It follows the Windows app: press **⌥S** (Option + S), drag a rectangle, then press **Enter** to copy or **R** to record. [繁體中文](#繁體中文)

## Install

1. Open **[QuickShot-2.2.0-macOS-universal.dmg](https://github.com/femtowave/quickshot/releases/download/v2.2.0/QuickShot-2.2.0-macOS-universal.dmg)** and drag **QuickShot** to **Applications**.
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
- Recordings above 4096 pixels on a side, or 4096 × 2160 in total, are scaled down to fit instead of refused. A 5K screen records at about 3960 × 2230.
- If macOS stops the capture, the microphone is unplugged or the disk is almost full, QuickShot saves what it recorded so far. After a crash, the **.part.mp4** file in the recordings folder usually plays up to the last few seconds.

## Build and test

You need Xcode 16 or later.

~~~sh
mac/build.sh test
mac/build.sh
~~~

The second command creates **build/mac/QuickShot.app** and **QuickShot-macOS.dmg**. Set `SIGN_IDENTITY` to a Developer ID Application certificate to sign for distribution. Notarize the disk image separately. Capture and recording tests are skipped when the terminal has no screen recording permission.

## 繁體中文

支援 macOS 14 以上，Apple 晶片與 Intel 皆可。

1. 打開 **QuickShot-2.2.0-macOS-universal.dmg**，把 **QuickShot** 拖到「應用程式」。
2. 這個版本沒有 Apple 公證，第一次開啟會被擋下。請到「系統設定」→「隱私權與安全性」，按「強制打開」。
3. 按 **⌥S**（Option + S），在「隱私權與安全性」→「螢幕與系統錄音」允許 QuickShot，然後結束並重新開啟。

操作與 Windows 版相同：拖曳框選後，按 **Enter** 或 **⌘C** 複製、**⌘S** 存成 PNG、**R** 錄影，再按一次 **⌥S** 停止。**⌥P** 暫停或繼續。資料夾、錄音來源、快捷鍵和語言都在選單列圖示裡。

更新版本後如果無法截圖，請在「螢幕與系統錄音」清單移除 QuickShot，再重新加入。

與 Windows 版不同的地方：一次只能在一個螢幕上框選；點選單列圖示一律打開選單；「登入時自動開啟」預設關閉，可在選單開啟；超過 4096 × 2160 像素的錄影會自動縮小。如果系統中止擷取、麥克風被拔除或磁碟快滿，會先儲存已錄下的內容。

