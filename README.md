# AERC C05 V3 啟動檔版本紀錄

| Git 標籤 | 內容 | 驗證 |
| --- | --- | --- |
| `v3-baseline` | 樹莓派部署紀錄中的 V3 啟動檔，保留 60 秒比賽模式 | 部署後通過靜止及全場啟動的版本預檢 |
| `v3-practice-recording` | 練習不限時、鏡頭與路線紀錄、預覽顯示電池資料 | 本機驗證，尚待實車驗證與部署 |

每個標籤的 `c05-start-v3.sh` 都是當時啟動檔的原始位元。兩版皆依賴樹莓派上原有的 ROS、容器與 C05 專案。啟動檔會檢查相依版本。
| `v3-route-decisions` | 補上選路紀錄、抑制無目標折返並比較原地轉向成本 | 已完成本機重播 |

## 取出回退版本

在這個儲存庫依序執行下列指令，從基準版開一條新分支。確認啟動檔內容後，再走原本的樹莓派更新流程。

```powershell
git switch -c restore/v3-baseline v3-baseline
Get-FileHash -Algorithm SHA256 .\c05-start-v3.sh
```

基準版 SHA-256 為 `bf5cd5681a727af1cb8d017dafd366d4192d75698f2dd4dc933057298e73767e`。上機後先以 `--stationary-check` 驗證。正式出發由操作者看完本輪路線後按 Enter。

練習版的全場練習入口為 `--reviewed-full-practice`，正式全場入口為 `--reviewed-full-race`。
