# QuickShot 2.2.0 · Windows preview

[New shortcuts and limitations](QuickStart.md) · Local build based on 7c30c5f. The public release link below points to the upstream release.

A free Windows screen capture tool from [FemtoWave](https://github.com/femtowave). Press **Alt + S**, drag a rectangle, then press **Enter** to copy without saving a file or **R** to start recording. Press the same capture shortcut to finish the MP4.

[Download for Windows x64](https://github.com/femtowave/quickshot/releases/latest) · [macOS version](mac/README.md) · [Report a problem](https://github.com/femtowave/quickshot/issues) · [繁體中文](#繁體中文)

![QuickShot selecting a chart and adding an arrow](preview.png)

## Get started

- Run **QuickShotSetup.exe** and select **English**, **繁體中文** or **简体中文** for a per-user installation with a Start menu shortcut and automatic launch at sign-in. For a portable copy, extract the Windows ZIP and open **QuickShot.exe**.
- Run one copy at a time. Before switching versions, right-click the tray icon and choose **Exit QuickShot**.
- To switch languages while idle, right-click the tray icon and select **Language / 語言 / 语言**. The selection is saved for your Windows account. A portable copy without a saved preference uses the Windows display language, with English as the fallback. The builds are unsigned. You can verify the SHA-256 checksums on the release page or compile the source below.
- Windows 10 22H2 or Windows 11 x64 with Media Foundation is the intended platform. Windows N editions may need the Media Feature Pack.

## Capture controls

| Control | Action |
| --- | --- |
| Alt + S | Select a region, cancel selection, or stop recording |
| Drag inside / drag an edge | Move / resize the selection |
| Arrow keys / Shift + arrows | Move by 1 / 10 pixels |
| Ctrl + A | Select the monitor under the pointer |
| Copy / Enter / Ctrl + C | Copy the screenshot to the clipboard. Paste with Ctrl + V. No file is created. |
| Save / Ctrl + S / Shift + Enter | Save a PNG without changing the clipboard. |
| Tray menu → Save last screenshot | Save the copied image as a PNG before the clipboard changes or QuickShot exits. |
| Arrow · Box · Mask | Draw an arrow, outline a box or cover an area with an opaque block. Select the tool again to exit drawing mode. |
| Ctrl + Z / Undo | Undo the last mark |
| R | Record the selected region live |
| Alt + P | Pause or resume if the shortcut is available |
| Esc / right-click | Cancel selection |

If another app has registered Alt + S, check the tray tooltip for the active shortcut. QuickShot tries **Ctrl + Alt + S**, **Alt + Shift + S**, then **Ctrl + Alt + Q**. It retries your preferred shortcut while idle. Right-click the tray icon and choose **Shortcut** to change it.

## Files and privacy

QuickShot keeps one unsaved copy of the cropped image in memory until you save it from the tray, replace or clear the clipboard, or exit. If copying fails, the selection stays open so you can retry. QuickShot never saves a PNG as a fallback.

Choose a capture folder from the tray menu to save both PNG screenshots and MP4 recordings there. By default, explicitly saved screenshots and recordings go to a **QuickShot** subfolder in Pictures and Videos respectively. The tray menu opens either one. QuickShot does not upload captures, require an account or add a watermark. Windows clipboard history and folder sync services may keep their own copies.

Recording starts with sound off at each launch. Before recording, open the tray menu **Audio** and select **Silent**, **System audio**, **Microphone** or **System + mic**. An enabled source remains selected until changed or the app exits. Check which devices are the Windows defaults. The cursor is included by default.

Annotations apply to still images. Recording asks before clearing marks. Anything visible inside the live region, including notifications, may appear in the video. Do not rely on the selection overlay to hide content.

The encoder targets 30 fps H.264 MP4 with optional 48 kHz stereo AAC. Throughput depends on the PC. Each side must be between 32 and 4096 pixels, with at most 4096 × 2160 encoded pixels. Odd dimensions are padded to even sizes. Some encoders have lower limits. Protected video, secure desktops and some full-screen apps may not capture correctly. The PC and display stay awake while recording. Signing out finishes the current recording first, but stop it yourself before a shutdown when you can.

## Build and test

Use a Visual Studio x64 developer command prompt with MSVC C++17 and the Windows SDK installed. The app uses Windows APIs and a statically linked C++ runtime.

~~~bat
build.cmd
build.cmd test
python installer.py
~~~

The first command builds the app. The second runs selection and rendering checks, writes a PNG, and encodes silent and two-tone test clips. It also records part of the screen for a few seconds, so it needs an interactive desktop. The installer script needs Python 3, makecab and Windows Installer. Distribute **build/QuickShotSetup.exe**. It contains the MSI and language picker. Running the internal MSI directly skips the language picker.

## Contributing

Fork the project, make your change on a branch and open a pull request. Describe the problem, Windows version, display scaling and test results. Please use sample data for screenshots. **@femtowave reviews changes to the official project**. Anyone may maintain their own fork under the [MIT license](LICENSE).

## 繁體中文

執行 **QuickShotSetup.exe**，選擇 **繁體中文** 後按「安裝」。也可以在待命時右鍵點選系統匣圖示，從「語言」切換。

按 **Alt + S**，拖曳框選桌面。按 **Enter** 或 **Ctrl + C** 只複製到剪貼簿，用 **Ctrl + V** 貼上。要存 PNG，請按「儲存」、**Ctrl + S** 或 **Shift + Enter**。複製後也能在剪貼簿內容被取代或程式結束前，從系統匣選「儲存上一張截圖」。按 **R** 開始錄影，再按一次目前的擷取快捷鍵結束。**Alt + P** 可暫停或繼續。截圖儲存在「圖片」的 QuickShot 資料夾，影片則在「影片」的 QuickShot 資料夾。

右鍵點系統匣圖示，可以選擇快捷鍵、錄音來源及是否錄製滑鼠。每次啟動預設無聲。若 Alt + S 已被占用，先試 **Ctrl + Alt + S**，或看系統匣圖示提示。原快捷鍵可用後，程式會在待命時自動切回。

截圖工具列可畫箭頭、方框或遮蓋內容。再按一次同一工具即可結束繪圖。**Ctrl + Z** 復原上一步。標記只適用於截圖，錄影前會詢問是否清除所有標記。

個人和公司都可免費使用、修改與再發行。歡迎從自己的 fork 提出 PR，由 **@femtowave** 審查後再決定是否合併。

## 简体中文

运行 **QuickShotSetup.exe**，选择 **简体中文**，然后点击「安装」。按 **Alt + S** 框选区域，按 **Enter** 或 **Ctrl + C** 仅复制到剪贴板，用 **Ctrl + V** 粘贴。要保存 PNG，请点击“保存”或按 **Ctrl + S**、**Shift + Enter**。复制后也可在剪贴板内容被替换或程序退出前，从托盘菜单选择“保存上一张截图”。按 **R** 开始录屏，再按一次截图快捷键停止。空闲时右击托盘图标，从「语言」切换界面语言。
