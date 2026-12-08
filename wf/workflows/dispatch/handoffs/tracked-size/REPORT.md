# 遮擋資料依部位拆分

## 做了什麼

將原 1,476,362 bytes 的 `art/mech-blueprint/data/overlaps.json` 拆成索引與七份縮排 JSON。索引保留版本、來源與 127 筆意圖，並記錄 16 段部位及段長。867 條規則按第一個部位前綴存入分片，載入時依段重組，因此保留不同部位交錯的原始順序。最大分片為胸部 329,028 bytes，索引 29,400 bytes。

`overlap-data.ts` 供展示建置與既有測試共用。它拒絕缺片、無效段、段長不符、重複規則及未被索引取用的規則。展示建置仍接受由舊單體陣列、`rules` 或 `overlaps` 欄位供應的資料。重產沿用 `layout-overlap.ts` 的 `planOverlapRules`，更新索引與分片後，各檔仍保有可讀縮排。沒有修改規則計算。

## 驗證

- `python -B wf/workflows/dispatch/handoffs/tracked-size/raw/verify-split.py` 比對原始 Git blob。原始 metadata 與意圖 token、重組後有序鍵值結構、規則 token 與順序全部相等。原始數字和字串表示均保留。各檔大小與 SHA-256 見本地 raw 證據。
- WSL Node 24.19.0 執行 `node art/mech-blueprint/overlap-data.ts --write` 與 `--check`，都回傳 0。後者以重算輸出核對各檔。指定 `node --test --test-concurrency=1 art/mech-blueprint/blueprint.test.ts` 回傳 0，12/12 通過。
- 本地反例核對正式讀取器，確認缺片、分片過短、重複規則與未被索引取用的規則遭拒，正常索引及舊物件格式可讀。
- 掃描 4,434 個 Git 追蹤工作檔及等量 index blob。工作檔無遺失、無檔達 1,000,000 bytes，七份新分片亦低於門檻。Index 仍只有原版索引檔路徑指向 1,476,362 bytes 的舊 blob。
- `brief_lint.py --strict` 與範圍內 `git diff --check` 均回傳 0。Git 對部分改動提示下次 checkout 可能將 LF 轉成 CRLF。

## 驗證範圍

本線執行資料重產與藍圖單檔測試。未重建展示 HTML、未開瀏覽器或執行全庫驗證。

## 待整合

本線未 stage 或提交。整合時應納入索引及全部七份分片，提交前複驗 index blob 大小及全庫 wf-lint。

## 以後交接書該點名的工具

`node art/mech-blueprint/overlap-data.ts --check` 核對重產一致性。Git index 容量用 `git ls-files` 與 `git cat-file` 核對。
