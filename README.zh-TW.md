# Discord Voice Hotkey for macOS

[English](README.md) | **繁體中文**

[![Build macOS DMG](https://github.com/EasonC13/discord-voice-hotkey-mac/actions/workflows/build-dmg.yml/badge.svg)](https://github.com/EasonC13/discord-voice-hotkey-mac/actions/workflows/build-dmg.yml)

原生 macOS 選單列 App，可快速錄音，並將語音檔案貼到 Discord 或其他支援貼上檔案的 App。

## 下載

請從 [GitHub Releases](https://github.com/EasonC13/discord-voice-hotkey-mac/releases/latest) 下載最新版 DMG。

## 安裝

1. 開啟 `Discord-Voice-Hotkey-*.dmg`。
2. 將 **Discord Voice Hotkey.app** 拖入 **Applications** 捷徑。
3. 從「應用程式」開啟 App。
   - 發布版採用 ad-hoc 簽署，但未經 Apple 公證。第一次啟動時，可能需要對 App 按右鍵並選擇「打開」。
4. 從選單列選單選擇 **Enable Microphone…** 與 **Enable Accessibility…** 授權。啟動不會自動要求權限；麥克風首次授權的系統提示由 macOS 管理，授權後回到輸入框再開始錄音。

不需要安裝 Homebrew、Hammerspoon、FFmpeg，也不需要在背景執行終端機程序。

## 使用方式

1. 啟動 App，並讓麥克風圖示留在 macOS 選單列。
2. 將游標放在 Discord 訊息輸入框中。
3. 按一次 `Control + R` 開始錄音。
4. 再按一次即可停止錄音、貼上語音附件，並在 0.2 秒後自動送出。

自動送出功能預設開啟。如果只想先貼上附件、不立即送出，可在選單列取消勾選 **Send Automatically After Paste (0.2s)**。為避免誤送，若 0.2 秒內焦點曾離開原本的 App，程式就不會按下 Enter。

App 先透過 AVFoundation 錄音，再使用 macOS 內建的 `afconvert` 與本機 Ogg 封裝器，送出 **`.ogg` 容器中的 Opus 音訊**。因此 Discord 與支援 Hermes 的 Agent 會收到明確的 `audio/ogg` 附件，不需要安裝 Homebrew 或 FFmpeg。若 macOS 無法完成轉換，App 會保留並送出原始 `.m4a`，避免語音遺失。

### 預設輸入裝置靜音（v2.6）

- **Command+M** 全域切換「目前預設輸入裝置」的 CoreAudio input-main mute，限裝置確實提供可寫的靜音屬性。App 執行且註冊成功時，**會取代前景 App 的縮小視窗快捷鍵**；長按只切換一次。
- **最近錄音：**最近 **10** 段完成的錄音**只暫存在記憶體**（結束 App 即清除）。若 ⌃R 貼到錯的視窗，切到正確的輸入框按 **⌃⌘R**，即可重新貼上最近一段（不會按 Enter）。選單列 → **Recent Recordings** 可把任一段複製到剪貼簿。⌃E 取消的錄音也會保留（標示 cancelled）。每筆都顯示時間與秒數。
- App 將原本未靜音的裝置靜音後，再按 Command+M 恢復。裝置回報靜音時，選單列改成**紅色斜線麥克風**，優先於錄音狀態。未靜音的錄音圖示為橘色，待機時依系統外觀顯示黑白。
- 待命且**由此 App 靜音**時，按 **Ctrl+R／Ctrl+T**（或自訂錄音鍵）會先安全恢復同一裝置、讀回確認，再**同一次按鍵直接開始錄音**。恢復失敗或無法安全確認就保持待命，安靜記錄診斷。停止鍵仍決定音訊／文字；**Ctrl+E** 取消不會偷偷改變裝置靜音。
- 休眠喚醒時不會自行開麥。原本由 App 靜音的同一支麥克風重新就緒後，可按 ⌘M 或以 ⌃R／⌃T 開始錄音時解除靜音。若舊版已卡住或重開後無法恢復，請先確認預設麥克風，從選單列點 **Unmute Current Input**。此手動操作也能解除原本已存在的靜音，不會切換裝置。僅在目前預設輸入支援且已靜音時顯示。
- **不是全機所有麥克風的斷音開關**：其他 App 明確選用另一輸入時不受影響，實際效果取決於驅動。屬性讀回不等於已驗證實體收音完全無聲。不支援／唯讀／僅分聲道靜音、藍牙（避免歷史上的輸入靜音誤動輸出問題）、無輸入與失敗只在主動開啟的選單／診斷呈現；**不以音量零冒充靜音、不安裝 dummy driver、不偷偷切換裝置**。
- UI 維持英文，不新增彈窗、tooltip、搶焦點。Command+M 不能設為新的自訂錄音快捷鍵；舊設定若已占用 Command+M，不覆寫它，兩個衝突註冊均暫停，請從 **Change Shortcut…** 改鍵。選單與診斷會說明，不跳衝突警告。

不開視窗、不錄音，即可查詢目前 HAL 支援狀態：

```bash
"/Applications/Discord Voice Hotkey.app/Contents/MacOS/DiscordVoiceHotkey" --microphone-status
```

[原生驗證與實體收音限制](docs/v2.6.0-microphone-mute-acceptance.md)。這版不宣稱已修復先前使用者 Mac 的文字貼上目標。

### 取消錄音

按 `Control + E`（英文字母 E），或選單中的 **Cancel Recording**，即可在任何錄音長度下停止並丟棄當次錄音，不貼上、不送出，且保持待命。必須再按 `Control + R` 才會重新開始錄音；再次按下則正常完成。待命時按 Ctrl+E 不會變動剪貼簿，長按快捷鍵不會重複觸發。

Ctrl+E／Ctrl+T／Command+M 保留給取消／轉錄／麥克風靜音，不能設為錄音快捷鍵。若已儲存的錄音快捷鍵與其衝突，App 會將衝突記錄在本機診斷（不彈窗），並停用錄音快捷鍵，直到你選擇其他錄音快捷鍵；不會覆寫設定。Ctrl+1 不再保留或作為取消快捷鍵註冊；其他自訂錄音快捷鍵保持不變。

### 自訂快捷鍵

點選選單列圖示，再選擇 **Change Shortcut…**，接著按下包含至少一個修飾鍵的任意快捷鍵。新快捷鍵會立即生效，並在重新啟動 App 後保留。更新 App 不會覆蓋你已自訂的快捷鍵。

### 剪貼簿行為

即使上一段語音的剪貼簿還在等待恢復，也能立即再次按快捷鍵開始錄音。App 會在貼上語音前保存剪貼簿，並在最後一次貼上約 1.5 秒後恢復。連續貼上會沿用這一輪開始前的原始剪貼簿，不會把暫時的語音附件當成原始內容。如果你在錄音或等待恢復期間複製新內容，新的剪貼簿優先保留。取消下一段錄音也不會提前恢復上一段仍在等待貼上的剪貼簿。

短於 0.5 秒的錄音會取消。語音附件的暫存錄音會在 30 分鐘後刪除；轉錄復原音檔依下述手動複製／丟棄規則保留。

## 搭配 Hermes Agent 使用

這個 App 負責錄音並送出語音檔案。[Hermes Agent](https://github.com/NousResearch/hermes-agent) 可以自動轉錄 Discord 語音附件，並將逐字稿視為一般訊息交給 Agent 處理。

若要了解維護者實測的低延遲流程，包括 fast provisional STT、背景 `large-v3` 核實、語意一致時靜默、只在實質差異時修正、副作用安全與可重用 Hermes skill，請參考 **[優化 Hermes Agent 語音控制](docs/hermes-agent-dual-pass-stt.zh-TW.md)**。

### 目前的轉錄服務

維護者目前採用下述 Tailscale 私有訂閱轉錄服務，**不會自動改用本機／GPU 或付費 API**。舊版雙模型與本機 Whisper 文件僅保留歷史整合方式，不代表目前 App 的引擎或備援。

### 轉文字並貼上（v2.5）

- 待命時，**Ctrl+R 或 Ctrl+T 都會開始同一種錄音**，起始按鍵不鎖定模式。
- 錄音中按 **Ctrl+R**（或已儲存的自訂錄音快捷鍵）維持原本的語音附件行為；按 **Ctrl+T** 則停止、轉錄並**只貼文字，不按 Enter**；**Ctrl+E** 丟棄當次錄音。
- 選單 **Transcription Server URL…** 可調整伺服器，預設 `http://100.81.16.55:18778`。Mac 須以端點擁有者的帳號連上 Tailscale。App 不需要 API key，也不存放訂閱憑證。Ctrl+E／Ctrl+T 保留給取消／轉錄，衝突的自訂設定不會被偷偷覆寫。
- 停止後立即釋放麥克風，再於背景處理網路轉錄，可馬上錄下一段。開始新錄音會取消舊結果的自動貼上資格，但舊文字仍可手動複製。
- 可用於一般支援輔助使用的文字輸入框，不限 Discord。必須確認原 App、視窗、輸入框、原文字與選取範圍未變動，並支援變更通知。焦點切換（包含切走再切回）、網頁導覽／版面變動、安全輸入框、不支援的 AX 介面或無法確定是否貼上，都透過 **Recover Transcript / Retry Audio… → Copy Text** 手動取回。不會自行切回舊視窗，也不會只因焦點變更就背景覆寫剪貼簿。
- 復原音檔私密儲存在 `~/Library/Application Support/DiscordVoiceHotkey/SpeechRecovery/`，直到選擇 **Copy Text** 或 **Discard Audio and Transcript**。失敗可手動重試，重新啟動後也保留音檔；重試的結果一律手動複製。文字只在記憶體中，結束 App 後須以保留音檔重試。成功自動貼上也保留手動複製的復原入口，因為送出鍵盤事件不等於目標確實收到了文字。
- 不記錄逐字稿／請求內容、不自動重試。伺服器將音訊轉送至未公開承諾的 ChatGPT 訂閱轉錄介面，**不是完全本機處理**；可用性、留存期限、實際模型與訂閱計量皆無保證。不傳送提示詞或對話上下文。

端點格式、擁有者身分驗證與部署邊界見 [Private speech endpoint](docs/private-speech-endpoint.md)。預設私有服務不是提供給任意公開下載者；其他使用者須部署自己的合法授權伺服器並修改 URL。

## 私有 HTTP 修復（v2.5.3）

修正既有 Tailscale 私有伺服器遭原生 URLSession 以 **-1022（App Transport Security 要求安全連線）** 擋下的問題。預設 URL 不變，不須修改伺服器設定；僅對字面 IPv4 `100.64.0.0/10` 開放 HTTP，不開放公網 HTTP、本機主機名稱或任意載入，HTTPS 憑證驗證與禁止重新導向保持不變。輸入框租約新增細分的安全拒絕原因，不記錄輸入內容；不支援的目標仍須手動 **Copy Text**，不宣稱已修復使用者 Mac 上的貼上目標。見[驗證證據與限制](docs/v2.5.3-transport-acceptance.md)。

## 安靜操作與診斷（v2.5.2）

啟動、錄音、取消、轉錄及錯誤不會自動顯示提示、彈窗、通知或搶焦點；滑鼠停在圖示上也沒有 tooltip，首次啟動不再顯示說明視窗。錄音時仍會改變麥克風圖示。狀態只在你主動開啟的選單中呈現；**Show / Copy / Export Diagnostics**、設定與復原視窗僅由明確選單操作開啟。麥克風未授權時快捷鍵安靜失敗，請從權限選單授權再錄音。音訊貼上不會切回舊 App；若原目標已不在前景，會跳過貼上與送出。Ctrl+R 音訊自動送出、Ctrl+T 只貼文字不按 Enter、Ctrl+E 取消與剪貼簿保護保持不變。

跨重啟保留最近 **256 筆純中繼資料**（封閉的階段／結果代碼與數字錯誤碼），不記錄語音、逐字稿、憑證、URL、AX 值或剪貼簿內容，不自動上傳。本機日誌：

```text
~/Library/Application Support/DiscordVoiceHotkey/Diagnostics/events.json
```

不開視窗即可讀取：

```bash
"/Applications/Discord Voice Hotkey.app/Contents/MacOS/DiscordVoiceHotkey" --diagnostics
cat "$HOME/Library/Application Support/DiscordVoiceHotkey/Diagnostics/events.json"
```

磁碟寫入失敗可使用 **Copy Diagnostics** 複製仍在記憶體中的紀錄。啟動時的 `hotkeyAudio failed code=1` 表示已儲存快捷鍵與保留按鍵衝突，請選 **Change Shortcut…**。轉錄失敗仍可透過 **Recover Transcript / Retry Audio…** 取回文字／重試音檔，不會自動跳出視窗。

macOS 自己的安全提示無法由 App 保證隱藏，包括首次開啟的 Gatekeeper、從權限選單要求的麥克風授權、系統設定的輔助使用權限，以及私有端點可能需要的區域網路授權。不會繞過系統權限。使用者 Mac 上的實體 Ctrl+T 開始／停止與目標實際文字插入仍待驗證，CI 不代表已完成。

## 權限

- **麥克風**：透過 AVFoundation 錄音。
- **輔助使用**：向開始錄音時所在的 App 傳送 `Command + V`。

選單列選單會顯示兩項權限的目前狀態，並提供前往相關「系統設定」頁面的連結。

## 系統需求

- macOS 13 Ventura 或更新版本
- Apple Silicon，或 GitHub macOS universal build 環境支援的 Intel Mac

## 在本機建置

```bash
swift test
scripts/build-dmg.sh dev
scripts/smoke-test-app.sh
```

建置腳本會：

- 編譯 release 版 Swift 執行檔
- 建立真正的 `.app` bundle
- 執行 ad-hoc 程式碼簽署與嚴格簽章驗證
- 使用 `hdiutil` 建立並驗證 DMG
- 產生可攜式 SHA-256 校驗檔

## 架構

- **AppKit** 選單列應用程式
- **Carbon** 全域快捷鍵註冊
- **AVFoundation** 原生錄音，透過內建 `afconvert` 轉為 Opus
- **本機 Ogg 封裝器**：不使用 FFmpeg 或網路服務即可封裝 Opus packets
- **NSPasteboard** 剪貼簿保存、檔案貼上與恢復
- **Core Graphics** 在取得輔助使用授權後模擬 `Command + V`
- **Swift Package Manager** 建置與 XCTest 測試套件

## 授權

MIT
