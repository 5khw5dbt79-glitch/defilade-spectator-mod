<div align="center">

# Defilade 正式版 · 观战指挥 & 老兵档案 Mod Pack

**适用游戏：Defilade 正式版 `v0.1.256`（兼容 `v0.1.250+`） · 作者 / 维护：B站 / 小黑盒 RyanGevin**

[![Latest Release](https://img.shields.io/github/v/release/5khw5dbt79-glitch/defilade-spectator-mod?label=Mod%20Version&color=e8c27a)](https://github.com/5khw5dbt79-glitch/defilade-spectator-mod/releases/latest)
[![Game Version](https://img.shields.io/badge/Defilade-%E6%AD%A3%E5%BC%8F%E7%89%88%20v0.1.256%2B-57b8f2)](https://store.steampowered.com/app/5246700/Defilade/)
[![Install](https://img.shields.io/badge/%E5%AE%89%E8%A3%85%E6%96%B9%E5%BC%8F-Steam%20%E7%9B%B4%E5%90%AF%20%C2%B7%20%E7%BB%9D%E4%B8%8D%E6%94%B9%20.pck-62d08a)](#快速安装steam-直启无需改启动项)
[![Author](https://img.shields.io/badge/Author-RyanGevin%20(B%E7%AB%99%20%2F%20%E5%B0%8F%E9%BB%91%E7%9B%92)-f0785c)](#作者与反馈)

外挂脚本增强套件：**观战全视角 HUD + AI 三级指挥链 + 独立老兵服役档案 + 9 大战区 315 地区王牌称号 + MVP 赛后战报 + 19 张地图动态对话 + 真实挖壕筑垒 + 十档倍速控制**。

不改写原版 `.pck` 内容，装完直接从 Steam 点击「开始游戏」即可生效，支持一键在线热更新与无损卸载。

</div>

---

## 双版本下载（二选一）

前往 [**Releases 最新版本页**](https://github.com/5khw5dbt79-glitch/defilade-spectator-mod/releases/latest) 或仓库 [`dist/`](./dist) 目录下载：

| 版本 | 文件名 | 大小 | 包含内容 | 适合人群 |
| --- | --- | --- | --- | --- |
| **完整整合版** | `Defilade-Spectator-ModPack-v4.0.4.zip` | 1.33 MB | 全视角观战 HUD + 44 张同源士兵/载具高清卡面 + AI 三级指挥链 + 工事/任务单 + 动态编制 + 19 图战区称号与动态对话 + 独立老兵档案 + 315 地区王牌 + 督战 + MVP 赛后战报 + 十档倍速条 + 性能监测（附 `切换纯老兵模式.cmd` / `切换完整观战模式.cmd`） | 想体验完整观战、AI 指挥与老兵成长系统的玩家 |
| **老兵档案独立版** | `Defilade-Veterans-Standalone-v4.0.4.zip` | 73 KB | 仅含独立老兵服役档案（`Alt+J`）+ 实时战术击杀播报（`Alt+K`）+ 迷雾安全 3D 军衔星标 + 9 大战区 315 地区王牌 + 督战 + MVP 赛后战报自动归档（**零观战 HUD / 零 AI 指挥链**） | 只想保留原版游玩体验与帧率，仅增加老兵成长与战报的玩家 |

> **Demo 版归档说明**：原 **Defilade Demo** 时期版本保留在 [Releases 历史版本（`v3.0.3` 及更早）](https://github.com/5khw5dbt79-glitch/defilade-spectator-mod/releases) 中，当前 `main` 分支与 `latest` 发布仅面向 **Steam 正式版**。

---

## 实机预览

| 独立老兵服役档案（`Alt+J`）+ 3D 地区王牌 & 实时播报 | 动态编制演进（排/连级）+ 指挥链 & `U` 总控菜单 |
| :---: | :---: |
| ![独立老兵档案与地区王牌](./docs/images/veteran-dossier.jpg) | ![动态编制与U总控菜单](./docs/images/formation-menu.jpg) |
| **玩家战场任务单（`FIELD ORDERS`）+ 快捷指挥** | **工程车协同真实挖壕 + 指挥权实时接任** |
| ![战场任务单 FIELD ORDERS](./docs/images/field-orders.jpg) | ![挖掘机协同挖壕与指挥接任](./docs/images/trench-coop.jpg) |

---

## 快速安装（Steam 直启，无需改启动项）

1. 将下载的压缩包**解压到任意文件夹**（无需提前放入游戏目录）。
2. 双击运行 **`一键安装mod.cmd`**：
   - 自动扫描 Steam 正式版 `Defilade` 安装目录；
   - 自动备份原版 `Defilade.pck` → `Defilade.original.pck`（**绝不修改 `.pck` 内容**）；
   - 自动清理旧版 `.godot` 类缓存，由 Godot 启动时直读玩家本地最新版 `.pck` 类缓存，**避免游戏后续更新新增 `class_name` 导致报错**。
3. **直接在 Steam 点击「开始游戏」**即可默认挂载生效！

### 常用维护脚本（位于游戏根目录）
- **`检查Mod更新.cmd`**：自动通过 GitHub Releases / jsDelivr CDN 获取 [`dist/spec_manifest.json`](./dist/spec_manifest.json)，校验 SHA-256 后升级并保留本地配置。
- **`切换纯老兵模式.cmd` / `切换完整观战模式.cmd`**（完整版附带）：随时无损切换运行模式。
- **`卸载mod.cmd`**：一键清除全部 Mod 文件并将 `Defilade.original.pck` 无损还原为 `Defilade.pck`。

> **提示**：如在 Steam 执行了「验证游戏文件完整性」，重新双击 `一键安装mod.cmd` 即可恢复挂载。

---

## 核心功能一览

- **正式版 `v0.1.256` 深度适配 & 三方阵营支持**
  - 完整对齐正式版 22 项 `RtsCommander.Task` 与原生信号，全模块清理双阵营硬编码。
  - **蓝方 / 红方 / 叛军（绿色系）** 三方阵营全面打通顶栏、左栏、任务单、指挥电台、小地图、3D 描边、指挥链与台词系统。
  - 接入动态编制演进（`adaptive_formation.gd`，**班 → 排 → 连 → 营 → 团**）。
- **独立老兵服役档案 & 督战系统（`hud_veteran_ui.gd` / `veteran_mgr.gd` / `commissar_mgr.gd`）**
  - 独立 `CanvasLayer`（不受 `F7` 隐藏观战 HUD 影响），可自由拖动 4 页档案窗：**王牌名册（`[定位]` 一键飞镜）/ 现役老兵 / 阵亡英雄纪念墙 / 战斗日志**。
  - 迷雾安全的 3D 原版 `RankInsignia` 军衔星标；左下角实时战术击杀播报（`Alt+K`，按载具去重 + 4 档过滤）。
  - 单机可选经验加速（`1.0x / 1.5x / 2.5x`）与督战规则（`commissar.cfg`）。
- **优化版独立赛后战报（`hud_aar_summary.gd`）**
  - 展示战区称号横幅、2/3 阵营终局票数/战损/老兵总览、全场 **MVP 勋章栏**（覆盖载具乘员与阵亡追授）、分阵营精锐 **TOP 6**、本局王牌榜与阵亡纪念碑。
  - 每局自动归档中文战报至 `asset_dump/battle_reports.txt`，支持在 `U` 面板或老兵档案窗口内随时回看。
- **19 张正式版地图战区称号、315 地区王牌与动态对话（`map_intel.gd` / `dialogue_manager.gd` / `dialogue_data.gd`）**
  - 覆盖正式版全部 19 张地图（含随机图特征与 `THE MALL` 商场），匹配专属战区称号、4 组具象地标与开局电台简报。
  - 新增 **9 大战区 × 7 兵种 = 315 个地区专属中文王牌呼号**与地区溢出前缀；阵亡纪念墙记录陨落战区。
  - 气候隔离杜绝跨气候穿帮，新增 6 项实时动态占位符（`{map}`/`{title}`/`{landmark}`/`{weather}`/`{foe_side}`/`{ace}`）、11 组战区双人对话、12 组动态模板，以及王牌目击、三方混战、持久拉锯与指挥链战区化反应。
- **AI 指挥链可视化、真实工事 & 独立性能监测**
  - 战术连线、精简指挥电台流、`FIELD ORDERS` 战场任务单（自动抽调 / 手动锁定排、`Shift+右键` 快捷指令环）。
  - 占点巩固期依托原版 `TrenchNet / TrenchBrush / DigIn` 真实挖壕与挖掘机协同，推进受阻时步兵触发紧急野战筑垒。
  - 暖烟熏玻璃视觉对齐原版 UI；内置 `perf_monitor.gd` 分模块耗时统计、T0–T3 动态降频与 `hitch_log.txt` 卡顿现场记录。

---

## 常用快捷键速查

| 快捷键 | 功能 | 适用版本 |
| --- | --- | --- |
| **`Alt + J`** | 打开 / 关闭独立老兵服役档案窗 | 双版通用 |
| **`Alt + K`** | 切换左下角实时战术击杀播报过滤档位（全部 / 装甲 / 王牌与晋升 / 仅友方） | 双版通用 |
| **`F7`** | 隐藏 / 显示观战 HUD（不影响独立老兵窗） | 完整整合版 |
| **`F6`** | 切换精简 / 完整观战 HUD 布局 | 完整整合版 |
| **`U`** | 展开 UI 面板开关总控菜单（含 `战局战报` 回看入口） | 完整整合版 |
| **`Alt + C`** | 切换 3D 自由观战视角 | 完整整合版 |
| **`Alt + L`** | 打开 / 关闭动态编制世系图 | 完整整合版 |
| **`F4`** | 显隐外置十档倍速悬浮条（`-/=` 或 `[/]` 调速，`Backspace` 复位 `1x`） | 完整整合版 |
| **`Shift + 右键`** | 3D 战场唤出快捷任务单指令环（或右键小地图） | 完整整合版 |

---

## 更新记录

### v4.0.4（当前最新 · 士兵卡 / 载具卡全量修复 & 内置 44 张同源卡面）
- **精确枚举驱动**：新增 `SOLDIER_KIND_CARDS`（`SoldierClass.Kind 0..17`）与 `VEH_KIND_CARDS`（`Vehicle.Kind 0..31`），对齐正式版 `rts_sidebar.gd` / `after_action.gd` 及 `defilade-wiki-miniapp` 素材表。
- **三方阵营与季节目录**：`_card_tex()` 优先加载 `res://Assets/UI/cards/<blue|red|rebels>/<snow|grass>/<name>.png`，缺失项（`AH-64 阿帕奇`、支援兵、迫击炮副手、搬运兵等）自动回退至随包内置的 **44 张同源 `.webp` 渲染图**（`Defilade-spectator/cards/`）。
- **修复错图、漏名与拉伸**：修复机枪手/医疗兵/支援兵/火箭兵/挖掘机等错配，补全 `T-90M` / `M1A2` / `Ka-52` / `AH-64` / `防空载具` / `架桥坦克` 中文规则，并新增 `_fit_photo_rect()` 保持真实宽高比居中绘制。
- **验证说明**：44/44 素材引用核验无缺失、`spectator_hud.gd` 0 静态错误、`audit_retail.py` 全项 `OK`；**卡面显示与 `SoloSplit` 双进程 IPC 暂未实机验证**。

<details>
<summary><b>v4.0.3 — `SoloSplit` 双核适配与 4 项群聊反馈热修</b></summary>

- **修复打人机误判「联机客机观战 · 只读」**：适配正式版 `SoloSplit` 单机双进程架构，正确显示 **「单机双核 · 指挥权」**，并独立区分 **「回放观战 · 只读」** 与真实联机客机。
- **双核 IPC 同步与无头端瘦身**：`bootstrap.gd` 在无头子进程仅挂载 `command_chain.gd`；窗口端禁止写傀儡兵力 / `TrenchNet._stroke_next`，通过轻量 JSON IPC 通道与模拟端双向同步任务单、排状态与电台。
- **修复前哨站交通壕黄线残留与挖掘机挂机**：彻底消除双进程战壕 stroke id 失步；权威端每 `2s` 巡检自动清除 `dug == 1` 幽灵黄线，并冲刷卡住的 `owed / done >= 1.0` 结算队列。
- **修复玩家选方不动 / 交还托管无效**：新增显式 `_ai_delegated_teams` 托管机制，点击 **「全托管（交回AI）」** 即可真正让 AI 指挥链接管该方（可随时点 **「收回控制权（AI托管中）」** 切回手操）。

</details>

<details>
<summary><b>v4.0.2 — 适配正式版 `v0.1.256` & 防缓存崩溃</b></summary>

- **全面适配正式版 `v0.1.256`（buildid `27538875`，新增「存档 / 读档」系统）**：实机审计新增 13 个全局类（`Save*` / `BatchRows` / `KeptTween`），0 移除、0 移动，全部 Mod 核心 API 兼容；修复旧版 `.godot` 类缓存遮蔽新版 `.pck` 导致的编译报错。
- **防未来游戏更新崩溃**：发布包不再捆绑易过期的 `global_script_class_cache.cfg` / `uid_cache.bin`（仅保留 `extension_list.cfg`），安装与升级器自动清理旧残留缓存，包体瘦身至 375 KB / 72 KB。
- **实机验证**：`v0.1.256` 进局与交火全程 `0` 编译/运行报错、`0` `[chain-spike]`（指挥链常规单帧耗时 `0.03~0.04ms`）。

</details>

<details>
<summary><b>v4.0.1 — 热修 & 指挥链性能大幅优化</b></summary>

- 修复 `veteran_mgr.gd:311` 地区王牌池 `s_idx` 静态类型推断报错，恢复独立老兵档案与 3D 军衔星标加载；顺带加固全项目 7 处可疑 `:=` 推断。
- 彻底消除 `command_chain.gd` 中 `_can_call0` / `_arity_of` / `_veh_order` 反复全量反射 `get_method_list()` 导致的 60~160ms 单帧卡顿尖峰（升级为脚本级 `O(1)` 缓存）。
- 修正 `_hull_engage()` 对齐正式版 `vehicle.gd`（`attack(who)` 实体目标 + `launcher.fire_mission`）。

</details>

<details>
<summary><b>v4.0.0 — 正式版大重构 & 老兵独立版上线</b></summary>

- 完成 Steam 根目录覆盖一键安装（不改 `.pck`，Steam 直启生效）与完整版 / 老兵独立版双包架构。
- 全面打通蓝方 / 红方 / 叛军三方阵营，新增动态编制演进（`adaptive_formation.gd`）。
- 拆出独立老兵服役档案窗（`Alt+J`）、督战系统与优化版 MVP 赛后战报（`hud_aar_summary.gd`）。
- 新增 19 张正式版地图战区称号、9 大战区 315 个地区中文王牌呼号与零穿帮动态对话库（`map_intel.gd`）。
- 对齐原版暖烟熏玻璃视觉风格与独立性能监测模块（`perf_monitor.gd`）。

</details>

---

## 作者与反馈

- **作者 / 维护**：**RyanGevin**（B站 / 小黑盒）
- **问题反馈与建议**：[GitHub Issues](https://github.com/5khw5dbt79-glitch/defilade-spectator-mod/issues)（反馈时请附上 `%APPDATA%\Godot\app_userdata\Defilade\logs\godot.log` 与当前游戏版本号）

## 作者打包发版
1. 修改 `src/` 源码后，更新 `release_config.json` 中的 `version`、`game_version` 与 `changelog`。
2. 运行 `打包发布与生成更新清单.cmd`，自动生成双版本 `.zip` 与 `dist/spec_manifest.json`（不包含易过期的 `.godot` 类/UID 缓存）。
3. 提交推送至 GitHub `main` 分支并发布 Release（设为 `latest`），玩家端即可通过 `检查Mod更新.cmd` 在线升级。
