# 大考中心 KK 音標資產

發行資產是 `assets/pronunciation/kk_ceec.json`。首版詞彙範圍採大考中心《高中英文參考詞彙表》（111 學年度起適用）的依字母排序正文，六級各 1,002 詞條。App 查詢鍵另包含合併詞條的個別拼寫和既有字庫使用的兩種簡寫。 [官方出處](https://www.ceec.edu.tw/xmdoc?xsmsid=0K213553204833715309)

底本為 CMUdict commit `74790861f652b15e4ac49015a90074ad62a27690`，資料檔 SHA-256 為 `81917843c7f44ce2b094ac63873c2c7a4cf802040792c455ba3ca406891c3d22`。授權全文隨 App 打包，可從關於頁查閱。 [CMUdict 資料](https://github.com/cmusphinx/cmudict/blob/74790861f652b15e4ac49015a90074ad62a27690/cmudict.dict)

從專案根目錄重新建置時，先下載上述版本的 `cmudict.dict`，再執行以下指令。報表列出官方詞條覆蓋率、缺字和待補語境標籤的讀音。

```sh
python3 tools/generate_ceec_kk.py \
  --cmudict /path/to/cmudict.dict \
  --aliases tools/kk_pronunciation/aliases.json \
  --lookup-aliases tools/kk_pronunciation/lookup_aliases.json \
  --overrides tools/kk_pronunciation/overrides.json \
  --output assets/pronunciation/kk_ceec.json \
  --missing /tmp/ceec-kk-coverage.json
```

`aliases.json` 保留官方合併詞條與其組成拼法。獨立的 `lookup_aliases.json` 保留既有 App 拼法。`overrides.json` 保存人工校訂及 CMUdict 缺少的讀音，可補詞性、時態與語義。其餘讀音由 ARPAbet 自動轉寫，保留不同發音；音節邊界及部分異讀語境可繼續逐詞校訂。產品設計與校訂原則見[首版設計](../../docs/technical/kk-phonetic-design.md)及[來源研究](../../docs/technical/kk-phonetic-source-research.md)。
