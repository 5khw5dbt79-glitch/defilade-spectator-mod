# Defilade 观战增强与整合 Mod Pack

> **Defilade Demo** 观战增强与整合 Mod：简体中文汉化 + 联机解锁 + 倍速控制 + 全视角观战 HUD 与实时合兵指挥，自带一键安装脚本与在线自动更新。

## 包含内容
- **简体中文汉化** (`Defilade-zh-CN`)
- **联机与阵营/地形解锁** (`Defilade-lan`)
- **倍速控制条** (`Defilade-speed`)
- **观战全视角 HUD 与实时指挥系统** (`Defilade-spectator`)：
  - 顶栏实时战局（胜利点、击倒比、士气、阵营描边开关、指挥条开关）
  - **实时指挥条**：蓝/红方切换、合兵攻点、集结、攻 A/B/C 点、援选中、交还 AI（3D 地面/小地图点选与战术汇聚线）
  - **深度信息卡**：步兵、武器与载具详情卡，按真实席位识别驾驶员/炮手/机枪手，汇总车组与载具击杀/击毁战绩
  - **战壕 / 补给线 / 前哨与设施图层**、排行榜点击跳转、无线电动态战术对话

## 快速安装（玩家使用）
1. 下载仓库 [`dist/`](./dist) 目录下的最新整合包 `Defilade-Spectator-ModPack-v1.0.0.zip`（或前往 Releases 下载）。
2. 将压缩包**解压到任意文件夹**（无需提前放进游戏目录）。
3. 双击运行 **`一键安装mod.cmd`**：
   - 自动扫描 Steam 游戏目录，自动备份原版 `Defilade.pck` 为 `Defilade.original.pck` 并部署全部 Mod。
4. 直接从 Steam 启动 **Defilade Demo** 即可生效。

## 在线更新与卸载
- **检查在线更新**：双击游戏根目录下的 **`检查Mod更新.cmd`**，将自动通过 GitHub Releases / jsDelivr CDN / 加速镜像获取 [`dist/spec_manifest.json`](./dist/spec_manifest.json)，校验 SHA-256 后自动升级并保留本地配置。
- **恢复纯净原版**：双击 **`卸载mod.cmd`** 即可自动清除 Mod 覆盖文件并将 `Defilade.original.pck` 还原为 `Defilade.pck`。

## 作者打包发版
1. 修改源码后，更新 `release_config.json` 中的 `version` 与 `changelog`。
2. 运行 `打包发布与生成更新清单.cmd`，自动生成新版 `.zip` 与 `dist/spec_manifest.json`。
3. 提交推送 `dist/` 至 GitHub `main` 分支（或同步上传至 GitHub Release `latest`），玩家端即可在线一键更新。
