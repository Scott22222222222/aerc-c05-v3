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

## 2026-12-09 備份

現用本機啟動來源為 c05-start-v3-prestart-recheck.local.sh，保存在根目錄 c05-start-v3.sh。startup 目錄收錄 Windows 啟動、裝置恢復及鏡頭與路線回放程式。保留原有啟動檔目錄配置時，可將 startup 內檔案放回 outputs/C05-half-live-reviewed-v3。它們仍依賴原有樹莓派環境。

measurements 收錄使用者提供的 P01–P24 瓶底中心實測座標，單位公分，場地左下角為原點。P16 為 (51,112)。這些為定位核對參考。樹莓派參考資料上傳尚未確認成功，定位校正仍待逐瓶對應和驗證。runs-manifest.json 列出六輪錄影與路線資料概況，完整同步回放另存於本機分享 ZIP。

這次備份沒有新增實車驗證結果。啟動後仍由操作者檢視新路線並按 Enter 出發。
