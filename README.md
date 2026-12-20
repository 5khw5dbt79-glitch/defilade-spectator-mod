# Defilade 正式版观战指挥 & 老兵档案 Mod Pack

> **by RyanGevin (B站 / 小黑盒)** · **Defilade 正式版 `v0.1.256`（兼容 `v0.1.250+`）** 外挂增强 Mod：观战全视角 HUD + AI 指挥链 + 独立老兵服役档案 + 9 大战区地区王牌称号 + 优化版赛后战报 + 19 张地图动态对话 + 倍速控制，根目录一键安装（不改 `.pck` 内容），装完直接从 Steam 启动生效。

## 双版本下载
前往 [Releases](https://github.com/5khw5dbt79-glitch/defilade-spectator-mod/releases/latest) 或仓库 [`dist/`](./dist) 目录下载对应版本：

- **完整整合版**：`Defilade-Spectator-ModPack-v4.0.2.zip`（观战全视角 HUD + AI 指挥链 + 工事/任务单 + 动态编制 + 19 图战区称号与动态对话 + 独立老兵档案 + 315 地区王牌 + 督战 + 赛后战报 + 倍速悬浮条 + 性能监测，自带一键切换纯老兵模式脚本）
- **老兵档案独立版**：`Defilade-Veterans-Standalone-v4.0.2.zip`（仅含独立老兵服役档案 `Alt+J` + 实时战术击杀播报 `Alt+K` + 3D 军衔星标 + 9 大战区 315 个地区王牌呼号 + 督战 + 赛后战报自动归档；零观战 HUD / 零 AI 指挥链，极致轻量）

## 快速安装（玩家使用）
1. 将压缩包**解压到任意文件夹**（无需提前放进游戏目录）。
2. 双击运行 **`一键安装mod.cmd`**：
   - 自动扫描 Steam 正式版 `Defilade` 目录，自动备份原版 `Defilade.pck` 为 `Defilade.original.pck`（绝不修改 `.pck` 内容）并写入 Mod 文件。
3. **直接在 Steam 点击「开始游戏」**即可默认挂载 Mod（无需修改任何启动项）。
4. 完整版若想临时体验轻量纯老兵模式，可随时双击游戏目录内的 `切换纯老兵模式.cmd` / `切换完整观战模式.cmd`。

## 最新更新说明（v4.0.2 · 适配正式版 v0.1.256）
- **全面适配正式版 `v0.1.256`（buildid `27538875`，新增「存档 / 读档」系统）**：经实机读取新版 `.pck` 接口审计，新增 13 个全局类（`Save*` / `BatchRows` / `KeptTween`），0 移除、0 移动，全部 Mod 核心 API 兼容；已修复因旧版 `.godot` 类缓存遮蔽新版 `.pck` 导致的编译报错。
- **防未来游戏更新崩溃**：安装包不再附带易过期的 `global_script_class_cache.cfg` / `uid_cache.bin`（安装/升级时自动清理旧残留），由 Godot 启动时直读玩家本地最新版 `Defilade.original.pck` 类缓存。
- **v4.0.1 热修内容**：
- **热修 `veteran_mgr.gd` 编译报错**：修复 `v4.0.0` 中地区王牌池 `s_idx` 静态类型推断报错，恢复老兵档案窗、3D 军衔星标与独立老兵版完整加载；并加固全项目 7 处可疑 `:=` 推断。
- **削平 `command_chain.gd` 60~160ms 单帧卡顿尖峰**：将 `_can_call0` / `_arity_of` / `_veh_order` 升级为脚本级 `O(1)` 方法签名缓存，不再在装甲火力请求时反复调用数百次 `get_method_list()`；同时修复 `_hull_engage()` 对齐正式版 `vehicle.gd`（`attack(who)` / `launcher.fire_mission`）。
- **v4.0 核心大更内容**：
- **正式版 `v0.1.250` 全面适配与三方阵营支持**：对齐正式版 22 项 `RtsCommander.Task` 与原生信号，全模块清理双方硬编码，全面支持 **蓝方 / 红方 / 叛军** 三方阵营（顶栏、左栏、任务单、指挥电台、小地图、3D 描边、指挥链与对话系统）。
- **独立老兵服役档案 & 督战系统（`hud_veteran_ui.gd` + `veteran_mgr.gd` + `commissar_mgr.gd` + `hud_killfeed.gd`）**：
  - 独立 `CanvasLayer`（不受 `F7` 隐藏观战 HUD 影响），可自由拖动 4 页档案窗（王牌名册 / 现役老兵 / 阵亡纪念墙 / 战斗日志）+ 实时兵力统计条。
  - 迷雾安全的 3D 原版 `RankInsignia` 军衔星标、左下角实时战术击杀播报（`Alt+K` 四档过滤）、单机可选经验加速（`1.0x / 1.5x / 2.5x`）与督战模式（`commissar.cfg`）。
  - 支持脱离观战 HUD 单独运行（`Defilade-Veterans-Standalone-v4.0.0.zip` 或完整版 `切换纯老兵模式.cmd`）。
- **优化版独立赛后战报（`hud_aar_summary.gd`）**：
  - 展示战区专属称号横幅、2/3 阵营终局票数/战损/老兵总览、全场 **MVP 勋章栏**（含载具乘员与阵亡追授）、分阵营全量精锐 **TOP 6**、本局王牌榜与阵亡英雄纪念区。
  - 每局自动归档完整中文战报至 `asset_dump/battle_reports.txt`，并支持在 U 面板或老兵档案窗口内随时重开回看。
- **19 张正式版地图战区称号、地区王牌与动态对话大升级（`map_intel.gd` + `dialogue_manager.gd` + `dialogue_data.gd`）**：
  - 覆盖正式版全部 19 张地图（含随机图特征与 `THE MALL` 商场），赋予专属战区称号（如 `铁幕中枢`、`赤河铁桥`、`寒铁烟囱`、`灰楼迷宫`、`琉璃穹顶`）、4 组具象地标与电台开局简报。
  - 新增 **9 大战区 × 7 兵种 = 315 个地区专属中文王牌呼号**与地区溢出前缀；阵亡纪念墙记录陨落战区。
  - 彻底清理通用台词的跨气候穿帮（杜绝沙漠喊雪、秋天喊冻土），修复信号表误清回归 Bug，新增 `{map}/{title}/{landmark}/{weather}/{foe_side}/{ace}` 6 个实时动态占位符、11 组战区双人对话、12 组动态模板以及王牌目击 / 三方混战 / 持久拉锯 / AI 指挥链战区化反应。
- **原版风格视觉重塑、动态编制与独立性能监测**：
  - 卡片、3D 药丸与军衔全面对齐原版 `v0.1.250` 暖烟熏玻璃与 `RankInsignia`/`OfficerInsignia` 绘制。
  - 新增动态编制演进（`adaptive_formation.gd`，班→排→连→营→团）与独立性能监测（`perf_monitor.gd`，分模块耗时统计、T0–T3 FPS 动态降频与 `hitch_log.txt` 卡顿现场记录）。

## 在线更新与卸载
- **检查在线更新**：双击游戏根目录下的 **`检查Mod更新.cmd`**，自动通过 GitHub Releases / jsDelivr CDN / 加速镜像获取 [`dist/spec_manifest.json`](./dist/spec_manifest.json)，校验 SHA-256 后自动升级并保留本地配置。
- **恢复纯净原版**：双击 **`卸载mod.cmd`** 即可自动清除全部 Mod 文件并将 `Defilade.original.pck` 无损还原为 `Defilade.pck`。

## 作者打包发版
1. 修改源码后，更新 `release_config.json` 中的 `version` 与 `changelog`。
2. 运行 `打包发布与生成更新清单.cmd`，自动生成双版本 `.zip` 与 `dist/spec_manifest.json`。
3. 提交推送至 GitHub `main` 分支并发布 Release `latest`，玩家端即可在线一键更新。
