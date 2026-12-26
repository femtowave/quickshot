# QuickShot guide

[QuickShot](../README.md) · [Downloads](https://github.com/femtowave/quickshot/releases/tag/v2.3.0)

## Work with a selection

<p align="center">
  <img src="images/quickshot-mac.png" width="100%" alt="QuickShot on macOS with arrow, box and opaque mask annotations on a sample chart. The toolbar offers Copy, Save, Record, Text, Pin and OCR.">
</p>

**Frame a window.** Move the pointer over a window and press <kbd>W</kbd>. Use <kbd>F2</kbd> to reuse the previous area.

Click the size badge or press **D**. Change **Output** to resize the entire screenshot without changing the selection. Choose Original, 720p, 1080p, 2K (2560 × 1440), 4K or Custom. Lock aspect ratio fits the image inside the target and rotates preset bounds for portrait captures. Unlock to stretch to exact dimensions. Check the PNG size before applying. This affects Copy and Save for this capture only.

**Explain a step.** Add a text label with <kbd>T</kbd> or numbered markers with <kbd>N</kbd>. Use the opaque mask to cover private details in screenshots. Live recordings show the original screen, including notifications.

**Keep a reference nearby.** Press <kbd>P</kbd> to pin an image above other windows. Scroll to zoom and right-click to close. Press <kbd>O</kbd> on a selection to recognize text locally and review it before copying.

**Capture a long page.** Press <kbd>L</kbd>, scroll down half a page, then use the capture shortcut again. This experimental tool needs matching rows between captures. Leave fixed headers out of the selection and check the joins.

**Record a walkthrough.** Click the audio label to choose system sound, your microphone or both. Each launch starts silent. Open **•••** for a three-second countdown and click indicators. Click indicators on Mac require macOS 15 or later.

<details>
<summary><strong>Windows installation, shortcuts and file storage</strong></summary>

### Get started on Windows

- Run **QuickShotSetup.exe** and select **English**, **繁體中文** or **简体中文** for a per-user installation with a Start menu shortcut and automatic launch at sign-in. For a portable copy, extract the Windows ZIP and open **QuickShot.exe**.
- Run one copy at a time. Before switching versions, right-click the tray icon and choose **Exit QuickShot**.
- To switch languages while idle, right-click the tray icon and select **Language / 語言 / 语言**. The selection is saved for your Windows account. A portable copy without a saved preference uses the Windows display language, with English as the fallback. The builds are unsigned. You can verify the SHA-256 checksums on the release page or compile the source below.
- Windows 10 22H2 or Windows 11 x64 with Media Foundation is the intended platform. Windows N editions may need the Media Feature Pack.

### Capture controls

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

### Files and privacy

QuickShot keeps one unsaved copy of the cropped image in memory until you save it from the tray, replace or clear the clipboard, or exit. If copying fails, the selection stays open so you can retry. QuickShot never saves a PNG as a fallback.

Choose a capture folder from the tray menu to save both PNG screenshots and MP4 recordings there. By default, explicitly saved screenshots and recordings go to a **QuickShot** subfolder in Pictures and Videos respectively. The tray menu opens either one. QuickShot does not upload captures, require an account or add a watermark. Windows clipboard history and folder sync services may keep their own copies.

Recording starts with sound off at each launch. Before recording, open the tray menu **Audio** and select **Silent**, **System audio**, **Microphone** or **System + mic**. An enabled source remains selected until changed or the app exits. Check which devices are the Windows defaults. The cursor is included by default.

Annotations apply to still images. Recording asks before clearing marks. Anything visible inside the live region, including notifications, may appear in the video. Do not rely on the selection overlay to hide content.

The encoder targets 30 fps H.264 MP4 with optional 48 kHz stereo AAC. Throughput depends on the PC. Each side must be between 32 and 4096 pixels, with at most 4096 × 2160 encoded pixels. Odd dimensions are padded to even sizes. Some encoders have lower limits. Protected video, secure desktops and some full-screen apps may not capture correctly. The PC and display stay awake while recording. Signing out finishes the current recording first, but stop it yourself before a shutdown when you can.
</details>

## Build and test

<details>
<summary><strong>Windows · Visual Studio and the Windows SDK</strong></summary>

Use a Visual Studio x64 developer command prompt with MSVC C++17 and the Windows SDK installed. The app uses Windows APIs and a statically linked C++ runtime.

~~~bat
build.cmd
build.cmd test
python installer.py
~~~

The first command builds the app. The second runs selection and rendering checks, writes a PNG, and encodes silent and two-tone test clips. It also records part of the screen for a few seconds, so it needs an interactive desktop. The installer script needs Python 3, makecab and Windows Installer. Distribute **build/QuickShotSetup.exe**. It contains the MSI and language picker. Running the internal MSI directly skips the language picker.
</details>

<details>
<summary><strong>macOS · Xcode 16 or later</strong></summary>

Run these commands from the repository root. Screen and recording tests need screen recording permission.

~~~sh
mac/build.sh test
mac/build.sh
~~~

The build produces a universal app and a disk image in `build/mac`. See the [Mac build instructions](../mac/README.md#build-and-test) for signing.

</details>

## Contributing

Open a pull request from your fork. Include your OS version, display scaling, steps to reproduce and test results. Use sample data in screenshots. **@femtowave** reviews changes to the official project.

[MIT License](../LICENSE) · [FemtoWave](https://github.com/femtowave) · [Releases](https://github.com/femtowave/quickshot/releases)
