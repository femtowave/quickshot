# QuickShot 2.3.0 · Windows x64

先從系統匣結束舊版 QuickShot，再解壓縮執行 QuickShot.exe。安裝版會為目前 Windows 帳戶安裝並設定登入時啟動。Windows 版未簽章，請從 [GitHub 正式發布頁](https://github.com/femtowave/quickshot/releases/tag/v2.3.0) 下載並核對 SHA-256。

## 擷取與編輯

按 Alt + S 後框選。拖動邊緣調整，方向鍵微調，按住 Shift 每次移動 10 像素。快捷鍵被占用時請看系統匣提示。

| 快捷鍵 | 操作 |
| --- | --- |
| Enter 或 Ctrl+C | 只複製截圖，不寫檔 |
| Ctrl+S 或 Shift+Enter | 儲存 PNG，保留剪貼簿 |
| F2 | 叫回本次啟動後上次使用的選區 |
| W / Ctrl+A | 選取滑鼠下的視窗 / 螢幕 |
| D 或點選尺寸 | 調整框選範圍及輸出解析度 |
| T / N | 開啟文字 / 自動編號工具，再點選位置。再按一次退出 |
| Ctrl+Z / Delete | 復原最後一筆 / 清除全部標記 |
| M 或 ••• | 顏色、粗細、模糊、馬賽克、資料夾與錄影設定 |
| P | 釘選到桌面，可拖動、滾輪縮放，右鍵或 Esc 關閉 |
| O | Windows 本機 OCR，校對後按複製。若無法辨識，請檢查 Windows 語言套件或縮小範圍 |
| Esc / 右鍵 | 取消選取 |

馬賽克與模糊只適合視覺處理。敏感資訊請使用實色遮蓋，確認輸出後再分享。釘選的圖片會出現在桌面上。結束程式時會關閉釘選視窗。

## 截圖尺寸

點選框選區左上角的尺寸或按 **D**。只改「輸出解析度」就能保留完整畫面。選擇原始、720p、1080p、2K（2560 × 1440）、4K 或自訂。鎖定比例時會等比縮放到指定範圍內，直圖的預設尺寸會自動轉向。取消鎖定會拉伸至指定寬高。下方會預覽實際像素。只套用於這次複製或儲存的截圖。

## 長截圖（實驗功能）

框選靜態內容，避開固定頁首、側欄、捲軸與動畫。按 L，選「是」後切回文件，向下捲動約半頁，停穩再按 Alt + S（或目前擷取快捷鍵）。每次捲動需保留至少 20% 且最少 16 列相同像素。選「否」複製已拼接的圖片，選「取消」捨棄。無法唯一對齊時不加入當頁，可捲回重試。上限為 3,200 萬像素及 32,000 像素高。請檢查接縫及內容後再分享。

## 錄影

點選錄音標籤切換音源，每次啟動預設靜音。按 R 開始，Alt + P 暫停或繼續，再按擷取快捷鍵結束。倒數期間按 Esc 回到選區。倒數與點擊提示預設關閉，在 ••• 選單開啟。音量條顯示混音峰值，剩餘分鐘依可用空間與目標位元率估計，並保留約 300 MB。

錄影會擷取即時畫面，包含通知，不會保留截圖遮罩。資料夾失效可重新選擇後再按 R。儲存後從系統匣開啟上一個檔案或在資料夾中顯示。

## English

Exit any running copy, extract the ZIP and launch QuickShot.exe. Press Alt+S and drag. Enter copies, Ctrl+S saves, R records, Alt+P pauses, and the capture shortcut stops recording. Click the audio badge to switch inputs. Live video contains no redactions.

F2 recalls the previous area during this session. W selects the window under the cursor. D sets dimensions. T and N place text or numbers. Delete clears all marks. M opens more tools. P pins, the wheel zooms and right-click closes. O opens editable local OCR results. L starts manual scrolling capture. Exclude sticky headers and keep half a page of overlap. Press the capture shortcut after each scroll. Choose No to copy, Cancel to discard. Review the result before sharing.

