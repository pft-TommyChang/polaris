# Polaris

Polaris 是沿用 Sirius 介面設計的 macOS GitHub Issue 監控器。第一次開啟時會載入 perfect-corp/YouCamPerfect 的八組預設監控。

## 啟動

需要 macOS 12 以上與 GitHub CLI。Polaris 透過本機 gh 發送唯讀查詢，沿用 gh 當前的 GitHub 帳號。首次使用或登入失效時，以有權限讀取目標 repo 和 Issue 的帳號登入。

    gh auth login --hostname github.com

在終端機執行 gh auth status 可檢查登入，執行 gh auth switch 可切換已登入的帳號。設定頁會顯示 App 實際連到的帳號。如果從已設定 GH_TOKEN 或 GITHUB_TOKEN 的終端機啟動，gh 會優先使用環境變數。憑證由 GitHub CLI 管理。

開發時需要 Flutter 和 Xcode。

    flutter pub get
    flutter run -d macos

用 flutter build macos 可產生 build/macos/Build/Products/Release/Polaris.app，之後從 Finder 開啟。

## 使用方式

- 點右下角齒輪新增監控。只要選 Repo 就能儲存，Polaris 會逐頁抓取該 Repo 的全部 open issues。Assignee 和 Status 是選填的檢視條件。
- 多個 Repo 各有自己的卡片。點卡片標題可打開該 Repo 的全部 open issues，點成員或狀態可縮小檢視範圍。
- 點成員長條可查看 Issue 清單。點 Issue 或「GitHub 查詢」可在瀏覽器開啟對應頁面。
- 開啟 App 後立即查詢，每十分鐘重新整理。也可以按更新圖示或 ⌘R。更新失敗時保留該分組上次成功讀取的資料。
- 監控設定保存在 ~/Library/Application Support/com.perfectcorp.polaris/watches.json。
