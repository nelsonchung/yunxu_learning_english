# yunxu_learning_english
yunxu推出學習英文的app

## App Store Connect 打包與上傳

iOS、iPadOS 和 macOS 的 Release Archive、App Store 簽署與上傳都使用同一組 Team API Key。設定後可直接從終端機發佈，無需登入 Xcode。執行 Archive 的 Mac 仍需能使用簽署所需的本機開發憑證及私鑰。

### 一次性設定

1. 由 Account Holder 或 Admin 到 App Store Connect 的 **Users and Access → Integrations → App Store Connect API → Team Keys** 建立或選取有簽署及上傳權限的 Team Key。記下該頁的 Issuer ID，再下載 `AuthKey_<KEY_ID>.p8`。Apple 只提供一次下載。 [Apple Team Key 設定說明](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/)
2. 在此 Mac 建立 `~/.config/yunxulearn/app-store-connect/`，保留 `.p8` 原檔名放進去，並將 Issuer ID 存成同目錄的純文字檔 `issuer-id`。目錄只放一把 `.p8` 金鑰，私鑰建議設為 `600`。需要指定其他本機目錄時，可設定 `YUNXULEARN_ASC_DIR`。

### 執行發佈

```sh
./release_app_store.sh ios --upload     # iPhone / iPad 共用一個 build
./release_app_store.sh macos --upload
```

也可使用 `./build_app.sh` 的選項 18 和 19。版本與 build number 從 `pubspec.yaml` 讀取，發佈前請確認 build number 可用。macOS 會先修正並檢查 Archive 內的 framework，再進行 App Store 簽署和上傳。

省略 `--upload` 會匯出簽署後的安裝包，產物在 `build/app-store-connect/`。若 Archive 已成功產生，但匯出或上傳需要重試，可加上 `--archive '<既有的 .xcarchive 路徑>'` 以重用同一份 Archive。上傳後可在 App Store Connect 查看 build 的處理狀態。

## macOS 上傳注意事項（ITMS-90291）
若遇到 Apple 驗證錯誤：
- `ITMS-90291: Malformed Framework`
- `objective_c.framework` 的 `Resources` symlink 不符規範

請使用以下流程：
1. Xcode 執行 `Product -> Archive`
2. 先不要上傳，改到專案根目錄執行：
   - `./fix_macos_archive_frameworks.sh`
   - `./check_macos_archive_frameworks.sh`
3. 確認結果是 `RESULT: PASS (可上傳)` 後，再回 Xcode Organizer 上傳

每次重新 Archive 都要重新執行一次 `fix + check`。

完整排查文件：
- `docs/technical/macos-archive-itms-90291-objective-c-framework.md`
