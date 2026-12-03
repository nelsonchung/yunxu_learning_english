#!/bin/bash
set -euo pipefail

usage() {
    cat <<'EOF'
用法：./release_app_store.sh <ios|macos> [--upload] [--archive <路徑>]

預設建立 Archive 並匯出簽署後的安裝包。加上 --upload 後直接上傳至 App Store Connect。
使用 --archive 可重用既有的 YunxuLearn Archive。
Team API Key 設定請見 README.md 的「App Store Connect 打包與上傳」。
EOF
}

fail() {
    printf '錯誤：%s\n' "$*" >&2
    exit 1
}

case "${1:-}" in
    ios) platform=ios; sdk=iphoneos; destination='generic/platform=iOS'; info_path=Info.plist ;;
    macos) platform=macos; sdk=macosx; destination='generic/platform=macOS'; info_path=Contents/Info.plist ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 1 ;;
esac
shift

export_destination=export
archive_path=''
while [[ $# -gt 0 ]]; do
    case "$1" in
        --upload) export_destination=upload; shift ;;
        --archive)
            [[ -z "$archive_path" && ${2:-} == *.xcarchive && -d "$2" ]] ||
                fail '--archive 需要一個已存在的 .xcarchive 目錄。'
            archive_path=$(cd "$2" && pwd -P)
            shift 2 ;;
        *) fail "無效選項 $1，請參考 --help。" ;;
    esac
done

cd "$(dirname "$0")"
project_root=$(pwd -P)
credentials_dir=${YUNXULEARN_ASC_DIR:-"$HOME/.config/yunxulearn/app-store-connect"}
[[ -d "$credentials_dir" ]] || fail "找不到 Team API Key 目錄 $credentials_dir，請參考 README.md。"
credentials_dir=$(cd "$credentials_dir" && pwd -P)
case "$credentials_dir/" in
    "$project_root/"*) fail '請將 Team API Key 設定放在專案目錄以外。' ;;
esac

shopt -s nullglob
keys=("$credentials_dir"/AuthKey_*.p8)
[[ ${#keys[@]} -eq 1 ]] || fail "請在 $credentials_dir 放入一個 AuthKey_<KEY_ID>.p8。"
key_path=${keys[0]}
[[ -f "$key_path" && -r "$key_path" && -s "$key_path" ]] || fail '無法讀取 .p8 私鑰。'
key_id=${key_path##*/AuthKey_}
key_id=${key_id%.p8}
[[ "$key_id" =~ ^[A-Za-z0-9]+$ ]] || fail '請保留 Apple 下載的 AuthKey_<KEY_ID>.p8 檔名。'
[[ -r "$credentials_dir/issuer-id" ]] || fail "請將 Team Key 的 Issuer ID 存到 $credentials_dir/issuer-id。"
issuer_id=$(<"$credentials_dir/issuer-id")
[[ "$issuer_id" =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]] ||
    fail 'issuer-id 應只包含 App Store Connect 顯示的 Issuer ID（UUID）。'

auth_args=(
    -allowProvisioningUpdates
    -authenticationKeyPath "$key_path"
    -authenticationKeyID "$key_id"
    -authenticationKeyIssuerID "$issuer_id"
)

output_root="$project_root/build/app-store-connect"
mkdir -p "$output_root"
output_dir=$(mktemp -d "$output_root/$platform.XXXXXXXX")
if [[ -z "$archive_path" ]]; then
    archive_path="$output_dir/YunxuLearn.xcarchive"
    flutter_args=(build "$platform" --release --config-only)
    if [[ "$platform" == ios ]]; then
        # Leave signing to the authenticated xcodebuild invocation.
        flutter_args+=(--no-codesign)
    fi
    LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 flutter "${flutter_args[@]}"
    xcodebuild -workspace "$platform/Runner.xcworkspace" -scheme Runner -configuration Release \
        -sdk "$sdk" -destination "$destination" -archivePath "$archive_path" "${auth_args[@]}" archive
fi

app_info="$archive_path/Products/Applications/YunxuLearn.app/$info_path"
bundle_id=$(plutil -extract CFBundleIdentifier raw "$app_info" 2>/dev/null) ||
    fail "此 Archive 不含 $platform 版 YunxuLearn。"
[[ "$bundle_id" == com.yunxu.yunxulearn ]] || fail "此 Archive 的 Bundle ID 不符：$bundle_id"
printf 'Archive：%s\n' "$archive_path"

if [[ "$platform" == macos ]]; then
    # The repair script validates the modified frameworks before returning.
    ./fix_macos_archive_frameworks.sh YunxuLearn "$archive_path"
fi

export_options="$output_dir/ExportOptions.plist"
cat > "$export_options" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>$export_destination</string>
    <key>signingStyle</key><string>automatic</string>
    <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
EOF

xcodebuild -exportArchive -archivePath "$archive_path" -exportOptionsPlist "$export_options" \
    -exportPath "$output_dir/export" "${auth_args[@]}"

if [[ "$export_destination" == upload ]]; then
    printf 'App Store Connect 上傳已完成，請等待 Apple 處理 build。\n'
else
    printf '匯出位置：%s/export\n' "$output_dir"
fi
