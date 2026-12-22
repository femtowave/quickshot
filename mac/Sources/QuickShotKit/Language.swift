import Foundation

/// Interface text in English, Traditional Chinese and Simplified Chinese.
public enum Language: Int, CaseIterable {
    case english, traditional, simplified

    public var name: String { ["English", "繁體中文", "简体中文"][rawValue] }
    public var tag: String { ["en", "zh-Hant", "zh-Hans"][rawValue] }

    /// Match a saved tag, or a system tag such as zh-Hant-TW, zh-HK or zh-CN.
    public static func resolve(_ tag: String) -> Language {
        let parts = tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" })
        guard parts.first == "zh" else { return .english }
        if parts.contains("hant") { return .traditional }
        if parts.contains("hans") { return .simplified }
        return parts.contains(where: { ["tw", "hk", "mo"].contains($0) }) ? .traditional : .simplified
    }
}

public enum UI {
    public static var current = Language.english

    private static func pick(_ english: String, _ traditional: String, _ simplified: String) -> String {
        [english, traditional, simplified][current.rawValue]
    }

    public static var audio: [String] { [silent, systemAudio, microphone, mixed] }

    public static var language: String { pick("Language", "語言", "语言") }
    public static var silent: String { pick("Silent", "無聲", "静音") }
    public static var systemAudio: String { pick("System audio", "電腦聲音", "系统声音") }
    public static var microphone: String { pick("Microphone", "麥克風", "麦克风") }
    public static var mixed: String { pick("System + mic", "電腦＋麥克風", "系统声音＋麦克风") }
    public static var arrow: String { pick("Arrow", "箭頭", "箭头") }
    public static var box: String { pick("Box", "方框", "方框") }
    public static var mask: String { pick("Mask", "遮蓋", "遮盖") }
    public static var undo: String { pick("Undo", "復原", "撤销") }
    public static var snap: String { pick("Copy", "複製", "复制") }
    public static var record: String { pick("Record", "錄影", "录屏") }
    public static var select: String { pick("Drag to select an area", "拖曳框選截圖或錄影範圍", "拖动选择截图或录屏区域") }
    public static var cancel: String { pick("Esc  Cancel", "Esc 取消", "Esc 取消") }
    public static var audioBadge: String { pick("Audio  /  ", "錄音  /  ", "录音  /  ") }
    public static var starting: String { pick("Starting recording…", "正在啟動錄影…", "正在开始录屏…") }
    public static var stop: String { pick("Stop", "停止", "停止") }
    public static var saving: String { pick("Saving MP4…", "正在儲存 MP4…", "正在保存 MP4…") }
    public static var resume: String { pick("Resume", "繼續", "继续") }
    public static var pause: String { pick("Pause", "暫停", "暂停") }
    public static var stopButton: String { pick("■  Stop", "■  停止", "■  停止") }
    public static var noDesktop: String {
        pick("Cannot capture the desktop. Unlock your screen and check that QuickShot is allowed in System Settings → Privacy & Security → Screen & System Audio Recording.",
             "無法擷取桌面。請確認螢幕已解鎖，並在「系統設定」→「隱私權與安全性」→「螢幕與系統錄音」允許 QuickShot。",
             "无法截取桌面。请确认屏幕已解锁，并在“系统设置”→“隐私与安全性”→“录屏与系统录音”中允许 QuickShot。")
    }
    public static var needScreen: String { pick("QuickShot needs permission to capture the screen.", "QuickShot 需要螢幕錄製權限", "QuickShot 需要录屏权限") }
    public static var needScreenNote: String {
        pick("Turn on QuickShot in System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen QuickShot. If it is already on after an update, remove it from the list and add it again.",
             "請在「系統設定」→「隱私權與安全性」→「螢幕與系統錄音」開啟 QuickShot，然後結束並重新開啟 QuickShot。如果更新後開關已開啟但仍無效，請先從清單移除再重新加入。",
             "请在“系统设置”→“隐私与安全性”→“录屏与系统录音”中打开 QuickShot，然后退出并重新打开 QuickShot。如果更新后开关已打开但仍无效，请先从列表移除再重新添加。")
    }
    public static var needMic: String { pick("QuickShot needs permission to use the microphone.", "QuickShot 需要麥克風權限", "QuickShot 需要麦克风权限") }
    public static var needMicNote: String {
        pick("Turn on QuickShot in System Settings → Privacy & Security → Microphone, or choose another audio source.",
             "請在「系統設定」→「隱私權與安全性」→「麥克風」開啟 QuickShot，或改選其他錄音來源。",
             "请在“系统设置”→“隐私与安全性”→“麦克风”中打开 QuickShot，或选择其他录音来源。")
    }
    public static var openSettings: String { pick("Open System Settings", "打開系統設定", "打开系统设置") }
    public static var close: String { pick("Close", "關閉", "关闭") }
    public static var copied: String { pick("Screenshot copied", "截圖已複製", "截图已复制") }
    public static var clipboardBusy: String {
        pick("Could not copy. Try again or choose Save. No file was created.",
             "無法複製，未建立檔案。請再試一次或按「儲存」。",
             "无法复制，未创建文件。请重试或点击“保存”。")
    }
    public static var saved: String { pick("Screenshot saved", "截圖已儲存", "截图已保存") }
    public static var saveButton: String { pick("Save", "儲存", "保存") }
    public static var saveLast: String { pick("Save last screenshot", "儲存上一張截圖", "保存上一张截图") }
    public static var pasteHint: String {
        pick("Paste with ⌘V. To save a PNG, choose Save last screenshot in the menu bar.",
             "按 ⌘V 貼上。需要 PNG 時，在選單列選「儲存上一張截圖」。",
             "按 ⌘V 粘贴。需要 PNG 时，在菜单栏选择“保存上一张截图”。")
    }
    public static var chooseFolder: String { pick("Choose screenshot and video folder…", "選擇截圖與錄影儲存資料夾…", "选择截图与录屏保存文件夹…") }
    public static var choose: String { pick("Choose", "選擇", "选择") }
    public static var unwritable: String { pick("Cannot write to this folder. Choose another one.", "無法寫入這個資料夾，請選擇其他位置。", "无法写入此文件夹，请选择其他位置。") }
    public static var saveFailed: String {
        pick("Could not save the PNG. Choose a writable folder in the menu bar and retry.",
             "無法儲存 PNG，請在選單列選擇可寫入的資料夾後再試一次。",
             "无法保存 PNG，请在菜单栏选择可写入的文件夹后重试。")
    }
    public static var noArea: String { pick("Cannot capture this area.", "無法擷取此區域。", "无法截取此区域。") }
    public static var marksWarning: String {
        pick("Annotations and masks only apply to screenshots. Undo all marks before recording. The video will show the original content.",
             "標記和遮蓋只適用於截圖。為避免錄出原始畫面，請先復原全部標記再錄影。",
             "标注和遮盖仅适用于截图。请在录屏前撤销所有标注，视频会显示原始画面。")
    }
    public static var areaLimit: String { pick("The recording area is too small. Each side must be at least 32 pixels.", "錄影範圍太小，每邊至少要 32 像素。", "录屏区域太小，每边至少需要 32 像素。") }
    public static var pauseBusy: String { pick("⌥P is already in use", "⌥P 已被占用", "⌥P 已被占用") }
    public static var pauseHint: String { pick("Pause from the recording bar or menu bar.", "請用控制列或選單列暫停。", "请使用控制栏或菜单栏暂停。") }
    public static var initFailed: String {
        pick("Cannot start recording. Choose a writable folder in the menu bar.",
             "錄影初始化失敗，請在選單列選擇可寫入的資料夾。",
             "无法开始录屏，请在菜单栏选择可写入的文件夹。")
    }
    public static var stopSave: String { pick("Stop and save", "停止並儲存", "停止并保存") }
    public static var resumeRec: String { pick("Resume recording", "繼續錄影", "继续录屏") }
    public static var pauseRec: String { pick("Pause recording", "暫停錄影", "暂停录屏") }
    public static var captureArea: String { pick("Capture or record an area", "框選截圖或錄影", "框选截图或录屏") }
    public static var cancelArea: String { pick("Cancel selection", "取消框選", "取消框选") }
    public static var openPictures: String { pick("Open screenshots folder", "開啟截圖資料夾", "打开截图文件夹") }
    public static var openVideos: String { pick("Open recordings folder", "開啟錄影資料夾", "打开录屏文件夹") }
    public static var showCursor: String { pick("Include cursor in recordings", "錄影包含滑鼠指標", "录制鼠标指针") }
    public static var login: String { pick("Open at login", "登入時自動開啟", "登录时自动打开") }
    public static var loginFailed: String {
        pick("Could not change the login item. Move QuickShot to the Applications folder and check System Settings → General → Login Items.",
             "無法變更登入項目。請先把 QuickShot 移到「應用程式」資料夾，並檢查「系統設定」→「一般」→「登入項目」。",
             "无法更改登录项。请先把 QuickShot 移到“应用程序”文件夹，并检查“系统设置”→“通用”→“登录项”。")
    }
    public static var audioMenu: String { pick("Audio  ·  ", "錄音  ·  ", "录音  ·  ") }
    public static var keyMenu: String { pick("Shortcut  ·  ", "快捷鍵  ·  ", "快捷键  ·  ") }
    public static var keyNone: String { pick("Use the menu bar", "請用選單列", "请使用菜单栏") }
    public static var help: String { pick("Help", "使用說明", "使用说明") }
    public static var exit: String { pick("Quit QuickShot", "結束 QuickShot", "退出 QuickShot") }
    public static var folderError: String { pick("Cannot open this folder.", "無法開啟資料夾。", "无法打开文件夹。") }
    public static var keyChanged: String { pick("Shortcut updated", "快捷鍵已設定", "快捷键已设置") }
    public static var audioChanged: String { pick("Audio source updated", "錄音來源已設定", "录音来源已设置") }
    public static var keyBusy: String { pick("Shortcut already in use. Keeping ", "這組快捷鍵已被占用，仍使用 ", "此快捷键已被占用，仍使用 ") }
    public static var helpTitle: String { pick("Free • Runs locally", "免費 • 本機處理", "免费 • 本地处理") }
    public static var helpText: String {
        pick("  Select an area / stop recording\nEnter / ⌘C  Copy only. Paste with ⌘V.\n⌘S / Shift + Enter  Save PNG only\nR  Record MP4 (choose audio in the menu bar)\n⌘Z  Undo the last mark\n⌥P  Pause / resume\nEsc or right-click  Cancel selection\n\nDrag an edge to resize. Use arrow keys to move the selection. ⌘A selects the screen under the pointer.\n\nTo save after copying, use Save last screenshot in the menu bar before replacing the clipboard.",
             "  框選範圍 / 停止錄影\nEnter / ⌘C  只複製，用 ⌘V 貼上\n⌘S / Shift + Enter  只儲存 PNG\nR  錄製 MP4（選單列可選錄音）\n⌘Z  復原標記\n⌥P  暫停 / 繼續\nEsc 或右鍵  取消框選\n\n拖曳邊框調整大小，方向鍵微調位置。⌘A 選取游標所在螢幕。\n\n複製後想存檔，請在剪貼簿內容被取代前，從選單列選「儲存上一張截圖」。",
             "  框选区域 / 停止录屏\nEnter / ⌘C  仅复制，用 ⌘V 粘贴\n⌘S / Shift + Enter  仅保存 PNG\nR  录制 MP4（在菜单栏选择录音来源）\n⌘Z  撤销标注\n⌥P  暂停 / 继续\nEsc 或右键  取消框选\n\n拖动边框调整大小，使用方向键微调位置。⌘A 选择鼠标指针所在的屏幕。\n\n复制后想保存，请在剪贴板内容被替换前，从菜单栏选择“保存上一张截图”。")
    }
    public static var restored: String { pick("QuickShot shortcut restored", "QuickShot 快捷鍵已恢復", "QuickShot 快捷键已恢复") }
    public static var canceled: String { pick("Recording canceled", "已取消錄影", "已取消录屏") }
    public static var noFrames: String { pick("No frames were captured.", "尚未擷取畫面", "尚未捕获画面") }
    public static var failed: String {
        pick("Recording failed. Check your audio devices or try Silent, and check disk space and the selected area.",
             "錄影失敗。請檢查錄音裝置或改用無聲，並確認儲存空間與錄影範圍。",
             "录屏失败。请检查录音设备或改为静音，并检查存储空间和录屏区域。")
    }
    public static var partial: String { pick("The partial recording was kept. It may not play.", "已保留部分檔案，可能無法播放。", "已保留部分文件，可能无法播放。") }
    public static var interrupted: String {
        pick("The recording stopped early. Saved up to that point",
             "錄影提前中止，已儲存先前的內容",
             "录屏提前中止，已保存之前的内容")
    }
    public static var microphoneLost: String { pick("The microphone was disconnected.", "麥克風已中斷連線。", "麦克风已断开连接。") }
    public static var displaysChanged: String { pick("The displays changed.", "螢幕配置已變更。", "显示器配置已更改。") }
    public static var diskLow: String {
        pick("Less than 300 MB of disk space is left.", "磁碟剩餘空間不到 300 MB。", "磁盘剩余空间不足 300 MB。")
    }
    public static var lostFrames: String { pick("Recording saved with skipped frames", "錄影已儲存，部分畫面未擷取", "录屏已保存，部分画面未捕获") }
    public static var videoSaved: String { pick("Recording saved", "錄影已儲存", "录屏已保存") }
    public static var skipped: String { pick("Frames skipped: ", "略過畫面數：", "跳过帧数：") }
    public static var fallback: String { pick("QuickShot shortcut changed", "QuickShot 快捷鍵已變更", "QuickShot 快捷键已更改") }
    public static var fallbackHint: String { pick("Your preferred shortcut is busy. For now use ", "原快捷鍵已被占用，暫時請用 ", "原快捷键已被占用，暂时请使用 ") }
    public static var ready: String { pick("QuickShot is ready", "QuickShot 已就緒", "QuickShot 已就绪") }
    public static var readyHint: String {
        pick(" to select. Enter to copy, ⌘S to save, R to record.",
             " 框選，Enter 複製，⌘S 儲存，R 錄影。",
             " 框选，Enter 复制，⌘S 保存，R 录屏。")
    }
}
