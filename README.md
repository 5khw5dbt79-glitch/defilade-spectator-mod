# Defilade 观战增强与整合 Mod Pack

> **by RyanGevin** · **Defilade Demo** 观战增强与整合 Mod：简体中文汉化 + 联机解锁 + 倍速控制 + 全视角观战 HUD 与实时合兵指挥，自带一键安装脚本与在线自动更新。

## 包含内容
- **简体中文汉化** (`Defilade-zh-CN`)
- **联机与阵营/地形解锁** (`Defilade-lan`)
- **倍速控制条** (`Defilade-speed`)
- **观战全视角 HUD、AI 指挥链、野战筑垒与动态对话** (`Defilade-spectator`)：
  - **AI 三级指挥链与自主野战筑垒 (`command_chain.gd` + `fortification_mgr.gd`)**：连-排-班协同、5 套连长战术风格、0.5s 抗劫持与卡死脱困看门狗、落后 40 分/全失旗背水反扑、据点巩固工事与推进受阻自主野战挖壕
  - **指挥电台与任务单系统 (`hud_radio.gd` + `player_orders.gd` + `hud_orders_panel.gd`)**：实时指挥电台流与排级状态徽章、小地图/战场右键微操覆盖任务单（进攻/死守/全线压上/退回托管）与联机权限隔离
  - **多视角与 3D 自由视角**：支持原生单兵第三人称/瞄准镜切换（`cycle_unit_view` / `scope_view`）、`Alt+C` 6DoF 3D 自由视角（让出 `F12` 给 Steam 截屏），跟随镜头 3 层防穿墙/防钻地保护
  - **3D 贴地攻击射程圈与模块化 UI**：点击士兵/载具实时显示 3D 地面射程圈，全部面板视口钳制、`×` 关闭、`U` 键选择器（布局自动持久化，`F2` 复位）、`Alt+L` 指挥官世系图
  - **即时事件对话与精准战况 (`dialogue_manager.gd` + `spectator_hud.gd`)**：接入原版 `died`/`went_down`/`fired` 信号、战绩卡与实时击倒/阵亡播报

## 快速安装（玩家使用）
1. 前往 Releases 或仓库 [`dist/`](./dist) 目录下载对应版本：
   - **整合版**：`Defilade-Spectator-ModPack-v3.0.3.zip`（含汉化 + 联机解锁 + 倍速条 + 观战指挥）
   - **纯净版**：`Defilade-Spectator-Pure-v3.0.3.zip`（仅含观战 HUD、AI 指挥链、筑垒与无线电对话，保留英文原版界面与规则）
2. 将压缩包**解压到任意文件夹**（无需提前放进游戏目录）。
3. 双击运行 **`一键安装mod.cmd`**：
   - 自动扫描 Steam 游戏目录，自动备份原版 `Defilade.pck` 为 `Defilade.original.pck` 并部署全部 Mod。
4. 直接从 Steam 启动 **Defilade Demo** 即可生效。

## 最新更新说明（v3.0.3）
- **AI 与玩家指令冲突修复**：`_sync_hijacked_squads`、`_tick_watchdog`、`fortification_mgr._order_squad_dig` 严格跳过玩家直操班（`sq.player == true`）；`_auto_plan` 跳过全员玩家直操排；背水一战（`_enter_last_stand` / `_enforce_last_stand`）全面尊重玩家任务单（`_is_field_ordered` / `_manual`），不再强行覆写。
- **操作防误触优化**：3D 战场快捷指令环改为必须 **`Shift + 右键`** 且通过 `can_issue_orders()` 权限校验才弹出，普通右键完整交还原版镜头拖拽与部队手操；小地图无权时不弹只读弹窗；新增 `_ui_hotkey_blocked()`，在输入框聚焦或暂停/战前菜单打开时拦截单键快捷键。
- **弱势方 / 非征服模式平衡修复**：`_conq()` 优先直连 `SupplyNet.rts_conquest`；无票数模式新增 `_is_behind_no_tickets` / `_no_ticket_ls_crisis` 按据点差 + 存活兵力比例兜底；收紧 `_try_heli_budget`（`men_cnt < 30`）与特种兵/高价单位门槛，防止劣势方预算被锁死。
- **热路径性能优化**：修复 `dialogue_manager._live_units()` 每秒误清 `_sig_hooked` / `_sig_queue` 与空表跳过 TTL 缓存问题；非征服模式 `_conq()` 20s 退避避免每 5s 全树扫描；`spectator_hud` 新增 `_ol_mesh_cache` 描边网格缓存、无闭包 `_prune_unit_arr()` 与 `_veh_set`/`_red_set` O(1) 查表。

## 在线更新与卸载
- **检查在线更新**：双击游戏根目录下的 **`检查Mod更新.cmd`**，将自动通过 GitHub Releases / jsDelivr CDN / 加速镜像获取 [`dist/spec_manifest.json`](./dist/spec_manifest.json)，校验 SHA-256 后自动升级并保留本地配置。
- **恢复纯净原版**：双击 **`卸载mod.cmd`** 即可自动清除 Mod 覆盖文件并将 `Defilade.original.pck` 还原为 `Defilade.pck`。

## 作者打包发版
1. 修改源码后，更新 `release_config.json` 中的 `version` 与 `changelog`。
2. 运行 `打包发布与生成更新清单.cmd`，自动生成新版 `.zip` 与 `dist/spec_manifest.json`。
3. 提交推送 `dist/` 至 GitHub `main` 分支（或同步上传至 GitHub Release `latest`），玩家端即可在线一键更新。
