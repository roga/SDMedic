# SDMedic

在 Mac 上檢查 microSD 與 SD 記憶卡的讀取狀況、建立救援映像，並修復 FAT 或 exFAT 檔案系統。支援繁體中文與英文。

**[下載 SDMedic 1.1.1 測試版 · macOS ZIP](https://raw.githubusercontent.com/roga/SDMedic/main/downloads/SDMedic-1.1.1-macOS-arm64.zip)**　·　[SHA-256](downloads/SDMedic-1.1.1-macOS-arm64.zip.sha256)　·　[使用手冊](docs/guide.md)

適用於 **Apple Silicon（M 系列）**，最低系統版本為 macOS 13。ZIP 已包含編譯好的 `SDMedic.app`，不需要 Xcode。

> [!IMPORTANT]
> 這是 Apple Development 簽署的開發測試版，尚未取得 Developer ID 發行簽章與 [Apple 公證](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。其他 Mac 可能無法啟動 App 或註冊背景服務。若系統拒絕，請保留錯誤訊息，勿停用 macOS 安全防護。

![完整讀取掃描進度及區塊分布圖，綠色代表通過，橘色代表延遲，紅色代表讀取錯誤，灰色代表未測](docs/screenshots/scan.png)

*截圖由 SDMedic 的 SwiftUI 介面搭配示範資料產生。畫面中的速度與錯誤數供說明使用。*

## 從哪裡開始

| 目前的狀況 | 建議操作 |
| --- | --- |
| 日常檢查 | 在「裝置健檢」執行快速檢測，或完整讀取整張卡並查看異常位置。 |
| 照片讀不出來，卡內還有重要資料 | 先在「備份與救援」把可讀資料複製到另一顆磁碟，再開啟 IMG 擷取 JPEG、PNG 或 PDF。 |
| 檔案系統損毀 | 開啟救援映像後，選「修復映像副本」，保留未修改的原始映像。 |
| 想驗證新卡是否有假容量 | 確認卡片可清空後，執行全卡寫入與讀回比對，完成後重新格式化。 |
| 想追蹤檢測結果 | 「歷史報告」提供完整掃描速度趨勢，支援匯出 HTML、PDF 和 JSON。 |

> [!WARNING]
> 全卡容量驗證、還原映像及分割區重建都會覆蓋整張卡，包含其他分割區。執行前請備份，並核對裝置代號與容量。檔案系統修復無法修復實體 NAND 損傷。

## 安裝與權限

1. 下載並解壓縮 ZIP，將 `SDMedic.app` 拖入「應用程式」，再從該處開啟。
2. 若要直接存取記憶卡，請使用本機管理員帳號，在「權限管理」安裝背景服務，依 macOS 提示核准。只處理 IMG 映像時不需要背景服務。
3. 插入記憶卡並選擇裝置。SDMedic 會嘗試唯讀開啟卷宗與原始裝置。若存取遭拒，按對應項目旁的「前往設定」檢查權限。
4. 看到「兩項存取測試都通過」後，即可開始檢測。移除 App 前，請先在「權限管理」移除服務。

「完全取用磁碟」會擴大 App 能存取的資料範圍，請只在信任此版本且有需要時授予。詳見[權限與服務管理](docs/guide.md#服務與安全)。

## 更多畫面

| 裝置健檢 | 修復與重建 | 權限管理 |
| :---: | :---: | :---: |
| [![裝置健檢](docs/screenshots/diagnostics.png)](docs/screenshots/diagnostics.png) | [![修復與重建](docs/screenshots/repair.png)](docs/screenshots/repair.png) | [![權限管理](docs/screenshots/permissions.png)](docs/screenshots/permissions.png) |

## 從原始碼建置

使用安裝了 Xcode 的 Mac，並準備有效的 Apple Development 簽章身分。主程式和背景服務需使用同一個開發團隊的簽章。

```sh
git clone https://github.com/roga/SDMedic.git
cd SDMedic
./test.sh
./build.sh
```

建置結果位於 `build/SDMedic-1.1.1/SDMedic.app`。使用 `bash Tests/Transfer.sh` 驗證 XPC，`bash Tests/render.sh` 重新產生截圖，`./package.sh` 封裝已簽章的 Apple Silicon 測試版。更多操作請參閱[命令列與測試說明](docs/guide.md#唯讀命令列)。

維護者 · [roga](https://roga.tw)
