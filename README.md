# Polaris - GitHub Issue Monitor

<img src="docs/screenshot.png" alt="Polaris screenshot" width="300" />

## 簡介

Polaris 是 macOS 上的 GitHub Issue 監控器，在一個小視窗裡看各個 Repo 目前有哪些 open issues、分給了誰、嚴重程度如何。

- 一個 Repo（或一組 Tag）一張卡片，可同時監控多個 Repo
- 長條圖顯示每個人手上的 Issue 數，顏色代表嚴重度（S1 紅、S2 藍、S3 綠）
- 自動定時更新，網路斷線時保留上次的資料
- 點一下就能看 Issue 清單，或直接開到 GitHub 上對應的頁面
- 支援淺色 / 深色模式

## 安裝前準備

1. macOS 12 以上。
2. 安裝 [GitHub CLI](https://cli.github.com)（`gh`）。有 Homebrew 的話：

       brew install gh

3. 在終端機登入 GitHub，選有權限讀取目標 Repo 的帳號：

       gh auth login --hostname github.com

   如果公司的 organization 有 SSO，登入後還要在瀏覽器授權該 organization。

Polaris 只透過本機的 `gh` 做唯讀查詢，不會修改任何 Issue，也不另外保存你的帳號密碼。

## 開始使用

### 1. 新增監控

第一次開啟時，按畫面中間的 **Add Watch**（或右下角 👁 **Watches** → **+**），搜尋並選擇要監控的 Repo 即可儲存。Polaris 會抓取該 Repo 的全部 open issues。

### 2. 看懂卡片

| 位置 | 說明 | 點了會怎樣 |
| --- | --- | --- |
| 卡片標題 | Repo 名稱 | 在 App 內打開該 Repo 的 Issue 清單 |
| 右上角數字 | 目前顯示的 Issue 總數 | 在 GitHub 打開同樣的查詢 |
| 總數左邊的紅色徽章 | 尚未指派的新 Issue 數量（不受 Status 設定影響），沒有時不顯示 | 在 GitHub 查看這些 Issue |
| 🏷 Tag 列 | 這張卡片只看哪些 Tag，`All tags` 代表全部 | 打開 Tag 清單，勾選要看的 Tag |
| 長條圖 | 每個人負責的 Issue 數，依嚴重度分色 | 查看該成員的 Issue 清單 |
| 底部標籤 | `S1`/`S2`/`S3`、各狀態的數量 | 查看對應的 Issue |
| 右下 ⌃ | 收合 / 展開卡片 | |

拖曳標題左邊的 ☰ 可以調整卡片順序。

### 3. 一個 Repo 拆成多張卡片

打開卡片的 Tag 清單後，每個 Tag 旁邊都有 **+Card**，按下去會在下方新增一張只看該 Tag 的卡片（例如把 iOS、Android 分開看）。

在卡片上按右鍵還有：

- **Clone**：複製這張卡片
- **Layout**：調整卡片高度
- **Remove**：移除卡片

### 4. Issue 清單

從卡片標題或成員長條進入 Issue 清單時，會帶入卡片當下顯示的狀態，所以清單一開始的數量和你點的數字一樣。之後可以用上方的 **Filter** 依狀態（Status）、Tag 或負責人（People）自由組合篩選，只影響這次瀏覽，不會改到設定。點 Issue 會在瀏覽器開啟該 Issue；**Search on GitHub** 會在 GitHub 打開同樣條件的搜尋。

### 5. 工具列

- 左上角顯示目前登入的 GitHub 帳號與指派給你的 Issue 數。點帳號名稱可在 GitHub 查看你的 Issue，點頭像開啟你的 GitHub 個人頁。
- 中間的狀態按鈕顯示卡片目前看哪些狀態（例如 `RD`）。點開可以一鍵套用 **RD**（Todo、In progress）或 **QA**（In review、Backlog），也可以逐一勾選狀態，跟設定頁的 Status 同步。
- 右上角按 ⟳ 或 **⌘R** 立即更新；外圈會隨著距離下次自動更新的時間填滿。

### 6. 設定（右下角 ⚙）

| 設定 | 說明 |
| --- | --- |
| Theme | 外觀：System（跟隨 macOS）、Light 或 Dark |
| Status | 要顯示哪些狀態的 Issue。可直接按 **RD**（Todo、In progress）或 **QA**（In review、Backlog）套用預設組合 |
| Refresh Time | 自動更新間隔：5 / 10 / 30 / 60 分鐘，或關閉。預設 10 分鐘 |
| Card Height | 卡片高度 |
| Full Page | 一頁只顯示一張卡片，用 ← / → 或觸控板滑動切換，適合掛在大螢幕上 |
| Count | 在長條圖上顯示數字 |

監控清單可以從右下角 👁 **Watches** 編輯或刪除。

## 常見問題

- **顯示「Sign in」或無法讀取資料**：點左上角的提示，照著步驟操作。也可以在終端機執行 `gh auth status` 確認登入狀態，`gh auth switch` 切換帳號。
- **看不到某個 Repo**：確認 `gh` 登入的帳號有權限讀取該 Repo；公司 organization 若有 SSO，需要在 GitHub 上授權。
- **帳號跟預期的不一樣**：如果從設定了 `GH_TOKEN` 或 `GITHUB_TOKEN` 的終端機啟動 Polaris，`gh` 會優先使用環境變數裡的帳號。
- **出現 rate limit**：GitHub API 查詢次數暫時用完，稍等一下會自動恢復，也可以把 Refresh Time 調長。
- **更新失敗**：Polaris 會保留上次成功讀取的資料，網路恢復後自動更新。

---

## 開發

以下給要修改 Polaris 的工程師。

### 環境

需要 Flutter 和 Xcode。

    flutter pub get
    flutter run -d macos

### 建置

    flutter build macos

產生 `build/macos/Build/Products/Release/Polaris.app`，從 Finder 開啟即可。

### 測試

    flutter test

### 資料位置

監控與顯示設定保存在 `~/Library/Application Support/com.perfectcorp.polaris/`：

- `watches.json`：監控清單
- `view.json`：設定頁的顯示偏好
