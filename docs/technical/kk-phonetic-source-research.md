# YunxuLearn 大考中心詞彙的 KK 音標來源研究

研究日期為 2026 年 12 月 11 日。適用範圍為大考中心《高中英文參考詞彙表》（111 學年度起適用）及 YunxuLearn 內建字庫中的對應詞條。依專案擁有者說明，YunxuLearn 為非商業 App，開放大眾免費下載使用。

## 建議採用的來源

以 **CMU Pronouncing Dictionary（CMUdict）作為發音資料底本，自行轉成臺灣學習者熟悉的 KK 寫法**。CMUdict 可批次下載，有明確的改作、原始資料和二進位散布條款，適合做成隨 App 發行的離線資產。用臺灣語音學教材及原典研究制定標音規格，再用美式 IPA 或發音錄音交叉校對疑難字。本次調查未找到同時具備**完整的逐詞 KK 標音、可批次取得、有明確條款允許隨本 App 改作及再散布**的現成資料集。這是目前查證的結果。 [CMUdict 專案](https://github.com/cmusphinx/cmudict) · [完整授權](https://github.com/cmusphinx/cmudict/blob/master/LICENSE) · [臺大 KK 與 IPA 講義](https://ocw.aca.ntu.edu.tw/uploads/course_item_file/file/2092/101S102_AA05L01.pdf)

公開查字、開放下載和允許把結果整理後隨 App 發行，必須逐項查證。詞表決定優先詞彙，發音資料決定音標，兩份資料各有自己的授權。CMUdict 的授權僅適用於其資料及衍生內容。 [大考中心詞表索引](https://www.ceec.edu.tw/xmdoc?xsmsid=0K213553204833715309) · [CMUdict 授權](https://github.com/cmusphinx/cmudict/blob/master/LICENSE)

## 來源與使用條件

| 來源 | 公開提供的內容 | 建議用途與使用條件 |
|---|---|---|
| CMUdict 原始資料 | 美式英文的 ARPAbet 音素序列，母音帶有重音級別，部分拼字有多種讀音。 | **主資料。** 可改作和再散布。原始及二進位散布須按條款保留版權、條件及免責聲明。鎖定上游 commit，於 repo 與 App 第三方授權頁保留全文。 [資料檔](https://github.com/cmusphinx/cmudict/blob/master/cmudict.dict) · [音素表](https://github.com/cmusphinx/cmudict/blob/master/cmudict.symbols) · [授權](https://github.com/cmusphinx/cmudict/blob/master/LICENSE) |
| ipa-dict 美式英語 | 可批次取得的美式 IPA，含重音符號。 | **轉換與音節參考。** 美式資料由 cmudict-ipa 改作而來，專案標示 MIT，並說明第三方資料維持各自原授權。若採用衍生資料，隨附適用的 MIT 及 CMUdict 授權聲明。 [來源說明](https://github.com/open-dict-data/ipa-dict#credits) · [授權](https://github.com/open-dict-data/ipa-dict#license) |
| 臺大 OCW，史嘉琳《英語語音學一》 | 可下載的 KK／IPA 教學講義與範例，公開課程有明確的授權標示。 | **訂定標音規格、人工對照。** 課程除另有標註外採 CC BY-NC-SA 3.0 臺灣版，重用教材內容要遵守非商業及相同方式分享條款。 [課程授權](https://ocw.aca.ntu.edu.tw/courses/101S102) · [講義](https://ocw.aca.ntu.edu.tw/uploads/course_item_file/file/2092/101S102_AA05L01.pdf) |
| Kenyon 與 Knott 原典、政大典藏的臺灣英語標音研究 | 原典可透過圖書館索引查考，研究逐項比較臺灣用法及原典的差異。 | **確認符號與歷史差異。** 逐詞字典的公開編目或借閱無法確認批次重製權，原典各版本也應分別確認。臺灣教材有不同 KK 慣例，應制定一套一致的 App 寫法。 [原典館藏](https://openlibrary.org/works/OL3532121W/A_pronouncing_dictionary_of_American_English) · [政大典藏研究](https://ah.lib.nccu.edu.tw/bitstream/140.119/100038/1/12%281%29-25-62.pdf) |
| 英文 Wiktionary | 可下載官方 dump，詞條常有 IPA、enPR，以及地域、音檔等標籤。 | **補查與交叉校訂。** 美式 IPA 可協助確認發音，但需另訂 KK 轉寫方式。若匯入詞條衍生資料，按適用授權處理署名、變更標示及相同方式分享，並分開保存來源及授權。音檔依個別檔案授權。 [發音標註規範](https://en.wiktionary.org/wiki/Wiktionary:Pronunciation) · [官方資料下載](https://dumps.wikimedia.org/enwiktionary/) · [Kaikki 結構化資料與授權](https://kaikki.org/dictionary/index.html#copyright-and-license) · [Wikimedia 條款](https://foundation.wikimedia.org/wiki/Policy:Terms_of_Use/en) |
| Cambridge Dictionary | 公開的英式、美式音標與音檔，有另列發音資料商業授權的聯繫方式。 | **逐字人工比對美式發音。** 若要批次取用或納入產品，可向出版方洽談發音資料授權。 [發音查詢](https://dictionary.cambridge.org/pronunciation/) · [資料授權](https://dictionary.cambridge.org/license) |
| 埃森美語、Q 咪翻譯 | 網頁直接顯示 KK，兩站都公開說明由 CMU 發音字典換算。 | **觀察輸出及介面。** 兩站與建議方案共用上游，彼此吻合無法驗證 CMU 的個別讀音。未查到可批次取用並隨 App 散布網站輸出的授權。 [埃森美語](https://americanenglish.com.tw/kk-phonetic-chart/) · [Q 咪](https://mod.bluezz.tw/translate/) |
| DICT.TW、快譯通文馨英漢辭典 | DICT.TW 自述字庫加註 KK 及音節。快譯通產品頁說明提供 KK 與詞義。 | **人工比對或洽談授權。** DICT.TW 依可見索引確認其自述，未核實當前端點或底層檔案授權。快譯通公開頁面未列供第三方再散布的詞庫授權。 [DICT.TW 自述](https://bbs.kt.com.tw/about.php) · [快譯通產品說明](https://www.instant.com.tw/products/APP-ec) |
| Yahoo 奇摩字典 | 公開英漢查詢，Yahoo 列出 Oxford 等資料供應商。 | **人工查閱。** 臺灣服務條款列有 Yahoo 字典，並限制未經事前同意的自動存取或收集。頁面列出的其他開放字典也各有獨立來源，需核實目標欄位的權利。 [資料來源](https://tw.help.yahoo.com/kb/search/sln9032.html) · [服務條款](https://legal.yahoo.com/tw/zh-hant/yahoo/terms/otos/index.html) |
| phonetic2word、ECDICT | phonetic2word 的 KK 選擇介面以 CMUdict 的 ARPAbet 索引搜尋；ECDICT 的音標欄以英式為主。 | **參考表示法。** phonetic2word 標示程式 MIT，第三方音訊有各自的 CC BY-SA 或 CC BY-NC 條款。ECDICT 說明音標來自多種來源與整理，無法確認每筆發音的出處，且其讀音體系不適合本案。 [phonetic2word](https://github.com/qiyoumin/phonetic2word) · [ECDICT 欄位和來源](https://github.com/skywind3000/ECDICT) |

## 詞表範圍與實測覆蓋率

大考中心《高中英文參考詞彙表》（111 學年度起適用）編修說明載明六級、約 6,000 詞條，常見宗教名、國家名等另列附錄。專案的 CEEC 小誌工作流程記載，「依字母排序」正文計 6,012 詞條。首版以官方正文為核對範圍，再和 App 既有標籤逐條對帳。「7,000 單字」可作為通稱，驗收宜使用所選版次的詞條和展開後的拼字數。 [大考中心官方 PDF](https://www.ceec.edu.tw/files/file_pool/1/0k213571061045122620/%E9%AB%98%E4%B8%AD%E8%8B%B1%E6%96%87%E5%8F%83%E8%80%83%E8%A9%9E%E5%BD%99%E8%A1%A8%28111%E5%AD%B8%E5%B9%B4%E5%BA%A6%E8%B5%B7%E9%81%A9%E7%94%A8%29.pdf) · [專案的 CEEC 詞表規格](../../.agents/skills/ceec-vocabulary-zines/SKILL.md)

以當時工作目錄中 26 個字庫分片、含 `twCeec` 的資料列為母體，得到 6,027 筆及 5,996 個不同的正規化拼字。去首尾空白、轉小寫，並將 CMUdict 的讀音變體編號合併成相同拼字。斜線、括號、連字號與縮寫維持原樣。

| 發音來源 | 命中資料列 | 命中不同拼字 | 相對 CMUdict 新增詞條 |
| --- | ---: | ---: | ---: |
| CMUdict | 5,874 / 6,027（97.5%） | 5,843 / 5,996 | — |
| ipa-dict 美式英語 | 5,874 / 6,027（97.5%） | 5,843 / 5,996 | 0 |

這兩份資料命中的詞條完全一致，剩下同一批 153 筆。結果衡量字面命中，音標、詞性、讀音變體和官方正文仍須核對。兩份資料的 SHA-256 分別為 `81917843c7f44ce2b094ac63873c2c7a4cf802040792c455ba3ca406891c3d22` 與 `2af6f154a5c363275f052d1f85acedef38ed185ca9745aa4314be77f6b70de67`。 [CMUdict 資料檔](https://github.com/cmusphinx/cmudict/blob/master/cmudict.dict) · [ipa-dict 美式英語資料檔](https://github.com/open-dict-data/ipa-dict/blob/master/data/en_US.txt) · [ipa-dict 的美式資料來源](https://github.com/open-dict-data/ipa-dict#credits)

官方 PDF 封面規定非營利使用、轉載須註明出處，營利用途須事先取得基金會書面同意。依目前的非商業發布前提，轉載詞表時標示大考中心、詞表全名、適用版次與官方連結。發音來源的再散布權利需各自查核。智慧財產局也指出，資料選擇和編排若具創作性，可作為編輯著作受保護。 [大考中心官方 PDF 封面](https://www.ceec.edu.tw/files/file_pool/1/0k213571061045122620/%E9%AB%98%E4%B8%AD%E8%8B%B1%E6%96%87%E5%8F%83%E8%80%83%E8%A9%9E%E5%BD%99%E8%A1%A8%28111%E5%AD%B8%E5%B9%B4%E5%BA%A6%E8%B5%B7%E9%81%A9%E7%94%A8%29.pdf#page=1) · [智慧財產局《著作權法》第 7 條](https://www.tipo.gov.tw/tw/copyright/694-17736.html)

## 轉換和校訂

1. **先訂顯示規格。** 確定母音及雙母音、捲舌母音、弱讀與重音的 Unicode 寫法。例如選用臺灣教材常見的 `[e]` 和 `[o]` 標記 FACE 與 GOAT 母音，就要在所有詞條採用同一慣例。重音標記需要落在音節起首；CMUdict 的重音數字附在母音上，需有音節劃分，不能直接把數字替換成母音前的符號。 [臺大 KK 與 IPA 講義](https://ocw.aca.ntu.edu.tw/uploads/course_item_file/file/2092/101S102_AA05L01.pdf) · [CMUdict 音素表](https://github.com/cmusphinx/cmudict/blob/master/cmudict.symbols)
2. **追蹤詞性不同的讀音和合併詞條。** 例如 `record` 的名詞與動詞重音不同，`read` 的時態影響發音，`a/an` 是兩種形式。CMUdict 的變體序號無法提供這些語境標籤。用人工維護的小表記錄詞性、語境、來源與校訂理由。 [Wiktionary record](https://en.wiktionary.org/wiki/record#Pronunciation) · [Wiktionary read](https://en.wiktionary.org/wiki/read#Pronunciation) · [CMUdict 詞條格式](https://github.com/cmusphinx/cmudict/blob/master/cmudict.dict)
3. **先抽查再決定批次發布。** 試做涵蓋各級、重音位置、詞性分音、弱讀和拼字合併的樣本。把「拼字有命中」「已產出 KK」「人工已校訂」分開計數。來源不一致時，保留原始讀音和決策理由。詳情頁只顯示有可用轉寫的音標。
4. **獨立打包發音資產。** 同一份離線資產可由內建單字預覽、既有收藏、自建單字按拼字查詢。發行的資料清單應記錄 CMUdict commit、授權及校訂來源，並讓 App 的第三方授權頁可查閱。若後續加入有不同授權的資料，為該資料保留獨立來源記錄和署名。

本次新增研究文件。尚未加入音標資產或修改單字詳情頁。
