#pragma once
#include <windows.h>
#include <cwchar>

namespace ui {
enum Language { English, Traditional, Simplified, Count };
inline constexpr const wchar_t* names[]={L"English",L"繁體中文",L"简体中文"};
inline constexpr const wchar_t* tags[]={L"en",L"zh-Hant",L"zh-Hans"};
inline constexpr wchar_t settings[]=L"Software\\QuickShot";
inline Language current=English;

struct Phrase {
    const wchar_t* words[Count];
    constexpr Phrase(const wchar_t* en,const wchar_t* tw,const wchar_t* cn):words{en,tw,cn}{}
    const wchar_t* operator()() const {return words[current];}
};
inline Language defaultLanguage(LANGID id){
    if(PRIMARYLANGID(id)!=LANG_CHINESE)return English;
    switch(SUBLANGID(id)){
    case 1: case 3: case 5: case 31: return Traditional; // Taiwan, Hong Kong, Macao, Hant
    default: return Simplified;
    }
}
inline Language resolve(const wchar_t* tag,LANGID id){
    for(int n=0;n<Count;n++)if(!wcscmp(tags[n],tag))return Language(n);
    return defaultLanguage(id);
}
inline Language load(){
    wchar_t tag[32]={};DWORD bytes=sizeof(tag);
    if(RegGetValueW(HKEY_CURRENT_USER,settings,L"Language",RRF_RT_REG_SZ,nullptr,tag,&bytes)!=ERROR_SUCCESS)
        tag[0]=0;
    return resolve(tag,GetUserDefaultUILanguage());
}
inline bool save(Language lang){
    if(lang<English || lang>=Count)return false;
    const auto tag=tags[lang];
    return RegSetKeyValueW(HKEY_CURRENT_USER,settings,L"Language",REG_SZ,tag,
        DWORD((wcslen(tag)+1)*sizeof(wchar_t)))==ERROR_SUCCESS;
}
inline constexpr Phrase language{L"Language",L"語言",L"语言"};
inline constexpr Phrase preferenceError{L"Could not save the language setting.",L"無法儲存語言設定。",L"无法保存语言设置。"};
inline constexpr Phrase silent{L"Silent",L"無聲",L"静音"};
inline constexpr Phrase systemAudio{L"System audio",L"電腦聲音",L"系统声音"};
inline constexpr Phrase microphone{L"Microphone",L"麥克風",L"麦克风"};
inline constexpr Phrase mixed{L"System + mic",L"電腦＋麥克風",L"系统声音＋麦克风"};
inline constexpr Phrase trayHint{L"Click the tray icon",L"點選系統匣圖示",L"点击托盘图标"};
inline constexpr Phrase arrow{L"Arrow",L"箭頭",L"箭头"};
inline constexpr Phrase box{L"Box",L"方框",L"方框"};
inline constexpr Phrase mask{L"Mask",L"遮蓋",L"遮盖"};
inline constexpr Phrase undo{L"Undo",L"復原",L"撤销"};
inline constexpr Phrase snap{L"Copy",L"複製",L"复制"};
inline constexpr Phrase record{L"Record",L"錄影",L"录屏"};
inline constexpr Phrase select{L"Drag to select an area",L"拖曳框選截圖或錄影範圍",L"拖动选择截图或录屏区域"};
inline constexpr Phrase cancel{L"Esc  Cancel",L"Esc 取消",L"Esc 取消"};
inline constexpr Phrase audioBadge{L"Audio  /  ",L"錄音  /  ",L"录音  /  "};
inline constexpr Phrase starting{L"Starting recording…",L"正在啟動錄影…",L"正在开始录屏…"};
inline constexpr Phrase stop{L"Stop",L"停止",L"停止"};
inline constexpr Phrase saving{L"Saving MP4…",L"正在儲存 MP4…",L"正在保存 MP4…"};
inline constexpr Phrase resume{L"Resume",L"繼續",L"继续"};
inline constexpr Phrase pause{L"Pause",L"暫停",L"暂停"};
inline constexpr Phrase stopButton{L"■  Stop",L"■  停止",L"■  停止"};
inline constexpr Phrase noDesktop{L"Cannot capture the desktop. Unlock your screen and check available memory.",L"無法擷取桌面。請確認螢幕已解鎖，並有足夠的記憶體。",L"无法截取桌面。请确认屏幕已解锁，并且有足够的内存。"};
inline constexpr Phrase copied{L"Screenshot copied",L"截圖已複製",L"截图已复制"};
inline constexpr Phrase clipboardBusy{L"Could not copy. Try again or choose Save. No file was created.",L"無法複製，未建立檔案。請再試一次或按「儲存」。",L"无法复制，未创建文件。请重试或点击“保存”。"};
inline constexpr Phrase saved{L"Screenshot saved",L"截圖已儲存",L"截图已保存"};
inline constexpr Phrase saveButton{L"Save",L"儲存",L"保存"};
inline constexpr Phrase saveLast{L"Save last screenshot",L"儲存上一張截圖",L"保存上一张截图"};
inline constexpr Phrase pasteHint{L"Paste with Ctrl + V. To save a PNG, select Save last screenshot in the tray menu.",L"按 Ctrl + V 貼上。需要 PNG 時，在系統匣選「儲存上一張截圖」。",L"按 Ctrl + V 粘贴。需要 PNG 时，在托盘菜单选择“保存上一张截图”。"};
inline constexpr Phrase chooseFolder{L"Choose screenshot and video folder...",L"選擇截圖與錄影儲存資料夾…",L"选择截图与录屏保存文件夹…"};
inline constexpr Phrase unwritable{L"Cannot write to this folder. Choose another one.",L"無法寫入這個資料夾，請選擇其他位置。",L"无法写入此文件夹，请选择其他位置。"};
inline constexpr Phrase saveFailed{L"Could not save the PNG. Choose a writable PNG folder in the tray menu and retry.",L"無法儲存 PNG，請在系統匣選擇可寫入的 PNG 儲存資料夾後再試一次。",L"无法保存 PNG，请在托盘菜单选择可写入的 PNG 保存文件夹后重试。"};
inline constexpr Phrase noArea{L"Cannot capture this area.",L"無法擷取此區域。",L"无法截取此区域。"};
inline constexpr Phrase marksWarning{L"Annotations and masks only apply to screenshots. Undo all marks before recording. The video will show the original content.",L"標記和遮蓋只適用於截圖。為避免錄出原始畫面，請先復原全部標記再錄影。",L"标注和遮盖仅适用于截图。请在录屏前撤销所有标注，视频会显示原始画面。"};
inline constexpr Phrase areaLimit{L"Resize the recording area. Each side must be 32 to 4096 pixels, with at most 4096 × 2160 pixels in total.",L"錄影範圍最小 32 × 32，單邊上限 4096 像素，總像素上限 4096 × 2160。請調整範圍。",L"请调整录屏区域。每边须为 32 至 4096 像素，总像素数不能超过 4096 × 2160。"};
inline constexpr Phrase recording{L"Recording",L"正在錄影",L"正在录屏"};
inline constexpr Phrase stopHint{L"Stop from the tray or press ",L"從系統匣停止錄影，或按 ",L"从托盘停止录屏，或按 "};
inline constexpr Phrase pauseBusy{L"Alt + P is already in use",L"Alt + P 已被占用",L"Alt + P 已被占用"};
inline constexpr Phrase pauseHint{L"Pause from the recording bar or tray menu.",L"請用控制列或系統匣暫停。",L"请使用控制栏或托盘菜单暂停。"};
inline constexpr Phrase initFailed{L"Cannot start recording. Choose a writable screenshot and video folder in the tray menu.",L"錄影初始化失敗，請在系統匣選擇可寫入的截圖與錄影資料夾。",L"无法开始录屏，请在托盘菜单选择可写入的截图与录屏文件夹。"};
inline constexpr Phrase stopSave{L"Stop and save\t",L"停止並儲存\t",L"停止并保存\t"};
inline constexpr Phrase resumeRec{L"Resume recording",L"繼續錄影",L"继续录屏"};
inline constexpr Phrase pauseRec{L"Pause recording",L"暫停錄影",L"暂停录屏"};
inline constexpr Phrase captureArea{L"Capture or record an area\t",L"框選截圖或錄影\t",L"框选截图或录屏\t"};
inline constexpr Phrase cancelArea{L"Cancel selection\t",L"取消框選\t",L"取消框选\t"};
inline constexpr Phrase openPictures{L"Open screenshots folder",L"開啟截圖資料夾",L"打开截图文件夹"};
inline constexpr Phrase openVideos{L"Open recordings folder",L"開啟錄影資料夾",L"打开录屏文件夹"};
inline constexpr Phrase showCursor{L"Include cursor in recordings",L"錄影包含滑鼠指標",L"录制鼠标指针"};
inline constexpr Phrase audioMenu{L"Audio  ·  ",L"錄音  ·  ",L"录音  ·  "};
inline constexpr Phrase keyMenu{L"Shortcut  ·  ",L"快捷鍵  ·  ",L"快捷键  ·  "};
inline constexpr Phrase help{L"Help",L"使用說明",L"使用说明"};
inline constexpr Phrase exit{L"Exit QuickShot",L"結束 QuickShot",L"退出 QuickShot"};
inline constexpr Phrase folderError{L"Cannot open this folder.",L"無法開啟資料夾。",L"无法打开文件夹。"};
inline constexpr Phrase keyChanged{L"Shortcut updated",L"快捷鍵已設定",L"快捷键已设置"};
inline constexpr Phrase audioChanged{L"Audio source updated",L"錄音來源已設定",L"录音来源已设置"};
inline constexpr Phrase keyBusy{L"Shortcut already in use. Keeping ",L"這組快捷鍵已被占用，仍使用 ",L"此快捷键已被占用，仍使用 "};
inline constexpr Phrase helpTitle{L"QuickShot  2.0.1     Free • Runs locally\n\n",L"QuickShot  2.0.1     免費 • 本機處理\n\n",L"QuickShot  2.0.1     免费 • 本地处理\n\n"};
inline constexpr Phrase helpText{L"    Select an area / stop recording\nEnter / Ctrl + C    Copy only. Paste with Ctrl + V.\nCtrl + S / Shift + Enter    Save PNG only\nTo save after copying, use Save last screenshot in the tray menu before replacing the clipboard.\nR    Record MP4 (choose audio in the tray menu)\nCtrl + Z    Undo the last mark\nAlt + P    Pause / resume when available\nEsc or right-click    Cancel selection\n\nDrag an edge to resize. Use arrow keys to move the selection.\nCtrl + A selects the screen under the pointer.",L"    框選範圍 / 停止錄影\nEnter / Ctrl + C    只複製，用 Ctrl + V 貼上\nCtrl + S / Shift + Enter    只儲存 PNG\n複製後想存檔，請在剪貼簿內容被取代前，從系統匣選「儲存上一張截圖」。\nR    錄製 MP4（系統匣可選錄音）\nCtrl + Z    復原標記\nAlt + P    暫停 / 繼續（若快捷鍵可用）\nEsc 或右鍵    取消框選\n\n拖曳邊框調整大小，方向鍵微調位置。\nCtrl + A 選取游標所在螢幕。",L"    框选区域 / 停止录屏\nEnter / Ctrl + C    仅复制，用 Ctrl + V 粘贴\nCtrl + S / Shift + Enter    仅保存 PNG\n复制后想保存，请在剪贴板内容被替换前，从托盘菜单选择“保存上一张截图”。\nR    录制 MP4（在托盘菜单选择录音来源）\nCtrl + Z    撤销标注\nAlt + P    暂停 / 继续（快捷键可用时）\nEsc 或右键    取消框选\n\n拖动边框调整大小，使用方向键微调位置。\nCtrl + A 选择鼠标指针所在的屏幕。"};
inline constexpr Phrase restored{L"QuickShot shortcut restored",L"QuickShot 快捷鍵已恢復",L"QuickShot 快捷键已恢复"};
inline constexpr Phrase canceled{L"Recording canceled",L"已取消錄影",L"已取消录屏"};
inline constexpr Phrase noFrames{L"No frames were captured.",L"尚未擷取畫面",L"尚未捕获画面"};
inline constexpr Phrase failed{L"Recording failed (0x%08X). Check your audio devices or try Silent. Check Windows media support, disk space and the selected area.",L"錄影失敗 (0x%08X)。請檢查錄音裝置或改用無聲，並確認 Windows 媒體功能、儲存空間與錄影範圍。",L"录屏失败 (0x%08X)。请检查录音设备或改为静音，并检查 Windows 媒体功能、存储空间和录屏区域。"};
inline constexpr Phrase inputError{L"Cannot configure MP4 video input (0x80004001). Use Windows 10 or 11 with Media Foundation installed.",L"無法設定 MP4 影片輸入格式 (0x80004001)。目前的媒體元件未實作此功能。請使用具備 Media Foundation 的 Windows 10 或 11。",L"无法设置 MP4 视频输入格式 (0x80004001)。请使用具有 Media Foundation 的 Windows 10 或 11。"};
inline constexpr Phrase partial{L"\n\nThe partial recording was kept. It may not play.\n",L"\n\n已保留部分檔案，可能無法播放。\n",L"\n\n已保留部分文件，可能无法播放。\n"};
inline constexpr Phrase lostFrames{L"Recording saved with skipped frames",L"錄影已儲存，部分畫面未擷取",L"录屏已保存，部分画面未捕获"};
inline constexpr Phrase stoppedEarly{L"The recording stopped early. Saved up to that point",L"錄影提前中止，已儲存先前的內容",L"录屏提前中止，已保存之前的内容"};
inline constexpr Phrase diskLow{L"Less than 300 MB of disk space is left.",L"磁碟剩餘空間不到 300 MB。",L"磁盘剩余空间不足 300 MB。"};
inline constexpr Phrase videoSaved{L"Recording saved",L"錄影已儲存",L"录屏已保存"};
inline constexpr Phrase skippedPrefix{L"Frames skipped: ",L"略過 ",L"跳过 "};
inline constexpr Phrase skippedSuffix{L"\n",L" 幀。\n",L" 帧。\n"};
inline constexpr Phrase fallback{L"QuickShot shortcut changed",L"QuickShot 快捷鍵已變更",L"QuickShot 快捷键已更改"};
inline constexpr Phrase busyPrefix{L" is busy. Use ",L" 已被占用，請用 ",L" 已被占用，请使用 "};
inline constexpr Phrase busySuffix{L" until the original shortcut is available again.",L"。原快捷鍵可用時會自動切回。",L"。原快捷键可用时将自动切回。"};
inline constexpr Phrase ready{L"QuickShot is ready",L"QuickShot 已就緒",L"QuickShot 已就绪"};
inline constexpr Phrase readyHint{L" to select. Enter to copy, Ctrl + S to save, R to record.",L" 框選，Enter 複製，Ctrl + S 儲存，R 錄影。",L" 框选，Enter 复制，Ctrl + S 保存，R 录屏。"};
} // namespace ui
