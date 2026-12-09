# AERC C05 V3

C05 機器人 V3 版的啟動檔、解包後的原始碼、模型、量測資料，以及各版本的紀錄。

啟動檔依賴樹莓派上原有的 ROS 2 工作區（`/root/ros2_ws`）、`humble` 容器與 C05 專案。主程式（`operator_run.py`、`c05/*.py` 等）目前**不在這個儲存庫裡**，啟動檔只用 SHA-256 核對樹莓派上的版本。

## 目錄

| 路徑 | 內容 |
| --- | --- |
| `launcher/c05-start-v3.sh` | 部署到樹莓派 `~/c05-start-v3.sh` 的啟動檔。保留原始位元，**不要直接手改** |
| `src/` | 從啟動檔解出的程式，用 `tools/embedded.py` 產生，可閱讀和比對 |
| `src/overlays/c05/` | 啟動時覆蓋樹莓派上 `c05/` 模組的程式（world、planner、live、race 等） |
| `src/overlays/diamond_watch.py` | 菱形標線的影像時間 TF 登錄 |
| `src/tools/replay_preview.py` | `--replay` 的鏡頭與路線回放伺服器 |
| `src/inline/` | 啟動檔內的 heredoc 腳本；`@EMBED(路徑)@` 表示該處嵌入了 `src/` 裡的對應檔案 |
| `tools/embedded.py` | 解包、檢查、重新打包啟動檔 |
| `startup/` | Windows 端啟動、錄影、裝置與容器恢復，以及錄影回顧程式 |
| `models/` | 五類 YOLO 權重 |
| `data/measurements/` | P01–P24 瓶底中心實測座標（公分，場地左下角為原點）與六輪錄影概況 |
| `offline/` | 本機路線比較、轉向估時與回放，未部署到樹莓派 |
| `releases/` | 各版本的建置資訊、回放摘要與回退說明 |

## 修改啟動檔內的程式

```powershell
python tools/embedded.py check                             # 確認 src/ 和啟動檔一致
# 修改 src/ 底下的檔案
python tools/embedded.py pack --out build/c05-start-v3.sh  # 產生新的啟動檔
python tools/embedded.py --launcher build/c05-start-v3.sh check
```

`src/` 的 Python 和 JSON 檔採用 LF 換行。工具也能讀取舊 Windows checkout 中已轉為 CRLF 的檔案。若內容相同，`pack` 會保留原始啟動檔的位元與 SHA-256，並把結果寫到指定的建置路徑。若內容有改動，請先核對啟動檔內的雜湊檢查，部署後以 `--stationary-check` 驗證，再將新啟動檔納入版控。

改完 `src/` 卻忘了打包，或直接手改了啟動檔，`check` 都會失敗。

## 啟動方式

在 Windows 執行 `startup/Start-C05-V3.ps1`，它會透過 SSH 先恢復裝置與容器，再執行樹莓派上的啟動檔。

| 參數 | 用途 |
| --- | --- |
| `--stationary-check`（預設） | 靜止自檢 |
| `--reviewed-race` | 半場正式 |
| `--reviewed-full-race` | 全場正式，60 秒 |
| `--reviewed-full-practice` | 全場練習，出發後 60 秒停車，可錄影 |
| `--diamond-preview` | 菱形標線預覽 |
| `--replay` | 鏡頭與路線回放 |
| `--check` | 只做版本預檢，不啟動 |

正式出發一律由操作者看完本輪路線後按 Enter。出發後按 Q 再按 Enter，或按 Ctrl+C 結束；兩者都已在樹莓派靜止驗證中確認會關閉扭力。

目前練習畫面和終端仍會顯示「無 60 秒上限」。實際出發後 60 秒觸發停車，63 秒是外層監控的逾時上限。

## 版本

依時間排序，最下面是最新的一版。

| 標籤 | 內容 | 驗證狀態 |
| --- | --- | --- |
| `v3-baseline` | 部署紀錄中的 V3 啟動檔，60 秒比賽模式 | 已部署，通過靜止及全場預檢 |
| `v3-practice-recording` | 練習不限時、鏡頭與路線紀錄、預覽顯示電池 | 僅本機 |
| `v3-route-decisions` | 選路紀錄、抑制無目標折返、比較原地轉向成本 | 本機重播 |
| `v3-coordinate-reference-20261209` | 24 點量測參考與啟動相依檔 | 無新實車結果 |
| `v3-yolo5-20261209` | 五類 YOLO 啟動檔與權重，見 `releases/yolo5/build.json` | — |
| `v3-managed-stop-20261209` | 三色左右校正與停止修正，見 `releases/managed-stop/build.json` | 樹莓派靜止驗證確認關閉扭力 |
| `v3-westbound-route-replay-20261209` | 向左開場與全場規劃對照 | 僅離線 |
| `v3-oblique-contact-replay-20261209` | 九輪轉向估時及雙瓶接續模擬 | 僅離線 |
| `v3-central-line-overlap-20261209` | 中央線版本，**實車回退點** | 樹莓派靜止預覽通過，開場實跑完成 |
| `v3-map-exploration-20261209` | 20 cm 地圖格探索未掃區域，見 `releases/map-exploration/` | 僅離線，未部署 |
| `v3-left-sweep-20261209` | 左下瓶位重算、避免西南折返，見 `releases/left-sweep/` | 本機回放、樹莓派靜止自檢 |
| `v3-early-exploration-20261209` | 依軌跡辨識折返、提早找新區，見 `releases/early-exploration/` | 本機回放、樹莓派靜止自檢 |
| `v3-speed-test-20261209` | 直線 0.22 m/s、轉向 0.50 rad/s，見 `releases/speed-test/` | 僅本機，**未部署、未量實車煞停** |

`launcher/` 目前是 `v3-speed-test-20261209` 版，SHA-256 為 `371d0883ee58c50fb80a463f064136eaf598c1e8fdffb818d2a5c70b9369b6ed`。

`releases/` 底下各版的說明寫的是該標籤當時的配置，所以提到的「根目錄啟動檔」，在那些標籤裡確實在根目錄。

## 回退

從標籤開一條新分支，核對雜湊後，再走原本的樹莓派更新流程。單純切換 Git 版本只會更換電腦上的檔案，不會動到樹莓派。

```powershell
git switch -c restore/v3-central-line v3-central-line-overlap-20261209
Get-FileHash -Algorithm SHA256 .\c05-start-v3.sh   # 舊標籤的啟動檔在根目錄
```

| 標籤 | 啟動檔 SHA-256 |
| --- | --- |
| `v3-baseline` | `bf5cd5681a727af1cb8d017dafd366d4192d75698f2dd4dc933057298e73767e` |
| `v3-central-line-overlap-20261209` | `9e015962b9aa7b0028734a8536e6f13f77054e9425404f0aa8ffc8f34f0adfbc` |
| `v3-left-sweep-20261209` | `e276c7f82bbceeb9a46b88a1b6b8f3122a3ccaa4f56c23beb1eda9b9f08bb9bb` |
| `v3-early-exploration-20261209` | `5bd0a3703a29b9615953b21327e341e455b2e6d1a97bf419d1b90de8b2eb39a2` |
| `v3-speed-test-20261209` | `371d0883ee58c50fb80a463f064136eaf598c1e8fdffb818d2a5c70b9369b6ed` |

## 離線回放

clone 或下載後，用瀏覽器開啟 [雙瓶接續回放](offline/turn-replay/replay.html)，頁面內含 22 段模擬資料，可以直接播放。重算需要本機工作區和原始錄影，原始錄影與逐幀照片不放在這裡。

## 待辦

- 把樹莓派上 `/root/ros2_ws` 的 C05 專案原始檔納入版控，否則樹莓派一壞，這個儲存庫無法重建系統。
- `src/inline/reviewed_preview.py` 裡還有兩段直接寫成字串常數的程式（`guard_recovery`，以及 `rolling_batch` 的 `bottle_legs` 實驗）尚未拆出。
- 用設定檔或命令列參數取代執行時對原始碼的字串替換（`replace_once`）。
- 量測座標上傳樹莓派是否成功尚未確認，定位校正仍待逐瓶對應和驗證。
