# QuickShot

A free Windows screen capture tool from [FemtoWave](https://github.com/femtowave). Press **Alt + S**, drag a rectangle, then press **Enter** for a PNG or **R** to start recording. Press the same capture shortcut to finish the MP4.

[Download for Windows x64](https://github.com/femtowave/quickshot/releases/latest) · [Report a problem](https://github.com/femtowave/quickshot/issues) · [繁體中文](#繁體中文)

![QuickShot selecting a chart and adding an arrow](preview.png)

## Get started

- Choose **QuickShotSetup.msi** for a per-user installation with a Start menu shortcut and automatic launch at sign-in. For a portable copy, extract the Windows ZIP and open **QuickShot.exe**.
- Run one copy at a time. Before switching versions, right-click the tray icon and choose **結束 QuickShot**. Uninstall an older MSI through Windows Settings before installing this version.
- The interface is in Traditional Chinese. The builds are unsigned. You can verify the SHA-256 checksums on the release page or compile the source below.
- Windows 10 22H2 or Windows 11 x64 with Media Foundation is the intended platform. Windows N editions may need the Media Feature Pack.

## Capture controls

| Control | Action |
| --- | --- |
| Alt + S | Select a region, cancel selection, or stop recording |
| Drag inside / drag an edge | Move / resize the selection |
| Arrow keys / Shift + arrows | Move by 1 / 10 pixels |
| Ctrl + A | Select the monitor under the pointer |
| Enter / Shift + Enter | Save and copy the PNG / save without changing the clipboard |
| 箭頭 · 方框 · 遮蓋 | Draw an arrow, outline a box or cover an area with an opaque block. Select the tool again to exit drawing mode. |
| Ctrl + Z / 復原 | Undo the last mark |
| R | Record the selected region live |
| Alt + P | Pause or resume if the shortcut is available |
| Esc / right-click | Cancel selection |

If another app has registered Alt + S, check the tray tooltip for the active shortcut. QuickShot tries **Ctrl + Alt + S**, **Alt + Shift + S**, then **Ctrl + Alt + Q**. It retries your preferred shortcut while idle. Right-click the tray icon and choose **快捷鍵** to change it.

## Files and privacy

Pictures and Videos each have a **QuickShot** subfolder. The tray menu opens either one. QuickShot does not upload captures, require an account or add a watermark. Windows clipboard history and folder sync services may keep their own copies.

Recording starts with sound off at each launch. Before recording, open the tray menu **錄音** and select **無聲** (silent), **電腦聲音** (system output), **麥克風** (microphone) or **電腦＋麥克風** (both). An enabled source remains selected until changed or the app exits. Check which devices are the Windows defaults. The cursor is included by default.

Marks appear in PNG files only. QuickShot blocks recording until you undo all marks. Anything visible inside the live region, including notifications, may appear in the video. Do not rely on the selection overlay to hide content.

The encoder targets 30 fps H.264 MP4 with optional 48 kHz stereo AAC. Throughput depends on the PC. Each side must be between 32 and 4096 pixels, with at most 4096 × 2160 encoded pixels. Odd dimensions are padded to even sizes. Some encoders have lower limits. Protected video, secure desktops and some full-screen apps may not capture correctly. Wait for recording to finish before shutdown.

## Build and test

Use a Visual Studio x64 developer command prompt with MSVC C++17 and the Windows SDK installed. The app uses Windows APIs and a statically linked C++ runtime.

~~~bat
build.cmd
build.cmd test
python installer.py
~~~

The first command builds the app. The second runs selection and rendering checks, writes a PNG, and encodes silent and two-tone test clips. The installer script needs Python 3, makecab and Windows Installer. Build products go in the build directory.

## Contributing

Fork the project, make your change on a branch and open a pull request. Describe the problem, Windows version, display scaling and test results. Please use sample data for screenshots. **@femtowave reviews changes to the official project**. Anyone may maintain their own fork under the [MIT license](LICENSE).

## 繁體中文

按 **Alt + S**，拖曳框選桌面。按 **Enter** 儲存並複製 PNG，按 **Shift + Enter** 只存檔。按 **R** 開始錄影，再按一次目前的擷取快捷鍵結束。**Alt + P** 可暫停或繼續。截圖儲存在「圖片」的 QuickShot 資料夾，影片則在「影片」的 QuickShot 資料夾。

右鍵點系統匣圖示，可以選擇快捷鍵、錄音來源及是否錄製滑鼠。每次啟動預設無聲。若 Alt + S 已被占用，先試 **Ctrl + Alt + S**，或看系統匣圖示提示。原快捷鍵可用後，程式會在待命時自動切回。

截圖工具列可畫箭頭、方框或遮蓋內容。再按一次同一工具即可結束繪圖。**Ctrl + Z** 復原上一步。標記只適用於截圖，錄影前必須先復原所有標記。

個人和公司都可免費使用、修改與再發行。歡迎從自己的 fork 提出 PR，由 **@femtowave** 審查後再決定是否合併。
