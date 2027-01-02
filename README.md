<img src="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png" alt="Polaris icon" width="128" />

# Polaris - GitHub Issue Monitor

<img src="docs/screenshot.png" alt="Polaris screenshot" width="300" />

## 簡介

Polaris 是 macOS 上的 GitHub Issue 監控器，在一個小視窗裡看各個 Repo 目前有哪些 open issues、分給了誰、嚴重程度如何。

- 一個 Repo（或一組 Label）一張卡片，可同時監控多個 Repo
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

Polaris 透過本機的 `gh` 查詢 GitHub，也不另外保存你的帳號密碼。除了你在「Assignee check」頁面按下 **Fix** 之外，不會修改任何 Issue。

## 開始使用

### 1. 新增監控

第一次開啟時，按畫面中間的 **Add Watch**（或右下角資料夾＋圖示 **Watches** → **+**），搜尋並選擇要監控的 Repo 即可儲存。Polaris 會抓取該 Repo 的全部 open issues。

### 2. 看懂卡片

| 位置 | 說明 | 點了會怎樣 |
| --- | --- | --- |
| 卡片標題 | Repo 名稱 | 在瀏覽器打開該 Repo 的 Issue 清單 |
| 右上角數字 | 目前顯示的 Issue 總數 | 在 GitHub 打開同樣的查詢 |
| 總數左邊的紅色徽章 | 尚未指派的新 Issue 數量（不受 Status 設定影響），沒有時不顯示 | 在 GitHub 查看這些 Issue |
| 🏷 Label 列 | 這張卡片只看哪些 Label，`All labels` 代表全部 | 打開 Label 清單，勾選要看的 Label |
| Label 列右側 ⚠ | 狀態和負責人 team 對不上的 Issue 數量，沒有時不顯示 | 打開 Assignee check 頁面（見下方） |
| 長條圖 | 每個人負責的 Issue 數，依嚴重度分色 | 查看該成員的 Issue 清單 |
| 底部標籤 | `S1`/`S2`/`S3`、各狀態的數量 | 查看對應的 Issue |
| 右下 ⌃ | 收合 / 展開卡片 | |

拖曳標題左邊的 ☰ 可以調整卡片順序。

### 3. 一個 Repo 拆成多張卡片

打開卡片的 Label 清單後，每個 Label 右邊都有 **+Card**，按下去會在下方新增一張只看該 Label 的卡片（例如把 iOS、Android 分開看）。已經有卡片的 Label 會顯示 **✓Card**，再按一次就移除那張卡片。

在卡片上按右鍵還有：

- **Clone**：複製這張卡片
- **Copy as Image**：把這張卡片截成圖片放到剪貼簿，可以直接貼到 Slack、Mail 等
- **Layout**：調整卡片高度
- **Always on Top**：視窗永遠在最上層（再按一次取消）
- **Remove**：移除卡片

### 4. Issue 清單

Issue 清單會在瀏覽器開一個本機網頁（點卡片標題、成員長條或底部的 repo／issue 數都會開）。一開始會帶入卡片當下顯示的狀態和角色，所以數量和你點的數字一樣。之後可以用上方一直展開的三排篩選，依狀態（Status）、Label 或負責人（People）自由組合，每排右邊有 All／None，People 的 All／None 下面還有 **RD**、**PM**、**QA**，點了只選那個 team 的人；只影響這一頁，不會改到設定，有篩選時上方會出現 **Reset filters**。點 Issue 會開啟該 Issue；**Search on GitHub** 會在 GitHub 打開同樣條件的搜尋；右上角可切換深淺色（預設跟 App 一樣）。網頁是點開當下的資料，要看最新的，回 Polaris 再點一次。

網頁上方有兩個分頁，預設開在 **Summary**（表格：左欄是功能類 label，bug、S1、ios 這類不列，最後一列是 No label；上排是負責人，依 RD、PM、QA、Other 分組，每組有標題、淡色底和分隔線；最右一欄和最下一列是 Total，每張 issue 只算一次），另一個是 **Issues**（清單，每張有序號，並寫出負責人；沒人負責的標紅色 Unassigned）。兩個分頁都跟著上方的篩選，表格裡的數字、人和 label 都可以點，會在 GitHub 打開同樣條件的搜尋。

### 5. Assignee check：狀態和負責人的 team 對不上

Issue 的狀態應該跟負責人的角色一致：In review 該在 QA 手上驗證，Todo 該在 RD 手上處理。卡片 Label 列最右邊的 ⚠ 按鈕會顯示有幾筆對不上，沒有時不顯示。會列出的情況：

| 情況 | 說明 | 修正方式 |
|---|---|---|
| In review，沒有 QA 在驗 | 開單者是 **QA** 的成員（Setting → Teams → QA，預設 `perfect-corp/qa`，可以設定多個 team），但目前的 assignee 裡**沒有** QA 的成員 | 改成只指派給開單者（原本的 assignee 會被移除） |
| In review，RD 還掛著 | assignee 有多人且其中有 **RD** 的成員（Setting → Teams → RD） | 只把 RD 拿掉，其他 assignee 保留 |
| Todo，卻指派給 QA | assignee 裡有 QA 的成員 | 有其他 assignee 時只把 QA 拿掉；只有 QA 時 Polaris 不知道該給哪位 RD，只能改 status |

修正後一定還有人負責：例如 In review 只指派給 RD、Todo 只指派給 QA，都不會自動移除 assignee。

每一種也可以改成**改 status、assignee 不動**：In review 的改回 **Todo**（RD 還要做），Todo 的改成 **In review**（輪到 QA）。

點按鈕會打開 **Assignee check** 頁面，列出這些 Issue：

- 每一筆標題下寫著哪裡對不上，下面每一種修法一行，直接寫「現在 → 修正後」：👤 現在的 assignee → 新的 assignee，或 ◉ 現在的狀態 → 新的狀態（assignee 不變）。
- 兩種修法都可以的，點一下要用的那一行（左邊的圓點），沒選的那行會變淡；預設是 assignee。只有一種修法的（例如 Todo 只指派給 QA）只有一行。
- 上方的 People 列跟 Open Issues 一樣：每個目前的 assignee 是一個頭像加數字的小標籤（滑鼠停上去看名字），點一下切換顯示／隱藏，例如把其他人都點掉，就只看某個人手上的 Issue。
- 每一筆都有勾選框，預設全選；可以用 All / None 一次全選或全不選，也可以點右邊的圖示在 GitHub 開啟該 Issue。
- **Fix** 只會處理目前顯示、而且有勾選的 Issue，每一筆照它選的方式修。
- 如果要指派的人沒有該 Repo 的權限，GitHub 無法指派給他，那一筆會顯示失敗原因並留在清單上。
- 完成後會自動重新整理，修好的 Issue 會從清單消失。

這是 Polaris 唯一會修改 GitHub 的功能，需要 `gh` 登入的帳號對該 Repo 有修改 Issue 的權限。讀取 QA team 成員只需要 Polaris 原本就要的 `repo` 權限，但必須是該組織的成員（外部協作者看不到組織的 team）；讀不到時，Assignee check 頁面會說明原因，卡片上也不會出現 ⚠。

### 6. 工具列

- 左上角顯示目前登入的 GitHub 帳號（視窗太窄放不下完整名稱時只顯示頭像），點一下開啟你的 GitHub 個人頁。帳號右邊是工作數字，查的是你看得到的所有 Repo，不只監控中的（哪些要顯示在 Setting → Menu Bar 選，和選單列同步；預設 My PRs 不顯示）：
  - 綠色 ◉ **Assigned Issues**：指派給你的 Issue
  - 橘色 PR 圖示 **Action Required PRs**：指派給你、或等你 Review 的 PR
  - 藍色 PR 圖示 **Created PRs**：你開的 PR

  滑鼠移上去會顯示名稱，點一下在 GitHub 打開。前兩個有新項目時圖示會出現紅點，點開後消失（項目關閉或被移走不會亮紅點）。每次更新時一起重查。
- 三個數字後面的紫色 **@ N** 是未讀的 mention（有人在 Issue 或 PR 裡 @你），0 也顯示，有未讀時出現紅點。點一下列出這些 mention（最新在上，標題最多兩行，下面是誰說了什麼）；點其中一則會直接開到那則留言，並在 GitHub 標成已讀，從清單消失。清單底部有 **Mark All as Read** 和 **Open Mentions on GitHub**。在 GitHub 網頁或手機上讀過的，約一分鐘內這裡也會消失。只有最新留言真的 @你 時才發通知，之後的一般回覆只安靜列在清單裡；@team（整個團隊被 @）不算。
- macOS 選單列也會顯示同樣這些數字，紅點相同。點選單列圖示會列出三種數字和 **Mentions of Me**（未讀 mention 數，0 也顯示），點任一項在 GitHub 打開；有未讀 mention 時下面多一段 **Mentions**（最多 10 則，點一則開啟並標已讀，另有 **Mark All as Read**）；**Open Polaris** 叫出視窗。
- 右上角的角色按鈕（**RD** / **QA** / **PM** / **All**）決定卡片要看誰的 Issue：選 RD 時，長條圖、總數和底部標籤只算 assignee 裡有 RD team 成員的 Issue，長條也只顯示 RD 的人；All 是全部。卡片底部一律列出 S1 / S2 / S3，後面的狀態標籤依角色：RD、PM 列 Review 和 Backlog，QA 列 Todo 和 In progress，All 全部列出（只影響顯示，不影響計數）。點一下就套用，會記住你的選擇。各角色是哪些 team 在 Setting → Teams 設定。紅色徽章（未指派）和 ⚠ 不受角色影響。
- 右上角按 ⟳ 或 **⌘R** 立即更新；外圈會隨著距離下次自動更新的時間填滿。

### 7. 設定（右下角 ⚙）

| 設定 | 說明 |
| --- | --- |
| Theme | 外觀：System（跟隨 macOS）、Light 或 Dark |
| Always on Top | 視窗永遠在其他 App 視窗上方。卡片右鍵選單、選單列圖示的選單也可以切換，三處同步 |
| Launch at Login | 登入 macOS 時自動開啟 Polaris（預設關閉，需要 macOS 13 以上）。與「系統設定 → 一般 → 登入項目」同步；若曾在系統設定裡關掉，打開時會跳到系統設定請你允許 |
| Status | 要顯示哪些狀態的 Issue，預設全部顯示 |
| Menu Bar | 最上面三選一：**Off** 不顯示選單列圖示（下面的設定全部停用）；**Simple**（預設）只顯示不為 0 的項目，全部是 0 時只顯示一顆北極星；**Full** 勾選的項目都顯示，0 也顯示。下面選哪些數字要顯示，工具列和 macOS 選單列同步（點選單列圖示的選單一律全部列出）：Assigned Issues（指派給你的 Issue）、Action Required（指派給你或等你 Review 的 PR）、My PRs（你開的 PR，預設關）、**Mentions**（紫色 @ 與未讀 mention 數，預設開）。全部關閉也不顯示選單列圖示 |
| Refresh Time | 自動更新間隔：5 / 10 / 30 / 60 分鐘，或關閉。預設 10 分鐘 |
| Card Height | 卡片高度 |
| Chart Counts | 在長條圖上顯示數字（預設開啟） |
| Teams | 各角色對應的 GitHub team（格式 `organization/team`，可以多個）。預設 RD：`perfect-corp/app-ap`、`perfect-corp/app-ai`、`perfect-corp/ai-at`、`perfect-corp/mt`、`perfect-corp/server`；PM：`perfect-corp/pm`；QA：`perfect-corp/qa`。工具列的角色按鈕會用到；QA、RD 也用在 Assignee check |
| Notifications | 紅點亮起時發 macOS 通知，並計入 Dock 圖示的紅色數字（還沒看過的新項目數，為 0 時消失；通知與徽章同一個開關，同開同關）。最上面是總開關 **Notify Me**，下面分兩區個別開關：**About Me**（Assigned Issues、Action Required 有新項目、新的 Mentions，@team 不算）與 **Watched Repos**（監控的 Repo 出現新的未指派 Issue，即卡片紅色徽章增加）。預設開啟、只開 About Me。點通知會在 GitHub 開啟該項目，個人類的紅點同時消失。徽章上，Assigned Issues、Action Required 點開看過後減少，Mentions 讀過後減少，New Issues 點卡片紅色徽章或通知後歸 0。最下面 **Test** 區的 **Send Test Notification** 不受開關影響，可測試通知是否被 macOS 允許；被封鎖時可直接打開系統設定。**Show Test Badge** 也不受開關影響，在 Dock 圖示上顯示範例數字 8 約 5 秒 |
| Check for updates | 在 About 區：向 GitHub 查最新版本。有新版時按 **Install update**，Polaris 會自動下載、核對 SHA-256、替換並重新啟動，不會再出現「無法驗證開發者」的警告（透過 `gh` 下載，macOS 不會標記為網路下載）。Polaris.app 需要放在「應用程式」等可寫入的資料夾；失敗時可按 **Open release page** 手動下載。Polaris 開啟約 5 秒後及之後每天也會自動檢查，有新版就跳出同一個視窗詢問；按 **Skip This Version** 後不會再為這一版自動詢問（手動 Check for updates 仍會顯示），更新的版本出來時會再問 |
| Auto Update | 在 About 區，預設開啟：開啟後及每天自動檢查新版並詢問是否升級；關掉後只有手動 Check for updates 才會檢查 |
| Reset to Defaults | 在 About 區：確認後把 Setting 裡的設定全部恢復成剛安裝時的樣子（Status 也恢復成全部顯示）。監控的 Repo、工具列的角色選擇、Launch at Login 不受影響 |

監控清單可以從右下角資料夾＋圖示 **Watches** 編輯或刪除。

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
