extends Node
## Defilade 排级编排 v1（CommandChain）
##
## 只写原版字段，不接管班内状态机：
##   squad.cmd(int 0-8) / squad.objective(Vector3) / squad.formation(int 0-7)
##   squad.ammo_auto,ammo_save(bool) / ammo_rev,ammo_hold(int)
##   squad.call_screen(toward: Vector3) -> bool
##   squad.set_play(i: int) / set_play_named(key: String)
##   squad.cohesion_level() -> int / radio_delay() -> float
##
## 三级：连（连部中断）→ 排（四班角色分配）→ 班（原版自己跑）
## 不能注册 autoload（project.binary 加密），由 bootstrap 手动 add_child，
## 用 static var inst 暴露单例。

static var inst: Node = null

const MAP_INTEL = preload("res://Defilade-spectator/map_intel.gd")

signal planned(team: int, pi: int, roles: Dictionary, reason: String)
signal disrupted(team: int, pi: int, seconds: float, reason: String)

# ---------------------------------------------------------------- 常量

const PLAT_SIZE := 4
const REFRESH := 0.5
const GRACE := 10.0          # 开局 10 秒不播继任
const ROLE_TAG := ["压", "烟", "突", "备"]

# 自动指挥（连长/排长自己打）
const AUTO_EVERY := 7.0      # 每 7 秒看一次
const AUTO_REACH := 420.0    # 只打这个距离内的敌人
const MANUAL_HOLD := 25.0    # 玩家下令后，该排 25 秒不被自动覆盖

# 条件放行窗口（PREP 不再数固定秒数）
const PREP_MIN_BASE := 2.0
const PREP_MIN_K := 2.0
const PREP_MAX_BASE := 5.0
const PREP_MAX_K := 4.0

# 止损与巩固
const HOLD_R := 12.0         # 突击班进这个半径且无敌 -> 提前固守

# 连级
const DEGRADED_JITTER := 14.0

# 通讯延迟与重申
const DELAY_BASE := 0.3
const REP_FAST := 2.6
const REP_SLOW := 4.0

# 播报节流（防止同一句话每轮复读）
const MAIN_REPEAT := 90.0     # 主攻排未变时，连长最多每 90 秒重申一次
const MAIN_MARGIN_PCT := 0.15  # 主攻排保持余量（按分数比例）：实测各排分数集中在 18~22，
const MAIN_MARGIN_MIN := 4.0  # 固定 14 的绝对值等于永久锁定，改用比例 + 下限
const ROLE_KEEP := 8.0        # 角色保持奖励：换岗要明显更合适才换
const ROLE_SWITCH_MIN := 12.0 # 单排 12 秒内最多换一次岗，防抖

## 作战命令类事件：语气看 aggression（猛将 vs 常规）
const EV_MARTIAL := ["go", "go_flank", "go_force", "relief_push", "co_main_effort",
	"co_push", "co_urgent_cap", "player_order", "ack_main", "ack_flank", "ack_rescue", "ack_order",
	"contact", "pinned", "push_half", "fire_ok", "last_stand_charge", "ack_last_stand"]

## 整顿/伤亡类事件：语气看 discipline（稳健 vs 常规）
## 双高军官（aggr>=0.6 且 disc>=0.6）在这两类事件上会呈现不同的声音，不至于永远走 aggro
const EV_SOBER := ["stop_loss_heavy", "stop_loss_stall", "cancel", "take_costly",
	"loss_report", "comm_back", "co_deny", "co_ask", "co_merge", "co_rescue",
	"prep_stall", "rest", "progress_report", "pl_distress", "co_confirm", "co_help",
	"pl_capture", "co_praise", "last_stand_hold", "field_entrench"]
const CONTACT_REPEAT := 45.0  # 接敌报告间隔
const REST_REPEAT := 75.0     # 无敌情时休整播报间隔
const CO_PUSH_REPEAT := 60.0  # 连长催促间隔
# ---- 火力审批（连部闸门）----
const FIRE_CD := 45.0        # 连部放行间隔，避免一次进攻叫空袭刷屏
const FIRE_MIN_FOES := 2     # 目标 25 m 内至少这么多敌人
const FIRE_MIN_SAFE := 70.0  # 友军距落弹点小于这个距离不批（怕炸自己）
const FIRE_PLAYER_DELAY := 1.5  # 玩家强行申请时的响应倍率（连部中断时体现）
# 原版 Facility.Kind (0..6: BARRACKS, FACTORY, RESEARCH, HELIPAD, MEDIC_TENT, DOCKS, SILO) / Vehicle / Tool
const FAC_BARRACKS := 0
const FAC_FACTORY := 1
const FAC_RESEARCH := 2
const FAC_HELIPAD := 3
const VEH_HIND := 6
const VEH_BLACKHAWK := 16
const UNIT_AIRSTRIKE := 200
const UNIT_SQ_SF := 230
const TOOL_HIND := 23
const TOOL_AIRSTRIKE := 46
const TOOL_BLACKHAWK := 52
const TOOL_SQ_SF := 83

## 排级战术状态（Defilade v3.0 自主野战筑垒与态势可视化共用）
enum PlatoonTacticalState {
	NORMAL,
	ADVANCING,
	SUPPRESSED,
	STALLED,
	ENTRENCHING,
	DEFENDING,
	RETREATING,
}
const TAC_STATE_LABEL := ["待命", "推进", "受压", "受阻", "筑垒", "防御", "撤退"]
# 三类可投送火力，各有独立冷却；连部中断时全部冻结
const FIRE_SMOKE := "smoke"      # 手抛烟幕（squad.call_screen）
const FIRE_ARMOUR := "armour"    # 坦克 / 步战 / 火箭炮的点名射击
const FIRE_AIR := "air"          # 空袭
const FIRE_CD_SMOKE := 18.0
const FIRE_CD_ARMOUR := 25.0
# 分层兜底射程：手够不到就别申请，从源头砍掉 deny 空转
const REACH_BATTERY := 900.0     # 自行火炮 / 火箭炮
const REACH_TANK := 480.0        # 坦克 / 步战
const REACH_LIGHT := 300.0       # 装甲车 / 防雷车
const ARMOUR_SAFE_SEP := 16.0    # 装甲直射时友军最近安全间隔，内缩时向敌后偏移
const ARMOUR_SHIFT := 12.0       # 友军过近时落点向敌后推移的距离
const PL_REQ_CD := 12.0          # 排级申请冷却：一次没戏，12 秒内不再敲门
const AIR_SAFE_SEP := 28.0       # 空袭落点距最近友军小于这个距离硬拒（杀伤半径大）

# ---------------------------------------------------------------- 医疗 / 工兵
const MEDIC_ASSAULT_PENALTY := 15.0  # 班内每有 1 名医疗兵，突击打分扣分
const MEDIC_SMOKE_BONUS := 8.0       # 医疗班优先排入拉烟/二线
const MEDIC_HP_READY := 76.0         # 恢复到此血量提前归建
const MEDIC_REST_SEC := 12.0         # 医疗站/FOB 休整时长（缩短抽离时间）
const DOWNED_SMOKE_CD := 15.0        # 同排倒地拉烟冷却

# ------------------------------------------------------- 占点接力与巩固构筑
const CAPTURE_RELAY_R := 45.0        # 突击班距非己方据点小于此距离 -> 切 CMD_CAPTURE(7)，避免撞上 ASSAULT 9 秒自动变 HOLD

## 落后抢点态（Urgent Capture）：票数落后时，目标筛选 / 放行门槛 / 接力距离 / 巩固时长同步收紧
const TICKET_URGENT_DIFF := 10.0     # 落后 10 票以上进入抢点态
const TICKET_PANIC_LOW := 48.0       # 我方剩余票数跌破此值且落后 >=8 票 -> 强制抢点
const CAPTURE_RELAY_URGENT_R := 70.0 # 落后时提前在 70m 外切 CMD_CAPTURE(7)
const HOLD_URGENT_SEC := 8.0         # 落后时占领巩固期压到 8 秒
const MEDIC_HP_URGENT := 25.0        # 落后时轻伤不下火线，低于 25 血才后撤

## 5 套连长战术风格：由连长 soldier_brain 的四维推导，换帅即换打法
const CO_STYLES := {
	"firepower": {
		"tag": "火力压制", "prep_scale": 1.15, "force_go": false,
		"flank_deg": 38.0, "flank_dist": 18.0, "stop_loss": 0.48,
		"med_hp": 45.0, "hold_sec": 24.0, "ammo_save": false, "hold_reserve": false,
	},
	"recon_pull": {
		"tag": "渗透迂回", "prep_scale": 0.80, "force_go": true,
		"flank_deg": 68.0, "flank_dist": 30.0, "stop_loss": 0.50,
		"med_hp": 42.0, "hold_sec": 18.0, "ammo_save": false, "hold_reserve": false,
	},
	"echelon": {
		"tag": "梯队突击", "prep_scale": 0.65, "force_go": true,
		"flank_deg": 24.0, "flank_dist": 12.0, "stop_loss": 0.65,
		"med_hp": 30.0, "hold_sec": 14.0, "ammo_save": false, "hold_reserve": false,
	},
	"attrition": {
		"tag": "弹性消耗", "prep_scale": 1.05, "force_go": false,
		"flank_deg": 48.0, "flank_dist": 22.0, "stop_loss": 0.45,
		"med_hp": 48.0, "hold_sec": 30.0, "ammo_save": true, "hold_reserve": true,
	},
	"conservative": {
		"tag": "协同保守", "prep_scale": 1.00, "force_go": false,
		"flank_deg": 42.0, "flank_dist": 20.0, "stop_loss": 0.42,
		"med_hp": 50.0, "hold_sec": 26.0, "ammo_save": true, "hold_reserve": false,
	},
}
const HOLD_REP_GAP := 5.0            # 巩固期重申间隔（仅在原版改走 cmd 时才补写，不打断挖壕）

var _fac: Array = []                 # HUD 推来的设施 {p,t,b,label}
var _med_rest := {}                  # squad_id -> {sq, until, pt, team, pi, held}
var _med_smoke_at := {}              # "team_pi" -> 上次为伤员拉烟的时间
var _sq_role_cache := {}             # squad_id -> {med, eng, at}：兵种识别缓存（assign 里被反复问）
var _role_cache_at := 0.0

# ---- 背水一战 ----
const LS_RATIO := 0.25       # 活人跌到峰值的 25% 以下即视为残局
const LS_MIN := 6            # 但至少要有这么多人还剩着
const LS_EVERY := 2.0        # 检测/接管周期
const LS_RADIUS := 12.0      # 死守时收缩半径
const LS_TICKET_LOW := 55.0  # 残局票数危机线：跌破此值且大劣势/无旗 -> 背水一战
const LS_TICKET_GAP := 15.0  # 与敌票差达到此值才触发票数危机
const LS_FOB_FOE_R := 55.0   # 失旗后敌兵逼近己方 FOB 判定半径

# ---- 卡死看门狗 ----
const WD_EVERY := 1.5        # 看门狗周期
const WD_STUCK_MOVE := 1.8   # 1.5 秒内位移小于这个算没动（屏蔽单兵原地抖动）
const WD_STUCK_SEC := 4.5    # 连续这么久没动 -> 脱困
const WD_RESCUE_SEC := 5.0   # 救援单位卡这么久 -> 帮它滑出来
const WD_GIVEUP_SEC := 14.0  # 救援拖这么久还没成 -> 放弃
const WD_JUMP := 4.5         # 脱困侧移距离

# squad.Cmd
const RC_DIG := 1
const RC_REARM := 5
const RC_AIR := 14
const CMD_MOVE := 1
const CMD_HOLD := 2
const CMD_SUPPRESS := 3
const CMD_FLANK_L := 4
const CMD_FLANK_R := 5
const CMD_ASSAULT := 6
const CMD_CAPTURE := 7
const CMD_WITHDRAW := 8

# assault_play.Play
const PLAY_SMOKE: int = 5
const PLAY_FLANK_L: int = 12
const PLAY_FLANK_R: int = 13

enum Role { SUPPRESS, SMOKE, ASSAULT, RESERVE }
enum Phase { IDLE, PREP, GO, HOLD, INTERRUPT }

# 命令优先级（数值越小越优先）
const PRIO_INTERRUPT := 0
const PRIO_PLAYER := 1
const PRIO_PLATOON := 2
const PRIO_COMPANY := 3

enum LogLevel { ERROR = 0, EVENT = 1, TRACE = 2 }
const LOG_LEVEL := LogLevel.EVENT
const LOG_FLUSH_GAP := 5.0
const LOG_MAX_BYTES := 512 * 1024

# ---------------------------------------------------------------- 台词库
# 每个事件按军官性格分四轨：aggro(猛将) / calm(稳健) / degraded(临时顶替) / norm(常规)
# 占位符：{pi} 本排号 {main} 主攻排 {src} 抽调排 {dst} 受援排 {dir} 翼别 {name} 军官名
const LINES := {
	"go": {
		"aggro": ["压住了！突击班给我捅进去！", "对面哑火了，别缩着，碾过去！", "好机会，突击班全速压上！", "火力盖住了，给我撕开这道口子！"],
		"calm": ["压制火力已建立，突击班按预定路线推进。", "掩护到位，突击班开始突击。", "敌火力已被压制，执行突击阶段。", "条件成熟，突击班跃进接敌。"],
		"degraded": ["对面好像抬不起头了…突击班快上！", "压制打起来了吧？快、快冲过去！", "应该能上了，突击班先顶上去！", "趁现在对面没还手，赶紧冲！"],
		"norm": ["压制到位，突击班上！", "掩护就位，开始突击！", "火力压住了，突击班跟进！", "就是现在，突击班冲击目标！"],
	},
	"go_flank": {
		"aggro": ["正面吸住他们了！突击班从{dir}翼抄过去吃掉他们！", "别硬撞正面，突击班{dir}翼迂回，端了他们！", "正面给我死死咬住，突击班从{dir}翼插进去！"],
		"calm": ["正面牵制已形成，突击班向{dir}翼迂回包抄。", "敌注意力已集中于正面，执行{dir}翼侧击。", "压制班维持正面火力，突击班从{dir}翼切入。", "按预定方案，突击班沿{dir}翼展开包抄。"],
		"degraded": ["正面太硬了…突击班试试从{dir}边绕过去！", "别走正面，往{dir}边绕一下看看！", "突击班往{dir}翼摸过去，正面先拖着！"],
		"norm": ["正面已吸引火力，突击班从{dir}翼包抄！", "掩护到位，突击班走{dir}翼侧击！", "压制班拉住正面，突击班{dir}翼切入！"],
	},
	"co_urgent_cap": {
		"aggro": ["票数落后了！全连别在野外磨蹭，给我死磕{pt}！", "再拖就输了！别恋战，全部压进{pt}把旗抢回来！", "管他伤亡！全连立刻扑向{pt}，拿不下来谁也别退！", "没时间了！甩开正面纠缠，全员强占{pt}！"],
		"calm": ["我方分数落后，各排停止纠缠，全力抢占{pt}。", "战局被动，命令全连放弃外围对射，优先夺取{pt}。", "时间紧迫，各排以占领{pt}为唯一目标，立即推进。", "局势不利，全连向{pt}集中，务必尽快扭转分数。"],
		"degraded": ["分数掉太快了…别在外面打了，快去占{pt}吧！", "要输了！大家别管旁边的敌人了，赶紧往{pt}冲！", "再不抢点就没戏了…全连往{pt}靠！"],
		"norm": ["分数落后了！全连别恋战，立刻抢占{pt}！", "再不占点就输了，各排全力夺取{pt}！", "放弃外围纠缠，全连集中兵力拿下{pt}！"],
	},
	"go_force": {
		"aggro": ["压制没打出来，不等了！突击班硬上！", "磨蹭什么！再等天都黑了，直接强突！", "管不了那么多了，突击班给我顶着火力冲！", "等不到完美时机，全排压上去拼了！"],
		"degraded": ["等太久了…不管了，突击班先冲吧！", "压制一直没起效，只能硬着头皮上了！", "再拖下去要挨打了，快冲！"],
		"norm": ["压制没打出来，不等了，直接突击！", "时间到了，突击班强行推进！", "不能再拖了，突击班立刻发起冲击！"],
	},
	"cancel": {
		"calm": ["压制不到位，取消本次进攻，各班保持隐蔽。", "敌火力未受遏制，强攻代价过高，中止行动。", "进攻条件未达成，全排回撤待机，重新评估。", "掩护不足，取消突击，不要做无谓牺牲。"],
		"degraded": ["对面火力太猛了…算了算了，先别上了！", "压不住啊，退回来吧，换个时候再打！", "冲不进去，先缩回来！"],
		"norm": ["压制不到位，取消这次进攻。", "火力没压住，暂停突击，重新找机会。", "打不进去，先收回来。"],
	},
	"prep_stall": {
		"aggro": ["压制班在干什么？火力再给我加一档！", "烟呢？压制呢？快点，别磨蹭！", "再压不住就别怪我硬冲了！"],
		"calm": ["压制火力偏弱，压制班加大射速。", "掩护尚未生效，各班保持隐蔽待机。", "压制效果不足，重新指定压制目标。"],
		"degraded": ["怎么还没压住…压制班再加把劲！", "烟是不是没扔到？再扔一次试试！", "快压住他们，不然冲不上去！"],
		"norm": ["压制班火力不够，再加把劲！", "掩护还没到位，再压一轮！", "火力再密一点，突击班等着呢！"],
	},
	"stop_loss_heavy": {
		"aggro": ["妈的，啃不动！突击班撤下来喘口气！", "伤亡太惨了，先收拢防线，这笔账等会儿算！", "打残了！别硬送了，撤回掩体！"],
		"calm": ["突击班战损超限，立即中止进攻，转入防御。", "伤亡过大，全排停止推进，就地构筑防线。", "受敌重创，命令突击班脱离接触，回撤整顿。", "兵力折损严重，全排收缩防御。"],
		"degraded": ["死伤太多了！快退回来！全排防守！", "顶不住了，突击班快撤！守住原地！", "人快打光了…别冲了，快撤！"],
		"norm": ["伤亡过大，全排转入防御！", "突击班损失惨重，立即撤回防守！", "打不动了，全排停止进攻，就地固守。"],
	},
	"stop_loss_stall": {
		"aggro": ["突击班被顶回来了！压制班掩护他们撤下来！", "推进受阻，先退一步，重新组织火力！", "对面硬骨头，突击班先撤回掩体！"],
		"calm": ["突击受挫，命令突击班有序后撤，压制班提供掩护。", "进攻势头已断，全排转入防御姿态。", "敌防御稳固，中止此次突击，退回出发阵地。"],
		"degraded": ["突击班溃下来了！快掩护他们！", "冲不动了，大家先退回来稳住！", "打散了，快收拢队形！"],
		"norm": ["突击受挫，全排转入防御。", "进攻受阻，突击班撤回重整。", "推进失败，各班就地转为防守。"],
	},
	"field_entrench": {
		"aggro": ["硬冲代价太大！各班就地挖壕稳住，别白送人头！", "对面火力封锁了，先就地构筑掩体顶住！"],
		"calm": ["推进受阻，{pt}前方转入临时野战筑垒，建立防线。", "进攻受压停滞，就地构筑散兵壕并重新评估推进。"],
		"degraded": ["冲不过去了！快就地挖坑挡一下！", "压制太狠了，先趴下构筑工事保命！"],
		"norm": ["推进受阻，正在就地构筑临时防御阵地！", "前方受敌压制，各班就地挖壕转入防御。"],
	},
	"relief_push": {
		"aggro": ["突击班顶不住了！预备队给我顶上去，别让攻势断了！", "预备队上！踩着这个缺口继续往里压！", "突击班撤下来休整，预备队接手强攻！", "不能退！预备队立刻投入战斗，把他们摁死！"],
		"norm": ["突击班受挫，预备队立刻顶上！", "预备队投入战斗，接替突击任务！", "突击班后撤，预备队继续推进！"],
	},
	"take_clean": {
		"aggro": ["轻松拿下{pt}！各班就地警戒，准备下一波！", "对面根本顶不住！占稳阵地，别给他们反扑机会！", "漂亮，干脆利落！全排就地巩固！"],
		"calm": ["已控制{pt}，战损轻微，各班建立环形警戒。", "阵地肃清，压制班前出，就地构筑防线。", "顺利占领预定目标，全排转入固守。", "目标区域安全，各班就地展开防御。"],
		"degraded": ["拿、拿下来了！没怎么掉人，快守住这里！", "太好了，阵地到手了，大家赶紧找掩体警戒！", "占住了！都别乱跑，就地防守！"],
		"norm": ["干得漂亮，轻伤拿下{pt}，就地固守！", "目标已控制，{pt}归我们了！", "拿下阵地，各班就地警戒！"],
	},
	"take_costly": {
		"aggro": ["总算啃下{pt}了！喘口气，给我死守！", "代价不小，但地盘是我们的了！就地固守！", "流血换来的阵地，谁也别想抢回去！"],
		"calm": ["已占领{pt}，但战损较高，立即巩固防线。", "阵地已夺取，全排伤亡偏大，转入防御姿态。", "惨胜，各班收缩兵力，优先防备敌军反击。", "目标已控，立即抢修掩体，稳定建制。"],
		"degraded": ["总算打下来了…伤亡好大，大家快找掩体守住！", "拿下来了…人少了一大半，千万守住别丢了！", "好险…阵地归我们了，快就地防御！"],
		"norm": ["拿下了{pt}…伤亡不轻，全排原地固守。", "总算啃下来了，各班立即构筑防线！", "付出不小代价拿下阵地，严防反扑！"],
	},
	"swap_leapfrog": {
		"aggro": ["换班！打头阵的架枪喘口气，后面那个班给我冲！", "交替推进！别让对面有喘息机会！", "轮换角色，刚压制的班现在上去啃！"],
		"calm": ["执行交替掩护，原突击班转入压制，另一班接替突击。", "两班轮换角色，保持进攻节奏。", "交替跃进，原压制班前出，原突击班掩护。"],
		"degraded": ["你们两个班换一下吧，轮流上，别累垮一个班！", "刚冲完的先架枪，另一个班接着上！", "换着打，压制的和突击的对调一下！"],
		"norm": ["交替跃进！两班互换压制与突击！", "轮换角色，保持推进节奏！", "压制班转突击，原突击班架枪掩护！"],
	},
	"comm_back": {
		"aggro": ["通讯回来了！都听我口令，马上再来一波！", "断线结束了，别磨蹭，继续压！", "接上了！刚才谁在乱动？重新归位！"],
		"calm": ["通讯恢复，各班报告位置与伤亡，准备重新组织进攻。", "指挥链已恢复，按原计划重新展开。", "电台恢复，全排重新归建待命。"],
		"degraded": ["能听见了吗？我这边刚接上，先都别动！", "通、通讯好了…各班报个数！", "总算接上了，大家先稳住。"],
		"norm": ["通讯恢复，重新组织进攻。", "稳住阵脚了，听我下一道命令。", "指挥恢复了，各班归位！"],
	},
	"co_main_effort": {
		"aggro": ["{main}排给我当尖刀主攻！其余各排侧翼咬死他们！", "{main}排正面碾过去，其他排从两翼包饺子！", "全连听令：{main}排主攻{pt}，其余排给我死死牵制！"],
		"calm": ["各排注意：{main}排担任主攻，其余各排展开侧翼牵制。", "确定主攻方向：{main}排突击{pt}，余部两翼策应。", "按钳形部署：{main}排主攻，其余各排侧翼施压。", "{main}排战力最整，负责主攻，其余排配合牵制。"],
		"degraded": ["那…那就{main}排先主攻吧，其他排从旁边帮忙拉扯一下！", "{main}排人多，你们打正面，别的排绕两边试试！", "先让{main}排顶上去主攻，其余的侧翼配合！"],
		"norm": ["{main}排主攻{pt}，其余各排侧翼牵制！", "全连展开：{main}排担任主攻，余部两翼策应！", "{main}排正面主攻，其他排侧翼掩护！"],
	},
	"co_rescue": {
		"aggro": ["{dst}排快顶不住了！{src}排立刻分一个班杀过去救场！", "{dst}排指挥断了，{src}排预备队火速过去补位！", "{src}排抽调预备队，立刻驰援{dst}排！"],
		"calm": ["{dst}排指挥受阻，命令{src}排抽调预备班前往掩护。", "{src}排立即派一个班增援{dst}排防区，稳住战线。", "为防{dst}排防线崩塌，{src}排预备队即刻前去策应。"],
		"degraded": ["{dst}排那边出事了！{src}排快派一个班过去帮帮他们！", "{dst}排联系不上了，{src}排抽点人过去看着点！", "快！{src}排匀一个班去救{dst}排！"],
		"norm": ["{src}排抽一个班去掩护{dst}排！", "{dst}排受创，{src}排预备队立刻增援！", "{src}排分兵一个班，火速驰援{dst}排！"],
	},
	"co_merge": {
		"aggro": ["{src}排打残了，别散着送死！残部全部并入{dst}排继续干！", "撤销{src}排番号！剩下的兄弟全归{dst}排统一指挥！"],
		"calm": ["{src}排建制已残，现将残部并入{dst}排统一编成。", "为保持作战效能，{src}排余部编入{dst}排，由{dst}排长统辖。", "整编命令：{src}排残部归建{dst}排，恢复排级建制。"],
		"degraded": ["{src}排和{dst}排都剩没几个人了…合到{dst}排一块儿打吧！", "人太散了管不过来，{src}排剩下的全去跟{dst}排汇合！"],
		"norm": ["{src}排残部并入{dst}排，统一指挥！", "{src}排建制打残，余部归入{dst}排继续战斗！", "合并建制：{src}排残部编入{dst}排！"],
	},
	"succ_normal": {
		"aggro": ["前任阵亡，现在由{name}接管！都给我打起精神来！", "别慌！{name}接手指挥，继续把对面摁着打！", "长官牺牲了，{name}顶上！血债血偿！"],
		"calm": ["指挥权移交，{name}接任指挥，各班保持队形与通讯。", "{name}已接管指挥，当前任务不变，听我口令。", "原指挥官阵亡，由{name}接替，各班稳住阵脚。"],
		"norm": ["{name}接管指挥！各班稳住，听我命令！", "前任阵亡，现在归{name}指挥，不要乱！", "{name}接任，各班迅速恢复建制！"],
	},
	"succ_degraded": {
		"degraded": ["军官和班长全倒了…我{name}先顶着，大家都别散！", "没人管了！我{name}来喊口令，活着的都靠拢点！", "长官全没了…听我{name}的，先稳住别乱跑！", "只能我{name}先带着打了，各班尽量互相照应！"],
		"norm": ["班长全倒了…{name}临时接管指挥，都别散！", "指挥链断了，{name}先带着大家打！"],
	},
	"player_order": {
		"aggro": ["收到死命令！{pi}排全员跟我强攻，拿下那个点！", "上面下死命令了！{pi}排别管伤亡，给我冲！", "指挥部点名要这个点，{pi}排全员压上！"],
		"calm": ["收到上级强制指令，{pi}排中止原计划，全力强攻指定目标。", "明白，{pi}排立刻按指挥部坐标展开强攻。", "上级命令优先，{pi}排全员转向目标点发起进攻。"],
		"degraded": ["上面催着要拿那个点！{pi}排全员快上吧！", "收到指挥部命令了，{pi}排别愣着，全冲过去！", "必须打下来…{pi}排所有人都跟我上！"],
		"norm": ["收到指挥部命令，{pi}排全员强攻！", "明白！{pi}排立刻向指定目标发起强攻！", "执行上级指令，{pi}排全员进攻！"],
	},
	"ack_main": {
		"aggro": ["{pi}排收到！尖刀任务交给我们！", "明白！{pi}排这就撕开正面！", "收到，看{pi}排的！"],
		"calm": ["{pi}排明白，立即展开主攻部署。", "收到，{pi}排接手主攻方向。", "明白，{pi}排按计划推进。"],
		"degraded": ["收、收到！{pi}排尽量往正面顶！", "明白，我们{pi}排先上！"],
		"norm": ["{pi}排收到，开始主攻！", "明白，{pi}排担任主攻！"],
	},
	"ack_flank": {
		"aggro": ["{pi}排收到，这就去侧翼咬住他们！", "明白，两翼交给我们！"],
		"calm": ["{pi}排收到，转入侧翼牵制。", "明白，{pi}排前往侧翼策应。"],
		"degraded": ["收到，{pi}排从旁边帮忙拉扯！", "明白，我们绕侧面！"],
		"norm": ["{pi}排收到，负责侧翼牵制！", "明白，{pi}排掩护侧翼！"],
	},
	"ack_rescue": {
		"aggro": ["{src}排收到！马上分兵杀过去救场！", "明白，预备队这就去拉{dst}排一把！"],
		"calm": ["{src}排明白，已派出预备班驰援{dst}排。", "收到，{src}排立即抽调兵力掩护{dst}排。"],
		"degraded": ["收到！{src}排这就匀一个班过去！", "明白，马上派人去帮{dst}排！"],
		"norm": ["{src}排收到，立刻派班增援{dst}排！", "明白，{src}排预备队出发！"],
	},
	"contact": {
		"aggro": ["{r}米外撞上敌人了！各班抢占火力位，先打先赢！", "发现敌军！别等了，压上去咬住！", "有敌人！{r}米，直接开火！"],
		"calm": ["{r}米正面发现敌军，各班就位，按预案展开。", "接触敌军，距离{r}米，进入战斗准备。", "发现敌步兵，{r}米，压制班先建立火力。"],
		"degraded": ["前面{r}米有敌人！快、快找掩体！", "撞上了…好近，{r}米！", "有情况！{r}米外，都小心点！"],
		"norm": ["{r}米发现敌军，各班准备接战！", "正面接敌，{r}米，抢占位置！", "发现敌人，{r}米，各班就位！"],
	},
	"pinned": {
		"aggro": ["谁被压住了？换位置，别趴着挨打！", "火力太猛就换边，别死磕一个坑！", "被压住就滚出去，换个角度再打！"],
		"calm": ["各班遭火力压制，立即转移至备用射击位。", "被压制，压制班加大还击，其余班侧移。", "火力压制中，各班交替移位。"],
		"degraded": ["抬不起头了！快换个地方！", "被摁住了…往旁边挪挪！", "打不过就先躲，别硬扛！"],
		"norm": ["被压住了，各班换位置还击！", "火力太猛，先找掩体再还击！", "各班转移，别在同一个点硬顶！"],
	},
	"push_half": {
		"aggro": ["过半了！再加把劲，别在这儿卡住！", "一半路走完了，冲起来！", "都到一半了，谁也别掉队！"],
		"calm": ["推进过半，各班保持队形，注意侧翼。", "已过半程，压制班继续跟紧。", "进度过半，按当前节奏继续。"],
		"degraded": ["走到一半了…再顶一会儿！", "还有一半，别停啊！", "过半了，快了快了！"],
		"norm": ["推进过半，各班跟上！", "一半了，保持节奏！", "过半，别停，继续压！"],
	},
	"loss_report": {
		"aggro": ["倒了{n}个！剩下的人给我顶住，别退！", "{n}个兄弟没了，这笔账现在就算！", "少了{n}个，火力补上，不许退！"],
		"calm": ["本班减员{n}人，收缩队形，继续任务。", "伤亡{n}人，各班注意掩护伤员。", "减员{n}人，调整火力分配后继续。"],
		"degraded": ["倒了{n}个…人不够了，小心点打！", "少了{n}个人，别再硬冲了！", "我们人少了…打得稳一点！"],
		"norm": ["减员{n}人，收紧队形继续打！", "倒下{n}个，注意掩护！", "少了{n}人，别恋战，稳住！"],
	},
	"rest": {
		"aggro": ["这片暂时干净，趁机补弹，别松懈！", "抓紧喘口气，下一波马上来！", "没敌人了？补弹，随时准备再上！"],
		"calm": ["当前区域暂无接触，各班补弹、检查伤员。", "警戒待命，各班整理弹药与队形。", "暂无敌情，转入警戒状态。"],
		"degraded": ["暂时没敌人了…赶紧喘口气！", "安静了？先补弹，别乱跑。", "好像没动静了，趁现在歇一下。"],
		"norm": ["这一带清空了，各班休整补弹。", "暂无接触，抓紧休整！", "先歇口气，补满弹再说。"],
	},
	"co_push": {
		"aggro": ["全连给我压上去！别让对方喘气！", "{main}排继续顶，其余排跟上，别掉队！", "别停！一直压到他们垮为止！"],
		"calm": ["各排保持压力，按当前部署继续推进。", "维持攻势，注意协同，不要脱节。", "各排按计划推进，保持间距与通讯。"],
		"degraded": ["都跟上…别掉队，继续往前压！", "别停，往前推！", "各排…继续走，别散！"],
		"norm": ["各排继续推进，保持压力！", "别松劲，压上去！", "保持节奏，别给对方喘息机会！"],
	},

	# ==================== 会话专用（多轮衔接，单句系统不会单独抽到） ====================

	# 排长进度回报（收到主攻令 ~14 秒后）
	"progress_report": {
		"aggro": ["{pi}排已经压到大半了，马上贴上去！", "还在往前啃，再给我两分钟！"],
		"calm": ["报告：{pi}排推进过半，伤亡可控，继续按计划执行。", "{pi}排已进入预定路线中段，队形完整。"],
		"degraded": ["{pi}排…还在往前挪，有点顶，但没停。", "走过一半了，就是慢了点。"],
		"norm": ["{pi}排推进过半，继续压上！", "{pi}排已到中段，请求保持支援！"],
	},
	# 连长确认/点评
	"co_confirm": {
		"aggro": ["好！继续压，别让他们抬头！", "收到，再加把劲，一口气拿下！"],
		"calm": ["收到，按当前节奏推进，注意侧翼。", "明白，保持队形，火力不要断。"],
		"degraded": ["好、好…继续走，别停。", "知道了，往前推就行。"],
		"norm": ["收到，继续推进！", "明白，保持压力！"],
	},
	# 排长报险
	"pl_distress": {
		"aggro": ["{pi}排被打住了！对面火力太猛，给点支援！", "{pi}排压不上去！要炮还是要人，给一句话！"],
		"calm": ["{pi}排遭敌顽强阻击，推进受阻，请求火力支援或批准后撤。", "{pi}排正面被压制，伤亡上升，请指示。"],
		"degraded": ["{pi}排顶不住了…快想想办法！", "{pi}排被摁住了，打不动了！"],
		"norm": ["{pi}排受阻！火力太猛，请求支援！", "{pi}排打不动了，要不要撤？"],
	},
	# 连长询问
	"co_ask": {
		"aggro": ["{pi}排，什么情况？说清楚！", "{pi}排报情况，别含糊！"],
		"calm": ["{pi}排，报告当前态势与伤亡。", "{pi}排，说明受阻原因。"],
		"degraded": ["{pi}排…怎么了？", "出什么事了？说话。"],
		"norm": ["{pi}排，报告情况！", "{pi}排，怎么回事？"],
	},
	# 连长批准增援（高激进）
	"co_help": {
		"aggro": ["顶着！我给你们调火力，别退！", "撑住，炮马上到，压回去！"],
		"calm": ["批准火力支援，{pi}排原地稳住，不要贸然脱离。", "已调火力压制，{pi}排保持接触，等待效果。"],
		"degraded": ["我、我想办法…先别退！", "撑一下，我看看能不能调人。"],
		"norm": ["{pi}排顶住，火力马上到！", "撑住，我调支援给你！"],
	},
	# 连长驳回后撤（低激进/纪律型）
	"co_deny": {
		"aggro": ["不许退！再顶五分钟！", "退什么退，给我咬住！"],
		"calm": ["不准后撤，{pi}排就地转入防御，等火力掩护再动。", "驳回后撤请求，{pi}排固守现位置。"],
		"degraded": ["别退…退了更麻烦，先守着。", "再撑一会儿，别乱动。"],
		"norm": ["先别撤，就地防守！", "不许退，顶住！"],
	},
	# 排长报占领
	"pl_capture": {
		"aggro": ["{pi}排拿下{pt}了！旗子插上了！", "{pi}排占住了，接下来打哪？"],
		"calm": ["报告：{pi}排已占领{pt}，正在构筑防线。", "{pi}排完成任务，转入固守，请指示下一步。"],
		"degraded": ["{pi}排…占住了，人少了点。", "拿、拿下来了！" ],
		"norm": ["{pi}排已占领{pt}！", "{pi}排拿下阵地，请求下一步！"],
	},
	# 连长表扬/下达下一步
	"fire_ok": {
		"aggro": ["火力到了！看落点，趁炸完往里冲！", "炸了！跟上烟尘，别给他们抬头！"],
		"calm": ["火力投送已开始，各班注意落点后推进。", "空袭已批准，冲击时机看爆烟。"],
		"degraded": ["炸、炸下来了！趁现在上去！", "火力来了…各班快跟上！"],
		"norm": ["火力到了，落点后跟进！", "炸完就上，别等！"],
	},
	"last_stand_hold": {
		"aggro": ["退个屁！守到最后一颗子弹！", "谁都别想撤，就死在这儿！"],
		"calm": ["没有退路了，全连就地死守。", "后撤无路，就地构筑最后防线。"],
		"degraded": ["别、别跑了…就守这儿吧。", "跑不掉了，在这儿顶住！"],
		"norm": ["没有退路了，全连就地死守！", "守到最后，谁也不许退！"],
	},
	"last_stand_charge": {
		"aggro": ["弹药省着也是给对面，跟我冲！", "反正都是死，拉几个垫背的！", "全连上刺刀，扑上去！"],
		"calm": ["全军压上，最后一击，不计代价。", "与其坐困，不如全力一击。"],
		"degraded": ["冲、冲出去还有活路！", "拼了…跟我上！"],
		"norm": ["剩下的人都跟我上！", "不留后手了，冲上去！"],
	},
	"ack_last_stand": {
		"aggro": ["{pi}排收到！死也死在这儿！", "{pi}排明白，跟他们拼了！"],
		"calm": ["{pi}排收到，就地死守。", "{pi}排明白，全体固守现阵地。"],
		"degraded": ["{pi}排…收到，守住。", "{pi}排明白，不退。"],
		"norm": ["{pi}排收到，死守！", "{pi}排明白，不退一步！"],
	},
	"co_praise": {
		"aggro": ["干得漂亮！别歇，准备下一波！", "好样的！守住，我给你们记一功！"],
		"calm": ["打得很好，{pi}排就地巩固，等待后续命令。", "收到，{pi}排转入防御，清点伤亡。"],
		"degraded": ["好…好样的，先守住。", "不错，别丢了就行。"],
		"norm": ["干得好，{pi}排就地固守！", "漂亮，守住阵地！"],
	},
	# 通用受令应答（会话第二三句用，语义中性）
	"ack_order": {
		"aggro": ["{pi}排明白！这就顶上去！", "收到，给我十分钟！"],
		"calm": ["{pi}排收到，按指示执行。", "明白，{pi}排保持现位置。"],
		"degraded": ["收到…我们尽量顶住。", "明白，先守着。"],
		"norm": ["{pi}排收到！", "明白，执行！"],
	},
}

# 5 套连长战术风格专属台词（仅连长、未退化时优先于通用 LINES 路由）
const STYLE_LINES := {
	"firepower": {
		"co_main_effort": [
			"{main}排别急着冲，先架枪把{pt}压死再动。",
			"火力优先。{main}排正面压制{pt}，其余排侧翼补火。",
			"机枪组先开火，把{pt}对面按在掩体里，{main}排再推。",
		],
		"co_push": [
			"火力别断，压着他们打，稳步往前推。",
			"弹药管够，把对面窗户口全封死。",
			"保持压制节奏，别急躁，一步步吃过去。",
		],
		"co_help": [
			"原地趴好，我调火力把对面按下去。",
			"别硬扛，等我这边重火力覆盖完再抬头。",
		],
		"co_deny": [
			"别退，就地架枪对射，火力压过去就行。",
			"原地建立火力点，不准后撤。",
		],
		"co_praise": [
			"打得稳。{pi}排就地架枪，封锁对面反扑路线。",
			"漂亮，战损很低。全排展开火力网守住。",
		],
	},
	"recon_pull": {
		"co_main_effort": [
			"正面别硬啃。{main}排试探{pt}，其余排直接绕侧翼。",
			"{main}排正面佯攻拉住人，其他排给我摸到{pt}侧面去。",
			"找他们防线缺口。{main}排主攻{pt}，两翼大迂回。",
		],
		"co_push": [
			"正面啃不动就换边，别在一条线上死磕。",
			"各排拉宽间距，从侧翼往里渗。",
			"盯紧他们薄弱那侧，绕过去端了。",
		],
		"co_help": [
			"{pi}排拖住正面，我调支援砸他们，顺便给侧翼开路。",
			"撑一下，我给你打掩护，趁乱往侧面挪。",
		],
		"co_deny": [
			"别往后退，往侧翼滑，把他们阵线扯开。",
			"原地牵制就行，不准撤，让侧翼有时间绕后。",
		],
		"co_praise": [
			"绕得漂亮。{pi}排占稳，留意他们残部动向。",
			"撕开口子了。{pi}排就地警戒，准备下一波穿插。",
		],
	},
	"echelon": {
		"co_main_effort": [
			"全连集中砸{pt}！{main}排一梯队先上，其余排紧跟补位！",
			"别分散！{main}排撕开{pt}，二梯队踩着缺口往里压！",
			"一口气拿下{pt}！{main}排尖刀强突，后面全给我顶上！",
		],
		"co_push": [
			"别在开阔地趴着挨炸！往前冲才能活！",
			"攻势不能断！前面的打残了后面的立刻顶上！",
			"全连压上去，别给对面喘气的时间！",
		],
		"co_help": [
			"顶住！火力马上砸过去，趁爆炸直接冲！",
			"别停！我给你叫支援，一口气碾过去！",
		],
		"co_deny": [
			"不准退！退一步全连就崩了，给我死顶！",
			"没有后退命令！就地给我咬死他们！",
		],
		"co_praise": [
			"干得好！{pi}排喘口气，马上准备下一波强攻！",
			"拿下来了！别松劲，准备继续往前压！",
		],
	},
	"attrition": {
		"co_main_effort": [
			"别抢着送。{main}排控制{pt}外围掩体，留人做预备队。",
			"{main}排先占住{pt}有利地形，其余排卡住侧翼打消耗。",
			"放慢节奏。{main}排逼近{pt}，等对面先露头。",
		],
		"co_push": [
			"省着点子弹，点射消耗他们，别盲目倾泻。",
			"别急着冲进开阔地，依托掩体慢慢磨。",
			"等他们弹药和士气掉下来，咱们再全线反推。",
		],
		"co_help": [
			"{pi}排缩进掩体，我调火力帮你们削一波。",
			"稳住防线，支援马上到，慢慢耗死他们。",
		],
		"co_deny": [
			"别乱撤，就地找掩体打防御反击。",
			"守住现位置就行，放他们过来吃咱们交叉火力。",
		],
		"co_praise": [
			"交换比很好。{pi}排就地构筑防线，准备打防反。",
			"稳住了。{pi}排原地固守，别急着追击。",
		],
	},
	"conservative": {
		"co_main_effort": [
			"注意伤亡。{main}排稳妥推进{pt}，其余排做好侧翼掩护。",
			"别冒进。{main}排按步推进{pt}，打不动立刻报告。",
			"保持建制完整。{main}排主攻{pt}，各排互相照应。",
		],
		"co_push": [
			"各排注意掩体，不要做无谓牺牲。",
			"伤亡大了就先停，等医疗和掩护到位再走。",
			"稳着打，把兄弟们活着带过去。",
		],
		"co_help": [
			"{pi}排先隐蔽！我立刻调支援掩护你们。",
			"别硬顶了，我给你们压火力，保护好伤员。",
		],
		"co_deny": [
			"先别乱退，原地找掩体稳住，等掩护到了再动。",
			"就地收缩防线，把建制收拢好再说。",
		],
		"co_praise": [
			"辛苦了。{pi}排立刻清点伤员，就地休整警戒。",
			"拿下来就好，{pi}排转入防御，优先照顾伤员。",
		],
	},
}

var _say_bags := {}      # "ev:tone" -> 打乱后索引袋，一轮内不重复
var _say_bag_last := {}  # "ev:tone" -> 上轮末句索引
var _say_cd := {}      # uid -> 下次可发言时间
var _skip_logged := {} # 被冷却拦截过的事件，诊断只记一次
var _last_main := {}   # team -> 上轮主攻排
var _last_main_say := {} # team -> 上次播主攻命令的时间
var _contact_at := {}  # "t_p" -> 上次接敌报告时间
var _rest_at := {}     # "t_p" -> 上次休整播报时间
var _urgent_say_at := {}  # team -> 上次播报"落后抢点"的时间
var _urgent_on := {}      # team -> 当前是否处于抢点态（只记状态变化）
var _map_info: Dictionary = {}
var _map_at := -999.0
var _map_briefed := {}    # team -> true（本局已播报战区称号与开局简报）
var _tick_dbg := {}       # team -> 上次打印票数诊断的时间
var _co_push_at := {}  # team -> 上次连长催促时间
var _distress_at := {} # "t_p" -> 上次报险会话时间

# ---------------------------------------------------------------- 会话（多轮对话）
# 每个排同时只跑一个会话；会话内句子按 delay 依次触发，双方 uid 变化即中止。
# delay 语义：本句说完后，下一句还要等多久。

const DIALOGUES := {
	# 连长下令 -> 排长受令 -> 排长进度回报 -> 连长确认
	"order": [
		{"who": "co", "ev": "co_main_effort", "delay": 1.0, "prio": 1},
		{"who": "pl", "ev": "ack_main", "delay": 13.0, "prio": 1},
		{"who": "pl", "ev": "progress_report", "delay": 2.5, "prio": 0},
		{"who": "co", "ev": "co_confirm", "delay": 0.0, "prio": 0},
	],
	# 排长报险 -> 连长批支援(c<0.55 则驳回) -> 排长受令
	"distress": [
		{"who": "pl", "ev": "pl_distress", "delay": 1.6, "prio": 1},
		{"who": "co", "ev": "co_help", "delay": 2.2, "prio": 1, "branch": "co_aggr"},
		{"who": "pl", "ev": "ack_order", "delay": 0.0, "prio": 0},
	],
	# 排长报占领 -> 连长点评
	"capture": [
		{"who": "pl", "ev": "pl_capture", "delay": 1.8, "prio": 2},
		{"who": "co", "ev": "co_praise", "delay": 0.0, "prio": 1},
	],
}

# 会话内可播的事件（不受「会话进行中」抑制）
const CONV_EV := ["co_main_effort", "ack_main", "progress_report", "co_confirm",
	"pl_distress", "co_help", "co_deny", "ack_order",
	"pl_capture", "co_praise", "take_clean", "take_costly"]

# 允许打断会话的关键事件（播完即终止该排会话）
const CONV_BREAK := ["stop_loss_heavy", "stop_loss_stall", "succ_normal",
	"succ_degraded", "player_order", "relief_push"]

# 可以插话但不终止会话的事件（战术节奏与关键战报不被长对话窗口吞掉）
const CONV_INTERJECT := [
	"go", "go_flank", "go_force", "cancel", "prep_stall", "contact", "pinned",
	"push_half", "loss_report", "comm_back", "swap_leapfrog", "take_clean", "take_costly",
	"ack_main", "ack_flank",
]

const CONV_TTL := 45.0    # 单会话最长存活
var _convs := {}          # "t_p" -> 会话实例

# ---------------------------------------------------------------- 状态

var t := 0.0
var duty := {}            # uid -> "班长"/"排长"/"连长"
var chains := {}          # team -> {co, co_men, co_degraded, platoons: {pi:{uid, squads, men}}}
var platoons := {}        # "t_p" -> 排级状态
var _formation: Variant = preload("res://Defilade-spectator/adaptive_formation.gd").new()
var company := {
	0: {"uid": 0, "disrupt": 0.0, "degraded": false, "chain_rev": 0},
	1: {"uid": 0, "disrupt": 0.0, "degraded": false, "chain_rev": 0},
	2: {"uid": 0, "disrupt": 0.0, "degraded": false, "chain_rev": 0},
}


func _team_count() -> int:
	var g := _game()
	if g != null:
		var cfg: Variant = g.get("cfg")
		if cfg != null and is_instance_valid(cfg as Object):
			var tv: Variant = (cfg as Object).get("teams")
			if (tv is int or tv is float) and int(tv) >= 3:
				return mini(int(tv), 3)
	return 2


func _teams() -> Array:
	return [0, 1, 2] if _team_count() >= 3 else [0, 1]


func _team_faction(tm: int) -> int:
	var g := _game()
	if g != null:
		var cfg: Variant = g.get("cfg")
		if cfg != null and is_instance_valid(cfg as Object):
			var fv: Variant = (cfg as Object).get("factions")
			if fv is Array and tm >= 0 and tm < (fv as Array).size():
				return int((fv as Array)[tm])
	return tm


func _team_label(tm: int) -> String:
	var fac := _team_faction(tm)
	match fac:
		0:
			return "蓝方"
		1:
			return "红方"
		2:
			return "叛军"
		_:
			return "队%d" % tm


func _ensure_team_state(tm: int) -> void:
	if not company.has(tm):
		company[tm] = {"uid": 0, "disrupt": 0.0, "degraded": false, "chain_rev": 0}
	if not _ls_on.has(tm):
		_ls_on[tm] = false
	if not _ls_mode.has(tm):
		_ls_mode[tm] = ""
	if not _saving_for_heli.has(tm):
		_saving_for_heli[tm] = false
	if not _lineage.has(tm):
		_lineage[tm] = {"co": [], "pl": {}}

var _orig_sq_to_pl := {}      # sid -> 原始排号（只增不改，供复盘）
var _curr_sq_to_pl := {}      # sid -> 当前作战归属（合编改这里）
var _sq_active_order := {}    # sid -> {prio, exp, issuer}：当前生效命令的仲裁记录
var _log_buf := PackedStringArray()
var _log_flush_at := 0.0
var _diag_at := 0.0
var _proc_us := 0.0      # chain 自身 _process 累计耗时（微秒），用于定位压帧
var _proc_n := 0
var _prof_us := {}       # 分段累计耗时（微秒）：refresh / plan / platoons / ...
var _prof_n := {}
var _last_proc_us := 0.0


## 分段计时无闭包版：零 Callable 分配
func _prof_end(key: String, t0: int) -> void:
	_prof_us[key] = float(_prof_us.get(key, 0.0)) + float(Time.get_ticks_usec() - t0)
	_prof_n[key] = int(_prof_n.get(key, 0)) + 1
var _score_cache := {}   # 单轮评估缓存，避免同一轮里重复扫人扫敌
var _fire_at := {}       # "team_kind" -> 上次批准火力的时间（三通道共用真值）
var _smoke_sq_fail := {}   # squad sid -> 上次空烟失败时间（无手抛烟幕弹时节流 40s，避免反复敲空 MortarSmoke）
var _pl_req_at := {}     # "team_pi" -> 该排上次全通道落空的时间（12 秒申请冷却）
var _start_men := {}     # team -> 本局见过的活人峰值（算残局比例用）
var _ls_on := {0: false, 1: false, 2: false}   # team -> 是否处于背水一战
var _ls_mode := {0: "", 1: "", 2: ""}       # team -> "hold" / "charge"
var _ls_at := 0.0
var _match_t0 := 0.0                 # 本局开始时间戳（reset_match 时刷新）
var _stuck := {}         # squad sid -> {pos, since, nudge}
var _rescue_at := {}     # squad sid -> 首次判定救援卡住的时间
var _watch_at := 0.0
var _veh_c: Array = []   # 载具缓存
var _veh_at := -999.0
var _posts_c: Array = []     # capture_post 节点缓存
var _posts_at := -999.0
var _fort_mgr_ref: RefCounted = null
var _orders_mgr_ref: RefCounted = null
var _fe_tick_at := -99.0
var _radio_buf: Array = []
var _ai_delegated_teams := {}    # team -> true（玩家主动点击“全托管（交回AI）”后置位，不改原版 sq.player）
var _ipc_cmd_seen := 0
var _ipc_poll_at := -99.0
var _ipc_pub_at := -99.0
var _split_snap_summary := {}    # team -> Array (SoloSplit 窗口端显示同步自无头子进程的排状态)

var _diag := {
	"cmd_issued": 0, "cmd_committed": 0,
	"drop_dead": 0, "drop_player_lock": 0, "drop_expired": 0,
	"drop_stale_rev": 0, "drop_issuer_dead": 0, "drop_lower_prio": 0,
	"player_overridden": 0, "successions": 0, "merges": 0,
	"conv_open": 0, "conv_done": 0, "conv_kill": 0,
	"role_swaps": 0, "main_keeps": 0, "main_switches": 0,
	"fire_req": 0, "fire_ok": 0, "fire_deny": 0, "fire_shot": 0, "fire_near": 0,
	"fire_skip": 0,
	"fire_smoke": 0, "fire_armour": 0, "fire_gun": 0, "smoke_fail": 0,
	"last_stand": 0, "stuck": 0, "unstick": 0, "unstick_veh": 0, "rescue_abort": 0,
	"dead_skip": 0, "rec_sf": 0, "rec_heli": 0, "rec_pad": 0, "rec_fob": 0,
}

var _live_uids := {}      # 本轮活人 uid 集合，refresh 时重建
var _prev_uid := {}
var _prev_role := {}      # squad sid -> 上轮角色 Role.*，用于保持奖励
var _ph_re: RegEx = null  # 残留占位符清理器（ctx 缺键时 format 会原样留下 {pt}）
var _role_at := {}        # squad sid -> 上次换岗时间，短时间内换岗代价更高
var _next_refresh := 0.0
var auto_enabled := true

# 指挥官世系表：team -> { "co": Array[Dictionary], "pl": { pi: Array[Dictionary] } }
# 单条结构：{ "gen": int, "uid": int, "name": String, "style": String, "from": float, "to": float,
#             "status": String, "deg": bool, "caps": int, "pushes": int, "fires": int, "losses": int }
var _lineage := {
	0: {"co": [], "pl": {}},
	1: {"co": [], "pl": {}},
}
var _pl_last_men := {}    # "team_pi" -> 上次 refresh_chain 记录的活人数
var _manual := {}         # "t_p" -> 玩家命令保护期
var _order_pl := {}       # "t_p" -> true：玩家任务单主动托管的排（允许跨过 sq.player 锁）
var _fob: Array = []      # HUD 推来的 FOB 基地 {p,t,c,b,x}
var _post: Array = []     # HUD 推来的前哨 {p,t,c,b,x}
var _auto_at := 0.0
var _pending: Array = []  # 通讯延迟队列 {at, sq, cmd, pos}
var _cc_expect := {}      # sid -> {cmd, pos}：指挥链最近下发的班组期望指令（抗 RtsCommander / go_firm 劫持）
var _sync_at := 0.0


func _enter_tree() -> void:
	inst = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	if get_tree() != null:
		get_tree().root.set_meta("command_chain", self)


var _state_at := -99.0


## 30 秒一份全排状态快照：排在哪、突击班吃什么命令、离目标多远
func _dump_state() -> void:
	if t - _state_at < 30.0:
		return
	_state_at = t
	var cq := _conq()
	if cq == null:
		return
	var dir := OS.get_executable_path().get_base_dir().path_join("asset_dump")
	var f := FileAccess.open(dir.path_join("chain_state.txt"), FileAccess.WRITE)
	if f == null:
		return
	f.store_line("t=%.0f tickets=%s" % [t, str(cq.get("tickets"))])
	for tm in _teams():
		_ensure_team_state(tm)
		f.store_line("team=%d behind=%s style=%s auto=%s" % [
			tm, str(_is_behind(tm, 5.0)),
			String((company[tm] as Dictionary).get("style", "")), str(auto_enabled)])
		f.store_line("  %s" % formation_summary(tm))
		for key in platoons.keys():
			var p: Dictionary = platoons[key]
			if int(p["team"]) != tm:
				continue
			var ass: Variant = p["roles"].get(Role.ASSAULT)
			var cmd := -1
			var dd := -1.0
			var tpos: Vector3 = p.get("target", Vector3.ZERO)
			var apos := Vector3.ZERO
			if is_instance_valid(ass):
				cmd = int((ass as Node).get("cmd"))
				var cen := _centre_of(_members_of(ass as Node))
				if cen != Vector3.ZERO:
					apos = cen
			if tpos != Vector3.ZERO and apos != Vector3.ZERO:
				dd = apos.distance_to(tpos)
			f.store_line("  pi=%d phase=%s tac=%s tgt=%.0f,%.0f ass_cmd=%d d=%.0f el=%.1f" % [
				int(p["pi"]) + 1, String(p["phase"]),
				platoon_tactical_label(tm, int(p["pi"])),
				tpos.x, tpos.z, cmd, dd, float(p["elapsed"])])
	# 原版 AI 经济 / 建造开关快照（走"调参"路线前先看真实值）
	var g0 := _game()
	if g0 != null:
		var rc0: Variant = g0.get("rts_commander")
		if rc0 != null and is_instance_valid(rc0 as Object):
			f.store_line("ai_off build_once_off=%s front_off=%s hook_off=%s" % [
				str((rc0 as Object).get("build_once_off")),
				str((rc0 as Object).get("front_off")),
				str((rc0 as Object).get("hook_off"))])
			var ec0: Variant = (rc0 as Object).get("economy")
			f.store_line("ai_eco_type=" + str(typeof(ec0)))
			if ec0 != null and is_instance_valid(ec0 as Object):
				var parts: Array = []
				for pp in (ec0 as Object).get_property_list():
					var pn0 := String(pp.get("name", ""))
					if pn0.begins_with("_") or pn0 == "script" or pn0 == "Resource":
						continue
					var pv0: Variant = (ec0 as Object).get(pn0)
					if pv0 is int or pv0 is float or pv0 is bool or pv0 is String:
						parts.append("%s=%s" % [pn0, str(pv0)])
				f.store_line("ai_eco=" + " ".join(parts))
				var np: Array = []
				for pp2 in (ec0 as Object).get_property_list():
					var pn2 := String(pp2.get("name", ""))
					if pn2.begins_with("_") or pn2 == "script":
						continue
					np.append("%s:%s" % [pn2, type_string(int(pp2.get("type", TYPE_NIL)))])
					if np.size() >= 24:
						break
				f.store_line("ai_eco_props=" + " ".join(np))
				var nf: Array = []
				for mm0 in (ec0 as Object).get_method_list():
					var mn0 := String(mm0.get("name", ""))
					if mn0.begins_with("_") or nf.has(mn0):
						continue
					nf.append(mn0)
					if nf.size() >= 24:
						break
				f.store_line("ai_eco_funcs=" + " ".join(nf))
	f.close()


const RECRUIT_EVERY := 6.0       # AI 特种部队/直升机招募权重干预周期
const RECRUIT_CD := 26.0         # 同方两次优先买特种/直升机的冷却
const HELI_SAVE_MIN := 600.0     # 攒钱买直升机的起始门槛
const HELI_APACHE_COST := 1552.0
const HELI_UH60_COST := 1287.0
var _recruit_at := 18.0
var _recruit_team_at := {}       # team -> 上次干预招募的时间
var _saving_for_heli := {0: false, 1: false, 2: false}
var _heli_pad_cd := {}           # team -> failed helipad retry time
var _rc_c: Node = null
var _rc_at := -99.0
var _net_c: Node = null
var _net_at := -99.0
var _recruit_pairs := {}         # tool_id -> [trainer, unit]
var _recruit_probed := false


func _process(delta: float) -> void:
	var _pt0 := Time.get_ticks_usec()
	# 与 HUD 用同一时间基准（真实秒）：倍速/慢放时指挥节拍不跟着变形
	var rdt := delta
	var ts := Engine.time_scale
	if ts > 0.01 and not is_equal_approx(ts, 1.0):
		rdt = delta / ts
	t += rdt
	for tm in company.keys():
		var c: Dictionary = company[tm]
		var d: float = float(c.get("disrupt", 0.0))
		if d > 0.0 and d < 900.0:
			c["disrupt"] = maxf(0.0, d - rdt)
	var _s_ref := 0
	var _s_dump := 0
	var _s_plan := 0
	var _s_rec := 0
	var _s_pend := 0
	var _s_conv := 0
	var _s_pl := 0
	var _s_med := 0
	var _s_ls := 0
	var _s_wd := 0
	var _s_fl := 0
	if t >= _next_refresh:
		_next_refresh = t + REFRESH
		var _pt_ref := Time.get_ticks_usec()
		refresh_chain()
		_s_ref = Time.get_ticks_usec() - _pt_ref
		_prof_end("refresh", _pt_ref)
	# SoloSplit 渲染窗口 / 回放 / 真实联机客机：绝不改写傀儡兵力或 TrenchNet._stroke_next！
	if is_sim_readonly():
		if is_split_window() and t >= _ipc_poll_at:
			_ipc_poll_at = t + 0.35
			_poll_split_state()
		var _dt_ro := float(Time.get_ticks_usec() - _pt0)
		_last_proc_us = _dt_ro
		_proc_us += _dt_ro
		_proc_n += 1
		return
	if is_split_child() and t >= _ipc_poll_at:
		_ipc_poll_at = t + 0.25
		_poll_split_commands()
	_probe_ai_player()
	var _pt_dmp := Time.get_ticks_usec()
	_dump_state()
	_s_dump = Time.get_ticks_usec() - _pt_dmp
	if auto_enabled and t >= _auto_at:
		_auto_at = t + AUTO_EVERY
		var _pt_plan := Time.get_ticks_usec()
		_auto_plan()
		_s_plan = Time.get_ticks_usec() - _pt_plan
		_prof_end("plan", _pt_plan)
	if auto_enabled and t >= _recruit_at:
		_recruit_at = t + RECRUIT_EVERY
		var _pt_rec := Time.get_ticks_usec()
		_tick_ai_recruit()
		_s_rec = Time.get_ticks_usec() - _pt_rec
		_prof_end("recruit", _pt_rec)
	var _pt_pend := Time.get_ticks_usec()
	_flush_pending()
	_s_pend = Time.get_ticks_usec() - _pt_pend
	_prof_end("pending", _pt_pend)
	var _pt_conv := Time.get_ticks_usec()
	_tick_convs()
	_s_conv = Time.get_ticks_usec() - _pt_conv
	_prof_end("convs", _pt_conv)
	var _pt_pl := Time.get_ticks_usec()
	_tick_platoons(rdt)
	_s_pl = Time.get_ticks_usec() - _pt_pl
	_prof_end("platoons", _pt_pl)
	var _pt_med := Time.get_ticks_usec()
	_tick_med_rest()
	_s_med = Time.get_ticks_usec() - _pt_med
	_prof_end("medrest", _pt_med)
	if t >= _ls_at:
		_ls_at = t + LS_EVERY
		var _pt_ls := Time.get_ticks_usec()
		_check_last_stand()
		_s_ls = Time.get_ticks_usec() - _pt_ls
		_prof_end("laststand", _pt_ls)
	if t >= _watch_at:
		_watch_at = t + WD_EVERY
		var _pt_wd := Time.get_ticks_usec()
		_tick_watchdog()
		_s_wd = Time.get_ticks_usec() - _pt_wd
		_prof_end("watchdog", _pt_wd)
	if is_split_child() and t >= _ipc_pub_at:
		_ipc_pub_at = t + 0.40
		_publish_split_state()
	if t >= _log_flush_at:
		var _pt_fl := Time.get_ticks_usec()
		_flush_log()
		_s_fl = Time.get_ticks_usec() - _pt_fl
	var _dt_chain := float(Time.get_ticks_usec() - _pt0)
	if _dt_chain >= 20000.0:
		print("[chain-spike] total=%.1fms | ref=%.1f dump=%.1f plan=%.1f rec=%.1f pend=%.1f conv=%.1f pl=%.1f med=%.1f ls=%.1f wd=%.1f flush=%.1f" % [
			_dt_chain / 1000.0, _s_ref / 1000.0, _s_dump / 1000.0, _s_plan / 1000.0,
			_s_rec / 1000.0, _s_pend / 1000.0, _s_conv / 1000.0, _s_pl / 1000.0,
			_s_med / 1000.0, _s_ls / 1000.0, _s_wd / 1000.0, _s_fl / 1000.0
		])
	_last_proc_us = _dt_chain
	_proc_us += _dt_chain
	_proc_n += 1


## 场上是否已经有部队（用于判断是否真的进了对局）
func _has_men() -> bool:
	var g := _game()
	if g == null:
		return false
	var arr: Variant = g.get("soldiers")
	return arr is Array and (arr as Array).size() > 0


## 台词自检：四种语气 × 全部事件各抽一句，验证 format 与 fallback
func refresh_chain() -> void:
	var g := _game()
	if g == null:
		return
	var all: Variant = g.get("squads")
	if not (all is Array):
		return
	# 本轮活人表：下面所有候选人筛选都查这张表，避免把尸体推上连长位
	_live_uids.clear()
	var sr: Variant = g.get("soldiers")
	if sr is Array:
		for u in (sr as Array):
			if not _combat_ready(u):
				continue
			_live_uids[(u as Node).get_instance_id()] = true
	duty.clear()
	chains.clear()
	var active_sids := {}
	for tm in _teams():
		_ensure_team_state(tm)
		var arr: Array = []
		var sizes := {}
		var people := {}
		var new_idle_pl := false
		for sq in all:
			if not is_instance_valid(sq) or int(sq.get("team")) != int(tm):
				continue
			var sid: int = sq.get_instance_id()
			if active_sids.has(sid):
				continue
			var count := 0
			for unit in _members_of(sq):
				var id: int = unit.get_instance_id()
				if not _live_uids.has(id) or people.has(id):
					continue
				people[id] = sid
				count += 1
			if count == 0:
				continue
			active_sids[sid] = true
			sizes[sid] = count
			arr.append(sq)
		var packed: Dictionary = _formation.pack(int(tm),arr,sizes,self,PLAT_SIZE)
		var pl: Dictionary = packed.pl
		new_idle_pl = bool(packed.fresh)
		var roster := {}
		for id in people:
			roster[id] = int(_curr_sq_to_pl[people[id]])
		for key in platoons.keys():
			var old_p: Dictionary = platoons[key]
			if int(old_p.team) == tm and not pl.has(int(old_p.pi)) and float(_manual.get(key,0.0)) <= t and not _is_field_ordered(tm,int(old_p.pi)):
				_retire_group(tm,int(old_p.pi),"撤编")
		# 活人与军衔：先标记活班长，再对连/排长执行"在任锁死"（只要仍在编活着就不换人，杜绝假调离刷屏）
		var co_uid := 0
		var co_best := -1
		var co_deg := false
		var men := 0
		var co_anchor := int((company[tm] as Dictionary).get("uid", 0))
		if co_anchor != 0 and not roster.has(co_anchor):
			co_anchor = 0
		for sq in arr:
			men += int(sizes[sq.get_instance_id()])
			var ldr: Variant = _leader(sq)
			if ldr == null:
				continue
			var lid: int = (ldr as Node).get_instance_id()
			if not roster.has(lid):
				continue
			if bool(_get(ldr, "is_leader")):
				duty[lid] = "班长"
		if co_anchor != 0 and _uid_in_squads(co_anchor, arr):
			co_uid = co_anchor
			var co_obj := instance_from_id(co_anchor)
			co_deg = not (co_obj != null and is_instance_valid(co_obj) and bool(_get(co_obj as Node, "is_leader")))
		else:
			for sq in arr:
				var ldr_c: Variant = _leader(sq)
				if ldr_c == null:
					continue
				var lid_c: int = (ldr_c as Node).get_instance_id()
				if not roster.has(lid_c):
					continue
				var gd: int = _grade(ldr_c)
				if bool(_get(ldr_c, "is_leader")) and gd > co_best:
					co_best = gd
					co_uid = lid_c
			if co_uid == 0:
				co_deg = true
				for sq in arr:
					var ldr2: Variant = _leader(sq)
					if ldr2 == null:
						continue
					var lid2: int = (ldr2 as Node).get_instance_id()
					if not roster.has(lid2):
						continue
					if _grade(ldr2) > co_best:
						co_best = _grade(ldr2)
						co_uid = lid2
		# 沙盒可能没有原生班长，仍从本方在编人员中选一名代理。
		if co_uid == 0:
			for uid in roster:
				var rank_score := _grade(instance_from_id(int(uid)))
				if co_uid == 0 or rank_score > co_best:
					co_uid = int(uid)
					co_best = rank_score
		if co_uid != 0:
			duty[co_uid] = "连长"
		var info := {}
		for pi in pl.keys():
			var bucket: Array = pl[pi]
			var best_uid := 0
			var best_g := -1
			var pl_anchor := int(_pl(tm, int(pi)).get("uid", 0))
			if pl_anchor != 0 and pl_anchor != co_uid and int(roster.get(pl_anchor,-1)) == pi and _uid_in_squads(pl_anchor, bucket):
				best_uid = pl_anchor
			else:
				for sq in bucket:
					var ldr_p: Variant = _leader(sq)
					if ldr_p == null:
						continue
					var u: int = (ldr_p as Node).get_instance_id()
					if u == co_uid or int(roster.get(u,-1)) != pi:
						continue
					var sc: int = _grade(ldr_p)
					if sc > best_g:
						best_g = sc
						best_uid = u
				if best_uid == 0:
					for sq_f in bucket:
						for m_f in _live(_members_of(sq_f as Node)):
							var mf_id: int = (m_f as Node).get_instance_id()
							if mf_id == co_uid or int(roster.get(mf_id,-1)) != pi:
								continue
							var gd_f := _grade(m_f)
							if gd_f > best_g:
								best_g = gd_f
								best_uid = mf_id
			if best_uid != 0:
				duty[best_uid] = "排长"
			var live_men := 0
			for sq in bucket:
				live_men += int(sizes[sq.get_instance_id()])
			info[pi] = {"uid": best_uid, "squads": bucket, "men": live_men}
		var org: Dictionary = _formation.organize(int(tm),info,co_uid,roster,t,self)
		if bool(org.changed):
			var note := formation_summary(int(tm))
			_log_raw("ORG team=%d %s" % [int(tm),note])
			if men > 0:
				_push_radio(int(tm),"编制",note,"info")
			new_idle_pl = true
		chains[int(tm)] = {
			"co": co_uid, "co_men": men, "co_degraded": co_deg, "platoons": info,
			"formation":org,
		}
		var had_pl_before := not platoons.is_empty()
		var old_co_uid := int((company[tm] as Dictionary).get("uid", 0))
		for pi in info.keys():
			var cur_men := int((info[pi] as Dictionary).get("men", 0))
			var lkey := "%d_%d" % [int(tm), int(pi)]
			if _pl_last_men.has(lkey):
				var ldrop := int(_pl_last_men[lkey]) - cur_men
				if ldrop > 0:
					_add_lineage_stat(int(tm), int(pi), "losses", ldrop)
			_pl_last_men[lkey] = cur_men
		_check_co(int(tm), co_uid, co_deg)
		var co_promoted := (old_co_uid != 0 and co_uid != 0 and co_uid != old_co_uid)
		for pi in info.keys():
			_check_pl(int(tm), int(pi), int((info[pi] as Dictionary).get("uid", 0)), info[pi]["squads"] as Array, co_promoted, co_uid)
		if (not had_pl_before and not platoons.is_empty()) or new_idle_pl:
			_auto_at = minf(_auto_at, t + 0.2)
	for sid in _curr_sq_to_pl.keys():
		if not active_sids.has(sid):
			_curr_sq_to_pl.erase(sid)


func _check_co(team: int, uid: int, deg: bool) -> void:
	var key := "co_%d" % team
	var old: int = int(_prev_uid.get(key, -1))
	var c: Dictionary = company[team]
	# 沙盒空阵营不重复建连、评估战局或写日志；新军官加入仍走首次建连。
	if uid == 0 and old <= 0:
		_prev_uid[key] = 0
		c["uid"] = 0
		c["degraded"] = deg
		return
	if old == -1 or old == 0:
		# 首次或此前无连长：静默建立，不播继任
		_prev_uid[key] = uid
		c["uid"] = uid
		c["degraded"] = deg
		c["style"] = _derive_co_style(uid, team)
		_record_co_lineage(team, uid, deg)
		var sp0 := _profile(uid)
		_log_raw("STYLE team=%d 建连 uid=%d -> %s (aggr=%.2f disc=%.2f pat=%.2f reac=%.2f)" % [
			team, uid, String(c["style"]), float(sp0["aggression"]), float(sp0["discipline"]),
			float(sp0["patience"]), float(sp0["reaction"])])
		return
	if (t - _match_t0) < GRACE or old == uid:
		return
	_prev_uid[key] = uid
	c["uid"] = uid
	c["degraded"] = deg
	c["style"] = _derive_co_style(uid, team)
	_record_co_lineage(team, uid, deg)
	var sp1 := _profile(uid)
	_log_raw("STYLE team=%d 换帅 uid=%d -> %s (aggr=%.2f disc=%.2f pat=%.2f reac=%.2f)" % [
		team, uid, String(c["style"]), float(sp1["aggression"]), float(sp1["discipline"]),
		float(sp1["patience"]), float(sp1["reaction"])])
	# 换帅后连级链版本 +1，旧连长发出的延迟命令自动作废
	c["chain_rev"] = int(c.get("chain_rev", 0)) + 1
	_diag["successions"] += 1
	# 控制中断惩罚在合理范围，避免连长阵亡冻结全连 22 秒被一波滚雪球
	var disr := 8.0 if deg else 5.0
	if _is_behind(team, 5.0):
		disr = 4.0
	elif co_safe(team):
		disr = 3.0
	c["disrupt"] = disr
	if uid != 0:
		_say_smart(uid, "[%s]" % _head_title(team), "succ_degraded" if deg else "succ_normal",
			_profile(uid), deg, 2, {"name": _officer_name(uid)})
	for pi in (chains.get(team, {}).get("platoons", {}) as Dictionary).keys():
		var p := _pl(team, int(pi))
		if int(p["uid"]) == 0:
			_enter(p, Phase.INTERRUPT, 6.0, "连部失联且本排无排长")


func _check_pl(team: int, pi: int, uid: int, squads: Array, co_promoted: bool = false, new_co_uid: int = 0) -> void:
	var key := "pl_%d_%d" % [team, pi]
	var old: int = int(_prev_uid.get(key, -1))
	var p := _pl(team, pi)
	if old == -1 or old == 0:
		# -1 首次，0 表示该排此前没有排长：都不算阵亡继任，别播「长官牺牲」
		_prev_uid[key] = uid
		p["uid"] = uid
		p["profile"] = _profile(uid)
		_record_pl_lineage(team, pi, uid, co_promoted, new_co_uid)
		return
	if (t - _match_t0) < GRACE or old == uid:
		return
	_prev_uid[key] = uid
	p["uid"] = uid
	p["profile"] = _profile(uid)
	_record_pl_lineage(team, pi, uid, co_promoted, new_co_uid)
	# 换将后旧排长的延迟命令作废，避免新人接令前被前任的旧命令带跑
	p["chain_rev"] = int(p.get("chain_rev", 0)) + 1
	# 若原排长是因高升接任连长而空出排长位，只记更替、不再发双份“长官牺牲”继任广播与中断
	if co_promoted and old == new_co_uid:
		return
	_diag["successions"] += 1
	var prof: Dictionary = p["profile"]
	var sec := clampf(6.5 - (float(prof["discipline"]) + float(prof["reaction"])) * 2.0, 2.5, 7.0)
	if _is_behind(team, 5.0):
		sec = minf(sec, 3.0)
	elif cp_safe(team, pi):
		sec = minf(sec, 3.0)
	else:
		sec = maxf(sec, 6.0)
	_enter(p, Phase.INTERRUPT, sec, "排长换人")
	# 继任播报：接管者自己的性格决定语气，关键优先级必说
	if uid != 0:
		_say_smart(uid, "[排长]", "succ_normal", prof, false, 2, {"name": _officer_name(uid)})
	disrupted.emit(team, pi, sec, "排长换人")


# ---------------------------------------------------------------- 编排

func plan(team: int, pi: int, target: Vector3, rally: Vector3 = Vector3.ZERO, force: bool = false, allow_player: bool = false) -> bool:
	var p := _pl(team, pi)
	if not force and String(p["phase"]) == "INTERRUPT":
		return false
	# 仅「固守模式」的背水一战阻止排级自动选点；「反扑(charge)」模式继续走排级进攻以便保留炮火/装甲/拉烟与 0.5s 抗劫持
	if not force and bool(_ls_on.get(team, false)) and String(_ls_mode.get(team, "hold")) == "hold":
		return false
	var pd: Dictionary = chains.get(team, {}).get("platoons", {}).get(pi, {})
	var squads: Array = pd.get("squads", [])
	if squads.is_empty():
		return false
	var roles := assign(squads, target, allow_player or _is_field_ordered(team, pi))
	if (roles[Role.ASSAULT] as Variant) == null:
		return false
	var prof: Dictionary = p["profile"]
	var deg := bool((company[team] as Dictionary).get("degraded", false))
	p["target"] = target
	if deg:
		# 退化接任：目标点带误差，部队各打各的
		p["target"] = target + Vector3(
			randf_range(-DEGRADED_JITTER, DEGRADED_JITTER), 0.0,
			randf_range(-DEGRADED_JITTER, DEGRADED_JITTER))
	p["rally"] = rally if rally != Vector3.ZERO else target
	p["roles"] = roles
	_set_phase(p, "PREP")
	# 每轮进攻重置状态位，否则上一轮的 pressed/smoked/dug 会让状态错乱
	p["pressed"] = false
	p["smoked"] = false
	p["stalled"] = false
	p["half_said"] = false
	p["loss_said"] = false
	p["fire_asked"] = false
	p["smoke_tried"] = false
	p["cover_adv"] = false
	# 新一轮进攻：清掉上一轮遗留的占点/巩固状态，否则新目标会被旧 capturing 卡死
	p["capturing"] = false
	p["hold_timer"] = 0.0
	p["hold_rep_at"] = HOLD_REP_GAP
	p["elapsed"] = 0.0
	var ps := float(_group_style(team,pi)["prep_scale"])
	if _is_behind(team, 5.0):
		ps = minf(ps, 0.70)
	p["prep_min"] = (PREP_MIN_BASE + float(prof["patience"]) * PREP_MIN_K) * ps
	p["prep_max"] = (PREP_MAX_BASE + float(prof["patience"]) * PREP_MAX_K) * ps
	p["rep_gap"] = REP_SLOW if deg else REP_FAST
	p["rep_at"] = 2.0
	var ass0: Variant = roles[Role.ASSAULT]
	p["start_men"] = _live(_members_of(ass0 as Node)).size() if is_instance_valid(ass0) else 0
	_issue_roles(p, false)
	print("[chain] plan team=%d pi=%d squads=%d t=%.0f" % [team, pi, squads.size(), t])
	planned.emit(team, pi, roles, "排级协同开始")
	return true


func player_order(team: int, pi: int, target: Vector3) -> bool:
	var p0 := _pl(team, pi)
	var cur: Vector3 = p0.get("target", Vector3.ZERO)
	# 同一目标重复下发（HUD 合兵攻点每 2.2s 一次）：不重置计划，只续锁
	if String(p0["phase"]) != "IDLE" and cur != Vector3.ZERO and target.distance_to(cur) < 15.0:
		_manual["%d_%d" % [team, pi]] = t + MANUAL_HOLD
		return true
	var ok := plan(team, pi, target, Vector3.ZERO, true)
	if not ok:
		return false
	_manual["%d_%d" % [team, pi]] = t + MANUAL_HOLD
	var p := _pl(team, pi)
	# 玩家命令用最高战术优先级，并锁 MANUAL_HOLD 秒：期间排长每 2 秒的重申全部被挡
	var ass: Variant = p["roles"].get(Role.ASSAULT)
	if is_instance_valid(ass):
		var order := _make_order(p, ass as Node, CMD_ASSAULT, target,
			PRIO_PLAYER, 1, PLAY_SMOKE, MANUAL_HOLD)
		_commit_squad_command(order)
	# 玩家强令优先，台词用关键优先级，必说
	_say_p(p, "player_order", 2, {"pi": pi + 1})
	return true


## 选点辅助：返回所有非己方的可占领据点（按距 from 近到远），避免全排挤一个点或漏占空点
func _hostile_post_candidates(team: int, from: Vector3, max_r: float) -> Array:
	var cands: Array = []
	for v in _post_views():
		if bool(v["dead"]):
			continue
		var tm := int(v["team"])
		if tm == team or tm == -2:
			continue
		var pp: Vector3 = v["pos"]
		var d := pp.distance_to(from)
		if d > max_r:
			continue
		var foes := _enemy_count(team, pp, 40.0)
		cands.append({"pos": pp, "d": d, "foes": foes})
	return cands


## 选点辅助：落后时优先攻薄弱非己方点，平时优先最近非己方/空点
func _pick_attack_post(team: int, from: Vector3, urgent: bool, slot_idx: int = 0, claimed: Array = []) -> Vector3:
	var cands := _hostile_post_candidates(team, from, 9999.0)
	if cands.is_empty():
		return Vector3.ZERO
	if urgent:
		# 落后集火最近、阻力较低的可占点（避免 45m/人 过高惩罚导致越过近点跑全图）
		cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var sa := float(a["d"]) + float(a["foes"]) * 20.0
			var sb := float(b["d"]) + float(b["foes"]) * 20.0
			return sa < sb
		)
		return cands[0]["pos"] as Vector3
	# 平时：先按距离排序；优先分配给还没有己方活跃排覆盖的空点/敌点，避免增援排全挤同一个点
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) < float(b["d"])
	)
	if slot_idx > 0 and not claimed.is_empty():
		for c_v in cands:
			var cp_c: Vector3 = (c_v as Dictionary)["pos"]
			var taken := false
			for cl_v in claimed:
				if cl_v is Vector3 and (cl_v as Vector3).distance_to(cp_c) <= 28.0:
					taken = true
					break
			if not taken:
				return cp_c
	var pick_i := slot_idx % cands.size() if slot_idx > 0 and cands.size() > 1 else 0
	return cands[pick_i]["pos"] as Vector3


## 连长/排长自主进攻：无玩家指令时，优先夺占中立/敌方据点，其次迎击最近敌人
func formation_summary(team: int) -> String:
	var state: Dictionary = _formation.teams.get(team,{})
	if int(state.get("men",0)) == 0:
		return "未编成"
	var s := "%s级 · %d人" % [str(state.label),int(state.men)]
	if int(state.level) >= 5:
		s += " · %d营" % state.battalions.size()
	if int(state.level) >= 4:
		s += " · %d连" % state.groups.size()
	if int(state.level) >= 3:
		s += " · %d排" % state.by_pi.size()
	return s

func _head_title(team: int) -> String:
	var state: Dictionary = _formation.teams.get(team,{})
	return str(state.get("label","连")) + "长" if int(state.get("level",3)) > 0 else "指挥员"

func formation_pi_label(team: int, pi: int) -> String:
	var state: Dictionary = _formation.teams.get(team,{})
	var g: Dictionary = _formation.group(team,pi)
	var prefix := ""
	if state.get("groups",[]).size() > 1 and not g.is_empty():
		prefix = "%d连·" % (int(g.id)+1)
	if int(state.get("level",3)) == 1:
		return "%d班组" % (pi+1)
	return prefix + "%d排" % (pi+1)

func is_main_effort(team: int, pi: int) -> bool:
	var grp: Dictionary = _formation.group(team,pi)
	return int(grp.get("main",_last_main.get(team,-1))) == pi

func _group_style(team: int, pi: int) -> Dictionary:
	var grp: Dictionary = _formation.group(team,pi)
	var tag := str(grp.get("style",""))
	return CO_STYLES[tag] if CO_STYLES.has(tag) else _co_style(team)

func _local_plans(team: int, preferred: int, pls: Dictionary) -> Array:
	# 各连独立选主攻、确定集结重心。团级先轮到每营的主攻连，再轮到其余连。
	var org: Dictionary = _formation.teams.get(team,{})
	var first := []
	var next := []
	var sides := []
	var priority := {}
	for grp in org.get("groups",[]):
		var leader := int(grp.uid)
		grp.style = _derive_co_style(leader,team) if leader != 0 else str(company[team].get("style","firepower"))
		var top := -INF
		var best := -1
		var active := []
		var members := []
		for idx in grp.pis:
			var pi := int(idx)
			if not pls.has(pi):
				continue
			var key := "%d_%d" % [team,pi]
			if float(_manual.get(key,0.0)) > t or _is_field_ordered(team,pi):
				continue
			var ai := false
			for sq in pls[pi].squads:
				if is_instance_valid(sq) and not _is_sq_player_locked(sq as Node):
					ai = true
					members.append(sq)
			if not ai:
				continue
			active.append(pi)
			var score := _platoon_score(team,pi)
			if score > top:
				top = score
				best = pi
		var prior := int(grp.get("main",-1))
		if active.has(preferred):
			best = preferred
		elif active.has(prior) and _platoon_score(team,prior) >= top - maxf(MAIN_MARGIN_MIN,absf(top)*MAIN_MARGIN_PCT):
			best = prior
		grp.main = best
		grp.center = _centre_of(members)
		grp.side = 0
		grp.reserve = -1
		if active.size() >= 4:
			grp.reserve = int(active[-1]) if int(active[-1]) != best else int(active[-2])
		if best < 0:
			continue
		var bn := int(grp.bn)
		var current := int(priority.get(bn,-1))
		if current < 0 or best == preferred or (current != preferred and _platoon_score(team,best) > _platoon_score(team,current)):
			if current >= 0:
				next.append(current)
			priority[bn] = best
		else:
			next.append(best)
	for main in priority.values():
		if int(main) == preferred:
			first.push_front(main)
		else:
			first.append(main)
	first.append_array(next)
	for pi in pls:
		if not first.has(pi):
			sides.append(pi)
	sides.sort()
	first.append_array(sides)
	return first
func _auto_plan() -> void:
	if not auto_enabled:
		return
	if platoons.is_empty():
		_auto_at = t + 1.2          # 指挥链还没建起来，1.2 秒后重试，避免开局发呆
		return
	_score_cache.clear()   # 一轮评估只算一次
	for team in _teams():
		_ensure_team_state(team)
		var co_disrupted := float((company[team] as Dictionary).get("disrupt", 0.0)) > 0.0
		var pls: Dictionary = chains.get(team, {}).get("platoons", {})
		var pis: Array = pls.keys()
		pis.sort()
		# 连长：选战力最高的排当主攻，其余侧翼牵制或分取次要空点
		var main_pi := -1
		var best := -INF
		var candidates := {}
		for pi_v0 in pis:
			var idx := int(pi_v0)
			if float(_manual.get("%d_%d" % [team,idx],0.0)) > t or _is_field_ordered(team,idx):
				continue
			for sq in pls[idx].squads:
				if is_instance_valid(sq) and not _is_sq_player_locked(sq as Node):
					candidates[idx] = true
					break
			if not candidates.has(idx):
				continue
			var sc0 := _platoon_score(team, int(pi_v0))
			if sc0 > best:
				best = sc0
				main_pi = int(pi_v0)
		# 战术惯性：现任主攻排只要不落后太多就继续用，避免尖刀每 7 秒换人、
		# 会话被反复重开。明显更强（超出 MAIN_MARGIN）才换。
		var prev_main := int(_last_main.get(team, -1))
		if prev_main != -1:
			if main_pi == prev_main:
				_diag["main_keeps"] += 1            # 自然最高分就是现任
			elif candidates.has(prev_main) \
					and _platoon_score(team, prev_main) >= best - maxf(MAIN_MARGIN_MIN, absf(best) * MAIN_MARGIN_PCT):
				main_pi = prev_main                  # 差得不多，保持惯性
				_diag["main_keeps"] += 1
			else:
				_diag["main_switches"] += 1          # 明显更强，或现任已消失
		var flank_acked := false
		var urgent := _is_behind(team)
		# 战局驱动：落后立即切抢点风格，其余时候按军官四维
		var co_uid := int((company[team] as Dictionary).get("uid", 0))
		var st_key := _derive_co_style(co_uid, team)
		if String((company[team] as Dictionary).get("style", "")) != st_key:
			(company[team] as Dictionary)["style"] = st_key
			_log_raw("STYLE team=%d 战局切换 -> %s" % [team, st_key])
		if t - float(_tick_dbg.get(team, -999.0)) > 60.0:
			_tick_dbg[team] = t
			var cq := _conq()
			var tks := "null"
			var cqs := "null"
			if cq != null:
				tks = str(cq.get("tickets"))
				cqs = String(cq.name)
				var sc: Variant = cq.get_script()
				if sc != null:
					cqs += ":" + String((sc as Script).resource_path).get_file()
			_log_raw("TICKETS team=%d %s behind=%s urgent=%s conq=%s" % [
				team, tks, str(_is_behind(team, 5.0)), str(urgent), cqs])
		var st := _co_style(team)
		if not bool(_map_briefed.get(team, false)):
			var mi_b := _map()
			_map_briefed[team] = true
			if team == 0 or not _map_briefed.has("_logged"):
				_map_briefed["_logged"] = true
				_log_raw("MAP id=%s title=%s biome=%s terrain=%s code=%s" % [
					String(mi_b.get("id", "")), String(mi_b.get("display", "")),
					String(mi_b.get("biome", "")), String(mi_b.get("terrain", "")),
					String(mi_b.get("code", ""))])
			_push_radio(team, "战区", String(mi_b.get("brief", "")), "info")
		if urgent and not bool(_urgent_on.get(team, false)):
			_urgent_on[team] = true
			_log_raw("URGENT team=%d 进入抢点态 style=%s" % [team, String(st["tag"])])
			var mt_u := String(_map().get("title", ""))
			_push_radio(team, _head_title(team), ("「%s」票数落后，转入全面抢点态势" % mt_u) if mt_u != "" else "票数落后，转入全面抢点态势", "warn")
		elif not urgent and bool(_urgent_on.get(team, false)):
			_urgent_on[team] = false
			_log_raw("URGENT team=%d 退出抢点态" % team)
			_push_radio(team, _head_title(team), "战局回稳，恢复常态推进节奏", "info")
		# 主攻排没变就不重播，避免每 7 秒一条复读机；90 秒补一次重申
		var announce := (not co_disrupted) and (int(_last_main.get(team, -1)) != main_pi \
			or t - float(_last_main_say.get(team, -999.0)) > MAIN_REPEAT)
		var claimed_posts: Array = []
		for pi_c in pis:
			var pc := _pl(team, int(pi_c))
			if String(pc.get("phase", "IDLE")) != "IDLE":
				var pt_c: Vector3 = pc.get("target", Vector3.ZERO)
				if pt_c != Vector3.ZERO:
					claimed_posts.append(pt_c)
		var sequence := _local_plans(team,main_pi,pls)
		for pi_v in sequence:
			var pi := int(pi_v)
			var key := "%d_%d" % [team, pi]
			if float(_manual.get(key, 0.0)) > t:
				var om_a := orders_mgr()
				var p_chk := _pl(team, pi)
				if om_a != null and String(p_chk.get("phase", "")) == "IDLE" and bool(om_a.call("is_platoon_locked", team, pi)):
					var od_v: Variant = om_a.call("order_for_platoon", team, pi)
					if od_v is Dictionary and not (od_v as Dictionary).is_empty():
						var od := od_v as Dictionary
						redeploy_platoon_to(team, pi, od.get("target_point", Vector3.ZERO), String(od.get("type", "attack")))
				continue
			if _is_field_ordered(team,pi):
				continue
			var p := _pl(team, pi)
			if String(p["phase"]) != "IDLE":
				continue
			var group: Dictionary = _formation.group(team,pi)
			var local_main := int(group.get("main",-1)) == pi
			var side_i := int(group.get("side",0))
			var local_style := _group_style(team,pi)
			if bool(local_style["hold_reserve"]) and not urgent and not _is_behind(team,5.0) and int(group.get("reserve",-1)) == pi:
				continue
			var bucket: Array = (pls[pi] as Dictionary).get("squads", [])
			if bucket.is_empty():
				continue
			# 全员均为玩家直操且未下任务单的排：完全交给原版玩家微操，不做 AI 规划与医护抽离
			var has_ai_sq := false
			for sq_chk in bucket:
				if is_instance_valid(sq_chk) and _has_live(sq_chk) and not _is_sq_player_locked(sq_chk as Node):
					has_ai_sq = true
					break
			if not has_ai_sq:
				continue
			# 开局 30 秒内或仅剩 <=2 班时不做后方医疗抽离，避免正面直接断兵
			if t >= 30.0 and bucket.size() >= 3:
				var med_sent := 0
				var ass_now: Variant = (p.get("roles", {}) as Dictionary).get(Role.ASSAULT)
				for sq_m in bucket:
					if med_sent >= 1:
						break
					if sq_m == ass_now:
						continue          # 突击班撤走等于放弃这次进攻
					if is_instance_valid(sq_m) and _try_send_med_rest(team, pi, sq_m as Node):
						med_sent += 1
			var anchor := _centre_of(bucket)
			var foe := _nearest_enemy(team, anchor)
			# 开局/空点必占：正常态用连重心兼顾分路，落后抢点态用排自身重心就近吃掉面前最近据点
			var ball: Vector3 = group.get("center",Vector3.ZERO)
			var pick := anchor if (urgent and anchor != Vector3.ZERO) else (ball if ball != Vector3.ZERO else anchor)
			var slot := 0 if (urgent or local_main) else (side_i + 1)
			var post_t := _pick_attack_post(team, pick, urgent, slot, claimed_posts)
			if foe == Vector3.ZERO and post_t == Vector3.ZERO:
				# 既没有可占点也没有近处敌人 -> 搜全图最近敌人，仍没有才休整
				var rkey := "%d_%d" % [team, pi]
				if t - float(_rest_at.get(rkey, -999.0)) > REST_REPEAT:
					if _say_p(p, "rest", 0):
						_rest_at[rkey] = t
				continue
			var base := post_t if post_t != Vector3.ZERO else foe
			var tgt := base
			if local_main or urgent:
				var a0 := float(team) * 0.7 + float(pi) * 0.4
				tgt = base + Vector3(cos(a0) * 4.0, 0.0, sin(a0) * 4.0)
			else:
				var side := -1.0 if side_i % 2 == 0 else 1.0
				# 打据点时贴点展开（<=12m），确保牵制排也在有效占点/支援圈内
				var fdist := float(local_style["flank_dist"])
				if post_t != Vector3.ZERO:
					fdist = minf(12.0, float(local_style["flank_dist"]))
				tgt = _flank_target(base, float(local_style["flank_deg"]) * side, fdist)
				group["side"] = side_i + 1
			if plan(team, pi, tgt):
				if post_t != Vector3.ZERO:
					claimed_posts.append(post_t)
				if local_main and pi != main_pi and not co_disrupted:
					_push_radio(team,"%d连" % (int(group.id)+1),"%d排负责本连主攻" % (pi+1),"atk")
				if pi == main_pi and not co_disrupted:
					if announce:
						_last_main_say[team] = t
						var ptn := _point_of(tgt)
						var octx := {"main": pi + 1, "pi": pi + 1, "pt": ptn if ptn != "" else "阵地"}
						if not _conv_start(team, pi, "order", octx):
							if not _in_conv(team, pi):
								_say_co_ev(team, "co_main_effort", 1, octx)
								_queue_ack(team, pi, "ack_main", {"pi": pi + 1}, randf_range(0.8, 1.1))
				elif not local_main and not co_disrupted and not flank_acked and announce:
					flank_acked = true
					_queue_ack(team, pi, "ack_flank", {"pi": pi + 1}, randf_range(1.3, 1.7))
				_say_contact(team, pi, foe, anchor)
		_last_main[team] = main_pi
		# 落后抢点播报：50 秒一次
		if not co_disrupted and urgent and t - float(_urgent_say_at.get(team, -999.0)) > 50.0:
			var any_post := _nearest_hostile_post(team, _team_centre(team), 9999.0)
			if any_post != Vector3.ZERO:
				var pt_word := _point_of(any_post)
				if _say_co_ev(team, "co_urgent_cap", 2, {"pt": pt_word if pt_word != "" else "据点"}):
					_urgent_say_at[team] = t
		# 连长每 60 秒催一次
		if not co_disrupted and main_pi >= 0 and not _in_conv(team, main_pi) \
				and t - float(_co_push_at.get(team, -999.0)) > CO_PUSH_REPEAT:
			_co_push_at[team] = t
			_say_co_ev(team, "co_push", 0, {"main": main_pi + 1})


## 接敌报告：目标够近才报，45 秒一次
func _say_contact(team: int, pi: int, foe: Vector3, anchor: Vector3) -> void:
	var d := anchor.distance_to(foe)
	if d > 260.0:
		return
	var key := "%d_%d" % [team, pi]
	if t - float(_contact_at.get(key, -999.0)) < CONTACT_REPEAT:
		return
	if _say_p(_pl(team, pi), "contact", 1, {"r": int(d / 10.0) * 10}):
		_contact_at[key] = t


# ---------------------------------------------------- 敌军位置快照（0.5 秒）
# _nearest_enemy / _enemy_within / _enemy_count 每轮被多个循环反复调用，
# 每次都全量扫 game.soldiers（95 人）是 chain 自身耗时的头号嫌疑
var _foe_c := {}     # team -> PackedVector3Array（0.5s 快照）
var _foe_at := {}


func _foe_pos(team: int) -> PackedVector3Array:
	# 0.5 秒一次全量快照，之后查询全是纯数组遍历，不再碰节点反射
	if t - float(_foe_at.get(team, -99.0)) < 0.5:
		var c: Variant = _foe_c.get(team)
		if c is PackedVector3Array:
			return c as PackedVector3Array
	_foe_at[team] = t
	var out := PackedVector3Array()
	var g := _game()
	if g == null:
		_foe_c[team] = out
		return out
	var arr: Variant = g.get("soldiers")
	if not (arr is Array):
		_foe_c[team] = out
		return out
	for u in (arr as Array):
		if not is_instance_valid(u) or not (u is Node3D):
			continue
		if int(_num_of(u, "team")) == team:
			continue
		if not _combat_ready(u):
			continue
		out.append((u as Node3D).global_position)
	_foe_c[team] = out
	return out


func _nearest_enemy(team: int, from: Vector3) -> Vector3:
	var best2 := AUTO_REACH * AUTO_REACH
	var out := Vector3.ZERO
	for pos_v in _foe_pos(team):
		var pos: Vector3 = pos_v
		var d2: float = pos.distance_squared_to(from)
		if d2 < best2:
			best2 = d2
			out = pos
	return out


func set_facilities(fob: Array, post: Array, fac: Array = []) -> void:
	_fob = fob
	_post = post
	_fac = fac


## 连部 = 本方 FOB 基地；没有就退回全连质心
func co_cp(team: int) -> Vector3:
	for f in _fob:
		if int(f.get("t", -1)) != team:
			continue
		if bool(f.get("x", false)):
			continue
		var pv: Variant = f.get("p", Vector3.ZERO)
		if pv is Vector3:
			return pv as Vector3
	return _team_centre(team)


## 排部 = 离本排最近的同阵营前哨；没有就退回本排质心
func cp_of(team: int, pi: int) -> Vector3:
	var pls: Dictionary = chains.get(team, {}).get("platoons", {})
	var d: Dictionary = pls.get(pi, {})
	var sqs: Variant = d.get("squads", [])
	if not (sqs is Array) or (sqs as Array).is_empty():
		return Vector3.ZERO
	var anchor := _centre_of(sqs as Array)
	var best := Vector3.ZERO
	var bd := INF
	for po in _post:
		if int(po.get("t", -1)) != team:
			continue
		if bool(po.get("x", false)):
			continue
		var pp: Variant = po.get("p", Vector3.ZERO)
		if not (pp is Vector3) or pp == Vector3.ZERO:
			continue
		var dd: float = (pp as Vector3).distance_to(anchor)
		if dd < bd:
			bd = dd
			best = pp as Vector3
	if best != Vector3.ZERO:
		return best
	return anchor


func cp_safe(team: int, pi: int) -> bool:
	var cp := cp_of(team, pi)
	if cp == Vector3.ZERO:
		return false
	if _contested(_post, team, cp):
		return false
	return _cp_clear(team, cp, 35.0)


func co_safe(team: int) -> bool:
	var cp := co_cp(team)
	if cp == Vector3.ZERO:
		return false
	if _contested(_fob, team, cp):
		return false
	return _cp_clear(team, cp, 45.0)


## ---------------------------------------------------------------- 火力审批
## 连部闸门：AI 申请不批就不打；玩家强行申请允许，但响应延迟放大
func _fire_key(team: int, kind: String) -> String:
	return "%d_%s" % [team, kind]


func _fire_cd(kind: String) -> float:
	if kind == FIRE_SMOKE:
		return FIRE_CD_SMOKE
	if kind == FIRE_ARMOUR:
		return FIRE_CD_ARMOUR
	return FIRE_CD


## 连部闸门：三类火力各自冷却；连部中断时全冻，玩家硬要就延迟放大
func fire_status(team: int, kind: String = FIRE_AIR, player_manual: bool = false) -> Dictionary:
	var c: Dictionary = company.get(team, {})
	if float(c.get("disrupt", 0.0)) > 0.0:
		if player_manual:
			return {"allowed": true, "delay": FIRE_PLAYER_DELAY, "why": "连部失联，火力转接"}
		return {"allowed": false, "delay": 0.0, "why": "连级指挥中断"}
	if t - float(_fire_at.get(_fire_key(team, kind), -999.0)) < _fire_cd(kind):
		return {"allowed": false, "delay": 0.0, "why": "冷却中"}
	return {"allowed": true, "delay": 1.0, "why": ""}


## 申请侧前置预检：通道冷却中 / 该排刚被拒过 -> 压根不敲门，也不计 deny
## （以前每 2 秒重申一次，25 分钟刷出 1133 次无效 deny，全是这种空转）
func _fire_precheck(team: int, pi: int, kind: String) -> bool:
	if t - float(_fire_at.get(_fire_key(team, kind), -999.0)) < _fire_cd(kind):
		_diag["fire_skip"] += 1
		return false
	if float(_pl_req_at.get("%d_%d" % [team, pi], -999.0)) + PL_REQ_CD > t:
		_diag["fire_skip"] += 1
		return false
	return true


## 场上有没有哪怕一辆能开火的本方战车（不看距离，只判火力可用性）
func _any_gun_on_field(team: int) -> bool:
	for v in _veh_list():
		if not is_instance_valid(v) or not (v is Node3D):
			continue
		if int(_num_of(v, "team")) != team:
			continue
		if _gun_reach(v) > 0.0:
			return true
	return false


## 该排记 12 秒申请冷却：三个通道全落空后不再每轮重申都来刷
func _pl_req_cool(team: int, pi: int) -> void:
	_pl_req_at["%d_%d" % [team, pi]] = t


## 烟幕前置检查：原版 call_screen 只在（有非队长烟幕弹 && 距离10~200m）或迫击炮烟幕就绪时成功
func _squad_can_smoke(sq: Node, at: Vector3) -> bool:
	if not is_instance_valid(sq) or not sq.has_method("call_screen"):
		return false
	var pos := _node_pos(sq)
	if pos != Vector3.ZERO:
		var d := pos.distance_to(at)
		if d < 10.0 or d > 200.0:
			return false
	for m in _members_of(sq):
		if not is_instance_valid(m) or bool(_get(m, "dead")) or bool(_get(m, "downed")):
			continue
		if bool(_get(m, "is_leader")):
			continue
		if int(_num_of(m, "smokes")) > 0:
			return true
	# 无手抛烟幕弹时，允许每隔 40 秒试一次迫击炮烟幕（MortarSmoke.call_on），不再每帧刷 smoke_fail
	var sid := sq.get_instance_id()
	return t - float(_smoke_sq_fail.get(sid, -999.0)) >= 40.0


## ① 烟幕：排长要用烟必须先过连部，防止每个排各扔各的
func request_smoke(team: int, pi: int, sq: Node, at: Vector3) -> bool:
	if not _fire_precheck(team, pi, FIRE_SMOKE):
		return false
	if not _squad_can_smoke(sq, at):
		return false
	_diag["fire_req"] += 1
	var ok := bool(sq.call("call_screen", at))
	if ok:
		_fire_at[_fire_key(team, FIRE_SMOKE)] = t
		_diag["fire_ok"] += 1
		_diag["fire_smoke"] += 1
		_push_radio(team, "支援", "烟幕申请通过，掩护 %d排 推进" % (pi + 1), "fire")
	else:
		_smoke_sq_fail[sq.get_instance_id()] = t
		_diag["fire_deny"] += 1
		_diag["smoke_fail"] += 1       # call_screen 返回 false：没烟了/距离不对
		# 只退避烟幕通道本身，别把装甲/空袭也一起锁死
		_fire_at[_fire_key(team, FIRE_SMOKE)] = t
	return ok


## ② 装甲点名：找一辆能打到的本方载具，让它对目标点开火
func request_armour_fire(team: int, pi: int, at: Vector3) -> bool:
	if not _fire_precheck(team, pi, FIRE_ARMOUR):
		return false
	if not _any_gun_on_field(team):
		return false                      # 场上压根没火力车，不占 deny 名额
	var foe := _nearest_enemy(team, at)
	if foe == Vector3.ZERO:
		foe = at
	# 友军过近不直接拒批：落点沿「友军 -> 目标」向敌后推 12m，压敌方纵深
	var safe_at := _safe_armour_point(team, foe, ARMOUR_SAFE_SEP)
	var v := _best_gun(team, safe_at)
	_diag["fire_req"] += 1
	if v == null:
		_diag["fire_deny"] += 1
		# 射程内没车：装甲通道自己退避一个 CD，不牵连烟幕和空袭
		_fire_at[_fire_key(team, FIRE_ARMOUR)] = t
		_log_raw("[chain] armour deny team=%d pi=%d why=射程内没有能打到的车" % [team, pi])
		return false
	_fire_at[_fire_key(team, FIRE_ARMOUR)] = t
	_diag["fire_ok"] += 1
	_diag["fire_armour"] += 1
	var ok := _hull_engage(v, safe_at)
	_log_raw("[chain] armour team=%d pi=%d gun=%s ok=%s to=%.0f,%.0f shift=%.0f" % [
		team, pi, String(v.name), str(ok), safe_at.x, safe_at.z,
		safe_at.distance_to(foe)])
	return ok


## ③ 空袭：只走连部批准这一条路，批准后才调原版 call_airstrike
func request_fire_support(team: int, pi: int, at: Vector3) -> bool:
	if not _fire_precheck(team, pi, FIRE_AIR):
		return false
	if _game() == null or not _fire_available(team):
		return false                      # 没架次没炮兵，直接不敲门
	var foe := _nearest_enemy(team, at)
	if foe == Vector3.ZERO:
		return false
	_diag["fire_req"] += 1
	if _enemy_count(team, foe, 25.0) < FIRE_MIN_FOES:
		_diag["fire_deny"] += 1
		# 敌人太散不值得炸：空袭通道自己退避，别每 2 秒刷一次 near/deny
		_fire_at[_fire_key(team, FIRE_AIR)] = t
		return false
	var bucket: Variant = chains.get(team, {}).get("platoons", {}).get(pi, {}).get("squads", [])
	if bucket is Array and not (bucket as Array).is_empty():
		# 空袭杀伤半径大：友军进圈必须拒批，宁可让排硬顶
		if _centre_of(bucket as Array).distance_to(foe) < FIRE_MIN_SAFE:
			_diag["fire_near"] += 1
			_fire_at[_fire_key(team, FIRE_AIR)] = t
			return false
	var st := fire_status(team, FIRE_AIR)
	if not bool(st["allowed"]):
		_diag["fire_deny"] += 1
		_log_raw("[chain] fire deny team=%d pi=%d why=%s" % [team, pi, String(st["why"])])
		return false
	_fire_at[_fire_key(team, FIRE_AIR)] = t
	_diag["fire_ok"] += 1
	var air_ok := _do_airstrike(team, pi, foe)
	if air_ok:
		_push_radio(team, "支援", "火力支援已压向 %d排 前方目标" % (pi + 1), "fire")
	return air_ok


## 玩家强行申请空袭：中断中也允许，但延迟按 FIRE_PLAYER_DELAY 放大
func _best_gun(team: int, at: Vector3) -> Node:
	var best: Node = null
	var bd := INF
	for v in _veh_list():
		if not is_instance_valid(v) or not (v is Node3D):
			continue
		if int(_num_of(v, "team")) != team:
			continue
		# 只判火力可用性：死车 / 伪装 / 掉血 / 正在起火殉爆
		if bool(_get(v, "dead")) or bool(_get(v, "dressing")):
			continue
		if float(_num_f(v, "hp", 1.0)) <= 0.0:
			continue
		if float(_num_f(v, "_cook_left", 0.0)) > 0.0:
			continue
		# 有炮/机枪的都能点名：坦克、步战、火箭炮、装甲车、防雷车
		var reach := _gun_reach(v)
		if reach <= 0.0:
			continue
		# 乘员组还在不在（有 can_shoot 就照它，没有就兜底看活人）
		var cr: Variant = _get(v, "crew")
		if cr != null and is_instance_valid(cr as Object):
			if _can_call0(cr as Object, "can_shoot"):
				if not bool((cr as Object).call("can_shoot")):
					continue
		# can_attack 有的版本带参数，只在无参时才敢调
		if v.has_method("can_attack") and _arity_of(v, "can_attack") == 0:
			if not bool(v.call("can_attack")):
				continue
		var d := (v as Node3D).global_position.distance_to(at)
		if d > reach:
			continue
		if d < bd:
			bd = d
			best = v as Node
	if best != null:
		_diag["fire_gun"] += 1
	return best


## 车型 -> 有效射程。原生 weapon_range() 优先但按车型封顶
## （封顶是必须的：不封顶会点名几公里外的目标，车够不着白打，还容易被原版 AI 拉着跑）
func _gun_reach(v: Node) -> float:
	var is_bat := _can_call0(v, "is_battery") and bool(v.call("is_battery"))
	var is_tk := _can_call0(v, "is_tank") and bool(v.call("is_tank"))
	var is_ifv := _can_call0(v, "is_ifv") and bool(v.call("is_ifv"))
	var is_apc := (_can_call0(v, "is_apc") and bool(v.call("is_apc"))) \
		or (_can_call0(v, "is_mrap") and bool(v.call("is_mrap")))
	if not (is_bat or is_tk or is_ifv or is_apc):
		return 0.0
	var cap := REACH_LIGHT
	if is_bat:
		cap = REACH_BATTERY
	elif is_tk or is_ifv:
		cap = REACH_TANK
	if _can_call0(v, "weapon_range"):
		var wr := float(v.call("weapon_range"))
		if wr > 50.0:
			return minf(wr, cap)
	if _can_call0(v, "hull_reach"):
		var rr: Variant = v.call("hull_reach")
		if (rr is float or rr is int) and float(rr) > 50.0:
			return minf(float(rr), cap)
	return cap


## 脚本/类级方法签名缓存：每个脚本全对局只做一次 get_method_list()，彻底消除装甲火力检测时的 60~160ms 单帧卡顿尖峰
var _method_sig_cache: Dictionary = {}   # sid -> { mname: [total_args, required_args] }


func _method_sigs_of(o: Object) -> Dictionary:
	if o == null or not is_instance_valid(o):
		return {}
	var sc: Variant = o.get_script()
	var sid := str((sc as Object).get_instance_id()) if (sc is Object and is_instance_valid(sc as Object)) else o.get_class()
	if _method_sig_cache.has(sid):
		return _method_sig_cache[sid] as Dictionary
	var table: Dictionary = {}
	for m in o.get_method_list():
		if typeof(m) != TYPE_DICTIONARY:
			continue
		var d := m as Dictionary
		var nm := String(d.get("name", ""))
		if nm == "" or table.has(nm):
			continue
		var args_v: Variant = d.get("args", [])
		var defs_v: Variant = d.get("default_args", [])
		var argc := (args_v as Array).size() if args_v is Array else 0
		var defc := (defs_v as Array).size() if defs_v is Array else 0
		table[nm] = [argc, maxi(argc - defc, 0)]
	_method_sig_cache[sid] = table
	return table


## 能否无参调用：方法存在，且所有参数都有默认值（走 _method_sig_cache O(1) 查询）
func _can_call0(o: Object, mname: String) -> bool:
	if o == null or not is_instance_valid(o):
		return false
	if not o.has_method(mname):
		return false
	var sigs := _method_sigs_of(o)
	if not sigs.has(mname):
		return false
	var pair: Array = sigs[mname]
	return int(pair[1]) <= 0


## 带默认值的数值读取（载具的 _cook_left 之类字段可能压根不存在）
func _num_f(o: Variant, key: String, dflt: float) -> float:
	var r: Variant = _get(o, key)
	if r == null:
		return dflt
	return float(r)


## 查找指定坐标附近最适合装甲直瞄的敌方实体（优先敌载具，其次敌士兵）
func _nearest_enemy_target(team: int, at: Vector3, max_r: float = 48.0) -> Object:
	var g := _game()
	if g == null:
		return null
	var best_obj: Object = null
	var best_d2 := max_r * max_r
	for v in _veh_list():
		if not is_instance_valid(v) or not (v is Node3D):
			continue
		var vt := int(_num_of(v, "team"))
		if vt < 0 or vt == team:
			continue
		if bool(_get(v, "dead")) or bool(_get(v, "dressing")) or float(_num_f(v, "hp", 1.0)) <= 0.0:
			continue
		var d2 := (v as Node3D).global_position.distance_squared_to(at)
		if d2 < best_d2:
			best_d2 = d2
			best_obj = v
	if best_obj != null:
		return best_obj
	var arr: Variant = g.get("soldiers")
	if arr is Array:
		for u in (arr as Array):
			if not is_instance_valid(u) or not (u is Node3D):
				continue
			var ut := int(_num_of(u, "team"))
			if ut < 0 or ut == team:
				continue
			if bool(_get(u, "dead")) or bool(_get(u, "retired")) or bool(_get(u, "surrendered")) or bool(_get(u, "cuffed")):
				continue
			var d2s := (u as Node3D).global_position.distance_squared_to(at)
			if d2s < best_d2:
				best_d2 = d2s
				best_obj = u
	return best_obj


## 让载具对点/目标开火：对齐正式版 vehicle.gd（attack(who) 接实体目标，launcher.fire_mission(at, rad) 接坐标；不再误调 0 参 getter attack_point）
func _hull_engage(v: Node, at: Vector3) -> bool:
	if not is_instance_valid(v):
		return false
	var ln: Variant = _get(v, "launcher")
	if ln != null and is_instance_valid(ln as Object) and (ln as Object).has_method("fire_mission"):
		var lo := ln as Object
		if not (lo.has_method("refusal") and String(lo.call("refusal", at)) != ""):
			var rad := float(lo.call("min_sheaf")) if lo.has_method("min_sheaf") else 18.0
			if bool(lo.call("fire_mission", at, rad)):
				return true
	if v.has_method("attack") and _arity_of(v, "attack") >= 1:
		var tm := int(_num_of(v, "team"))
		var target_obj := _nearest_enemy_target(tm, at, 55.0)
		if target_obj != null and is_instance_valid(target_obj):
			if not v.has_method("can_attack") or _arity_of(v, "can_attack") != 1 or bool(v.call("can_attack", target_obj)):
				var ok_v: Variant = v.call("attack", target_obj)
				return true if ok_v == null else bool(ok_v)
	return false


func _arity_of(o: Object, mname: String) -> int:
	if o == null or not is_instance_valid(o) or not o.has_method(mname):
		return -1
	var sigs := _method_sigs_of(o)
	if not sigs.has(mname):
		return -1
	var pair: Array = sigs[mname]
	return int(pair[0])


## 离 at 最近的友军班位置（误伤间距判定用；没有班就退回载具/连部）
func _nearest_friendly_pos(team: int, at: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var bd := INF
	var pls: Dictionary = chains.get(team, {}).get("platoons", {})
	for pi in pls.keys():
		var sqs: Variant = (pls[pi] as Dictionary).get("squads", [])
		if not (sqs is Array):
			continue
		for sq in (sqs as Array):
			if not is_instance_valid(sq):
				continue
			var pos := _node_pos(sq as Node)
			if pos == Vector3.ZERO:
				continue
			var d := pos.distance_to(at)
			if d < bd:
				bd = d
				best = pos
	if best == Vector3.ZERO:
		var v := _near_veh(team, at, 400.0)
		if v != null and v is Node3D:
			return (v as Node3D).global_position
	return best


## 装甲直射遇友军过近：落点沿「友军 -> 目标」方向向敌后推 12m 压制纵深，不直接拒批
## （空袭另算：杀伤半径大，必须硬拒，走 request_fire_support 里的 near 分支）
func _safe_armour_point(team: int, at: Vector3, min_sep: float) -> Vector3:
	var near_f := _nearest_friendly_pos(team, at)
	if near_f == Vector3.ZERO:
		return at
	if near_f.distance_to(at) >= min_sep:
		return at
	var dir := at - near_f
	dir.y = 0.0
	if dir.length() < 0.5:
		# 目标点和友军几乎重合：沿本方纵深轴推一下，别原地炸自己人
		dir = Vector3(0.0, 0.0, -1.0 if team == 0 else (1.0 if team == 1 else 0.7))
	return at + dir.normalized() * ARMOUR_SHIFT


## 火力投送：优先走 command.gd 的炮击（_begin_fire_mission + _commit_fire_mission，
## 就是 UI 拖拽划射界的那两步）；没有炮兵时退回 game.call_airstrike
func _do_airstrike(team: int, pi: int, at: Vector3) -> bool:
	var ok := _do_battery_fire(team, at)
	if ok:
		_diag["fire_shot"] += 1
		_say_co_ev(team, "fire_ok", 2, {})
		return true
	var g := _game()
	if g == null or not g.has_method("call_airstrike"):
		return false
	if not _airstrikes_ready(team):
		_log_raw("[chain] fire deny team=%d pi=%d why=无架次且无炮兵" % [team, pi])
		return false
	var from := co_cp(team)
	if from == Vector3.ZERO or from.distance_to(at) < 30.0:
		var bucket: Variant = chains.get(team, {}).get("platoons", {}).get(pi, {}).get("squads", [])
		from = _centre_of(bucket as Array) if bucket is Array and not (bucket as Array).is_empty() else at - Vector3(0.0, 0.0, 120.0)
	var ok2: bool = bool(g.call("call_airstrike", team, from, at))
	if ok2:
		_diag["fire_shot"] += 1
		_say_co_ev(team, "fire_ok", 2, {})
	_log_raw("[chain] airstrike team=%d pi=%d ok=%s to=%.0f,%.0f" % [team, pi, str(ok2), at.x, at.z])
	return ok2


## ------------------------------------------------------- 呼救火力三通道降级链


## 排长报险时的降级链：AIR -> ARMOUR -> SMOKE
## 返回真正打出去的通道名（"air"/"armour"/"smoke"），全落空返回 ""
## 先批后喊：这里面没成功，外层就把 co_help 改成 co_deny，不让连长空口画饼
func _dispatch_distress_fire(team: int, pi: int, p: Dictionary) -> String:
	# 连部中断时闸口直接锁死
	if float((company.get(team, {}) as Dictionary).get("disrupt", 0.0)) > 0.0:
		return ""
	# 该排上一次三通道全落空 -> 12 秒内不再敲门
	if float(_pl_req_at.get("%d_%d" % [team, pi], -999.0)) + PL_REQ_CD > t:
		return ""
	var at := _distress_target(team, p)
	if at == Vector3.ZERO:
		return ""
	_diag["fire_req"] += 1
	if _try_fire_air(team, pi, at):
		_diag["fire_ok"] += 1
		_add_lineage_stat(team, pi, "fires", 1)
		return "air"
	if _try_fire_armour(team, pi, at):
		_diag["fire_ok"] += 1
		_diag["fire_armour"] += 1
		_add_lineage_stat(team, pi, "fires", 1)
		return "armour"
	if _try_fire_smoke(p, at, false):
		_diag["fire_ok"] += 1
		_diag["fire_smoke"] += 1
		_add_lineage_stat(team, pi, "fires", 1)
		return "smoke"
	_diag["fire_deny"] += 1
	_pl_req_cool(team, pi)
	return ""


## 打击坐标：优先打离突击/压制班最近的敌人，兜底用该排目标点
func _distress_target(team: int, p: Dictionary) -> Vector3:
	var roles: Dictionary = p.get("roles", {})
	var anchor := Vector3.ZERO
	for r in [Role.ASSAULT, Role.SUPPRESS]:
		var sq: Variant = roles.get(r)
		if is_instance_valid(sq) and _has_live(sq):
			var ap := _node_pos(sq as Node)
			if ap != Vector3.ZERO:
				anchor = ap
				break
	if anchor != Vector3.ZERO:
		var foe := _nearest_enemy(team, anchor)
		if foe != Vector3.ZERO and foe.distance_to(anchor) <= 220.0:
			return foe
	var tg: Variant = p.get("target", Vector3.ZERO)
	if tg == null:
		return Vector3.ZERO
	if typeof(tg) == TYPE_VECTOR3:
		return tg as Vector3
	return Vector3.ZERO


func _try_fire_air(team: int, pi: int, at: Vector3) -> bool:
	if t - float(_fire_at.get(_fire_key(team, FIRE_AIR), -999.0)) < _fire_cd(FIRE_AIR):
		return false
	if _game() == null or not _fire_available(team):
		return false
	# 空袭杀伤半径大：友军 28m 内硬拒，宁可让排硬顶
	var near_f := _nearest_friendly_pos(team, at)
	if near_f != Vector3.ZERO and near_f.distance_to(at) < AIR_SAFE_SEP:
		_diag["fire_near"] += 1
		return false
	if not _do_airstrike(team, pi, at):
		return false
	_fire_at[_fire_key(team, FIRE_AIR)] = t
	return true


func _try_fire_armour(team: int, pi: int, at: Vector3) -> bool:
	if t - float(_fire_at.get(_fire_key(team, FIRE_ARMOUR), -999.0)) < _fire_cd(FIRE_ARMOUR):
		return false
	if not _any_gun_on_field(team):
		return false
	# 友军过近不拒批：落点向敌后推 12m 压纵深
	var safe_at := _safe_armour_point(team, at, ARMOUR_SAFE_SEP)
	var gun := _best_gun(team, safe_at)
	if gun == null:
		return false
	var ok := _hull_engage(gun, safe_at)
	if ok:
		_fire_at[_fire_key(team, FIRE_ARMOUR)] = t
		_log_raw("[chain] distress armour team=%d pi=%d gun=%s to=%.0f,%.0f" % [
			team, pi, String(gun.name), safe_at.x, safe_at.z])
	return ok


## 按 烟雾班 -> 压制班 -> 突击班 -> 预备队 顺序找第一个能拉烟的活班
func _try_fire_smoke(p: Dictionary, at: Vector3, count_diag: bool = true) -> bool:
	var team := int(p.get("team", 0))
	if t - float(_fire_at.get(_fire_key(team, FIRE_SMOKE), -999.0)) < _fire_cd(FIRE_SMOKE):
		return false
	if count_diag:
		_diag["fire_req"] += 1
	var roles: Dictionary = p.get("roles", {})
	for r in [Role.SMOKE, Role.SUPPRESS, Role.ASSAULT, Role.RESERVE]:
		var sq: Variant = roles.get(r)
		if not is_instance_valid(sq) or not _has_live(sq):
			continue
		if not _squad_can_smoke(sq as Node, at):
			continue
		if bool((sq as Node).call("call_screen", at)):
			p["smoked"] = true
			_fire_at[_fire_key(team, FIRE_SMOKE)] = t
			if count_diag:
				_diag["fire_ok"] += 1
				_diag["fire_smoke"] += 1
			return true
		_smoke_sq_fail[(sq as Node).get_instance_id()] = t
	_diag["smoke_fail"] += 1
	return false


## 炮兵/迫击炮直接火力投送（不占用玩家 CommandLayer 选择与鼠标状态，支持红蓝双方）
func _do_battery_fire(team: int, at: Vector3) -> bool:
	var near_f := _nearest_friendly_pos(team, at)
	if near_f != Vector3.ZERO and near_f.distance_to(at) < AIR_SAFE_SEP:
		_diag["fire_near"] += 1
		return false
	for v in _veh_list():
		if not is_instance_valid(v) or not (v is Node3D):
			continue
		if int(_num_of(v, "team")) != team or bool(_get(v, "dead")) or bool(_get(v, "dressing")):
			continue
		if float(_num_f(v, "hp", 1.0)) <= 0.0:
			continue
		var ln: Variant = _get(v, "launcher")
		if ln == null or not is_instance_valid(ln as Object):
			continue
		var lobj := ln as Object
		if not lobj.has_method("fire_mission"):
			continue
		if lobj.has_method("refusal") and String(lobj.call("refusal", at)) != "":
			continue
		var rad := float(lobj.call("min_sheaf")) if lobj.has_method("min_sheaf") else 18.0
		if bool(lobj.call("fire_mission", at, rad)):
			_log_raw("[chain] battery fire team=%d veh=%s to=%.0f,%.0f rad=%.0f" % [
				team, String((v as Node).name), at.x, at.z, rad])
			return true
	# 无可用自行火炮/火箭炮时，尝试本方迫击炮班
	var seen_mt := {}
	for pl in chains.get(team, {}).get("platoons", {}).values():
		var sqs: Variant = (pl as Dictionary).get("squads", [])
		if not (sqs is Array):
			continue
		for sq in (sqs as Array):
			if not is_instance_valid(sq):
				continue
			for s in _members_of(sq as Node):
				var mt: Variant = _get(s, "mortar_team")
				if mt == null or not is_instance_valid(mt as Object):
					continue
				var mobj := mt as Object
				var mid := mobj.get_instance_id()
				if seen_mt.has(mid):
					continue
				seen_mt[mid] = true
				if int(_num_of(mobj, "team")) != team:
					continue
				if mobj.has_method("ready_to_fire") and not bool(mobj.call("ready_to_fire")):
					continue
				if mobj.has_method("refusal") and String(mobj.call("refusal", at)) != "":
					continue
				var m_rad := float(mobj.call("min_sheaf")) if mobj.has_method("min_sheaf") else 14.0
				if mobj.has_method("fire_mission") and bool(mobj.call("fire_mission", at, m_rad)):
					_log_raw("[chain] mortar fire team=%d to=%.0f,%.0f rad=%.0f" % [
						team, at.x, at.z, m_rad])
					return true
	return false


## 检查指定阵营是否仍有可用火力（己方炮兵/迫击炮或空袭架次）
func _any_battery_ready(team: int) -> bool:
	for v in _veh_list():
		if not is_instance_valid(v) or int(_num_of(v, "team")) != team:
			continue
		if bool(_get(v, "dead")) or bool(_get(v, "dressing")) or float(_num_f(v, "hp", 1.0)) <= 0.0:
			continue
		var ln: Variant = _get(v, "launcher")
		if ln != null and is_instance_valid(ln as Object) and (ln as Object).has_method("fire_mission"):
			if int(_num_of(ln, "rounds")) > 0:
				return true
	for pl in chains.get(team, {}).get("platoons", {}).values():
		var sqs: Variant = (pl as Dictionary).get("squads", [])
		if not (sqs is Array):
			continue
		for sq in (sqs as Array):
			if not is_instance_valid(sq):
				continue
			for s in _members_of(sq as Node):
				var mt: Variant = _get(s, "mortar_team")
				if mt == null or not is_instance_valid(mt as Object):
					continue
				var mobj := mt as Object
				if int(_num_of(mobj, "team")) == team and (not mobj.has_method("ready_to_fire") or bool(mobj.call("ready_to_fire"))):
					if int(_num_of(mobj, "rounds")) > 0:
						return true
	return false


## 有没有可投送的火力：本方炮兵/迫击炮或空袭架次
func _fire_available(team: int) -> bool:
	return _airstrikes_ready(team) or _any_battery_ready(team)


func _airstrikes_ready(team: int) -> bool:
	var g := _game()
	if g != null:
		if g.has_method("strikes_ready") and int(g.call("strikes_ready", team)) > 0:
			return true
		if g.has_method("free_strikes") and bool(g.call("free_strikes")):
			return true
	var net := _supply_net()
	if net != null and net.has_method("strikes_ready") and int(net.call("strikes_ready", team)) > 0:
		return true
	return false


func _contested(arr: Array, team: int, at: Vector3) -> bool:
	for f in arr:
		if int(f.get("t", -1)) != team:
			continue
		var pv: Variant = f.get("p", Vector3.ZERO)
		if not (pv is Vector3):
			continue
		if (pv as Vector3).distance_to(at) < 1.5 and bool(f.get("c", false)):
			return true
	return false


func _team_centre(team: int) -> Vector3:
	var all: Array = []
	var pls: Dictionary = chains.get(team, {}).get("platoons", {})
	for pi in pls.keys():
		var sqs: Variant = (pls[pi] as Dictionary).get("squads", [])
		if sqs is Array:
			all.append_array(sqs as Array)
	if all.is_empty():
		return Vector3.ZERO
	return _centre_of(all)


func _cp_clear(team: int, cp: Vector3, r: float) -> bool:
	if cp == Vector3.ZERO:
		return false
	return not _enemy_within(team, cp, r)


## 统一定位：士兵/载具直接用 global_position，班节点取成员中心
func _node_pos(n: Node) -> Vector3:
	if n == null or not is_instance_valid(n):
		return Vector3.ZERO
	if n is Node3D:
		return (n as Node3D).global_position
	return _centre_of(_members_of(n))


func _centre_of(bucket: Array) -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for sq in bucket:
		if not is_instance_valid(sq):
			continue
		if sq is Node3D:
			sum += (sq as Node3D).global_position
			n += 1
		elif sq is Node:
			for m in _live(_members_of(sq as Node)):
				if is_instance_valid(m) and m is Node3D:
					sum += (m as Node3D).global_position
					n += 1
	if n <= 0:
		return Vector3.ZERO
	return sum / float(n)


func _num_of(o: Variant, key: String) -> int:
	if o == null or not is_instance_valid(o as Object):
		return -1
	return int((o as Object).get(key))


func platoon_ids(team: int) -> Array:
	var pls: Dictionary = chains.get(team, {}).get("platoons", {})
	var out: Array = pls.keys()
	out.sort()
	return out


func platoon_squads(team: int, pi: int) -> Array:
	var pls: Dictionary = chains.get(team, {}).get("platoons", {})
	var d: Dictionary = pls.get(pi, {})
	var sqs: Variant = d.get("squads", [])
	return sqs if sqs is Array else []


func assign(squads: Array, target: Vector3, allow_player: bool = false) -> Dictionary:
	var pool: Array = []
	for sq in squads:
		if not is_instance_valid(sq) or not _has_live(sq):
			continue
		if not allow_player and _is_sq_player_locked(sq as Node):
			continue
		if int(sq.get("cmd")) == CMD_WITHDRAW:
			continue
		if _is_med_resting(sq as Node):
			continue                      # 正在医疗站休整的班不纳入本轮编组
		pool.append(sq)
	var out := {Role.SUPPRESS: null, Role.SMOKE: null, Role.ASSAULT: null, Role.RESERVE: null}
	if pool.is_empty():
		return out
	if pool.size() == 1:
		out[Role.ASSAULT] = pool[0]
		_note_roles(out)
		return out
	out[Role.SUPPRESS] = _pop(pool, func(sq: Node) -> float:
		var sc := float(_coh(sq)) * 0.4
		sc += float(_men_count(sq)) * 1.5
		sc += 12.0 if _supp_count(sq) > 0 else 0.0
		sc += _fire_weight(sq)          # 机枪/反坦克班优先去压制
		sc -= _dist(sq, target) * 0.02
		sc += _role_keep(sq, Role.SUPPRESS)
		return sc)
	out[Role.ASSAULT] = _pop(pool, func(sq: Node) -> float:
		var sc := float(_coh(sq)) * 0.6
		sc += float(_men_count(sq)) * 2.0
		sc -= _dist(sq, target) * 0.06
		# 医疗班不该第一波冲锋：每名医疗兵扣 15 分，留着在二线救人
		sc -= float(_medic_count(sq)) * MEDIC_ASSAULT_PENALTY
		sc += _role_keep(sq, Role.ASSAULT)
		return sc)
	if not pool.is_empty():
		out[Role.SMOKE] = _pop(pool, func(sq: Node) -> float:
			var sc := float(_coh(sq)) * 0.2
			sc += 6.0 if _screen_ready(sq) else 0.0
			# 医疗班倾向留二线：拉烟/预备比突击更合适
			sc += float(_medic_count(sq)) * MEDIC_SMOKE_BONUS
			sc += _role_keep(sq, Role.SMOKE)
			return sc)
	if not pool.is_empty():
		# 预备队优先给工兵班：进攻时跟在后头，拿下阵地第一时间前出修工事
		var eng_idx := -1
		for i in pool.size():
			if is_instance_valid(pool[i]) and _has_engineer(pool[i] as Node):
				eng_idx = i
				break
		out[Role.RESERVE] = pool[eng_idx] if eng_idx >= 0 else pool[0]
	_note_roles(out)
	return out


## 角色保持奖励：同岗 +8；刚换过岗的班再加一层粘性，避免两轮之间反复对调
func _role_keep(sq: Node, role: int) -> float:
	var sid := sq.get_instance_id()
	if int(_prev_role.get(sid, -1)) != role:
		return 0.0
	if t - float(_role_at.get(sid, -999.0)) < ROLE_SWITCH_MIN:
		return ROLE_KEEP * 2.5
	return ROLE_KEEP


## 记录本轮各班的角色，供下一轮保持奖励与诊断使用
func _note_roles(roles: Dictionary) -> void:
	for role in roles.keys():
		var sq: Variant = roles[role]
		if not is_instance_valid(sq):
			continue
		var sid := (sq as Node).get_instance_id()
		var prev := int(_prev_role.get(sid, -1))
		if prev != -1 and prev != int(role):
			_role_at[sid] = t
			_diag["role_swaps"] += 1
		_prev_role[sid] = int(role)


func _issue_roles(p: Dictionary, go: bool) -> void:
	var roles: Dictionary = p["roles"]
	var target: Vector3 = p["target"]
	var prof: Dictionary = p["profile"]
	var sup: Variant = roles[Role.SUPPRESS]
	var smk: Variant = roles[Role.SMOKE]
	var ass: Variant = roles[Role.ASSAULT]
	var res: Variant = roles[Role.RESERVE]
	# 发令前先看这班还有没有活人：长局里班被打光后角色槽还指着它，
	# 每 2 秒重申一次就成了白发给死人的命令（实测占 dead 拦截的大头）
	var ok_sup := _has_live(sup)
	var ok_smk := _has_live(smk)
	var ok_ass := _has_live(ass)
	var ok_res := _has_live(res)
	# 突击班打光时立刻从同排存活班递补突击职责，禁止整排等 56 秒 GO 超时才换人
	if not ok_ass:
		for prom_r in [Role.RESERVE, Role.SMOKE, Role.SUPPRESS]:
			var cand_p: Variant = roles.get(prom_r)
			if is_instance_valid(cand_p) and _has_live(cand_p):
				roles[prom_r] = null
				roles[Role.ASSAULT] = cand_p
				ass = cand_p
				ok_ass = true
				sup = roles[Role.SUPPRESS]
				smk = roles[Role.SMOKE]
				res = roles[Role.RESERVE]
				ok_sup = _has_live(sup)
				ok_smk = _has_live(smk)
				ok_res = _has_live(res)
				break
	# 只统计“槽里有人但已经打光”的情况；空槽（比如只有 2 个班时的拉烟/预备）不算
	if is_instance_valid(sup) and not ok_sup:
		_diag["dead_skip"] += 1
	if is_instance_valid(smk) and not ok_smk:
		_diag["dead_skip"] += 1
	if is_instance_valid(ass) and not ok_ass:
		_diag["dead_skip"] += 1
	if is_instance_valid(res) and not ok_res:
		_diag["dead_skip"] += 1
	var urgent_role := _is_behind(int(p["team"]), 10.0)
	if is_instance_valid(sup) and ok_sup and not _is_digging(p, sup as Node):
		var sup_n := sup as Node
		var behind_s := _is_behind(int(p["team"]), 5.0)
		var sup_pos := _node_pos(sup_n)
		var sup_lim := 36.0 if urgent_role else (55.0 if behind_s else 75.0)
		# 压制班离目标还远时先跟着推进，落后强抢且到点边时直接跟着进点
		if sup_pos != Vector3.ZERO and sup_pos.distance_to(target) > sup_lim:
			_write_delay(p, sup_n, CMD_MOVE, target, PRIO_PLATOON, -1)
		elif urgent_role and go and _post_owner_near(target, 28.0) != int(p["team"]) and _post_owner_near(target, 28.0) != -9:
			_write_delay(p, sup_n, CMD_CAPTURE, target, PRIO_PLATOON, -1)
		else:
			_write_delay(p, sup_n, CMD_SUPPRESS, target, PRIO_PLATOON, 2)
	if is_instance_valid(smk) and ok_smk and not _is_digging(p, smk as Node):
		var smk_n := smk as Node
		if not bool(p.get("smoke_tried", false)):
			p["smoke_tried"] = true
			var ok := request_smoke(int(p["team"]), int(p["pi"]), smk_n, target)
			if not ok and is_instance_valid(sup) and ok_sup:
				ok = request_smoke(int(p["team"]), int(p["pi"]), sup as Node, target)
			p["smoked"] = true
		var smk_pos := _node_pos(smk_n)
		if urgent_role and go:
			if smk_pos != Vector3.ZERO:
				var sd := smk_pos.distance_to(target)
				_write_delay(p, smk_n, CMD_CAPTURE if sd <= CAPTURE_RELAY_URGENT_R else CMD_MOVE, target, PRIO_PLATOON, -1)
		else:
			var smk_anchor := target
			if is_instance_valid(ass) and ok_ass:
				var ap_s := _node_pos(ass as Node)
				if ap_s != Vector3.ZERO:
					smk_anchor = ap_s.lerp(target, 0.35)
			var sd2 := smk_pos.distance_to(smk_anchor) if smk_pos != Vector3.ZERO else 999.0
			var smk_lim := 38.0 if go else 50.0
			if sd2 > smk_lim:
				_write_delay(p, smk_n, CMD_MOVE, smk_anchor, PRIO_PLATOON, -1)
			elif go and smk_pos != Vector3.ZERO and smk_pos.distance_to(target) <= CAPTURE_RELAY_R and bool(p.get("capturing", false)):
				_write_delay(p, smk_n, CMD_CAPTURE, target, PRIO_PLATOON, -1)
			elif go:
				_write_delay(p, smk_n, CMD_SUPPRESS, target, PRIO_PLATOON, 2)
	if is_instance_valid(ass) and ok_ass and not _is_digging(p, ass as Node):
		var behind := _is_behind(int(p["team"]), 5.0)
		var an := ass as Node
		# 清掉"原地驻守/找掩体"状态：原版不管领先落后都会趴下来不出来
		an.set("standing", false)
		an.set("standing_until", 0.0)
		an.set("_pushed", true)
		if go:
			var side: float = float(an.get("flank_side"))
			var play := PLAY_SMOKE
			# 纪律型排长偏好侧翼包抄，猛将偏好正面
			if float(prof["discipline"]) >= 0.6:
				play = PLAY_FLANK_L if side <= 0.0 else PLAY_FLANK_R
			var cmd := CMD_ASSAULT
			if play == PLAY_FLANK_L:
				cmd = CMD_FLANK_L
			elif play == PLAY_FLANK_R:
				cmd = CMD_FLANK_R
			# 远距离先纯移动，贴近据点直接切 CMD_CAPTURE 避免 ASSAULT 9 秒超时变 HOLD 卡死在圈外
			var acen0 := _node_pos(an)
			var host_near := _nearest_hostile_post(int(p["team"]), acen0, 90.0) if acen0 != Vector3.ZERO else Vector3.ZERO
			if acen0 != Vector3.ZERO:
				var ad0 := acen0.distance_to(target)
				if host_near != Vector3.ZERO and acen0.distance_to(host_near) <= CAPTURE_RELAY_R and host_near.distance_to(target) <= 55.0:
					cmd = CMD_CAPTURE
					play = -1
				elif ad0 > 45.0:
					cmd = CMD_MOVE
					play = -1
			# 落后方抢点：70m 外提前切 CMD_CAPTURE(7)，更远走 CMD_MOVE 强行前推
			if behind:
				var acen := _node_pos(an)
				var ad := -1.0
				if acen != Vector3.ZERO:
					ad = acen.distance_to(target)
				if ad >= 0.0 and ad <= CAPTURE_RELAY_URGENT_R:
					cmd = CMD_CAPTURE
				else:
					cmd = CMD_MOVE
				play = -1
			# 已切入占点：重申不能把命令改回 ASSAULT/FLANK，否则刚踩到圈边又被拉出去
			if bool(p.get("capturing", false)):
				cmd = CMD_CAPTURE
				play = -1
			_write_delay(p, an, cmd, target, PRIO_PLATOON, 1, play)
		else:
			# PREP 阶段一律往目标压；若已进接力圈直接切 CMD_CAPTURE，禁止把已占点改回 CMD_MOVE
			var ac_prep := _node_pos(an)
			var pre_rel := CAPTURE_RELAY_URGENT_R if behind else CAPTURE_RELAY_R
			var near_pre := _nearest_hostile_post(int(p["team"]), ac_prep, pre_rel) if ac_prep != Vector3.ZERO else Vector3.ZERO
			if bool(p.get("capturing", false)) or near_pre != Vector3.ZERO:
				_write(p, an, CMD_CAPTURE, near_pre if near_pre != Vector3.ZERO else target)
			else:
				_write(p, an, CMD_MOVE, target)
	if is_instance_valid(res) and ok_res and not _is_digging(p, res as Node):
		var res_n := res as Node
		var res_pos := _node_pos(res_n)
		var behind_r := _is_behind(int(p["team"]), 5.0)
		if urgent_role and go:
			var rd := res_pos.distance_to(target) if res_pos != Vector3.ZERO else 999.0
			_write_delay(p, res_n, CMD_CAPTURE if rd <= CAPTURE_RELAY_URGENT_R else CMD_MOVE, target, PRIO_PLATOON, -1)
		else:
			var follow_lim := 32.0 if behind_r else 48.0
			var anchor := target
			var ass_near_tgt := true
			if is_instance_valid(ass) and ok_ass:
				var ap := _node_pos(ass as Node)
				if ap != Vector3.ZERO and res_pos != Vector3.ZERO:
					ass_near_tgt = ap.distance_to(target) <= 85.0
					anchor = target if (behind_r or not ass_near_tgt) else ap.lerp(target, 0.3)
			if res_pos != Vector3.ZERO and res_pos.distance_to(anchor) > follow_lim:
				# 预备队不蹲出生点：前线拉走或仍在远处开进时立刻跟进，禁止开局蹲原地
				_write_delay(p, res_n, CMD_MOVE, anchor, PRIO_PLATOON, -1)
			elif ass_near_tgt:
				var rp: Vector3 = p.get("rally", target)
				if rp.distance_to(target) > follow_lim:
					rp = anchor
				_write_delay(p, res_n, CMD_HOLD, rp)


func _tick_platoons(delta: float) -> void:
	if t >= _fe_tick_at:
		_fe_tick_at = t + 0.5
		var fm_t := _fort_mgr()
		if fm_t != null:
			fm_t.call("tick_field_entrench")
		var om_t := orders_mgr()
		if om_t != null:
			om_t.call("tick", t)
	for key in platoons.keys():
		var p: Dictionary = platoons[key]
		var ph := String(p["phase"])
		if ph == "INTERRUPT":
			p["timer"] = float(p["timer"]) - delta
			p["tac_state"] = PlatoonTacticalState.SUPPRESSED if _platoon_is_pinned(p) else PlatoonTacticalState.NORMAL
			# 落后方被打断也不能停：指挥层一乱就原地 10 秒，等于白送
			if _is_behind(int(p["team"]), 5.0) and t >= float(p.get("int_rep_at", 0.0)):
				p["int_rep_at"] = t + 2.0
				_issue_roles(p, true)
			if float(p["timer"]) <= 0.0:
				_set_phase(p, "IDLE")   # 交回自动指挥重新评估（HOLD 会让该排永久停摆）
				_say_p(p, "comm_back", 1)
		elif ph == "PREP":
			p["elapsed"] = float(p["elapsed"]) + delta
			p["tac_state"] = PlatoonTacticalState.ADVANCING
			p["rep_at"] = float(p["rep_at"]) - delta
			if _is_behind(int(p["team"]), 5.0):
				_check_capture_relay(p)
			if t >= _sync_at:
				_sync_hijacked_squads()
			if float(p["rep_at"]) <= 0.0:
				p["rep_at"] = float(p.get("rep_gap", REP_FAST))
				_issue_roles(p, false)
			# 压制判定要扫敌人，原版过载时很贵：0.4 秒一次就够，没必要每帧问
			if not bool(p["pressed"]) and t >= float(p.get("pressed_at", 0.0)):
				p["pressed_at"] = t + 0.4
				var _pt_pr := Time.get_ticks_usec()
				var pr := _pressed(p)
				_prof_end("p_pressed", _pt_pr)
				if pr:
					p["pressed"] = true
			var no_smoke := not is_instance_valid(p["roles"].get(Role.SMOKE))
			var ready := bool(p["pressed"]) and (bool(p["smoked"]) or no_smoke)
			# 过了大半个窗口还没形成压制 -> 排长催一次
			if not bool(p.get("stalled", false)) \
					and float(p["elapsed"]) >= float(p["prep_max"]) * 0.7 \
					and not bool(p["pressed"]):
				p["stalled"] = true      # 说没说都置位，避免每帧重试把日志刷满
				_say_p(p, "prep_stall", 0)
				# 压制打不出来：让排长向连部申请一次火力（连部闸门 + 45s 冷却）
				if not bool(p.get("fire_asked", false)):
					p["fire_asked"] = true
					# 先叫就近的坦克/步战/火箭炮点名，不行再要空袭
					if not request_armour_fire(int(p["team"]), int(p["pi"]), p["target"]):
						request_fire_support(int(p["team"]), int(p["pi"]), p["target"])
			if float(p["elapsed"]) >= float(p["prep_min"]) and ready:
				_go(p)
			elif _is_behind(int(p["team"]), 5.0) and float(p["elapsed"]) >= 2.0:
				_go(p, true)
			elif float(p["elapsed"]) >= float(p["prep_max"]):
				# 禁掉"PREP 超时取消进攻"：无论领先落后一律强冲
				_say_p(p, "go_force", 1)
				_go(p, true)

		elif ph == "GO":
			p["go_timer"] = float(p.get("go_timer", 18.0)) - delta
			# 过半提醒，让推进段也有声音
			if not bool(p.get("half_said", false)) and float(p["go_timer"]) <= 9.0:
				p["half_said"] = true
				_say_p(p, "push_half", 0)
			if t >= _sync_at:
				_sync_hijacked_squads()
			p["rep_at"] = float(p["rep_at"]) - delta
			if float(p["rep_at"]) <= 0.0:
				p["rep_at"] = float(p.get("rep_gap", REP_FAST))
				# 摸到据点就切 CMD_CAPTURE，必须先于 _issue_roles 判定
				var _pt_rl := Time.get_ticks_usec()
				_check_capture_relay(p)
				_prof_end("p_relay", _pt_rl)
				_dig_in_on_point(p)
				# 突击班压到 40m：二线打压制与拉烟掩护（战壕挖掘全面交给原版单兵 AI）
				if not bool(p.get("cover_adv", false)):
					var av0: Variant = p["roles"].get(Role.ASSAULT)
					if is_instance_valid(av0) and _has_live(av0):
						var acx := _node_pos(av0 as Node)
						var tcx: Vector3 = p["target"]
						if acx != Vector3.ZERO and tcx != Vector3.ZERO and acx.distance_to(tcx) < 40.0:
							p["cover_adv"] = true
							_cover_push(p, tcx)
				var _pt_is := Time.get_ticks_usec()
				_issue_roles(p, true)
				_prof_end("p_issue", _pt_is)
				if _check_stop(p):
					_set_phase(p, "IDLE")
					_maybe_swap(p, false)
					continue
				var _pt_rf := Time.get_ticks_usec()
				_check_relief(p)
				_prof_end("p_relief", _pt_rf)
				_say_pinned(p)
				_say_loss(p)
				var _pt_cv := Time.get_ticks_usec()
				_cover_downed(p)
				_prof_end("p_cover", _pt_cv)
				_update_go_tactical_state(p)
				# 占领判定扫敌人+据点，跟重申同频（2 秒）即可
				var _pt_hd := Time.get_ticks_usec()
				var held := _check_hold(p)
				_prof_end("p_hold", _pt_hd)
				if held:
					# _enter_hold 已把 phase 切成 HOLD，这里不能再写回 IDLE
					_maybe_swap(p, false)
			elif float(p["go_timer"]) <= 0.0:
				_set_phase(p, "IDLE")
				_maybe_swap(p)
		elif ph == "HOLD":
			# 占领巩固期：依托 fortification_mgr 推进据点工事，已 HOLD/digging 班不打断
			p["hold_timer"] = float(p.get("hold_timer", 0.0)) - delta
			p["hold_rep_at"] = float(p.get("hold_rep_at", HOLD_REP_GAP)) - delta
			var h_center: Vector3 = p.get("hold_center", p.get("target", Vector3.ZERO))
			var fm_h := _fort_mgr()
			if float(p["hold_rep_at"]) <= 0.0:
				p["hold_rep_at"] = HOLD_REP_GAP
				if h_center != Vector3.ZERO and fm_h != null:
					fm_h.call("fortify_captured_point", p, h_center, true)
					fm_h.call("assign_point_diggers", p, h_center)
				var roles_h: Dictionary = p.get("roles", {})
				for r in roles_h.keys():
					var sq: Variant = roles_h[r]
					if not is_instance_valid(sq) or not _has_live(sq):
						continue
					var sn := sq as Node
					if int(sn.get("cmd")) == CMD_HOLD or _is_squad_digging(sn):
						continue
					var here := _node_pos(sn)
					if here == Vector3.ZERO or (h_center != Vector3.ZERO and here.distance_to(h_center) > DIG_IN_RADIUS * 2.0):
						here = h_center
					_commit_squad_command(_make_order(
						p, sn, CMD_HOLD, here, PRIO_PLATOON, 2, -1, 6.0))
			if float(p["hold_timer"]) <= 0.0:
				var tm_h := int(p["team"])
				var om_h := orders_mgr()
				if om_h != null and bool(om_h.call("is_platoon_defending_order", tm_h, int(p["pi"]))):
					p["hold_timer"] = 20.0
					continue
				var has_dig := fm_h != null and bool(fm_h.call("has_squad_digging_platoon", p))
				var open_w: Variant = fm_h.call("nearest_open_work", tm_h, h_center, 28.0) if (fm_h != null and h_center != Vector3.ZERO) else Vector3.INF
				if not _is_behind(tm_h) and h_center != Vector3.ZERO \
						and not _enemy_within(tm_h, h_center, 25.0) \
						and not bool(p.get("fort_ext_done", false)) \
						and has_dig and (open_w is Vector3 and (open_w as Vector3) != Vector3.INF):
					p["hold_timer"] = 14.0
					p["fort_ext_done"] = true
				else:
					p["fort_ext_done"] = false
					if fm_h != null:
						fm_h.call("clear_platoon_build_orders", p)
					_set_phase(p, "IDLE")


func _go(p: Dictionary, force: bool = false) -> void:
	_set_phase(p, "GO")
	# 落后方与正常推进均给足跨地图行军与接敌时间，防止 18 秒就中断重置导致进不了点也测不出受阻
	p["go_timer"] = 56.0 if _is_behind(int(p["team"]), 5.0) else 36.0
	p["stalled"] = false
	p["tac_state"] = PlatoonTacticalState.ADVANCING
	p["prog_t"] = t
	p["stall_hits"] = 0
	p["fe_tried_at"] = -999.0
	p["rep_at"] = float(p.get("rep_gap", REP_FAST))
	var ass: Variant = p["roles"].get(Role.ASSAULT)
	var tgt0: Vector3 = p.get("target", Vector3.ZERO)
	var ap0 := _node_pos(ass as Node) if is_instance_valid(ass) else Vector3.ZERO
	p["prog_dist"] = ap0.distance_to(tgt0) if (ap0 != Vector3.ZERO and tgt0 != Vector3.ZERO) else 9999.0
	p["start_men"] = _live(_members_of(ass as Node)).size() if is_instance_valid(ass) else 0
	p["start_coh"] = _coh(ass as Node) if is_instance_valid(ass) else 0
	_issue_roles(p, true)
	# 强行放行已在调用处说过 go_force，这里不再重复
	if not force:
		var prof: Dictionary = p["profile"]
		var ev := "go"
		var ctx := {}
		if is_instance_valid(ass) and float(prof["discipline"]) >= 0.6:
			ev = "go_flank"
			var side := float((ass as Node).get("flank_side"))
			ctx = {"dir": "左" if side <= 0.0 else "右"}
		_say_p(p, ev, 1, ctx)
		var g_pt := _point_of(tgt0)
		var g_tm := int(p["team"])
		var g_pi := int(p["pi"])
		var g_main := is_main_effort(g_tm,g_pi)
		_push_radio(g_tm, formation_pi_label(g_tm,g_pi),
			"%s，向 %s 推进" % ["接收主攻命令" if g_main else "协同出发", g_pt if g_pt != "" else "前沿目标"],
			"atk" if g_main else "info")
	_add_lineage_stat(int(p["team"]), int(p["pi"]), "pushes", 1)


## 某班被敌方火力钉住 -> 排长喊一句换位置
func _say_pinned(p: Dictionary) -> void:
	if t - float(p.get("pin_at", -999.0)) < 8.0:
		return
	var roles: Dictionary = p["roles"]
	for r in roles.keys():
		var sq: Variant = roles[r]
		if not is_instance_valid(sq):
			continue
		var pin: Variant = (sq as Node).get("enemy_pinned")
		var n := 0
		if pin is Array:
			n = (pin as Array).size()
		elif pin is Dictionary:
			n = (pin as Dictionary).size()
		if n <= 0:
			continue
		# 先尝试走「报险 -> 连长批复」会话，45 秒内只报一次
		var pkey := "%d_%d" % [int(p["team"]), int(p["pi"])]
		if t - float(_distress_at.get(pkey, -999.0)) > 45.0:
			_distress_at[pkey] = t
			if _conv_start(int(p["team"]), int(p["pi"]), "distress"):
				p["pin_at"] = t
				return
		# 说出去才记冷却，否则下次检查还能再说
		if _say_p(p, "pinned", 0):
			p["pin_at"] = t
		return


## 减员 15%~50% 之间报一次；超过 25% 走「报险 + 连长批复」会话
func _say_loss(p: Dictionary) -> void:
	if bool(p.get("loss_said", false)):
		return
	var lost := _lost_ratio(p)
	if lost < 0.15 or lost >= 0.5:
		return
	var ass: Variant = p["roles"].get(Role.ASSAULT)
	if not is_instance_valid(ass):
		return
	var start := maxi(int(p.get("start_men", 0)), 1)
	var men := _live(_members_of(ass as Node)).size()
	if men <= 0:
		return
	# 损失过重：让排长正式报险，连长当场批复
	if lost >= 0.25 and _conv_start(int(p["team"]), int(p["pi"]), "distress"):
		p["loss_said"] = true
		return
	# 说出去才记「已报」，被会话抑制时下一轮还能补说
	if _say_p(p, "loss_report", 1, {"n": maxi(start - men, 1)}):
		p["loss_said"] = true


func _pressed(p: Dictionary) -> bool:
	var sup: Variant = p["roles"].get(Role.SUPPRESS)
	if not is_instance_valid(sup):
		return false
	return _supp_count(sup as Node) > 0


## 突击班崩了就止损；猛将且还有预备队时交给 _check_relief 打二次突击
func _check_stop(p: Dictionary) -> bool:
	if bool(_ls_on.get(int(p["team"]), false)):
		return false        # 背水一战：没有撤退这个选项
	if not _is_broken(p):
		return false
	# 落后时死战不退：这时候撤退等于直接放弃这个点
	if _is_behind(int(p["team"]), 5.0):
		return false
	var ass: Variant = p["roles"].get(Role.ASSAULT)
	var prof: Dictionary = p["profile"]
	if float(prof["aggression"]) >= 0.6 and is_instance_valid(p["roles"].get(Role.RESERVE)):
		# 猛将不肯止损：让排长当场报险、连长压回去，形成一次真实争执
		var dk := "%d_%d" % [int(p["team"]), int(p["pi"])]
		if t - float(_distress_at.get(dk, -999.0)) > 45.0:
			_distress_at[dk] = t
			_conv_start(int(p["team"]), int(p["pi"]), "distress")
		return false
	var lost := _lost_ratio(p)
	var at := _node_pos(ass as Node)
	p["tac_state"] = PlatoonTacticalState.RETREATING
	var fm_s := _fort_mgr()
	if fm_s != null:
		fm_s.call("clear_platoon_build_orders", p)
	_write(p, ass as Node, CMD_WITHDRAW, at, PRIO_PLATOON)
	# 突击班已经撤了，别再叠一次"送医疗站"，那会把整个排抽空
	print("[chain] stop team=%d pi=%d lost=%.2f" % [int(p["team"]), int(p["pi"]), lost])
	if lost >= 0.3:
		_say_p(p, "stop_loss_heavy", 2)
	else:
		_say_p(p, "stop_loss_stall", 2)
	return true


func _lost_ratio(p: Dictionary) -> float:
	var ass: Variant = p["roles"].get(Role.ASSAULT)
	if not is_instance_valid(ass):
		return 0.0
	var men := _live(_members_of(ass as Node)).size()
	var start := maxi(int(p.get("start_men", men)), 1)
	return 1.0 - float(men) / float(start)


## 只认真实减员、原版自行撤退、凝聚力相对下滑；开局 cohesion 恒 0，不能用绝对值
func _is_broken(p: Dictionary) -> bool:
	var ass: Variant = p["roles"].get(Role.ASSAULT)
	if not is_instance_valid(ass):
		return false
	var an := ass as Node
	# 读不到成员（类型不匹配/空数组）时不判崩，避免空数据误报伤亡
	if _live(_members_of(an)).size() <= 0:
		return false
	var lim := float(_group_style(int(p["team"]),int(p["pi"]))["stop_loss"])
	# 突击班已咬住据点 45m 内 -> 提高止损容忍度，避免刚摸圈边就撤回重生
	var tgt: Vector3 = p.get("target", Vector3.ZERO)
	var ap := _node_pos(an)
	if tgt != Vector3.ZERO and ap != Vector3.ZERO and ap.distance_to(tgt) <= 45.0:
		lim = clampf(lim + 0.18, 0.5, 0.85)
	if _lost_ratio(p) >= lim:
		return true
	if int(an.get("cmd")) == CMD_WITHDRAW:
		return true
	var coh0 := int(p.get("start_coh", 0))
	if coh0 > 10:
		var now := _coh(an)
		if now < int(float(coh0) * 0.5):
			return true
	return false


## 离 pos 最近的、不属于本方的据点（flag != team，中立 -1 也算可占）
## 复用 _posts() 的 10 秒缓存，不再另建一套扫描
## 据点归属真值：capture_post.flag 是 town_flag.gd 节点，归属在它的 team 字段上
## 探针实测（v0.1.212）：town_flag 有 team / want_team / height / want_height
## 读不到返回 -2（保守不碰），中立是 -1
func _post_team(po: Node) -> int:
	var fl: Variant = po.get("flag")
	if fl == null or not is_instance_valid(fl as Object):
		return -2
	var fv: Variant = (fl as Object).get("team")
	if fv == null:
		return -2
	return int(fv)


## 读条中的目标归属（want_team）：跟 team 不同说明正在被占领
func _cap_diag_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("  capchain:")
	for v in _post_views():
		var pp: Vector3 = v["pos"]
		out.append("    post %s team=%d reach=%.1f pos=%.0f,%.0f" % [
			String(v["label"]), int(v["team"]), float(v["reach"]), pp.x, pp.z])
	for key in platoons.keys():
		var p: Dictionary = platoons[key]
		var team := int(p.get("team", 0))
		var pi := int(p.get("pi", 0))
		var ass: Variant = (p.get("roles", {}) as Dictionary).get(Role.ASSAULT)
		var apos := Vector3.ZERO
		var ok_ass := false
		if is_instance_valid(ass) and _has_live(ass as Node):
			apos = _node_pos(ass as Node)
			ok_ass = apos != Vector3.ZERO
		var tgt: Vector3 = p.get("target", Vector3.ZERO)
		var hp := _nearest_hostile_post(team, apos, 260.0) if ok_ass else Vector3.ZERO
		var d_ass := -1.0
		var d_tgt := -1.0
		if hp != Vector3.ZERO:
			d_ass = apos.distance_to(hp)
			d_tgt = tgt.distance_to(hp)
		out.append("    team=%d %d排 ph=%s ass=%s d_ass=%.0f d_tgt=%.0f cap=%s tgt=%.0f,%.0f" % [
			team, pi + 1, String(p.get("phase", "?")), str(ok_ass),
			d_ass, d_tgt, str(p.get("capturing", false)), tgt.x, tgt.z])
	return out


## 场上据点视图：只认 capture_post 节点
## HUD 推来的 _post 是 fob.gd / outpost_block.gd（哨卡、路障、兵站入口），不是占点目标，
## 混进来会让 CMD_CAPTURE 指向一个根本不能踩旗的地方 —— 所以那条来源不参与占点判定
## team 字段：-2 = 归属读不到（保守不碰），-1 = 中立，其余为占领方
func _post_views() -> Array:
	var out: Array = []
	for po in _posts():
		if not is_instance_valid(po) or not (po is Node3D):
			continue
		out.append({
			"pos": (po as Node3D).global_position,
			"team": _post_team(po as Node),
			"dead": false,
			"reach": float(_num_f(po, "_reach", 7.2)),
			"label": String(po.name),
		})
	return out


## 找离 pos 最近的非己方据点，找不到返回 Vector3.ZERO
func _nearest_hostile_post(team: int, pos: Vector3, max_r: float) -> Vector3:
	var best := Vector3.ZERO
	var bd := max_r
	for v in _post_views():
		if bool(v["dead"]):
			continue
		var tm := int(v["team"])
		if tm == team or tm == -2:
			continue                      # 己方的 / 归属读不到的都不碰
		var pp: Vector3 = v["pos"]
		var d := pp.distance_to(pos)
		if d < bd:
			bd = d
			best = pp
	return best


## pos 附近 r 米内据点的占领方；附近没有据点返回 -9
func _post_owner_near(pos: Vector3, r: float) -> int:
	var best := -9
	var bd := r
	for v in _post_views():
		if bool(v["dead"]):
			continue
		var pp: Vector3 = v["pos"]
		var d := pp.distance_to(pos)
		if d < bd:
			bd = d
			best = int(v["team"])
	return best


## 距 pos 最近的据点节点（用来判定"这一轮目标到底是不是据点"）
func _check_capture_relay(p: Dictionary) -> bool:
	var roles: Dictionary = p.get("roles", {})
	var team := int(p["team"])
	var urgent := _is_behind(team)
	var relay_r := CAPTURE_RELAY_URGENT_R if urgent else CAPTURE_RELAY_R
	var role_order := [Role.ASSAULT, Role.RESERVE, Role.SUPPRESS, Role.SMOKE] if urgent else [Role.ASSAULT, Role.RESERVE]
	var ass: Variant = roles.get(Role.ASSAULT)
	var ass_live := is_instance_valid(ass) and _has_live(ass)
	var cap_sq: Node = null
	var post_pos := Vector3.ZERO
	var best_d := relay_r
	for r in role_order:
		var cand: Variant = roles.get(r)
		if not is_instance_valid(cand) or not _has_live(cand):
			continue
		var cpos := _node_pos(cand as Node)
		if cpos == Vector3.ZERO:
			continue
		var np := _nearest_hostile_post(team, cpos, best_d)
		if np != Vector3.ZERO:
			var d := cpos.distance_to(np)
			if d < best_d:
				best_d = d
				post_pos = np
				cap_sq = cand as Node
	if cap_sq == null or post_pos == Vector3.ZERO:
		# 诊断：突击班离最近敌据点还有多远、当前 cmd 是什么（30 秒一次/排）
		if ass_live and t - float(p.get("cap_far_at", -999.0)) > 30.0:
			p["cap_far_at"] = t
			var apos := _node_pos(ass as Node)
			var far := _nearest_hostile_post(team, apos, 9999.0) if apos != Vector3.ZERO else Vector3.ZERO
			var dd := apos.distance_to(far) if (apos != Vector3.ZERO and far != Vector3.ZERO) else -1.0
			_log_raw("CAP far team=%d pi=%d d=%.0f cmd=%d relay_r=%.0f" % [
				team, int(p["pi"]) + 1, dd, int((ass as Node).get("cmd")), relay_r])
		return false
	# 落后抢点态：面前 70m 内只要有非己方据点就直接进圈夺旗，不再因原定目标更远而拒止（CAP dev）
	var tgt: Vector3 = p.get("target", Vector3.ZERO)
	var max_dev := 95.0 if urgent else 55.0
	if not urgent and tgt != Vector3.ZERO and post_pos.distance_to(tgt) > max_dev:
		if t - float(p.get("cap_dev_at", -999.0)) > 30.0:
			p["cap_dev_at"] = t
			_log_raw("CAP dev team=%d pi=%d d=%.0f dev=%.0f max=%.0f" % [
				team, int(p["pi"]) + 1, best_d,
				post_pos.distance_to(tgt), max_dev])
		return false
	p["capturing"] = true
	p["target"] = post_pos
	var cur_at_v: Variant = cap_sq.get("cmd_at")
	var cur_at_bad := not (cur_at_v is Vector3) or (cur_at_v as Vector3).distance_to(post_pos) > 6.0
	var cur_firm := bool(_get(_get(cap_sq, "drill"), "firm"))
	if int(cap_sq.get("cmd")) != CMD_CAPTURE or cur_at_bad or cur_firm:
		_commit_squad_command(_make_order(
			p, cap_sq, CMD_CAPTURE, post_pos, PRIO_PLATOON, 1, -1, 6.0))
		_log_raw("CAP relay team=%d %d排%s -> 切 CMD_CAPTURE" % [
			team, int(p["pi"]) + 1, " [紧急]" if urgent else ""])
	return true


## 进入占领巩固期：面朝敌方的扇形展开 + CMD_HOLD(LINE)，给原版 AI 留挖壕时间
const DIG_IN_RADIUS := 15.0   # 原版 11m 内判"已到位"会撤命令+自由发挥，必须提前 15m 钉 HOLD


const DIG_INNER_SKIP := 12.0 # 据点内圈免强留挖掘（直接依托原生沙袋作战）
const DIG_OUTER_MAX := 18.0  # 允许单班外环原地 CMD_HOLD 触发原版挖壕的半径


func _fort_mgr() -> RefCounted:
	if _fort_mgr_ref != null:
		return _fort_mgr_ref
	if ResourceLoader.exists("res://Defilade-spectator/fortification_mgr.gd"):
		var sc := load("res://Defilade-spectator/fortification_mgr.gd") as Script
		if sc != null and sc.can_instantiate():
			var ins: Variant = sc.new()
			if ins is RefCounted:
				_fort_mgr_ref = ins as RefCounted
				_fort_mgr_ref.call("setup", self)
	return _fort_mgr_ref


func orders_mgr() -> RefCounted:
	if _orders_mgr_ref != null:
		return _orders_mgr_ref
	if ResourceLoader.exists("res://Defilade-spectator/player_orders.gd"):
		var sc := load("res://Defilade-spectator/player_orders.gd") as Script
		if sc != null and sc.can_instantiate():
			var ins: Variant = sc.new()
			if ins is RefCounted:
				_orders_mgr_ref = ins as RefCounted
				_orders_mgr_ref.call("setup", self)
	return _orders_mgr_ref


## P2 一键强转进与安全打断：终止旧筑垒/驻守，清旧锁并立刻转进新目标
func _is_field_ordered(team: int, pi: int) -> bool:
	var pk := "%d_%d" % [team, pi]
	if bool(_order_pl.get(pk, false)):
		return true
	var om := orders_mgr()
	return om != null and bool(om.call("is_platoon_locked", team, pi))


func redeploy_platoon_to(team: int, pi: int, target: Vector3, otype: String = "attack") -> bool:
	var p := _pl(team, pi)
	if p.is_empty():
		return false
	var fm := _fort_mgr()
	if fm != null:
		fm.call("clear_platoon_build_orders", p)
	p["capturing"] = false
	p["hold_timer"] = 0.0
	p["fort_ext_done"] = false
	p["stalled"] = false
	p["stall_hits"] = 0
	p["fe_tried_at"] = -999.0
	var pk := "%d_%d" % [team, pi]
	_manual[pk] = t + 3600.0
	_order_pl[pk] = true
	if not plan(team, pi, target, target, true, true):
		_manual.erase(pk)
		_order_pl.erase(pk)
		return false
	var p2 := _pl(team, pi)
	var roles_now: Dictionary = p2.get("roles", {})
	var ass: Variant = roles_now.get(Role.ASSAULT)
	var ap := _node_pos(ass as Node) if is_instance_valid(ass) else _centre_of(platoon_squads(team, pi))
	if otype == "defend" and ap != Vector3.ZERO and ap.distance_to(target) <= 22.0 and not _enemy_within(team, target, 10.0):
		_enter_hold(p2, target)
		p2["hold_timer"] = 45.0
		return true
	_go(p2, true)
	if is_instance_valid(ass):
		var cmd_now := CMD_ASSAULT
		var d_tgt := ap.distance_to(target) if ap != Vector3.ZERO else 999.0
		var owner := _post_owner_near(target, 22.0)
		if owner != -9 and owner != team and d_tgt <= 48.0:
			cmd_now = CMD_CAPTURE
		elif d_tgt > 38.0:
			cmd_now = CMD_MOVE
		_commit_squad_command(_make_order(p2, ass as Node, cmd_now, target, PRIO_PLAYER, 1, -1, 16.0))
	for r_extra in [Role.SUPPRESS, Role.SMOKE, Role.RESERVE]:
		var ex_v: Variant = roles_now.get(r_extra)
		if not is_instance_valid(ex_v):
			continue
		var ex_n := ex_v as Node
		var ex_pos := _node_pos(ex_n)
		if ex_pos != Vector3.ZERO and ex_pos.distance_to(target) > 42.0:
			_commit_squad_command(_make_order(p2, ex_n, CMD_MOVE, target, PRIO_PLAYER, 0, -1, 16.0))
	return true


func release_player_platoon(team: int, pi: int) -> void:
	var pk := "%d_%d" % [team, pi]
	_manual.erase(pk)
	_order_pl.erase(pk)
	var p := _pl(team, pi)
	if not p.is_empty() and String(p.get("phase", "")) == "HOLD":
		p["hold_timer"] = minf(float(p.get("hold_timer", 0.0)), 4.0)


func platoon_tactical_state(team: int, pi: int) -> int:
	var p := _pl(team, pi)
	if p.is_empty():
		return PlatoonTacticalState.NORMAL
	return int(p.get("tac_state", PlatoonTacticalState.NORMAL))


func platoon_tactical_label(team: int, pi: int) -> String:
	var st := platoon_tactical_state(team, pi)
	if st >= 0 and st < TAC_STATE_LABEL.size():
		return TAC_STATE_LABEL[st]
	return TAC_STATE_LABEL[0]


func _platoon_is_pinned(p: Dictionary) -> bool:
	var roles: Dictionary = p.get("roles", {})
	for r in roles.keys():
		var sq: Variant = roles[r]
		if not is_instance_valid(sq):
			continue
		var pin: Variant = (sq as Node).get("enemy_pinned")
		if pin is Array and not (pin as Array).is_empty():
			return true
		if pin is Dictionary and not (pin as Dictionary).is_empty():
			return true
	return false


func _update_go_tactical_state(p: Dictionary) -> void:
	var team := int(p["team"])
	var pi := int(p["pi"])
	var fm := _fort_mgr()
	var prev_st := int(p.get("tac_state", PlatoonTacticalState.ADVANCING))
	if fm != null and bool(fm.call("is_field_defending_platoon", team, pi)):
		p["tac_state"] = PlatoonTacticalState.DEFENDING
		p["go_timer"] = maxf(float(p.get("go_timer", 0.0)), 6.0)
		return
	if fm != null and bool(fm.call("is_field_entrenching_platoon", team, pi)):
		p["tac_state"] = PlatoonTacticalState.ENTRENCHING
		p["go_timer"] = maxf(float(p.get("go_timer", 0.0)), 8.0)
		return
	var tgt: Vector3 = p.get("target", Vector3.ZERO)
	var ass: Variant = p.get("roles", {}).get(Role.ASSAULT)
	var acen := _node_pos(ass as Node) if is_instance_valid(ass) else _centre_of(platoon_squads(team, pi))
	var cur_d := acen.distance_to(tgt) if (acen != Vector3.ZERO and tgt != Vector3.ZERO) else 9999.0
	if prev_st == PlatoonTacticalState.ENTRENCHING or prev_st == PlatoonTacticalState.DEFENDING:
		p["prog_t"] = t
		p["prog_dist"] = cur_d
		p["stall_hits"] = 0
	var pinned := _platoon_is_pinned(p)
	p["tac_state"] = PlatoonTacticalState.SUPPRESSED if pinned else PlatoonTacticalState.ADVANCING
	if t - float(p.get("prog_t", t)) < 11.0:
		return
	var prev_d := float(p.get("prog_dist", cur_d))
	var net_gain := prev_d - cur_d
	p["prog_t"] = t
	p["prog_dist"] = cur_d
	if bool(p.get("capturing", false)) or cur_d <= 24.0 or acen == Vector3.ZERO:
		p["stall_hits"] = 0
		return
	if net_gain >= 5.0:
		p["stall_hits"] = 0
		return
	var under_pressure := pinned or _enemy_within(team, acen, 130.0) or _lost_ratio(p) >= 0.08
	if not under_pressure:
		return
	p["stall_hits"] = int(p.get("stall_hits", 0)) + 1
	var need_hits := 2 if _is_behind(team, 15.0) else 1
	if int(p["stall_hits"]) < need_hits or (t - float(p.get("fe_tried_at", -999.0))) < 25.0:
		return
	p["tac_state"] = PlatoonTacticalState.STALLED
	p["stalled"] = true
	p["fe_tried_at"] = t
	if fm != null:
		var started := int(fm.call("evaluate_stalled_platoon", p))
		if started > 0:
			p["tac_state"] = PlatoonTacticalState.ENTRENCHING
			var pt_nm := _point_of(tgt)
			_say_p(p, "field_entrench", 1, {"pt": pt_nm if pt_nm != "" else "前沿"})
			_push_radio(team, "%d排" % (pi + 1), "推进受阻，正在就地构筑临时阵地", "warn")


## 检测该班是否已有士兵进入原版挖掘状态（_is_digging 与看门狗共用，防打断原版读条）
func _is_squad_digging(sq: Node) -> bool:
	var fm := _fort_mgr()
	return fm != null and bool(fm.call("is_squad_digging", sq))


## 这个班是不是已经在点内 HOLD、正在挖壕或处于紧急野战筑垒，是就别再打断它
func _is_digging(p: Dictionary, sq: Node) -> bool:
	var fm := _fort_mgr()
	return fm != null and bool(fm.call("is_digging_protected", p, sq))


## 进点即原地钉死 HOLD（仅当当前不是 HOLD 且未在挖掘时写一次，不强迫开挖、留给原版 AI 顺着地形自己挖）
func _dig_in_on_point(p: Dictionary) -> void:
	var tgt: Vector3 = p.get("target", Vector3.ZERO)
	if tgt == Vector3.ZERO:
		return
	var team := int(p["team"])
	var owner := _post_owner_near(tgt, 15.0)
	var need_step_in := (owner != -9 and owner != team)
	var roles: Dictionary = p.get("roles", {})
	for r in roles.keys():
		var sq: Variant = roles[r]
		if not is_instance_valid(sq) or not _has_live(sq):
			continue
		var sn := sq as Node
		if _is_squad_digging(sn):
			continue
		var pos := _node_pos(sn)
		if pos == Vector3.ZERO:
			continue
		var dd := pos.distance_to(tgt)
		if dd > DIG_OUTER_MAX:
			continue
		# 12m 内在原生沙袋圈里：非己方旗保持踩旗，己方旗直接依托沙袋作战，不在中心圈另起炉灶
		if dd < DIG_INNER_SKIP:
			if need_step_in and int(sn.get("cmd")) != CMD_CAPTURE:
				_commit_squad_command(_make_order(p, sn, CMD_CAPTURE, tgt, PRIO_PLATOON, -1, -1, 10.0))
			continue
		# 外环 (12m ~ 18m)：仅在非 HOLD 时写一次 CMD_HOLD 脚下坐标，绝不重复覆盖打断原版 digging
		if int(sn.get("cmd")) == CMD_HOLD:
			continue
		_commit_squad_command(_make_order(p, sn, CMD_HOLD, pos, PRIO_PLATOON, -1, -1, 18.0))


## 突击班贴近 40m 或巩固时：二线打压制与拉烟掩护（不动已在 HOLD/digging 的班）
func _cover_push(p: Dictionary, center: Vector3) -> void:
	var team := int(p["team"])
	var foe := _nearest_enemy(team, center)
	var fwd := Vector3(1.0, 0.0, 0.0) if team == 0 else (Vector3(-1.0, 0.0, 0.0) if team == 1 else Vector3(0.0, 0.0, -1.0))
	if foe != Vector3.ZERO:
		var dv := foe - center
		dv.y = 0.0
		if dv.length() > 1.0:
			fwd = dv.normalized()
	var is_holding := String(p.get("phase", "")) == "HOLD"
	var roles: Dictionary = p.get("roles", {})
	for r in roles.keys():
		var sq: Variant = roles[r]
		if not is_instance_valid(sq) or not _has_live(sq):
			continue
		var sn := sq as Node
		if is_holding or int(sn.get("cmd")) == CMD_HOLD or _is_digging(p, sn):
			continue
		_commit_squad_command(_make_order(p, sn, CMD_SUPPRESS,
			center + fwd * 8.0, PRIO_PLATOON, 2, -1, 15.0))
	_try_fire_smoke(p, center + fwd * 6.0)


func _enter_hold(p: Dictionary, center: Vector3) -> void:
	var team := int(p["team"])
	# 落后时巩固期压到 10 秒：拿下这个点立刻去抢下一个；平时按风格走
	var hold_sec := HOLD_URGENT_SEC if _is_behind(team) else float(_group_style(team,int(p["pi"]))["hold_sec"])
	_set_phase(p, "HOLD")
	p["capturing"] = false
	p["hold_timer"] = hold_sec
	p["hold_rep_at"] = HOLD_REP_GAP
	p["hold_center"] = center

	var roles: Dictionary = p.get("roles", {})
	for r in roles.keys():
		var sq: Variant = roles[r]
		if not is_instance_valid(sq) or not _has_live(sq):
			continue
		var sn := sq as Node
		# 已经是 CMD_HOLD 或正在挖壕的班：绝不改写 objective，留给原版单兵静默开挖
		if int(sn.get("cmd")) == CMD_HOLD or _is_squad_digging(sn):
			continue
		var here := _node_pos(sn)
		if here == Vector3.ZERO or here.distance_to(center) > DIG_IN_RADIUS:
			here = center
		_commit_squad_command(_make_order(
			p, sn, CMD_HOLD, here, PRIO_PLATOON, 2, -1, hold_sec))
	_log_raw("HOLD enter team=%d %d排 巩固 %.0fs" % [team, int(p["pi"]) + 1, hold_sec])
	p["tac_state"] = PlatoonTacticalState.DEFENDING
	_cover_push(p, center)
	var fm_e := _fort_mgr()
	if fm_e != null:
		fm_e.call("fortify_captured_point", p, center, false)
		fm_e.call("assign_point_diggers", p, center)
	var h_pt := _point_of(center)
	_push_radio(team, "%d排" % (int(p["pi"]) + 1),
		"控制 %s，转入固守并构筑外围工事" % (h_pt if h_pt != "" else "阵地"), "ok")
	_add_lineage_stat(team, int(p["pi"]), "caps", 1)


## 排内任一活班拿下目标且旗已归我方、无近身敌兵 -> 全排就地固守，进入巩固期
func _check_hold(p: Dictionary) -> bool:
	var tgt: Vector3 = p.get("target", Vector3.ZERO)
	if tgt == Vector3.ZERO:
		return false
	var roles: Dictionary = p.get("roles", {})
	var hold_r := maxf(HOLD_R, 24.0)
	var near_ok := false
	for r in [Role.ASSAULT, Role.RESERVE, Role.SUPPRESS, Role.SMOKE]:
		var sq: Variant = roles.get(r)
		if not is_instance_valid(sq) or not _has_live(sq):
			continue
		var acen := _node_pos(sq as Node)
		if acen != Vector3.ZERO and acen.distance_to(tgt) <= hold_r:
			near_ok = true
			break
	if not near_ok:
		return false
	if _enemy_within(int(p["team"]), tgt, 8.0):
		return false
	# 目标本身是据点时，必须真翻成己方颜色才巩固：
	# 读条没走完就散开扇形，人会离开踩旗半径，据点永远翻不了色
	var owner := _post_owner_near(tgt, 18.0)
	if owner != -9 and owner != int(p["team"]):
		return false
	_enter_hold(p, tgt)
	var cap_ev := "take_costly" if _lost_ratio(p) >= 0.3 else "take_clean"
	var cpt := _point_of(tgt)
	var cctx := {"first_ev": cap_ev, "pt": cpt if cpt != "" else "阵地"}
	# 占领走会话：排长报占领 -> 连长点评，形成一问一答
	if not _conv_start(int(p["team"]), int(p["pi"]), "capture", cctx):
		_say_p(p, cap_ev, 2, cctx)
	return true


## 只有压制+突击两个班时，下一轮交换角色，避免同一个班一直当炮灰
func _maybe_swap(p: Dictionary, say_it: bool = true) -> void:
	var roles: Dictionary = p["roles"]
	var a: Variant = roles.get(Role.SUPPRESS)
	var b: Variant = roles.get(Role.ASSAULT)
	if not is_instance_valid(a) or not is_instance_valid(b):
		return
	if is_instance_valid(roles.get(Role.SMOKE)) or is_instance_valid(roles.get(Role.RESERVE)):
		return
	roles[Role.SUPPRESS] = b
	roles[Role.ASSAULT] = a
	p["roles"] = roles
	if say_it:
		_say_p(p, "swap_leapfrog", 0)


## 构造命令包：cmd/objective/formation/play 一起打包，避免"阵型先变、命令还没到"
func _make_order(p: Dictionary, sq: Node, cmd: int, at: Vector3, prio: int,
		formation: int = -1, play: int = -1, ttl: float = 8.0, issuer_uid: int = -99) -> Dictionary:
	var uid := issuer_uid if issuer_uid != -99 else int(p.get("uid", 0))
	return {
		"kind": "cmd",
		"sq": sq,
		"sid": sq.get_instance_id(),
		"team": int(p.get("team", 0)),
		"pi": int(p.get("pi", 0)),
		"issuer": uid,
		"prio": prio,
		"cmd": cmd,
		"pos": at,
		"formation": formation,
		"play": play,
		"at": t,
		"exp": t + ttl,
		"chain_rev": int(p.get("chain_rev", 0)),
		"phase_rev": int(p.get("phase_rev", 0)),
	}


## 读取原版 RtsCommander 对某班的当前 job（DIG=1 / REARM=5 / AIR=14 等），避免外挂与原生后勤/空运抢控制
func _rc_job_age(job: Dictionary) -> float:
	# 任务 since 属于原版 SimClock，不能减去 Mod 自己的运行时长。
	var rc := _rts_commander()
	if rc == null or not rc.has_method("_now") or not job.has("since"):
		return 0.0
	return maxf(0.0, float(rc.call("_now")) - float(job["since"]))


func _rc_busy_job(sn: Node) -> Dictionary:
	var rc := _rts_commander()
	if rc == null:
		return {}
	var plan_v: Variant = rc.get("_plan")
	if not (plan_v is Dictionary):
		return {}
	var job_v: Variant = (plan_v as Dictionary).get(sn.get_instance_id())
	if not (job_v is Dictionary):
		return {}
	return job_v as Dictionary


func _rc_busy_task(sn: Node) -> int:
	var job := _rc_busy_job(sn)
	if job.is_empty():
		return -1
	return int(job.get("task", -1))


## 清掉原版 SquadDrill.firm / RtsCommander _post_screen / 士兵 DEFEND 锚点，彻底解除原地罚站
func _release_squad_motion(sn: Node, keep_cap_post: bool = false) -> void:
	if not is_instance_valid(sn):
		return
	sn.set("standing", false)
	sn.set("standing_until", 0.0)
	var dr_v: Variant = sn.get("drill")
	if dr_v is Object and is_instance_valid(dr_v as Object):
		var dr_o := dr_v as Object
		dr_o.set("firm", false)
		dr_o.set("_stall_t", 0.0)
		dr_o.set("_no_progress_t", 0.0)
	if keep_cap_post:
		return
	for m in _live(_members_of(sn)):
		if not is_instance_valid(m):
			continue
		var un := m as Node
		if _get(un, "drag_target") != null or _get(un, "heal_target") != null or _get(un, "carried_crate") != null:
			continue
		var br_v: Variant = un.get("brain")
		if not (br_v is Object) or not is_instance_valid(br_v as Object):
			continue
		var br := br_v as Object
		if bool(br.get("direct_on")) or bool(br.get("build_ordered")):
			continue
		var has_o := br.has_method("has_order") and bool(br.call("has_order"))
		var sec_o := br.has_method("securing") and bool(br.call("securing"))
		if int(br.get("stance")) != 0:
			br.set("stance", 0)
		if sec_o:
			br.set("secure_hold", false)
		if has_o and br.has_method("clear_order"):
			br.call("clear_order", true)


## 0.5s 抗劫持同步：阻止 RtsCommander._deal / ASSAULT 9 秒超时 / SquadDrill.go_firm 把正在推进的班拉回去或锁死 HOLDING
func _sync_hijacked_squads() -> void:
	_sync_at = t + 0.5
	var fm := _fort_mgr()
	for key in platoons.keys():
		var p: Dictionary = platoons[key]
		var team := int(p.get("team", 0))
		var ls_charge := bool(_ls_on.get(team, false)) and String(_ls_mode.get(team, "")) == "charge"
		var ph := String(p.get("phase", ""))
		if ph != "GO" and ph != "PREP" and not ls_charge:
			continue
		var field_ord := _is_field_ordered(team, int(p.get("pi", 0)))
		if not field_ord and float(_manual.get(key, 0.0)) > t:
			continue
		var roles: Dictionary = p.get("roles", {})
		for r in roles.keys():
			var sq_v: Variant = roles[r]
			if not is_instance_valid(sq_v) or not _has_live(sq_v):
				continue
			var sn := sq_v as Node
			# 原版 RtsCommander 不会劫持 sq.player==true 的玩家班，任何指令变更均为玩家手操，严禁回拉覆盖
			if _is_sq_player_locked(sn) or _is_med_resting(sn):
				continue
			if fm != null and bool(fm.call("is_digging_protected", p, sn)):
				continue
			var rc_job := _rc_busy_job(sn)
			var rc_t := int(rc_job.get("task", -1))
			if rc_t == RC_REARM or rc_t == RC_AIR:
				continue
			if rc_t == RC_DIG and not _is_behind(team, 5.0) and not bool(_ls_on.get(team, false)):
				if roles.get(Role.ASSAULT) != sn and _rc_job_age(rc_job) < 20.0:
					continue
			var sid := sn.get_instance_id()
			var exp_v: Variant = _cc_expect.get(sid)
			if not (exp_v is Dictionary):
				continue
			var exp := exp_v as Dictionary
			var exp_cmd := int(exp.get("cmd", 0))
			if exp_cmd <= 0 or exp_cmd == CMD_HOLD:
				continue
			var exp_pos: Vector3 = exp.get("pos", Vector3.ZERO)
			var cur_cmd := int(sn.get("cmd"))
			var cur_at_v: Variant = sn.get("cmd_at")
			var pos_bad := not (cur_at_v is Vector3) or (exp_pos != Vector3.ZERO and (cur_at_v as Vector3).distance_to(exp_pos) > 10.0)
			var dr_firm := bool(_get(_get(sn, "drill"), "firm"))
			var sn_pos := _node_pos(sn)
			var sync_prio := PRIO_PLAYER if field_ord else PRIO_PLATOON
			if dr_firm and exp_pos != Vector3.ZERO and sn_pos != Vector3.ZERO and sn_pos.distance_to(exp_pos) <= 12.0:
				# 停在目标附近：若目标或周边有未占领据点，立即切 CMD_CAPTURE 进圈，否则允许到达后自然固守
				var h_near := _nearest_hostile_post(team, sn_pos, 22.0)
				if h_near != Vector3.ZERO:
					_commit_squad_command(_make_order(p, sn, CMD_CAPTURE, h_near, sync_prio, 1, -1, 6.0))
					continue
				dr_firm = false
			if cur_cmd != exp_cmd or pos_bad or dr_firm:
				var next_cmd := exp_cmd
				var next_pos := exp_pos
				if exp_cmd == CMD_ASSAULT or exp_cmd == CMD_FLANK_L or exp_cmd == CMD_FLANK_R:
					if sn_pos != Vector3.ZERO:
						var hn := _nearest_hostile_post(team, sn_pos, CAPTURE_RELAY_R)
						if hn != Vector3.ZERO:
							next_cmd = CMD_CAPTURE
							next_pos = hn
				_commit_squad_command(_make_order(p, sn, next_cmd, next_pos, sync_prio, -1, -1, 6.0))


## 唯一落盘入口：判活 → 玩家锁 → 原生Task避让 → 过期 → 版本 → 发令人存活 → 优先级仲裁 → 原子写
func _commit_squad_command(order: Dictionary) -> bool:
	_diag["cmd_issued"] += 1
	var sq: Variant = order.get("sq")
	if not _has_live(sq):
		_diag["drop_dead"] += 1
		return false
	var sn := sq as Node
	var prio := int(order.get("prio", PRIO_PLATOON))
	var team := int(order.get("team", 0))
	var pi := int(order.get("pi", 0))
	var p := _pl(team, pi)
	# 若 RtsCommander 正指派该班执行 补给(REARM=5) / 直升机空运(AIR=14) 始终避让；
	# 筑垒(DIG=1) 仅在顺风局、非主攻突击班且未超时(<20s)时短暂避让，防止把冲锋班拖在后方挖坑
	if prio >= PRIO_PLATOON:
		var rc_job := _rc_busy_job(sn)
		var rc_task := int(rc_job.get("task", -1))
		if rc_task == RC_REARM or rc_task == RC_AIR:
			return false
		if rc_task == RC_DIG and not _is_behind(team, 5.0) and not bool(_ls_on.get(team, false)):
			var ass_cur: Variant = p.get("roles", {}).get(Role.ASSAULT)
			if ass_cur != sn and _rc_job_age(rc_job) < 20.0:
				return false
	if _is_sq_player_locked(sn) and prio > PRIO_PLAYER and not _is_field_ordered(team, pi):
		_diag["drop_player_lock"] += 1
		return false

	if t > float(order.get("exp", 0.0)):
		_diag["drop_expired"] += 1
		return false

	if prio >= PRIO_PLATOON:
		if int(p.get("chain_rev", 0)) != int(order.get("chain_rev", -1)) \
				or int(p.get("phase_rev", 0)) != int(order.get("phase_rev", -1)):
			_diag["drop_stale_rev"] += 1
			return false
		var issuer := int(order.get("issuer", 0))
		# 首帧 _live_uids 还没建好时不判「发令阵亡」，否则会把命令全丢掉
		if issuer > 0 and not _live_uids.is_empty() and not _live_uids.has(issuer):
			_diag["drop_issuer_dead"] += 1
			return false

	var sid := int(order.get("sid", sn.get_instance_id()))
	var active: Variant = _sq_active_order.get(sid)
	if active is Dictionary and t < float((active as Dictionary).get("exp", 0.0)):
		var act_prio := int((active as Dictionary).get("prio", 99))
		if prio > act_prio:
			_diag["drop_lower_prio"] += 1
			return false
		if act_prio == PRIO_PLAYER and prio == PRIO_INTERRUPT:
			# 只有连部真中断时才允许压掉玩家命令
			if float((company[team] as Dictionary).get("disrupt", 0.0)) <= 0.0:
				_diag["drop_lower_prio"] += 1
				return false
			_diag["player_overridden"] += 1

	# 连长风格同步到原版弹药节约开关（只写已存在字段，且不碰玩家班/无队号命令）
	var st_cmd := _group_style(team,pi)
	if order.has("team") and not bool(sn.get("player")) and _get(sn, "ammo_save") != null:
		sn.set("ammo_save", bool(st_cmd["ammo_save"]))

	var ord_pos: Vector3 = order["pos"]
	var cmd_i := int(order["cmd"])
	var prev_cmd := int(sn.get("cmd"))
	var prev_at_v: Variant = sn.get("cmd_at")
	var prev_at: Vector3 = prev_at_v as Vector3 if prev_at_v is Vector3 else Vector3.INF
	var dr_v: Variant = sn.get("drill")
	var prev_firm := bool(_get(dr_v, "firm"))
	var sn_pos := _node_pos(sn)
	if cmd_i == CMD_MOVE and sn.has_method("order_move"):
		if prev_cmd != CMD_MOVE or prev_at.distance_to(ord_pos) > 4.0 or prev_firm:
			sn.call("order_move", ord_pos)
		if prev_cmd == CMD_HOLD or prev_firm or prio < PRIO_PLATOON:
			_release_squad_motion(sn, false)
		var far_march := sn_pos != Vector3.ZERO and sn_pos.distance_to(ord_pos) > 55.0
		if far_march or _is_behind(team, 5.0) or bool(_ls_on.get(team, false)) or prio < PRIO_PLATOON:
			if dr_v is Object and is_instance_valid(dr_v as Object):
				(dr_v as Object).set("_push", true)
	elif cmd_i == CMD_HOLD and sn.has_method("order_work"):
		if prev_cmd != CMD_HOLD or prev_at.distance_to(ord_pos) > 4.0:
			sn.call("order_work", ord_pos)
	else:
		if prev_cmd != cmd_i or prev_at.distance_to(ord_pos) > 6.0 or prev_firm:
			var wp_v: Variant = sn.get("waypoints")
			if wp_v is Array:
				(wp_v as Array).clear()
			if cmd_i == CMD_CAPTURE:
				sn.set("_posted", false)
		if cmd_i != CMD_SUPPRESS:
			var keep_post := (cmd_i == CMD_CAPTURE and prev_cmd == CMD_CAPTURE and bool(sn.get("_posted")) and sn_pos != Vector3.ZERO and sn_pos.distance_to(ord_pos) <= 30.0)
			if prev_cmd == CMD_HOLD or prev_firm or prio < PRIO_PLATOON or (cmd_i == CMD_CAPTURE and not keep_post):
				_release_squad_motion(sn, keep_post)
			if dr_v is Object and is_instance_valid(dr_v as Object):
				(dr_v as Object).set("_push", true)
	sn.set("cmd_at", ord_pos)
	sn.set("objective", ord_pos)
	sn.set("cmd", cmd_i)
	if cmd_i == CMD_HOLD or cmd_i == CMD_WITHDRAW:
		_cc_expect.erase(sid)
	else:
		_cc_expect[sid] = {"cmd": cmd_i, "pos": ord_pos}
	if cmd_i != CMD_HOLD:
		var fm_ord := _fort_mgr()
		if fm_ord != null:
			fm_ord.call("clear_squad_build_orders", sn, true)
	var fm := int(order.get("formation", -1))
	if fm >= 0:
		sn.set("formation", fm)
	var pl := int(order.get("play", -1))
	if pl >= 0 and sn.has_method("set_play"):
		sn.call("set_play", pl)

	_sq_active_order[sid] = {
		"prio": prio, "exp": float(order.get("exp", t + 4.0)), "issuer": int(order.get("issuer", 0)),
	}
	_diag["cmd_committed"] += 1
	return true


## 即时命令（停止/撤退/中断待命）：不走延迟队列
func _write(p: Dictionary, sq: Node, cmd: int, at: Vector3,
		prio: int = PRIO_PLATOON, formation: int = -1, play: int = -1) -> bool:
	if not is_instance_valid(sq):
		return false
	return _commit_squad_command(_make_order(p, sq, cmd, at, prio, formation, play, 8.0))


## 通讯延迟：命令按距离排部的远近推迟落盘，formation/play 随命令一起到
func _write_delay(p: Dictionary, sq: Node, cmd: int, at: Vector3,
		prio: int = PRIO_PLATOON, formation: int = -1, play: int = -1) -> void:
	if not is_instance_valid(sq):
		return
	var team := int(p["team"])
	var pi := int(p["pi"])
	var d := DELAY_BASE + _dist(sq, cp_of(team, pi)) * 0.01
	if cp_safe(team, pi):
		d *= 0.5
	var delay := minf(d, 2.0)
	var order := _make_order(p, sq, cmd, at, prio, formation, play, delay + 4.0)
	order["at"] = t + delay
	_pending.append(order)


func _flush_pending() -> void:
	if _pending.is_empty():
		return
	var keep: Array = []
	for e in _pending:
		if t >= float(e.get("at", 0.0)):
			var kind := String(e.get("kind", "cmd"))
			if kind == "say":
				_fire_queued_ack(e)
			elif kind == "fire":
				_do_airstrike(int(e.get("team", 0)), int(e.get("pi", 0)), e.get("pos", Vector3.ZERO))
			else:
				_commit_squad_command(e)
		else:
			keep.append(e)
	_pending = keep


## 开启一段会话；该排已有会话/双方长官缺失则失败
func _unit_alive(uid: int) -> bool:
	if uid == 0:
		return false
	var u := _unit_of(uid)
	if u == null:
		return false
	if bool(_get(u, "dead")) or bool(_get(u, "retired")) or bool(_get(u, "downed")):
		return false
	return true


func _conv_start(team: int, pi: int, pattern: String, ctx: Dictionary = {}) -> bool:
	if not DIALOGUES.has(pattern):
		return false
	var key := "%d_%d" % [team, pi]
	if _convs.has(key):
		var old_pat := String((_convs[key] as Dictionary).get("pattern", ""))
		# 高优会话（占领/报险）允许抢占陈旧的“接令”会话，避免长期锁死其他播报
		if (pattern == "capture" or pattern == "distress") and old_pat == "order":
			_conv_kill(team, pi, "被" + pattern + "抢占")
		else:
			return false
	var p := _pl(team, pi)
	var pl_uid := int(p.get("uid", 0))
	var co_uid := int((company.get(team, {}) as Dictionary).get("uid", 0))
	if not _unit_alive(pl_uid) or not _unit_alive(co_uid):
		return false
	var c: Dictionary = ctx.duplicate()
	c["pi"] = pi + 1
	_convs[key] = {
		"team": team, "pi": pi, "pattern": pattern, "stage": 0,
		"next_at": t, "ctx": c, "pl_uid": pl_uid, "co_uid": co_uid, "born": t,
	}
	_diag["conv_open"] += 1
	_log_raw("CONV open %s %d排" % [pattern, pi + 1])
	return true


func _conv_kill(team: int, pi: int, why: String) -> void:
	var key := "%d_%d" % [team, pi]
	if not _convs.has(key):
		return
	var cv: Dictionary = _convs[key]
	_diag["conv_kill"] += 1
	_log_raw("CONV kill %s %d排 (%s)" % [String(cv["pattern"]), pi + 1, why])
	_convs.erase(key)


## 会话推进：到点说一句，然后排下一句的时间
func _tick_convs() -> void:
	if _convs.is_empty():
		return
	for key in _convs.keys():
		if not _convs.has(key):
			continue
		var cv: Dictionary = _convs[key]
		if t < float(cv.get("next_at", 0.0)):
			continue
		if t - float(cv.get("born", 0.0)) > CONV_TTL:
			_conv_kill(int(cv["team"]), int(cv["pi"]), "超时")
			continue
		var team := int(cv["team"])
		var pi := int(cv["pi"])
		var p := _pl(team, pi)
		# 任一方换人/阵亡/倒地，或该排进入指挥中断 -> 会话直接结束（无线电沉默）
		if int(p.get("uid", 0)) != int(cv["pl_uid"]) or not _unit_alive(int(cv["pl_uid"])):
			_conv_kill(team, pi, "排长阵亡或换人")
			continue
		if int((company.get(team, {}) as Dictionary).get("uid", 0)) != int(cv["co_uid"]) or not _unit_alive(int(cv["co_uid"])):
			_conv_kill(team, pi, "连长阵亡或换人")
			continue
		var ph_now := String(p.get("phase", ""))
		if ph_now == "INTERRUPT":
			_conv_kill(team, pi, "指挥中断")
			continue
		if String(cv["pattern"]) == "order" and (ph_now == "IDLE" or ph_now == "HOLD"):
			_conv_kill(team, pi, "接令会话已过时")
			continue
		var steps: Array = DIALOGUES.get(String(cv["pattern"]), [])
		var si := int(cv["stage"])
		if si >= steps.size():
			_convs.erase(key)
			continue
		var step: Dictionary = steps[si]
		var ev := String(step["ev"])
		# 首句可被外部指定（例如占领按战损分 take_clean / take_costly）
		if si == 0 and (cv["ctx"] as Dictionary).has("first_ev"):
			ev = String((cv["ctx"] as Dictionary)["first_ev"])
		# 连长批复分支：激进不够就驳回；够激进则先真打一炮，打不出去也退回 co_deny
		# （先批后喊：火力没真投送就别播 co_help，避免连长空口画饼）
		if String(step.get("branch", "")) == "co_aggr":
			var cp := _profile(int(cv["co_uid"]))
			if float(cp.get("aggression", 0.5)) < 0.55:
				ev = "co_deny"
			else:
				var fired := _dispatch_distress_fire(team, pi, p)
				if fired.is_empty():
					ev = "co_deny"
				else:
					_log_raw("[chain] FIRE distress %d排 -> %s team=%d" % [pi + 1, fired, team])
		var sprio := int(step.get("prio", 1))
		if String(step["who"]) == "co":
			# 会话内按步骤自己的优先级发 HUD，并用 force_conv 绕过闲聊冷却
			_say_co_ev(team, ev, sprio, cv["ctx"], true)
		else:
			_say_p(p, ev, sprio, cv["ctx"], true)
		cv["stage"] = si + 1
		cv["next_at"] = t + float(step["delay"])
		if si + 1 >= steps.size():
			_diag["conv_done"] += 1
			_log_raw("CONV done %s %d排" % [String(cv["pattern"]), pi + 1])
			_convs.erase(key)


## 该排是否正在会话中
func _in_conv(team: int, pi: int) -> bool:
	return _convs.has("%d_%d" % [team, pi])


## 排长无线电应答入队：0.8~1.5s 后到期，到期再做三项校验
func _queue_ack(team: int, pi: int, ev: String, ctx: Dictionary = {}, delay: float = -1.0) -> void:
	var p := _pl(team, pi)
	var uid := int(p.get("uid", 0))
	if uid == 0:
		return
	var d := delay if delay >= 0.0 else randf_range(0.8, 1.5)
	_pending.append({
		"kind": "say", "at": t + d, "team": team, "pi": pi,
		"uid": uid, "ev": ev, "ctx": ctx,
	})


## 排没了 / 排长这一秒内被狙 / 正在中断 -> 无线电直接沉默
func _fire_queued_ack(item: Dictionary) -> void:
	var team := int(item.get("team", 0))
	var pi := int(item.get("pi", 0))
	var p := _pl(team, pi)
	var want_uid := int(item.get("uid", 0))
	if int(p.get("uid", 0)) != want_uid or not _unit_alive(want_uid):
		return
	if String(p.get("phase", "")) == "INTERRUPT":
		return
	var ctx: Dictionary = item.get("ctx", {})
	_say_p(p, String(item.get("ev", "")), 1, ctx)


## 性格分轨：degraded > aggro > calm > norm
func _tone_of(prof: Dictionary, degraded: bool, ev: String = "") -> String:
	if degraded:
		return "degraded"
	var aggr := float(prof.get("aggression", 0.5))
	var disc := float(prof.get("discipline", 0.5))
	# 按事件类型选轨：同一个双高军官，下令时像猛将，收拢时像老兵
	if EV_MARTIAL.has(ev):
		if aggr >= 0.6:
			return "aggro"
		if disc >= 0.6:
			return "calm"
		return "norm"
	if EV_SOBER.has(ev):
		if disc >= 0.6:
			return "calm"
		if aggr >= 0.6:
			return "aggro"
		return "norm"
	# 其余事件按主导属性（同分归 norm，避免固定偏向 aggro）
	if aggr >= 0.6 and aggr > disc:
		return "aggro"
	if disc >= 0.6 and disc > aggr:
		return "calm"
	return "norm"


func _say_bag_pick(key: String, n: int) -> int:
	if n <= 1:
		return 0
	var bag: Array = _say_bags.get(key, [])
	if bag.is_empty() or bag.size() != n:
		bag = []
		for i in n:
			bag.append(i)
		bag.shuffle()
		var last := int(_say_bag_last.get(key, -1))
		if n > 1 and int(bag[0]) == last:
			var f0: Variant = bag.pop_front()
			bag.append(f0)
		_say_bags[key] = bag
	var idx := int(bag.pop_front())
	_say_bags[key] = bag
	_say_bag_last[key] = idx
	return clampi(idx, 0, n - 1)


func _map() -> Dictionary:
	if _map_info.is_empty() or t - _map_at >= 20.0:
		_map_info = MAP_INTEL.detect(_game())
		_map_at = t
	return _map_info


func map_info() -> Dictionary:
	return _map()


## 选一句：同轨用洗牌袋，一轮内不重复且首尾不相连；池里没该轨就退 norm
func _pick_line(ev: String, prof: Dictionary, degraded: bool, ctx: Dictionary, style: String = "") -> String:
	var arr: Variant = []
	var key := ""
	# 最高优先（55%）：未退化且命中当前战区/地形/气候专属台词
	if not degraded and randf() < 0.55:
		var mlines: Array = MAP_INTEL.chain_lines_for(_map(), ev)
		if not mlines.is_empty():
			arr = mlines
			key = ev + ":map_" + String(_map().get("id", ""))
	# 次优先：连长未退化且命中风格专属池
	if (not (arr is Array) or (arr as Array).is_empty()) and not degraded and not style.is_empty():
		var st_tbl: Dictionary = STYLE_LINES.get(style, {})
		if st_tbl.has(ev):
			arr = st_tbl[ev]
			key = ev + ":st_" + style
	# 回落：原有四轨性格池
	if not (arr is Array) or (arr as Array).is_empty():
		var pool: Dictionary = LINES.get(ev, {})
		if pool.is_empty():
			return ""
		var tone := _tone_of(prof, degraded, ev)
		arr = pool.get(tone, pool.get("norm", []))
		if not (arr is Array) or (arr as Array).is_empty():
			arr = pool.get("norm", [])
		key = ev + ":" + tone
	if not (arr is Array) or (arr as Array).is_empty():
		return ""
	var a := arr as Array
	var idx := _say_bag_pick(key, a.size())
	var line := String(a[idx])
	if not ctx.is_empty():
		line = line.format(ctx)
	if line.contains("{"):
		var mi_f := _map()
		if line.contains("{map}"):
			line = line.replace("{map}", String(mi_f.get("name", "战区")))
		if line.contains("{title}"):
			line = line.replace("{title}", String(mi_f.get("title", "前沿阵地")))
		if line.contains("{landmark}"):
			line = line.replace("{landmark}", MAP_INTEL.landmark_of(mi_f))
		if line.contains("{weather}"):
			line = line.replace("{weather}", MAP_INTEL.weather_word(mi_f))
	# 安全网：ctx 缺某个键时 format 会把 "{pt}" 原样留在气泡里
	if line.contains("{"):
		if _ph_re == null:
			_ph_re = RegEx.new()
			_ph_re.compile("\\{[a-zA-Z0-9_]+\\}")
		line = _ph_re.sub(line, "", true).replace("  ", " ").strip_edges()
	return line


## prio 0=常规(4.5s冷却) 1=重要(1.5s) 2=关键(无视冷却)
## 返回是否真的说出去了：被冷却/被会话抑制时返回 false，调用方据此决定要不要记冷却
func _say_smart(uid: int, prefix: String, ev: String, prof: Dictionary, degraded: bool, prio: int = 1, ctx: Dictionary = {}, style: String = "", force_conv: bool = false) -> bool:
	if uid == 0:
		_log_raw("SKIP uid=0 ev=" + ev)
		return false
	if prio < 2 and not force_conv and t < float(_say_cd.get(uid, 0.0)):
		if not _skip_logged.has(ev):
			_skip_logged[ev] = true
			_log_raw("SKIP cd ev=" + ev)
		return false
	var text := _pick_line(ev, prof, degraded, ctx, style)
	if text.is_empty():
		_log_raw("SKIP empty ev=" + ev)
		return false
	if not _emit_say(uid, text, prio, force_conv):
		return false
	var cd := 4.5
	if prio >= 2:
		cd = 0.0
	elif prio == 1:
		cd = 1.5
	_say_cd[uid] = t + cd
	_log_raw("t=%.0f p%d %s %s" % [t, prio, prefix, text])
	return true


## 播报落盘：实战验证用，跑完不影响功能
func _log_raw(line: String, level: int = LogLevel.EVENT) -> void:
	if level > LOG_LEVEL:
		return
	_log_buf.append(line)


## 每 2 秒批量落盘；超 512 KB 轮转一次，避免长局日志无限膨胀
func _flush_log() -> void:
	_log_flush_at = t + LOG_FLUSH_GAP
	# 每 30 秒打一条实时仲裁摘要，不必等退出就能判断命令有没有被误杀
	if t - _diag_at > 30.0:
		_diag_at = t
		var iss := maxi(int(_diag["cmd_issued"]), 1)
		# 六类拦截全部列出，否则 issued-ok 会和明细对不上（之前就把 idead 当成了 dead）
		_log_buf.append("DIAG t=%.0f issued=%d ok=%d stale=%d prio=%d idead=%d dead=%d exp=%d plock=%d merges=%d | swaps=%d keep=%d msw=%d | chain=%.2fms" % [
			t, _diag["cmd_issued"], _diag["cmd_committed"], _diag["drop_stale_rev"],
			_diag["drop_lower_prio"], _diag["drop_issuer_dead"], _diag["drop_dead"],
			_diag["drop_expired"], _diag["drop_player_lock"], _diag["merges"],
			_diag["role_swaps"], _diag["main_keeps"], _diag["main_switches"],
			(_proc_us / float(maxi(_proc_n, 1))) / 1000.0])
		_proc_us = 0.0
		_proc_n = 0
		_log_buf.append("  fire req=%d ok=%d deny=%d near=%d skip=%d no_smoke=%d | smoke=%d armour=%d air=%d" % [
			_diag["fire_req"], _diag["fire_ok"], _diag["fire_deny"], _diag["fire_near"],
			_diag["fire_skip"], _diag["smoke_fail"], _diag["fire_smoke"], _diag["fire_armour"],
			_diag["fire_shot"]])
		var fm_d := _fort_mgr()
		var fdiag: Dictionary = fm_d.get("diag") if fm_d != null else {}
		_log_buf.append("  ls=%d stuck=%d unstick=%d veh=%d ra=%d ds=%d | rec sf=%d heli=%d pad=%d fob=%d | fort t=%d td=%d h=%d f=%d fe=%d fed=%d" % [
			_diag["last_stand"], _diag["stuck"], _diag["unstick"],
			_diag["unstick_veh"], _diag["rescue_abort"], _diag["dead_skip"],
			_diag["rec_sf"], _diag["rec_heli"], _diag["rec_pad"], _diag["rec_fob"],
			int(fdiag.get("pt_trench", 0)), int(fdiag.get("pt_dug", 0)),
			int(fdiag.get("pt_house", 0)), int(fdiag.get("pt_feat", 0)),
			int(fdiag.get("fe_dug", 0)), int(fdiag.get("fe_dug_done", 0))])
		# 分段耗时：每段平均毫秒 + 调用次数，定位 58ms 尖峰是哪一段
		var segs := PackedStringArray()
		for k in _prof_us.keys():
			var nk := maxi(int(_prof_n.get(k, 1)), 1)
			segs.append("%s=%.2fms/%d" % [String(k), float(_prof_us[k]) / float(nk) / 1000.0, nk])
		_log_buf.append("  prof: " + " ".join(segs))
		_prof_us.clear()
		_prof_n.clear()
		for cl in _cap_diag_lines():
			_log_buf.append(cl)
	if _log_buf.is_empty():
		return
	var dir := OS.get_executable_path().get_base_dir().path_join("asset_dump")
	var path := dir.path_join("say_log.txt")
	var prev := dir.path_join("say_log.prev.txt")
	if FileAccess.file_exists(path):
		var rf := FileAccess.open(path, FileAccess.READ)
		if rf != null:
			var big := rf.get_length() > LOG_MAX_BYTES
			rf.close()
			if big:
				if FileAccess.file_exists(prev):
					DirAccess.remove_absolute(prev)
				DirAccess.rename_absolute(path, prev)
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	for s in _log_buf:
		f.store_line(s)
	f.close()
	_log_buf.clear()


## 局末报告：命令执行率、各类拦截、会话完成率
func _exit_tree() -> void:
	var issued := maxi(int(_diag["cmd_issued"]), 1)
	var rate := float(_diag["cmd_committed"]) / float(issued) * 100.0
	var conv_open := maxi(int(_diag["conv_open"]), 1)
	var conv_rate := float(_diag["conv_done"]) / float(conv_open) * 100.0
	_log_buf.append("========== CommandChain v5 局末自检 ==========")
	_log_buf.append("命令执行率: %.1f%% (%d/%d)" % [rate, _diag["cmd_committed"], _diag["cmd_issued"]])
	_log_buf.append("拦截: 过期=%d 陈旧版本=%d 发令阵亡=%d 低优=%d 玩家锁=%d 失效=%d" % [
		_diag["drop_expired"], _diag["drop_stale_rev"], _diag["drop_issuer_dead"],
		_diag["drop_lower_prio"], _diag["drop_player_lock"], _diag["drop_dead"]])
	_log_buf.append("玩家命令被覆盖: %d | 继任: %d | 合编: %d" % [
		_diag["player_overridden"], _diag["successions"], _diag["merges"]])
	_log_buf.append("会话完成率: %.1f%% (open=%d done=%d kill=%d)" % [
		conv_rate, _diag["conv_open"], _diag["conv_done"], _diag["conv_kill"]])
	_append_lineage_report()
	_flush_log()


func _emit_say(uid: int, text: String, prio: int = 1, force_conv: bool = false) -> bool:
	var u := _unit_of(uid)
	if u == null:
		return false
	if bool(_get(u, "dead")) or bool(_get(u, "retired")) or bool(_get(u, "downed")):
		return false
	var tr := get_tree()
	if tr == null or tr.root == null or not tr.root.has_meta("spec_hud"):
		return false
	var hud: Variant = tr.root.get_meta("spec_hud")
	if hud == null or not is_instance_valid(hud as Object):
		return false
	var ho := hud as Object
	if not ho.has_method("_say"):
		return false
	# 尊重玩家 F7 隐藏 HUD / F8 关闭对话开关
	if not bool(ho.get("_shown")) or not bool(ho.get("_dlg_on")):
		return false
	# 职务前缀由 HUD 按 _duty 自动拼，这里只给正文，否则会出现 "[排长] 张三: [排长] ..."
	# HUD 侧优先级：prio 0->1, prio 1->2, prio >=2->3；仅关键事件或进行中会话绕过单兵冷却
	var hud_prio := clampi(prio + 1, 1, 3)
	var no_cool := (prio >= 2) or force_conv
	ho.call("_say", u, text, Color(0.95, 0.78, 0.35, 1.0), hud_prio, no_cool)
	return true


func _resolve_live_uid(team: int, pi: int) -> int:
	var squads := platoon_squads(team, pi)
	var fallback_uid := 0
	for sq in squads:
		if not is_instance_valid(sq):
			continue
		var ldr: Variant = _leader(sq)
		if ldr != null and is_instance_valid(ldr) and not bool(_get(ldr, "dead")) and not bool(_get(ldr, "downed")):
			var lid: int = (ldr as Node).get_instance_id()
			if _live_uids.has(lid):
				return lid
			if fallback_uid == 0 and lid != 0:
				fallback_uid = lid
	for sq2 in squads:
		if not is_instance_valid(sq2):
			continue
		for m in _live(_members_of(sq2 as Node)):
			var mid: int = (m as Node).get_instance_id()
			if _live_uids.has(mid):
				return mid
			if fallback_uid == 0 and mid != 0:
				fallback_uid = mid
	return fallback_uid


## 排长说话：语气只看本人性格（临时顶替的情况由 degraded 事件单独覆盖）
## 会话进行中时，闲聊让位；关键事件可以打断会话。返回是否说出去了
func _say_p(p: Dictionary, ev: String, prio: int = 1, ctx: Dictionary = {}, force_conv: bool = false) -> bool:
	var team := int(p.get("team", 0))
	var pi := int(p.get("pi", 0))
	if _convs.has("%d_%d" % [team, pi]) and not CONV_EV.has(ev):
		if CONV_INTERJECT.has(ev):
			pass   # 战术节奏变化，允许插一句，会话继续
		elif CONV_BREAK.has(ev):
			_conv_kill(team, pi, "被 " + ev + " 打断")
		else:
			_log_raw("SKIP conv-busy ev=" + ev)
			return false
	var uid := int(p.get("uid", 0))
	if uid == 0 or not _live_uids.has(uid):
		var fb := _resolve_live_uid(team, pi)
		if fb == 0:
			return false
		uid = fb
		p["uid"] = fb
		p["profile"] = _profile(fb)
	var prof: Dictionary = p.get("profile", {})
	return _say_smart(uid, "[排长]", ev, prof, false, prio, ctx, "", force_conv)


## 连长说话：连部退化接任时切 degraded 语气
func _say_co_ev(team: int, ev: String, prio: int = 1, ctx: Dictionary = {}, force_conv: bool = false) -> bool:
	var c: Dictionary = company.get(team, {})
	var uid := int(c.get("uid", 0))
	if uid == 0 or not _live_uids.has(uid):
		for pk in platoons.keys():
			var pv: Variant = platoons[pk]
			if pv is Dictionary and int((pv as Dictionary).get("team", -1)) == team:
				var fb := _resolve_live_uid(team, int((pv as Dictionary).get("pi", 0)))
				if fb != 0:
					uid = fb
					break
		if uid == 0:
			return false
	return _say_smart(uid, "[%s]" % _head_title(team), ev, _profile(uid),
		bool(c.get("degraded", false)), prio, ctx, String(c.get("style", "")), force_conv)


## 借 dialogue_manager 现成能力：兵种识别 / 点位词 / 真人名
## 拿不到就回退本地精简判断，不让 chain 依赖 HUD 的加载时序
var _dlg_ref: Object = null
var _dlg_at := -99.0


func _dlg() -> Variant:
	# 缓存：plan 一轮会对每个班每个人问一次，别再每次走 3 层反射
	var age := t - _dlg_at
	if _dlg_ref != null and is_instance_valid(_dlg_ref) and age < 10.0:
		return _dlg_ref
	if _dlg_ref == null and age < 1.0:
		return null
	_dlg_at = t
	var root := get_tree().root
	if not root.has_meta("spec_hud"):
		return null
	var hud: Variant = root.get_meta("spec_hud")
	if hud == null or not is_instance_valid(hud as Object):
		return null
	var d: Variant = (hud as Object).get("_dlg")
	if d == null or not is_instance_valid(d as Object):
		return null
	_dlg_ref = d as Object
	return d


## 兵种标签：优先问 dialogue_manager，拿不到就看装备字段
func _role_tag(u: Node) -> String:
	var d: Variant = _dlg()
	if d != null and (d as Object).has_method("_unit_role_tag"):
		var r: Variant = (d as Object).call("_unit_role_tag", u)
		if r is String and String(r) != "":
			return String(r)
	if bool(_get(u, "_pkm_gun")):
		return "MG"
	if bool(_get(u, "atgm_team")) or bool(_get(u, "_rpg")):
		return "AT"
	if float(_get(u, "rockets")) > 0.0:
		return "AT"
	return ""


## 班组火力权重：机枪 +10 / 反坦克 +4，解决开局 cohesion=0 时压制班全靠距离
func _fire_weight(sq: Node) -> float:
	var w := 0.0
	for u in _members_of(sq):
		if not is_instance_valid(u):
			continue
		var tag := _role_tag(u as Node)
		if tag == "MG":
			w += 10.0
		elif tag == "AT":
			w += 4.0
	return w


# ---------------------------------------------------------- 医疗 / 工兵识别

## 是不是医疗兵：先问原版标记（aid），再看兵种标签与装备字段
func _is_medic(u: Node) -> bool:
	if not is_instance_valid(u):
		return false
	if bool(_get(u, "aid")):
		return true
	var tag := _role_tag(u).to_lower()
	if tag.contains("medic") or tag.contains("medevac") or tag.contains("医"):
		return true
	for k in ["trade", "role", "cls", "unit_type"]:
		var s := String(_get(u, k)).to_lower()
		if s.contains("medic") or s.contains("medevac") or s.contains("医"):
			return true
	return false


## 是不是工兵：原版可能用 engineer / 工程 / 工兵 几种写法
func _is_engineer(u: Node) -> bool:
	if not is_instance_valid(u):
		return false
	var tag := _role_tag(u).to_lower()
	if tag.contains("engineer") or tag.contains("工"):
		return true
	for k in ["trade", "role", "cls", "unit_type"]:
		var s := String(_get(u, k)).to_lower()
		if s.contains("engineer") or s.contains("工"):
			return true
	return false


func _medic_count(sq: Node) -> int:
	return int(_sq_roles(sq).get("med", 0))


func _has_engineer(sq: Node) -> bool:
	return bool(_sq_roles(sq).get("eng", false))


## 班级兵种构成：2 秒缓存。assign 的每个打分 lambda 都会问一遍，
## 不缓存的话每轮要跑上百次 _role_tag -> dialogue_manager，实测会压帧
func _sq_roles(sq: Node) -> Dictionary:
	if not is_instance_valid(sq):
		return {"med": 0, "eng": false}
	if t - _role_cache_at > 30.0:
		_sq_role_cache.clear()          # 定期清理失效 sid，别让它无限长
		_role_cache_at = t
	var sid := sq.get_instance_id()
	var c: Variant = _sq_role_cache.get(sid)
	if c is Dictionary and t - float((c as Dictionary).get("at", -99.0)) < 5.0:
		return c as Dictionary
	# 原版 squad 自带 medical 标记（探针 squad_probe.txt 确认）：
	# 有就直接采信，连逐人扫都省掉；只有读不到标记时才退回逐人识别
	var mv: Variant = _get(sq, "medical")
	var med := 0
	if mv != null:
		med = 1 if bool(mv) else 0
	var eng := false
	for u in _members_of(sq):
		if not eng and _is_engineer(u as Node):
			eng = true
		if mv == null and _is_medic(u as Node):
			med += 1
	var rec := {"med": med, "eng": eng, "at": t}
	_sq_role_cache[sid] = rec
	return rec


## 活人平均血量（只算活着的成员，避免尸体把均值拉低）
func _avg_hp(sq: Node) -> float:
	var live := _live(_members_of(sq))
	if live.is_empty():
		return 0.0
	var sum := 0.0
	for u in live:
		sum += clampf(float(_get(u, "hp")), 0.0, 100.0)
	return sum / float(live.size())


# ---------------------------------------------------------- 伤员后撤休整

func _is_med_resting(sq: Node) -> bool:
	if not is_instance_valid(sq):
		return false
	var sid := sq.get_instance_id()
	if not _med_rest.has(sid):
		return false
	return t < float((_med_rest[sid] as Dictionary).get("until", 0.0))


## 优先找最近的本方医疗站（HUD 扫出的 medic_tent），没有就退回本方连部/FOB
func _med_point(team: int, from: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var bd := INF
	for fa in _fac:
		if int(fa.get("t", -1)) != team:
			continue
		if not String(fa.get("label", "")).contains("医疗"):
			continue
		var pv: Variant = fa.get("p", Vector3.ZERO)
		if typeof(pv) != TYPE_VECTOR3 or (pv as Vector3) == Vector3.ZERO:
			continue
		var d := (pv as Vector3).distance_to(from)
		if d < bd:
			bd = d
			best = pv as Vector3
	if best != Vector3.ZERO:
		return best
	return co_cp(team)


## 残血班送去医疗站休整。返回 true 表示已下发撤退命令并登记休整
func _try_send_med_rest(team: int, pi: int, sq: Node) -> bool:
	if not is_instance_valid(sq) or not _has_live(sq):
		return false
	# 落后时没有后送：伤员留在前线，宁可换血也不让整排缩回后方
	if _is_behind(team, 5.0):
		return false
	var sc := _node_pos(sq)
	if sc == Vector3.ZERO:
		return false
	if _is_sq_player_locked(sq) or _is_med_resting(sq):
		return false
	if bool(_ls_on.get(team, false)):
		return false                      # 背水一战：没得歇
	# 落后时轻伤不下火线：血线从 55 压到 30；平时按连长风格走
	var hp_lim := MEDIC_HP_URGENT if _is_behind(team) else float(_group_style(team,pi)["med_hp"])
	# 血读不到（0）多半是空班/代理节点，送去只会让排少一个班
	var ahp := _avg_hp(sq)
	if ahp <= 5.0 or ahp >= hp_lim:
		return false
	var pt := _med_point(team, sc)
	if pt == Vector3.ZERO:
		return false
	var dst := pt + Vector3(randf_range(-4.0, 4.0), 0.0, randf_range(-4.0, 4.0))
	var p := _pl(team, pi)
	if not _commit_squad_command(_make_order(
			p, sq, CMD_MOVE, dst, PRIO_PLATOON, -1, -1, MEDIC_REST_SEC)):
		return false
	_med_rest[sq.get_instance_id()] = {
		"sq": sq, "until": t + MEDIC_REST_SEC, "pt": dst,
		"team": team, "pi": pi, "held": false,
	}
	_log_raw("MED rest team=%d %d排 avg_hp=%.0f" % [team, pi + 1, _avg_hp(sq)])
	return true


## 维护休整中的班：到达医疗点转 HOLD，回满血或到期自动归建
func _tick_med_rest() -> void:
	if _med_rest.is_empty():
		return
	for sid in _med_rest.keys():
		var rec: Dictionary = _med_rest[sid]
		var sq: Variant = rec.get("sq")
		if not is_instance_valid(sq) or not _has_live(sq):
			_med_rest.erase(sid)
			continue
		# 血量判定 1 秒一次就够，别每帧扫全组成员
		if t - float(rec.get("hp_at", -99.0)) >= 1.0:
			rec["hp_at"] = t
			if t >= float(rec["until"]) or _avg_hp(sq as Node) >= MEDIC_HP_READY:
				_med_rest.erase(sid)      # 归建：下一轮 _auto_plan 会重新纳入
				continue
		if not bool(rec["held"]):
			var pt: Vector3 = rec["pt"]
			var mpos := _node_pos(sq as Node)
			if mpos != Vector3.ZERO and mpos.distance_to(pt) <= 10.0:
				rec["held"] = true
				var p := _pl(int(rec["team"]), int(rec["pi"]))
				var rem := maxf(float(rec["until"]) - t, 2.0)
				_commit_squad_command(_make_order(
					p, sq as Node, CMD_HOLD, pt, PRIO_PLATOON, -1, -1, rem))


## GO 阶段：突击/压制班有人倒地 -> 对伤员位置拉烟，给原版拖救创造窗口
func _cover_downed(p: Dictionary) -> void:
	var team := int(p["team"])
	var pi := int(p["pi"])
	var key := "%d_%d" % [team, pi]
	if t - float(_med_smoke_at.get(key, -999.0)) < DOWNED_SMOKE_CD:
		return
	var roles: Dictionary = p.get("roles", {})
	var downed_pos := Vector3.ZERO
	for r in [Role.ASSAULT, Role.SUPPRESS]:
		var sq: Variant = roles.get(r)
		if not is_instance_valid(sq):
			continue
		var sn := sq as Node
		# 先用原版 awaiting_rescue() 过滤：没人在等救援就整班跳过，省掉逐人扫
		if sn.has_method("awaiting_rescue") and not bool(sn.call("awaiting_rescue")):
			continue
		for u in _members_of(sn):
			if not is_instance_valid(u) or not (u is Node3D):
				continue
			if bool(_get(u, "dead")) or bool(_get(u, "retired")):
				continue
			if bool(_get(u, "downed")):
				downed_pos = (u as Node3D).global_position
				break
		if downed_pos != Vector3.ZERO:
			break
	if downed_pos == Vector3.ZERO:
		return
	# 优先让拉烟班、其次压制/突击/预备队往伤员脚下拉烟
	for r2 in [Role.SMOKE, Role.SUPPRESS, Role.ASSAULT, Role.RESERVE]:
		var sq2: Variant = roles.get(r2)
		if not is_instance_valid(sq2) or not _has_live(sq2):
			continue
		var sn := sq2 as Node
		if sn.has_method("call_screen") and bool(sn.call("call_screen", downed_pos)):
			_med_smoke_at[key] = t
			_log_raw("MED smoke %d排 -> 掩护倒地伤员" % (pi + 1))
			return


## 最近的据点字母（capture_post.letter），给台词锚定 A点/B点
func _point_of(at: Vector3) -> String:
	var best := ""
	var bd := 1e18
	for p in _posts():
		if p == null or not is_instance_valid(p) or not (p is Node3D):
			continue
		var lt: Variant = (p as Node).get("letter")
		if not (lt is String or lt is StringName):
			continue
		var ls := String(lt).strip_edges()
		if ls == "":
			continue
		var d := (p as Node3D).global_position.distance_squared_to(at)
		if d < bd:
			bd = d
			best = ls
	if best == "":
		return ""
	if best.length() > 2:
		best = best.substr(0, 2)
	return best + "点"


func _posts() -> Array:
	if t - _posts_at < 1.0:
		return _posts_c
	_posts_at = t
	_posts_c.clear()
	var g := _game()
	if g == null:
		return _posts_c
	var root := get_tree().root
	var hud: Variant = root.get_meta("spec_hud") if root.has_meta("spec_hud") else null
	if is_instance_valid(hud) and hud.has_method("indexed_nodes"):
		_posts_c.append_array(hud.call("indexed_nodes", g, "capture_post.gd", 256))
	else:
		# 单独挂载指挥链时保留原来的十秒扫描周期。
		_posts_at = t + 9.0
		_collect_posts(g, _posts_c)
	return _posts_c


func _collect_posts(n: Node, out: Array) -> void:
	if n == null or not is_instance_valid(n):
		return
	var scr: Script = n.get_script()
	if scr != null and scr.resource_path.contains("capture_post"):
		out.append(n)
		return
	for c in n.get_children():
		if out.size() >= 12:
			return
		_collect_posts(c, out)


## 军官名字：优先呼号，其次节点名，都没有用「我」
func _officer_name(uid: int) -> String:
	var u := _unit_of(uid)
	if u == null:
		return "我"
	var d: Variant = _dlg()
	if d != null and (d as Object).has_method("_human_name"):
		var hn: Variant = (d as Object).call("_human_name", u)
		if hn is String and String(hn).strip_edges() != "":
			return String(hn)
	var cs: Variant = u.get("callsign")
	if cs != null and String(cs) != "":
		return String(cs)
	var nm := String(u.name)
	if nm != "":
		return nm.replace("_", " ")
	return "我"


func _unit_of(uid: int) -> Node:
	if uid == 0:
		return null
	var g := _game()
	if g == null:
		return null
	var arr: Variant = g.get("soldiers")
	if not (arr is Array):
		return null
	for u in (arr as Array):
		if is_instance_valid(u) and (u as Node).get_instance_id() == uid:
			return u as Node
	return null


func _enemy_within(team: int, at: Vector3, r: float) -> bool:
	if r <= 0.0:
		return false
	var r2 := r * r
	for pos in _foe_pos(team):
		if pos.distance_squared_to(at) < r2:
			return true
	return false


## 四维战场评分（0~100）：战斗力 30 / 位置 30 / 指挥 20 / 压力 20
## 旧版是 men + coh*0.2 + aggr*8，尺度只有 18~22，任何阈值都会退化成永久锁定或每轮抖动。
func _platoon_score(team: int, pi: int) -> float:
	var key := "%d_%d" % [team, pi]
	if _score_cache.has(key):
		return float(_score_cache[key])
	var v := _score_platoon(team, pi)
	_score_cache[key] = v
	return v


func _score_platoon(team: int, pi: int) -> float:
	var pls: Dictionary = chains.get(team, {}).get("platoons", {})
	var d: Dictionary = pls.get(pi, {})
	var sqs: Variant = d.get("squads", [])
	if not (sqs is Array) or (sqs as Array).is_empty():
		return 0.0
	var arr := sqs as Array
	var men := 0
	var coh_sum := 0.0
	var fw := 0.0
	for sq in arr:
		if not is_instance_valid(sq):
			continue
		men += _live(_members_of(sq as Node)).size()
		coh_sum += float(_coh(sq as Node))
		fw += _fire_weight(sq as Node)
	var n := maxi(arr.size(), 1)
	var centre := _centre_of(arr)
	var p := _pl(team, pi)
	var prof: Dictionary = p["profile"]

	# 兵力按当前排额定人数归一化。
	var men_r := clampf(float(men) / float(_formation.platoon_size), 0.0, 1.0)
	var coh_r := clampf((coh_sum / float(n)) / 100.0, 0.0, 1.0)
	var fw_r := clampf(fw / 20.0, 0.0, 1.0)
	var combat := men_r * 0.5 + coh_r * 0.3 + fw_r * 0.2

	# 2) 位置：离敌越近越好（七成）+ 相对全连正面已偏出侧翼（三成）
	var pos_s := 0.3
	var foe := _nearest_enemy(team, centre)
	if foe != Vector3.ZERO:
		var dist := centre.distance_to(foe)
		pos_s = clampf(1.0 - dist / AUTO_REACH, 0.0, 1.0)
		var tcen := _team_centre(team)
		if tcen != Vector3.ZERO:
			var v_foe := foe - tcen
			var v_me := centre - tcen
			if v_foe.length() > 1.0 and v_me.length() > 1.0:
				var ang := rad_to_deg(absf(v_foe.normalized().angle_to(v_me.normalized())))
				pos_s = pos_s * 0.7 + clampf(ang / 60.0, 0.0, 1.0) * 0.3

	# 3) 指挥：纪律 + 反应；中断 ×0.4，无排长 ×0.2
	var command := clampf((float(prof["discipline"]) + float(prof["reaction"])) * 0.5, 0.0, 1.0)
	if String(p["phase"]) == "INTERRUPT":
		command *= 0.4
	if int(p["uid"]) == 0:
		command *= 0.2

	# 4) 战场压力：60 m 内敌人越多、被压制班越多，越不该当尖刀（取反后计分）
	var supp := 0
	for sq in arr:
		if is_instance_valid(sq) and _supp_count(sq as Node) > 0:
			supp += 1
	var press := clampf(float(_enemy_count(team, centre, 60.0)) / 8.0
		+ float(supp) / float(n) * 0.5, 0.0, 1.0)

	return combat * 30.0 + pos_s * 30.0 + command * 20.0 + (1.0 - press) * 20.0


## 某点半径内的敌兵数（活人，排除已投降/被俘）
func _enemy_count(team: int, at: Vector3, r: float) -> int:
	if r <= 0.0:
		return 0
	var r2 := r * r
	var c := 0
	for pos in _foe_pos(team):
		if pos.distance_squared_to(at) < r2:
			c += 1
	return c


func _flank_target(centre: Vector3, deg: float, dist: float) -> Vector3:
	var a := deg_to_rad(deg)
	return centre + Vector3(cos(a) * dist, 0.0, sin(a) * dist)


## 两个排都只剩 1 个班时合并建制，解决 _sq_to_pl 只增不清
func _retire_group(team: int, pi: int, reason: String) -> void:
	var key := "%d_%d" % [team,pi]
	var records: Array = _lineage.get(team,{}).get("pl",{}).get(pi,[])
	if not records.is_empty() and float(records.back().get("to",-1.0)) < 0.0:
		records.back()["to"] = t
		records.back()["status"] = reason
	if reason.begins_with("合编"):
		_diag["merges"] += 1
	_pl_last_men.erase(key)
	_prev_uid.erase("pl_" + key)
	_convs.erase(key)
	platoons.erase(key)
	_formation.weak_since.erase(key)

## 排长中断时，从邻排抽预备队班去掩护
func _rescue_platoon(p: Dictionary) -> void:
	var team := int(p["team"])
	var pi := int(p["pi"])
	var cp := cp_of(team, pi)
	if cp == Vector3.ZERO:
		return
	for other in platoon_ids(team):
		var oi := int(other)
		if oi == pi:
			continue
		var op := _pl(team, oi)
		var res: Variant = op["roles"].get(Role.RESERVE)
		if not is_instance_valid(res):
			continue
		_write(op, res as Node, CMD_MOVE, cp, PRIO_COMPANY)
		op["roles"][Role.RESERVE] = null
		_say_co_ev(team, "co_rescue", 2, {"src": oi + 1, "dst": pi + 1})
		_queue_ack(team, oi, "ack_rescue", {"src": oi + 1, "dst": pi + 1}, randf_range(1.0, 1.6))
		return


## 唯一阶段切换入口：递增 phase_rev，让延迟中的旧命令自动作废
func _set_phase(p: Dictionary, new_phase: String) -> void:
	if String(p.get("phase", "")) == new_phase:
		return
	p["phase"] = new_phase
	p["phase_rev"] = int(p.get("phase_rev", 0)) + 1
	if new_phase == "IDLE":
		p["rescued"] = false
		p["tac_state"] = PlatoonTacticalState.NORMAL


func _enter(p: Dictionary, ph: Phase, sec: float, why: String) -> void:
	_set_phase(p, String(Phase.keys()[ph]))
	p["timer"] = sec
	p["why"] = why
	# cmd_at 是目标点(Vector3)不是时间戳，无法加秒；中断改为写 HOLD 原地待命
	if ph == Phase.INTERRUPT:
		var roles: Dictionary = p.get("roles", {})
		for r in roles.keys():
			var sq: Variant = roles[r]
			if not is_instance_valid(sq):
				continue
			var at := _node_pos(sq as Node)
			if at != Vector3.ZERO:
				_write(p, sq as Node, CMD_HOLD, at, PRIO_INTERRUPT)
		if not bool(p.get("rescued", false)):
			p["rescued"] = true
			_rescue_platoon(p)


## 突击班崩了就换人：性格激进才压预备队，保守排长收拢
func _check_relief(p: Dictionary) -> void:
	var roles: Dictionary = p["roles"]
	var ass: Variant = roles.get(Role.ASSAULT)
	var res: Variant = roles.get(Role.RESERVE)
	if not is_instance_valid(ass) or not is_instance_valid(res):
		return
	var broken := _is_broken(p)
	if not broken:
		return
	var prof: Dictionary = p["profile"]
	if float(prof["aggression"]) < 0.6:
		return
	roles[Role.ASSAULT] = res
	roles[Role.RESERVE] = null
	p["roles"] = roles
	_issue_roles(p, true)
	_say_p(p, "relief_push", 2)
	print("[chain] relief team=%d pi=%d aggr=%.2f" % [int(p["team"]), int(p["pi"]), float(prof["aggression"])])


# ---------------------------------------------------------------- 对外

func tag_of(sq: Node) -> String:
	for key in platoons.keys():
		var p: Dictionary = platoons[key]
		var roles: Dictionary = p.get("roles", {})
		for r in roles.keys():
			if roles[r] == sq:
				return ROLE_TAG[int(r)]
	return ""


func _tick_watchdog() -> void:
	if not _has_men():
		return
	for team in _teams():
		for pi in platoon_ids(team):
			var p := _pl(team, int(pi))
			for sq_v in platoon_squads(team, int(pi)):
				if not is_instance_valid(sq_v) or not _has_live(sq_v):
					continue
				if bool(_get(sq_v, "player")):
					continue                      # 玩家直操班绝不由防卡死看门狗强推
				var sq := sq_v as Node
				var sid := sq.get_instance_id()
				var pos := _node_pos(sq)
				if pos == Vector3.ZERO:
					continue
				var rec: Dictionary = _stuck.get(sid, {"pos": pos, "since": t, "nudge": 0.0})
				if t < float(rec["nudge"]):
					continue
				# 正在交火（压制/突击且 40m 内有敌人）不算卡死：
				# 钉在掩体里对射本来就不会挪窝，拽走反而毁了它的火力位
				var cm := int(sq.get("cmd"))
				var dr_firm := bool(_get(_get(sq, "drill"), "firm"))
				var tgt_w: Vector3 = p.get("target", Vector3.ZERO)
				if cm == CMD_SUPPRESS and _enemy_within(team, pos, 40.0):
					rec["pos"] = pos
					rec["since"] = t
					_stuck[sid] = rec
					continue
				if cm == CMD_ASSAULT and not dr_firm and (_enemy_within(team, pos, 25.0) or (tgt_w != Vector3.ZERO and pos.distance_to(tgt_w) <= 22.0)):
					rec["pos"] = pos
					rec["since"] = t
					_stuck[sid] = rec
					continue
				if pos.distance_to(rec["pos"]) > WD_STUCK_MOVE and not dr_firm:
					rec["pos"] = pos
					rec["since"] = t
					_stuck[sid] = rec
					_rescue_at.erase(sid)
					continue
				var rescuing := _rescuing(sq)
				var dig_prot := _is_digging(p, sq)
				var hold_ok := cm == CMD_HOLD and (String(p.get("phase", "")) == "HOLD" or dig_prot)
				if not hold_ok and cm == CMD_HOLD and String(p.get("phase", "")) == "GO" and not _is_behind(team):
					var roles_w: Dictionary = p.get("roles", {})
					if roles_w.get(Role.SUPPRESS) == sq and tgt_w != Vector3.ZERO and pos.distance_to(tgt_w) <= 55.0:
						hold_ok = true
				if (hold_ok or _is_squad_digging(sq)) and not rescuing:
					rec["pos"] = pos
					rec["since"] = t
					continue                      # 巩固固守 / 正在挖壕 / 顺风局近点架枪压制不算卡死
				var stuck_for := t - float(rec["since"])
				if rescuing and not _rescue_at.has(sid):
					_rescue_at[sid] = t
				var wait := WD_RESCUE_SEC if rescuing else (WD_STUCK_SEC * 0.5 if dr_firm else WD_STUCK_SEC)
				if stuck_for >= wait:
					_unstick(team, int(pi), p, sq, pos)
					_diag["stuck"] += 1
					rec["pos"] = pos
					rec["since"] = t
					rec["nudge"] = t + 2.5
					_stuck[sid] = rec
				if rescuing and t - float(_rescue_at.get(sid, t)) >= WD_GIVEUP_SEC:
					_abort_rescue(p, sq)
					_rescue_at.erase(sid)


func _rescuing(sq: Node) -> bool:
	if bool(_get(sq, "force_rescue")):
		return true
	var r: Variant = _get(sq, "rescuer")
	return r != null and is_instance_valid(r as Object)


func _unstick(team: int, pi: int, p: Dictionary, sq: Node, pos: Vector3) -> void:
	var tgt_u: Vector3 = p.get("target", Vector3.ZERO)
	# 1) 旁边有友军车：有空位且能动 -> 让车往前挪 4.5m 把尾门让出来（距目标远时仍继续推步兵）
	var v := _near_veh(team, pos, 14.0)
	if v != null:
		var space := _veh_space(v)
		var mob := float(_get(v, "mobility"))
		if space > 0 and mob >= 0.5:
			var fwd := -(v as Node3D).global_transform.basis.z
			if _veh_order(v, (v as Node3D).global_position + fwd * WD_JUMP):
				_diag["unstick_veh"] += 1
				if tgt_u == Vector3.ZERO or pos.distance_to(tgt_u) <= 25.0:
					return
		if space <= 0 or mob < 0.5:
			# 车满/趴窝，别再傻等，把人带走
			var dir := pos - (v as Node3D).global_position
			dir.y = 0.0
			if dir.length() < 1.0:
				dir = Vector3(1.0, 0.0, 0.0)
			var away := pos + dir.normalized() * 10.0
			_commit_squad_command(_make_order(p, sq, CMD_MOVE, away, PRIO_PLAYER, -1, -1, 3.0))
			_diag["unstick"] += 1
			return
	# 2) CMD_CAPTURE / CMD_HOLD / CMD_ASSAULT / CMD_SUPPRESS 停在目标圈外（>14m）卡死时直接向目标方向强推
	var cm_u := int(sq.get("cmd"))
	if tgt_u != Vector3.ZERO and pos.distance_to(tgt_u) > 14.0 and (cm_u == CMD_CAPTURE or cm_u == CMD_HOLD or cm_u == CMD_ASSAULT or cm_u == CMD_MOVE or cm_u == CMD_SUPPRESS):
		var step_dir := tgt_u - pos
		step_dir.y = 0.0
		if step_dir.length() > 1.0:
			var relay_lim := CAPTURE_RELAY_URGENT_R if _is_behind(team) else CAPTURE_RELAY_R
			var h_u := _nearest_hostile_post(team, pos, relay_lim)
			if h_u != Vector3.ZERO:
				_commit_squad_command(_make_order(p, sq, CMD_CAPTURE, h_u, PRIO_PLAYER, -1, -1, 6.0))
			else:
				_commit_squad_command(_make_order(p, sq, CMD_MOVE, tgt_u, PRIO_PLAYER, -1, -1, 5.0))
			_diag["unstick"] += 1
			return
	# 3) 侧向脱困：绕开墙角/残骸/门口
	var ang := randf() * TAU
	var esc := pos + Vector3(cos(ang) * WD_JUMP, 0.0, sin(ang) * WD_JUMP)
	_commit_squad_command(_make_order(p, sq, CMD_MOVE, esc, PRIO_PLAYER, -1, -1, 2.0))
	_diag["unstick"] += 1


## 救援拖太久还没拉回来 -> 放弃，别为了一个人搭进整班
func _abort_rescue(p: Dictionary, sq: Node) -> void:
	var at := _node_pos(sq)
	if at != Vector3.ZERO:
		_write(p, sq, CMD_HOLD, at, PRIO_PLATOON)
	_diag["rescue_abort"] += 1
	_log_raw("[chain] rescue abort pi=%d (%s)" % [int(p["pi"]), String(sq.name)])


func _veh_list() -> Array:
	# 注意：缓存条件不能带 "非空"，否则场上没车时每个班都会重扫一遍全树（实测会冻帧）
	if t - _veh_at < 3.0:
		return _veh_c
	_veh_at = t
	_veh_c.clear()
	var g := _game()
	if g == null:
		return _veh_c
	# 优先用 game 自己的载具表
	var arr: Variant = g.get("hulls")
	if arr is Array:
		for v in (arr as Array):
			if is_instance_valid(v) and _veh_ok(v as Node):
				_veh_c.append(v)
		return _veh_c
	for v in _scene_nodes(g, "vehicles/vehicle.gd", 2048):
		if _veh_ok(v):
			_veh_c.append(v)
	return _veh_c


func _veh_ok(n: Node) -> bool:
	var scr: Script = n.get_script()
	if scr == null or not scr.resource_path.ends_with("vehicles/vehicle.gd"):
		return false
	if bool(_get(n, "dressing")) or bool(_get(n, "dead")):
		return false
	return float(_get(n, "hp")) > 0.0


func _near_veh(team: int, pos: Vector3, r: float) -> Node:
	var best: Node = null
	var bd := r
	for v in _veh_list():
		if not is_instance_valid(v) or not (v is Node3D):
			continue
		if int(_num_of(v, "team")) != team:
			continue
		var d := (v as Node3D).global_position.distance_to(pos)
		if d < bd:
			bd = d
			best = v as Node
	return best


## 乘员舱还剩几个位置（含车顶）
func _veh_space(v: Node) -> int:
	var bay: Variant = v.get("bay")
	if bay == null or not is_instance_valid(bay as Object):
		return 0
	var bo := bay as Object
	var cap := 0
	if bo.has_method("inside_capacity"):
		cap += int(bo.call("inside_capacity"))
	if bo.has_method("top_capacity"):
		cap += int(bo.call("top_capacity"))
	var used := 0
	var ins: Variant = bo.get("inside")
	if ins is Array:
		used += (ins as Array).size()
	var top: Variant = bo.get("on_top")
	if top is Array:
		used += (top as Array).size()
	return cap - used


func _veh_order(v: Node, dst: Vector3) -> bool:
	if not v.has_method("order_to"):
		return false
	var arity := _arity_of(v, "order_to")
	if arity >= 2:
		v.call("order_to", dst, false)
		return true
	if arity == 1:
		v.call("order_to", dst)
		return true
	return false


## ---------------------------------------------------------------- 背水一战
func _alive_team(team: int) -> int:
	var g := _game()
	if g == null:
		return 0
	var arr: Variant = g.get("soldiers")
	if not (arr is Array):
		return 0
	var c := 0
	for u in (arr as Array):
		if not is_instance_valid(u):
			continue
		if int(_num_of(u, "team")) != team:
			continue
		if bool(_get(u, "dead")) or bool(_get(u, "retired")):
			continue
		if bool(_get(u, "surrendered")) or bool(_get(u, "cuffed")):
			continue
		c += 1
	return c


## 据点是否全丢（本方没有任何一面活着的旗）
func _posts_lost(team: int) -> bool:
	for po in _post:
		if int(po.get("t", -1)) != team:
			continue
		if bool(po.get("x", false)):
			continue
		return false
	return true


## 本方是否已丢光全部战旗据点
func _all_flags_lost(team: int) -> bool:
	var views := _post_views()
	if views.is_empty():
		return false
	for v in views:
		if bool(v.get("dead", false)):
			continue
		if int(v.get("team", -1)) == team:
			return false
	return true


## 非征服模式 / 拿不到 tickets 节点时，开局 60s 后若全旗尽失且兵力不及最强敌方 40% 也触发残局冲锋危机
func _enemy_alive_max(team: int) -> int:
	var best := 0
	for tm in _teams():
		if tm == team:
			continue
		best = maxi(best, _alive_team(tm))
	return best


func _enemy_ticket_max(tk: Variant, team: int) -> float:
	var best := 0.0
	for i in range(tk.size()):
		if i == team:
			continue
		best = maxf(best, float(tk[i]))
	return best


func _enemy_bleed_min(bl: Variant, team: int) -> float:
	var best := INF
	for i in range(bl.size()):
		if i == team:
			continue
		best = minf(best, float(bl[i]))
	return 0.0 if best == INF else best


func _no_ticket_ls_crisis(team: int, flags_lost: bool) -> bool:
	if (t - _match_t0) < 60.0 or not flags_lost:
		return false
	var my_men := _alive_team(team)
	var en_men := _enemy_alive_max(team)
	return my_men > 0 and en_men >= 15 and float(my_men) <= float(en_men) * 0.40


## 残局票数危机：本方票数跌破 LS_TICKET_LOW 且大劣势并伴随全点失守/票数见底
func _ticket_ls_crisis(team: int, flags_lost: bool) -> bool:
	var cq := _conq()
	if cq == null:
		return _no_ticket_ls_crisis(team, flags_lost)
	var tk: Variant = cq.get("tickets")
	var tv := typeof(tk)
	if tv != TYPE_ARRAY and tv != TYPE_PACKED_INT32_ARRAY and tv != TYPE_PACKED_FLOAT32_ARRAY and tv != TYPE_PACKED_INT64_ARRAY:
		return _no_ticket_ls_crisis(team, flags_lost)
	if tk.size() <= team or tk.size() < 2:
		return _no_ticket_ls_crisis(team, flags_lost)
	var my_t := float(tk[team])
	var en_t := _enemy_ticket_max(tk, team)
	# 同时读取原版 RtsConquest.bleed（每秒失血率）：劣势掉血过快时提前进入抢点危机
	var bleed_bad := false
	var bl: Variant = cq.get("bleed")
	if (bl is Array or bl is PackedFloat32Array) and bl.size() > team and bl.size() >= 2:
		if float(bl[team]) > _enemy_bleed_min(bl, team) + 0.08 and my_t <= LS_TICKET_LOW + 12.0:
			bleed_bad = true
	if (en_t - my_t) >= 40.0:
		return true
	if (en_t - my_t) >= 35.0 and (flags_lost or bleed_bad or my_t <= 105.0):
		return true
	if flags_lost and (en_t - my_t) >= 22.0 and my_t <= 80.0:
		return true
	if my_t > LS_TICKET_LOW and not bleed_bad:
		return false
	if (en_t - my_t) < LS_TICKET_GAP and not bleed_bad:
		return false
	return flags_lost or my_t <= 22.0 or bleed_bad


func _check_last_stand() -> void:
	for team in _teams():
		_ensure_team_state(team)
		var alive := _alive_team(team)
		if alive <= 0:
			continue
		_start_men[team] = maxi(int(_start_men.get(team, 0)), alive)
		if (t - _match_t0) < 45.0:
			continue
		var peak := maxi(int(_start_men[team]), 1)
		var thin := alive <= maxi(LS_MIN, int(float(peak) * LS_RATIO))
		var flags_lost := _all_flags_lost(team)
		var cp := co_cp(team)
		var fob_threat := _contested(_fob, team, cp) or (cp != Vector3.ZERO and _enemy_within(team, cp, LS_FOB_FOE_R))
		var doomed := flags_lost and _posts_lost(team) and fob_threat
		var ticket_crisis := _ticket_ls_crisis(team, flags_lost)
		if bool(_ls_on.get(team, false)):
			# 打完收工：场上无敌军，或危机已彻底解除 -> 退出死守恢复正常指挥
			var centre := _team_centre(team)
			if centre == Vector3.ZERO or _foe_pos(team).is_empty() or (not thin and not doomed and not ticket_crisis):
				_ls_on[team] = false
				_ls_mode[team] = ""
				_log_raw("[chain] last stand over team=%d" % team)
				continue
			_enforce_last_stand(team, centre)
			continue
		if not (thin or doomed or ticket_crisis):
			continue
		_enter_last_stand(team, doomed or ticket_crisis)


func _enter_last_stand(team: int, doomed: bool) -> void:
	var c: Dictionary = company.get(team, {})
	var prof := _profile(int(c.get("uid", 0)))
	var mode := "hold"
	var flags_lost := _all_flags_lost(team)
	# 全线失旗或票数危机时无条件强冲夺点（不因指挥官偏稳健而缩回出生点）；其余残局再按侵略性决定
	if flags_lost or _ticket_ls_crisis(team, flags_lost) \
			or float(prof.get("aggression", 0.5)) > float(prof.get("discipline", 0.5)) + 0.15:
		mode = "charge"
	_ls_on[team] = true
	_ls_mode[team] = mode
	var fm_ls := _fort_mgr()
	if mode == "charge" and fm_ls != null:
		for pi_ls in platoon_ids(team):
			if _is_field_ordered(team, int(pi_ls)):
				continue
			fm_ls.call("clear_platoon_build_orders", _pl(team, int(pi_ls)))
	_diag["last_stand"] += 1
	print("[chain] last stand team=%d mode=%s doomed=%s" % [team, mode, str(doomed)])
	var mt_ls := String(_map().get("title", ""))
	var ls_pre := ("「%s」" % mt_ls) if mt_ls != "" else ""
	_push_radio(team, "连部", "%s兵力告急，转入背水一战（%s）" % [ls_pre, "固守" if mode == "hold" else "反扑"], "bad")
	_say_co_ev(team, "last_stand_hold" if mode == "hold" else "last_stand_charge", 2, {})
	var pis := platoon_ids(team)
	if not pis.is_empty():
		var pi := int(pis[0])
		_queue_ack(team, pi, "ack_last_stand", {"pi": pi + 1}, randf_range(0.9, 1.3))


## 死守/反冲锋的实际接管：hold 收拢保家，charge 主动驱使班组反抢最近敌旗/冲击最近敌军
func _enforce_last_stand(team: int, centre: Vector3) -> void:
	var mode := String(_ls_mode.get(team, "hold"))
	var anchor := co_cp(team)
	if anchor == Vector3.ZERO:
		anchor = centre
	var i := 0
	for pi in platoon_ids(team):
		var pi_i := int(pi)
		if _is_field_ordered(team, pi_i) or float(_manual.get("%d_%d" % [team, pi_i], 0.0)) > t:
			continue
		var p := _pl(team, pi_i)
		for sq in platoon_squads(team, pi_i):
			if not is_instance_valid(sq) or not _has_live(sq):
				continue
			if _is_sq_player_locked(sq as Node):
				continue
			var pos := _node_pos(sq as Node)
			if pos == Vector3.ZERO:
				continue
			var cmd := int(sq.get("cmd"))
			i += 1
			if mode == "hold":
				# 撤 / 跑 / 离孤点太远 -> 拉回来死守
				if cmd == CMD_WITHDRAW or cmd == CMD_MOVE or pos.distance_to(anchor) > LS_RADIUS:
					var ang := float(i) * 2.39996
					var at := anchor + Vector3(cos(ang) * 6.0, 0.0, sin(ang) * 6.0)
					_write(p, sq as Node, CMD_HOLD, at, PRIO_INTERRUPT, 2)
			else:
				var hpost := _nearest_hostile_post(team, pos, 9999.0)
				if hpost != Vector3.ZERO:
					var dp := pos.distance_to(hpost)
					var dr_firm_ls := bool(_get(_get(sq, "drill"), "firm"))
					var at_v: Variant = sq.get("cmd_at")
					var at_far := not (at_v is Vector3) or (at_v as Vector3).distance_to(hpost) > 28.0
					var c_cmd := CMD_CAPTURE if dp <= CAPTURE_RELAY_URGENT_R else CMD_MOVE
					if cmd == CMD_WITHDRAW or cmd == CMD_HOLD or cmd == CMD_SUPPRESS or cmd == 0 \
							or cmd == CMD_FLANK_L or cmd == CMD_FLANK_R \
							or (cmd == CMD_ASSAULT and dp > 35.0) \
							or dr_firm_ls or at_far or (dp <= CAPTURE_RELAY_URGENT_R and cmd != CMD_CAPTURE):
						_write(p, sq as Node, c_cmd, hpost, PRIO_INTERRUPT)
				else:
					var foe := _nearest_enemy(team, pos)
					if foe != Vector3.ZERO and (cmd == CMD_WITHDRAW or cmd == CMD_HOLD or cmd == 0):
						_write(p, sq as Node, CMD_ASSAULT, foe, PRIO_INTERRUPT)


func _pl(team: int, pi: int) -> Dictionary:
	var key := "%d_%d" % [team, pi]
	if not platoons.has(key):
		platoons[key] = {
			"team": team, "pi": pi, "uid": 0, "phase": "IDLE", "timer": 0.0, "why": "",
			"go_timer": 0.0, "rep_at": 0.0,
			"chain_rev": 0, "phase_rev": 0, "rescued": false,
			"target": Vector3.ZERO, "rally": Vector3.ZERO, "roles": {},
			"profile": {"aggression": 0.5, "discipline": 0.5, "patience": 0.5, "reaction": 0.5},
		}
	return platoons[key]


func _game() -> Node:
	var cur := get_tree().current_scene
	if cur != null and cur.get("pause_menu") != null:
		return cur
	for c in get_tree().root.get_children():
		if c != null and c.get("pause_menu") != null:
			return c
	return null


## 本方是否处于"必须抢点"的紧迫态：票数落后 20 以上，或对手已到 110 票且领先
const AI_NODE_KW := ["ai", "bot", "cpu", "director", "commander", "conquest", "economy", "build", "fort"]
var _ai_probed := false


## 探测原版 AI 玩家（经济/建造/招募）节点与接口，决定走"调参"还是"替它下单"
func _probe_ai_player() -> void:
	if _ai_probed:
		return
	if not FileAccess.file_exists(OS.get_executable_path().get_base_dir().path_join("Defilade-spectator/probe.on")):
		_ai_probed = true
		return
	var g := _game()
	if g == null:
		return
	_ai_probed = true
	var lines := PackedStringArray()
	lines.append("========== Native AI Player Probe ==========")
	_scan_ai_nodes(get_tree().root, 0, lines)
	var out := OS.get_executable_path().get_base_dir().path_join("asset_dump/ai_player_probe.txt")
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f != null:
		for l in lines:
			f.store_line(l)
		f.close()
	print("[chain] ai_player_probe saved: %d lines" % lines.size())


func _scan_ai_nodes(n: Node, depth: int, lines: PackedStringArray) -> void:
	if n == null or not is_instance_valid(n) or depth > 4:
		return
	var scr: Variant = n.get_script()
	if scr is Script:
		var sp := String((scr as Script).resource_path).to_lower()
		var nm := String(n.name).to_lower()
		var hit := (n == _game())
		for kw in AI_NODE_KW:
			if nm.contains(kw) or sp.contains(kw):
				hit = true
				break
		if hit:
			lines.append("\n[%s] %s" % [String(n.name), String((scr as Script).resource_path)])
			for p: Dictionary in (scr as Script).get_script_property_list():
				var pn := String(p.get("name", ""))
				if not pn.begins_with("_") or pn.contains("ai") or pn.contains("supply") or pn.contains("build"):
					lines.append("  var %s: %s" % [pn, type_string(int(p.get("type", TYPE_NIL)))])
			for m: Dictionary in (scr as Script).get_script_method_list():
				var mn := String(m.get("name", ""))
				if mn.contains("ai") or mn.contains("buy") or mn.contains("build") or mn.contains("spawn") or mn.contains("place") or mn.contains("fort") or mn.contains("trench") or mn.contains("recruit"):
					lines.append("  func %s(%d args)" % [mn, (m.get("args", []) as Array).size()])
	for c in n.get_children():
		_scan_ai_nodes(c, depth + 1, lines)


var _conq_ref: Node = null
var _conq_at := -99.0

## conquest 节点：game.conquest 直取，拿不到就递归找 rts_conquest.gd，5 秒缓存
## 跨局状态复位：换局后 _urgent_on 等残留会让"进入抢点态"再也不打印
func _push_radio(team: int, who: String, msg: String, kind: String = "info") -> void:
	if msg == "":
		return
	_radio_buf.append({
		"t": t,
		"team": team,
		"who": who,
		"msg": msg,
		"kind": kind,
	})
	if _radio_buf.size() > 16:
		_radio_buf.remove_at(0)


func drain_radio_feed() -> Array:
	if _radio_buf.is_empty():
		return []
	var out: Array = _radio_buf.duplicate(true)
	_radio_buf.clear()
	return out


func fort_status_at(team: int, center: Vector3) -> Dictionary:
	var fm := _fort_mgr()
	if fm == null or team < 0:
		return {"total": 0, "done": 0, "open": 0, "house": false, "feat": 0}
	var res: Variant = fm.call("fort_status_at", team, center)
	return res as Dictionary if res is Dictionary else {"total": 0, "done": 0, "open": 0, "house": false, "feat": 0}


func _is_sq_player_locked(sq: Node) -> bool:
	if not is_instance_valid(sq) or not bool(sq.get("player")):
		return false
	var tm := int(sq.get("team"))
	return not bool(_ai_delegated_teams.get(tm, false))


func is_team_delegated(team: int) -> bool:
	return bool(_ai_delegated_teams.get(team, false))


func team_has_player_squads(team: int) -> bool:
	var g := _game()
	if g == null:
		return false
	var pt_v: Variant = g.get("player_team")
	if pt_v != null and int(pt_v) == team:
		return true
	var sqs_v: Variant = g.get("squads")
	if sqs_v is Array:
		for sq in (sqs_v as Array):
			if is_instance_valid(sq) and int((sq as Node).get("team")) == team and bool((sq as Node).get("player")):
				return true
	return false


func delegate_team_to_ai(team: int, on: bool) -> void:
	if is_split_window():
		_ai_delegated_teams[team] = on
		var om_w := orders_mgr()
		if om_w != null and om_w.has_method("queue_split_cmd"):
			om_w.call("queue_split_cmd", {"op": "delegate_team", "team": team, "on": on})
		return
	_ai_delegated_teams[team] = on
	var om := orders_mgr()
	if om != null and on:
		om.call("release_all", team)
	var tm_lbl := _team_label(team) if has_method("_team_label") else ("蓝方" if team == 0 else ("红方" if team == 1 else "叛军"))
	if on:
		_push_radio(team, _head_title(team), "%s 已交由 AI 指挥链托管，立即执行自主作战" % tm_lbl, "ok")
		_auto_at = minf(_auto_at, t + 0.2)
		_log_raw("DELEGATE team=%d ON (交回AI指挥链托管)" % team)
	else:
		for pi_v in platoon_ids(team):
			release_player_platoon(team, int(pi_v))
		_push_radio(team, _head_title(team), "%s 已收回玩家手动控制权" % tm_lbl, "info")
		_log_raw("DELEGATE team=%d OFF (收回手动控制)" % team)


func is_split_window() -> bool:
	var om := orders_mgr()
	return om != null and om.has_method("is_split_window") and bool(om.call("is_split_window"))


func is_split_child() -> bool:
	var om := orders_mgr()
	return om != null and om.has_method("is_split_child") and bool(om.call("is_split_child"))


func is_sim_readonly() -> bool:
	var om := orders_mgr()
	return om != null and om.has_method("is_sim_client_readonly") and bool(om.call("is_sim_client_readonly"))


func _poll_split_commands() -> void:
	var om := orders_mgr()
	if om == null or not om.has_method("split_cmd_path"):
		return
	var fp := String(om.call("split_cmd_path"))
	if fp == "" or not FileAccess.file_exists(fp):
		return
	var rf := FileAccess.open(fp, FileAccess.READ)
	if rf == null:
		return
	var txt := rf.get_as_text()
	rf.close()
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return
	var cmds_v: Variant = (parsed as Dictionary).get("cmds")
	if not (cmds_v is Array):
		return
	for c_v in (cmds_v as Array):
		if not (c_v is Dictionary):
			continue
		var cmd := c_v as Dictionary
		var seq := int(cmd.get("seq", 0))
		if seq <= _ipc_cmd_seen:
			continue
		_ipc_cmd_seen = seq
		var op := String(cmd.get("op", ""))
		if op == "create_order":
			var tp_a: Variant = cmd.get("target")
			var tp := Vector3.ZERO
			if tp_a is Array and (tp_a as Array).size() >= 3:
				tp = Vector3(float((tp_a as Array)[0]), float((tp_a as Array)[1]), float((tp_a as Array)[2]))
			var mpis: Array = (cmd.get("manual_pis", []) as Array).duplicate()
			om.call("create_order", int(cmd.get("team", 0)), String(cmd.get("type", "attack")), tp, mpis, String(cmd.get("pt_label", "")))
		elif op == "cancel_order":
			om.call("cancel_order", int(cmd.get("oid", 0)))
		elif op == "release_all":
			om.call("release_all", int(cmd.get("team", -1)))
		elif op == "reinforce_blocked":
			om.call("reinforce_blocked_order", int(cmd.get("oid", 0)))
		elif op == "delegate_team":
			delegate_team_to_ai(int(cmd.get("team", 0)), bool(cmd.get("on", false)))
		elif op == "spectate_lock":
			om.set("spectate_lock", bool(cmd.get("on", false)))
	_publish_split_state()


func _publish_split_state() -> void:
	var om := orders_mgr()
	if om == null or not om.has_method("split_state_path"):
		return
	var fp := String(om.call("split_state_path"))
	if fp == "":
		return
	var dir_p := ProjectSettings.globalize_path("user://solo_split")
	DirAccess.make_dir_recursive_absolute(dir_p)
	var sums := {}
	for tm in _teams():
		var arr_s: Array = []
		for row_v in platoon_hud_summary(int(tm)):
			if not (row_v is Dictionary):
				continue
			var rd := row_v as Dictionary
			var tv: Variant = rd.get("target", Vector3.ZERO)
			var tp := tv as Vector3 if tv is Vector3 else Vector3.ZERO
			arr_s.append({
				"pi": int(rd.get("pi", 0)),
				"phase": String(rd.get("phase", "IDLE")),
				"tac": int(rd.get("tac", 0)),
				"tac_lbl": String(rd.get("tac_lbl", "")),
				"target": [tp.x, tp.y, tp.z],
				"pt": String(rd.get("pt", "")),
				"live": int(rd.get("live", 0)),
				"peak": int(rd.get("peak", 0)),
				"loss_pct": int(rd.get("loss_pct", 0)),
				"formation_label": String(rd.get("formation_label", "")),
				"is_main": bool(rd.get("is_main", false)),
			})
		sums[str(int(tm))] = arr_s
	var deleg := {}
	for k in _ai_delegated_teams.keys():
		deleg[str(int(k))] = bool(_ai_delegated_teams[k])
	var payload := {
		"t": t,
		"orders_snap": om.call("export_split_snapshot"),
		"delegated": deleg,
		"summaries": sums,
		"radio": drain_radio_feed(),
	}
	var wf := FileAccess.open(fp, FileAccess.WRITE)
	if wf != null:
		wf.store_string(JSON.stringify(payload))
		wf.close()


func _poll_split_state() -> void:
	var om := orders_mgr()
	if om == null or not om.has_method("split_state_path"):
		return
	var fp := String(om.call("split_state_path"))
	if fp == "" or not FileAccess.file_exists(fp):
		return
	var rf := FileAccess.open(fp, FileAccess.READ)
	if rf == null:
		return
	var parsed: Variant = JSON.parse_string(rf.get_as_text())
	rf.close()
	if not (parsed is Dictionary):
		return
	var d := parsed as Dictionary
	var os_v: Variant = d.get("orders_snap")
	if os_v is Dictionary and om.has_method("apply_split_snapshot"):
		om.call("apply_split_snapshot", os_v as Dictionary)
	var dg_v: Variant = d.get("delegated")
	if dg_v is Dictionary:
		for k in (dg_v as Dictionary).keys():
			_ai_delegated_teams[int(k)] = bool((dg_v as Dictionary)[k])
	var sm_v: Variant = d.get("summaries")
	if sm_v is Dictionary:
		var out_sum := {}
		for tk in (sm_v as Dictionary).keys():
			var rows_out: Array = []
			var rv: Variant = (sm_v as Dictionary)[tk]
			if rv is Array:
				for row_v in (rv as Array):
					if not (row_v is Dictionary):
						continue
					var rd := row_v as Dictionary
					var ta: Variant = rd.get("target")
					var tp := Vector3.ZERO
					if ta is Array and (ta as Array).size() >= 3:
						tp = Vector3(float((ta as Array)[0]), float((ta as Array)[1]), float((ta as Array)[2]))
					var copy_r := rd.duplicate(true)
					copy_r["target"] = tp
					rows_out.append(copy_r)
			out_sum[int(tk)] = rows_out
		_split_snap_summary = out_sum
	var rad_v: Variant = d.get("radio")
	if rad_v is Array:
		for ev_v in (rad_v as Array):
			if ev_v is Dictionary:
				_radio_buf.append(ev_v)
		while _radio_buf.size() > 16:
			_radio_buf.remove_at(0)


func platoon_hud_summary(team: int) -> Array:
	if is_split_window() and _split_snap_summary.has(team):
		var sv: Variant = _split_snap_summary[team]
		if sv is Array and not (sv as Array).is_empty():
			return sv as Array
	var out: Array = []
	for pi_v in platoon_ids(team):
		var pi := int(pi_v)
		var p := _pl(team, pi)
		var sqs := platoon_squads(team, pi)
		var live_men := 0
		for sq in sqs:
			if is_instance_valid(sq):
				live_men += _live(_members_of(sq as Node)).size()
		var peak := maxi(int(p.get("peak_men", live_men)), live_men)
		p["peak_men"] = peak
		var loss_pct := int(round(float(maxi(peak - live_men, 0)) / float(maxi(peak, 1)) * 100.0)) if peak > 0 else 0
		var tgt: Vector3 = p.get("target", Vector3.ZERO)
		var pt_s := _point_of(tgt) if tgt != Vector3.ZERO else ""
		out.append({
			"pi": pi,
			"phase": String(p.get("phase", "IDLE")),
			"tac": platoon_tactical_state(team, pi),
			"tac_lbl": platoon_tactical_label(team, pi),
			"target": tgt,
			"pt": pt_s,
			"live": live_men,
			"peak": peak,
			"loss_pct": loss_pct,
			"formation_label":formation_pi_label(team,pi),
			"is_main": is_main_effort(team,pi),
		})
	return out


func platoon_tac_lines(team_filter: int = -1) -> Array:
	var out: Array = []
	var teams := [team_filter] if (team_filter >= 0 and team_filter <= 2) else _teams()
	for tm_v in teams:
		var tm := int(tm_v)
		for pi_v in platoon_ids(tm):
			var pi := int(pi_v)
			var p := _pl(tm, pi)
			if p.is_empty():
				continue
			var tgt: Vector3 = p.get("target", Vector3.ZERO)
			var tac := platoon_tactical_state(tm, pi)
			var roles: Dictionary = p.get("roles", {})
			for r in roles.keys():
				var sq_v: Variant = roles[r]
				if not is_instance_valid(sq_v) or not _has_live(sq_v):
					continue
				var sn := sq_v as Node
				var from_p := _node_pos(sn)
				if from_p == Vector3.ZERO:
					continue
				var to_p: Vector3 = tgt
				var obj_v: Variant = sn.get("objective")
				if obj_v is Vector3 and (obj_v as Vector3) != Vector3.ZERO and (obj_v as Vector3).length_squared() < 1e8:
					to_p = obj_v as Vector3
				if to_p == Vector3.ZERO:
					to_p = from_p
				out.append({
					"team": tm,
					"pi": pi,
					"role": int(r),
					"from": from_p,
					"to": to_p,
					"tac": tac,
					"is_main": is_main_effort(tm,pi),
					"cmd": int(sn.get("cmd")),
				})
	return out


func reset_match() -> void:
	_formation.reset()
	duty.clear()
	chains.clear()
	platoons.clear()
	company = {
		0: {"uid": 0, "disrupt": 0.0, "degraded": false, "chain_rev": 0},
		1: {"uid": 0, "disrupt": 0.0, "degraded": false, "chain_rev": 0},
		2: {"uid": 0, "disrupt": 0.0, "degraded": false, "chain_rev": 0},
	}
	_map_info.clear()
	_map_at = -999.0
	_map_briefed.clear()
	_orig_sq_to_pl.clear()
	_curr_sq_to_pl.clear()
	_sq_active_order.clear()
	_cc_expect.clear()
	_manual.clear()
	_order_pl.clear()
	_sync_at = 0.0
	_prev_uid.clear()
	_prev_role.clear()
	_role_at.clear()
	_last_main.clear()
	_last_main_say.clear()
	_score_cache.clear()
	_fire_at.clear()
	_pl_req_at.clear()
	_smoke_sq_fail.clear()
	_stuck.clear()
	_rescue_at.clear()
	_veh_c.clear()
	_veh_at = -999.0
	_posts_c.clear()
	_posts_at = -999.0
	_urgent_on.clear()
	_urgent_say_at.clear()
	_behind_cache.clear()
	_tick_dbg.clear()
	_prof_cache.clear()
	_conq_ref = null
	_conq_at = -99.0
	_dlg_ref = null
	_dlg_at = -99.0
	_rc_c = null
	_rc_at = -99.0
	_net_c = null
	_net_at = -99.0
	_fe_tick_at = -99.0
	_radio_buf.clear()
	_ai_delegated_teams.clear()
	_ipc_cmd_seen = 0
	_ipc_poll_at = -99.0
	_ipc_pub_at = -99.0
	_split_snap_summary.clear()
	if _fort_mgr_ref != null:
		_fort_mgr_ref.call("reset")
	if _orders_mgr_ref != null:
		_orders_mgr_ref.call("reset")
	_recruit_team_at.clear()
	_saving_for_heli = {0: false, 1: false, 2: false}
	_heli_pad_cd.clear()
	_recruit_at = t + 18.0
	_next_refresh = t
	_auto_at = t + 0.5
	_match_t0 = t
	_ls_at = t + LS_EVERY
	_watch_at = t + WD_EVERY
	_convs.clear()
	_pending.clear()
	_manual.clear()
	_start_men.clear()
	_ls_on = {0: false, 1: false, 2: false}
	_ls_mode = {0: "", 1: "", 2: ""}
	_say_cd.clear()
	_skip_logged.clear()
	_distress_at.clear()
	_med_smoke_at.clear()
	_state_at = -99.0
	_lineage = {0: {"co": [], "pl": {}}, 1: {"co": [], "pl": {}}, 2: {"co": [], "pl": {}}}
	_pl_last_men.clear()


func _conq() -> Node:
	if _attached(_conq_ref):
		return _conq_ref
	if t < _conq_at:
		return null
	_conq_at = t + 5.0
	var g := _game()
	if g == null:
		return null
	# 沙盒没有票数是正常情况。按正式版接口和索引查询，不遍历所有节点找 tickets。
	var sn := _supply_net()
	if sn != null:
		_conq_ref = _attached_child(sn, "rts_conquest")
		if _conq_ref != null:
			return _conq_ref
	_conq_ref = _attached_child(g, "conquest")
	if _conq_ref == null:
		_conq_ref = _find_script_node(g, "rts_conquest.gd")
	if _conq_ref == null and sn != null and not g.is_ancestor_of(sn):
		_conq_ref = _find_script_node(sn, "rts_conquest.gd")
	return _conq_ref


func _attached(n: Node) -> bool:
	return is_instance_valid(n) and n.is_inside_tree() and not n.is_queued_for_deletion()


func _attached_child(parent: Node, key: String) -> Node:
	var value: Variant = parent.get(key)
	if typeof(value) == TYPE_OBJECT and is_instance_valid(value) and value is Node and _attached(value):
		return value as Node
	return null


func _scene_nodes(scope: Node, script_name: String, cap: int) -> Array:
	var root := get_tree().root
	var hud: Variant = root.get_meta("spec_hud") if root.has_meta("spec_hud") else null
	if is_instance_valid(hud) and hud.has_method("indexed_nodes"):
		return hud.call("indexed_nodes", scope, script_name, cap)
	# 独立指挥链没有 HUD 时，保留有限搜索。游标单向前移，队列总长受限。
	var out := []
	var queue: Array[Node] = [scope]
	var cursor := 0
	while cursor < queue.size() and out.size() < cap:
		var cur: Node = queue[cursor]
		cursor += 1
		if not _attached(cur):
			continue
		var sc := cur.get_script() as Script
		if sc != null and sc.resource_path.ends_with(script_name):
			out.append(cur)
		for i in mini(cur.get_child_count(), 4000 - queue.size()):
			queue.append(cur.get_child(i))
	return out


func _find_script_node(root: Node, script_name: String) -> Node:
	var nodes := _scene_nodes(root, script_name, 1)
	return null if nodes.is_empty() else nodes[0]


var _behind_cache := {}   # "team:diff" -> {"v": bool, "at": t}


func _is_behind_no_tickets(team: int, diff: float, key: String) -> bool:
	# 非征服模式 / 拿不到 tickets 时，开局 30s 后改按据点归属差 + 活兵力比例兜底判定劣势
	if (t - _match_t0) < 30.0:
		_behind_cache[key] = {"v": false, "at": t}
		return false
	var my_flags := 0
	var en_flag_map := {}
	for pv in _post_views():
		if bool((pv as Dictionary).get("dead", false)):
			continue
		var ft := int((pv as Dictionary).get("team", -2))
		if ft == team:
			my_flags += 1
		elif ft >= 0 and ft != team:
			en_flag_map[ft] = int(en_flag_map.get(ft, 0)) + 1
	var en_flags := 0
	for fk in en_flag_map.keys():
		en_flags = maxi(en_flags, int(en_flag_map[fk]))
	var my_men := _alive_team(team)
	var en_men := _enemy_alive_max(team)
	var v := false
	if diff >= TICKET_URGENT_DIFF:
		# 紧急抢点线：据点落后 >=2 面，或少旗且兵力不及敌方 65%，或兵力跌破敌方 55%
		v = (en_flags >= my_flags + 2) \
			or (en_flags > my_flags and en_men >= 8 and my_men > 0 and float(my_men) < float(en_men) * 0.65) \
			or (en_men >= 12 and my_men > 0 and float(my_men) < float(en_men) * 0.55)
	else:
		# 轻度劣势线：据点落后 >=2 面，或少旗且兵力少于敌方，或兵力不足敌方 70%
		v = (en_flags >= my_flags + 2) \
			or (en_flags > my_flags and my_men < en_men) \
			or (en_men >= 10 and my_men > 0 and float(my_men) < float(en_men) * 0.70)
	_behind_cache[key] = {"v": v, "at": t}
	return v


func _is_behind(team: int, diff: float = TICKET_URGENT_DIFF) -> bool:
	var key := "%d:%.1f" % [team, diff]
	var bc: Variant = _behind_cache.get(key)
	if bc is Dictionary and t - float((bc as Dictionary).get("at", -99.0)) < 1.0:
		return bool((bc as Dictionary)["v"])
	var cq := _conq()
	if cq == null:
		return _is_behind_no_tickets(team, diff, key)
	var tk: Variant = cq.get("tickets")
	var tv := typeof(tk)
	if tv != TYPE_ARRAY and tv != TYPE_PACKED_INT32_ARRAY and tv != TYPE_PACKED_FLOAT32_ARRAY and tv != TYPE_PACKED_INT64_ARRAY:
		return _is_behind_no_tickets(team, diff, key)
	if tk.size() <= team or tk.size() < 2:
		return _is_behind_no_tickets(team, diff, key)
	var my_t := float(tk[team])
	var en_t := _enemy_ticket_max(tk, team)
	# 票数从 150 往下掉：落后者我方剩余 <= TICKET_PANIC_LOW(48) 且比最强敌少 >= 8 票，或失血率显著劣势且已落后 >= 5 票即触发抢点
	var bleed_behind := false
	var bl: Variant = cq.get("bleed")
	if (bl is Array or bl is PackedFloat32Array) and bl.size() > team and bl.size() >= 2:
		if float(bl[team]) > _enemy_bleed_min(bl, team) + 0.08 and (en_t - my_t) >= 5.0:
			bleed_behind = true
	var v := (en_t - my_t >= diff) or (my_t <= TICKET_PANIC_LOW and en_t - my_t >= 8.0) or bleed_behind
	_behind_cache[key] = {"v": v, "at": t}
	return v


## -------------------------------- AI 特种部队 / 直升机招募权重干预
func _rts_commander() -> Node:
	if _attached(_rc_c):
		return _rc_c
	if t < _rc_at:
		return null
	_rc_at = t + 5.0
	var g := _game()
	if g == null:
		return null
	var rv: Variant = g.get("rts_commander")
	if rv is Node and is_instance_valid(rv as Object):
		_rc_c = rv as Node
		return _rc_c
	var root := get_tree().root if get_tree() != null else null
	if root != null:
		var direct := root.get_node_or_null("Main/RtsCommander")
		if direct != null and is_instance_valid(direct):
			_rc_c = direct
			return _rc_c
	_rc_c = _find_script_node(g, "rts_commander.gd")
	return _rc_c


func _supply_net() -> Node:
	if _attached(_net_c):
		return _net_c
	if t < _net_at:
		return null
	_net_at = t + 5.0
	var g := _game()
	if g == null:
		return null
	_net_c = _attached_child(g, "supply")
	if _net_c == null:
		_net_c = _attached_child(g, "supply_net")
	if _net_c != null:
		return _net_c
	var root := get_tree().root if get_tree() != null else null
	if root != null:
		var direct := root.get_node_or_null("Main/Supply")
		if direct != null and is_instance_valid(direct):
			_net_c = direct
			return _net_c
	_net_c = _find_script_node(g, "supply_net.gd")
	return _net_c


func _team_has_player(team: int) -> bool:
	for pi in platoon_ids(team):
		for sq_v in platoon_squads(team, int(pi)):
			if is_instance_valid(sq_v) and bool(_get(sq_v, "player")):
				return true
	return false


func _discover_recruit_pairs(rc: Node) -> void:
	if _recruit_probed:
		return
	_recruit_probed = true
	if not rc.has_method("_unit_tool"):
		_recruit_pairs[TOOL_HIND] = [FAC_HELIPAD, VEH_HIND]
		_recruit_pairs[TOOL_BLACKHAWK] = [FAC_HELIPAD, VEH_BLACKHAWK]
		_recruit_pairs[TOOL_SQ_SF] = [FAC_BARRACKS, UNIT_SQ_SF]
		_recruit_pairs[TOOL_AIRSTRIKE] = [FAC_HELIPAD, UNIT_AIRSTRIKE]
		return
	# HIND=23 (FAC_HELIPAD=3, u=6), BLACKHAWK=52 (FAC_HELIPAD=3, u=16), SQ_SF=83 (FAC_BARRACKS=0, u=230), AIRSTRIKE=46 (FAC_HELIPAD=3, u=200)
	var specs := [
		[TOOL_HIND, VEH_HIND, [FAC_HELIPAD]],
		[TOOL_BLACKHAWK, VEH_BLACKHAWK, [FAC_HELIPAD]],
		[TOOL_SQ_SF, UNIT_SQ_SF, [FAC_BARRACKS, FAC_FACTORY, FAC_HELIPAD]],
		[TOOL_AIRSTRIKE, UNIT_AIRSTRIKE, [FAC_HELIPAD]],
	]
	for sp in specs:
		var tid := int(sp[0])
		var uid_c := int(sp[1])
		var tr_list: Array = sp[2]
		for tr_k in tr_list:
			if int(rc.call("_unit_tool", int(tr_k), uid_c)) == tid:
				_recruit_pairs[tid] = [int(tr_k), uid_c]
				break
	if not _recruit_pairs.has(TOOL_HIND):
		_recruit_pairs[TOOL_HIND] = [FAC_HELIPAD, VEH_HIND]
	if not _recruit_pairs.has(TOOL_BLACKHAWK):
		_recruit_pairs[TOOL_BLACKHAWK] = [FAC_HELIPAD, VEH_BLACKHAWK]
	if not _recruit_pairs.has(TOOL_SQ_SF):
		_recruit_pairs[TOOL_SQ_SF] = [FAC_BARRACKS, UNIT_SQ_SF]
	if not _recruit_pairs.has(TOOL_AIRSTRIKE):
		_recruit_pairs[TOOL_AIRSTRIKE] = [FAC_HELIPAD, UNIT_AIRSTRIKE]


func _team_helipad_count(net: Node, team: int) -> int:
	if net == null:
		return 0
	var fv: Variant = net.get("facilities")
	if not (fv is Array):
		return 0
	var cnt := 0
	for f in (fv as Array):
		if is_instance_valid(f) and int(_get(f, "team")) == team and int(_get(f, "kind")) == FAC_HELIPAD:
			if bool(_get(f, "built")) and (not (f as Object).has_method("orphaned") or not bool((f as Object).call("orphaned"))):
				cnt += 1
	return cnt


func _team_tech_open(net: Node, team: int) -> bool:
	if net == null:
		return true
	if net.has_method("tech_open"):
		return bool(net.call("tech_open", team))
	return true


## 利用 RtsCommander 原生选址与建桩扩展前线 FOB（不走误指 DOCKS=5 的 _place_facility）
func _try_expand_fob(tm: int, rc: Node, net: Node, pers: Variant, bal: float, base_cnt: int) -> bool:
	if base_cnt >= 3 or pers == null or not is_instance_valid(pers as Object):
		return false
	# 逆风/背水或兵力不足 40 人时禁止继续花钱铺第 2/3 座 FOB，先保证正面出兵与补员
	if _is_behind(tm, 5.0) or bool(_ls_on.get(tm, false)):
		return false
	if base_cnt >= 2 and rc.has_method("_men") and int(rc.call("_men", tm)) < 40:
		return false
	if rc.has_method("at_ceiling") and bool(rc.call("at_ceiling", tm, pers)):
		return false
	if rc.has_method("staking_party") and bool(rc.call("staking_party", tm)):
		return false
	var fob_cost := 175.0
	if net != null and net.has_method("fob_price"):
		fob_cost = float(net.call("fob_price", tm))
	if bal < fob_cost + 350.0:
		return false
	if not (rc.has_method("_best_site") and rc.has_method("_start_base")):
		return false
	var site_v: Variant = rc.call("_best_site", tm, [], pers, true)
	if not (site_v is Dictionary) or not (site_v as Dictionary).has("at"):
		return false
	var site_at: Vector3 = (site_v as Dictionary)["at"]
	var built_now := bool(rc.call("_start_base", tm, site_at))
	var started_stake := rc.has_method("staking_party") and bool(rc.call("staking_party", tm))
	if built_now or started_stake:
		_recruit_team_at[tm] = t
		_diag["rec_fob"] += 1
		_log_raw("RECRUIT team=%d -> FOB %s (bases=%d bal=%.0f cost=%.0f)" % [
			tm, "built" if built_now else "staked", base_cnt, bal, fob_cost])
		return true
	return false


func _tick_ai_recruit() -> void:
	var rc := _rts_commander()
	if rc == null or not rc.has_method("_can_buy") or not rc.has_method("_order_unit"):
		return
	_discover_recruit_pairs(rc)
	var net := _supply_net()
	for tm in _teams():
		_ensure_team_state(tm)
		if _team_has_player(tm):
			continue
		if t - float(_recruit_team_at.get(tm, -999.0)) < RECRUIT_CD:
			continue
		var can_b := bool(rc.call("_can_buy", tm))
		var base_cnt := int(rc.call("_bases", tm)) if rc.has_method("_bases") else 1
		var men_cnt := int(rc.call("_men", tm)) if rc.has_method("_men") else 0
		var bal := -1.0
		if net != null:
			if net.has_method("balance"):
				bal = float(net.call("balance", tm))
			else:
				var fsup: Variant = net.get("fsupply")
				if fsup is Dictionary:
					bal = float((fsup as Dictionary).get(tm, -1.0))
		if bal < 0.0:
			bal = 1e9
		var ac := int(rc.call("_aircraft", tm)) if rc.has_method("_aircraft") else 0
		var pads := _team_helipad_count(net, tm)
		var tech := _team_tech_open(net, tm)
		if t - float(_recruit_team_at.get("dbg_%d" % tm, -999.0)) >= 45.0:
			_recruit_team_at["dbg_%d" % tm] = t
			var may_bar := bool(rc.call("_may_build", tm, FAC_BARRACKS)) if rc.has_method("_may_build") else false
			var may_fac := bool(rc.call("_may_build", tm, FAC_FACTORY)) if rc.has_method("_may_build") else false
			var may_res := bool(rc.call("_may_build", tm, FAC_RESEARCH)) if rc.has_method("_may_build") else false
			var may_pad := bool(rc.call("_may_build", tm, FAC_HELIPAD)) if rc.has_method("_may_build") else false
			var p23: Array = _recruit_pairs.get(TOOL_HIND, [FAC_HELIPAD, VEH_HIND])
			var p52: Array = _recruit_pairs.get(TOOL_BLACKHAWK, [FAC_HELIPAD, VEH_BLACKHAWK])
			var p83: Array = _recruit_pairs.get(TOOL_SQ_SF, [FAC_BARRACKS, UNIT_SQ_SF])
			var cp23 := bool(rc.call("_can_produce", tm, int(p23[0]), int(p23[1]))) if rc.has_method("_can_produce") else false
			var cp52 := bool(rc.call("_can_produce", tm, int(p52[0]), int(p52[1]))) if rc.has_method("_can_produce") else false
			var cp83 := bool(rc.call("_can_produce", tm, int(p83[0]), int(p83[1]))) if rc.has_method("_can_produce") else false
			var alw23 := bool(rc.call("_unit_allowed", tm, int(p23[0]), int(p23[1]))) if rc.has_method("_unit_allowed") else false
			var alw52 := bool(rc.call("_unit_allowed", tm, int(p52[0]), int(p52[1]))) if rc.has_method("_unit_allowed") else false
			var alw83 := bool(rc.call("_unit_allowed", tm, int(p83[0]), int(p83[1]))) if rc.has_method("_unit_allowed") else false
			var mp_left := float(net.call("men", tm)) if (net != null and net.has_method("men")) else -1.0
			_log_raw("REC dbg team=%d buy=%s bal=%.0f mp=%.0f bases=%d men=%d pads=%d ac=%d tech=%s may=(B:%s F:%s R:%s H:%s) cp=(HIND:%s BH:%s SF:%s) alw=(HIND:%s BH:%s SF:%s) save=%s" % [
				tm, str(can_b), bal, mp_left, base_cnt, men_cnt, pads, ac, str(tech),
				str(may_bar), str(may_fac), str(may_res), str(may_pad),
				str(cp23), str(cp52), str(cp83), str(alw23), str(alw52), str(alw83),
				str(bool(_saving_for_heli.get(tm, false)))])
		if not can_b or base_cnt <= 0:
			continue
		# 前线至少 8 名活兵才考虑扩展高阶单位/FOB，防止开局死等攒钱断兵
		if men_cnt < 8 or bal < 260.0:
			continue
		var pers: Variant = null
		if rc.has_method("effective"):
			pers = rc.call("effective", tm)
		elif rc.has_method("general"):
			pers = rc.call("general", tm)
		if _try_heli_budget(tm, rc, net, pers, bal, men_cnt, pads, ac):
			continue
		# 0) 前线 FOB 不足 3 座时按原生 _best_site + _start_base 向前扩展
		if _try_expand_fob(tm, rc, net, pers, bal, base_cnt):
			continue
		# 兵力不足或处于劣势/背水期：把预算留给原版补充常规步兵与反坦力量，避免花 2310 强买特种兵/高价单位
		if men_cnt < 24 or _is_behind(tm, 5.0) or bool(_ls_on.get(tm, false)):
			continue
		if not rc.has_method("_can_produce"):
			continue
		var cands: Array = []
		var pair_sf: Array = _recruit_pairs.get(TOOL_SQ_SF, [])
		if pair_sf.size() == 2 and bool(rc.call("_can_produce", tm, int(pair_sf[0]), int(pair_sf[1]))):
			var c_sf := float(rc.call("_unit_cost", int(pair_sf[0]), int(pair_sf[1]), tm)) if rc.has_method("_unit_cost") else 2310.0
			if bal >= c_sf + 150.0:
				cands.append({"tid": TOOL_SQ_SF, "tr": int(pair_sf[0]), "u": int(pair_sf[1]), "w": 0.55, "tag": "SQ_SF"})
		if ac < 2:
			for h_spec in [[TOOL_HIND, 0.25, "HIND"], [TOOL_BLACKHAWK, 0.25, "BLACKHAWK"]]:
				var h_tid := int(h_spec[0])
				var hp: Array = _recruit_pairs.get(h_tid, [])
				if hp.size() != 2:
					continue
				if not bool(rc.call("_can_produce", tm, int(hp[0]), int(hp[1]))):
					continue
				var c_h := float(rc.call("_unit_cost", int(hp[0]), int(hp[1]), tm)) if rc.has_method("_unit_cost") else 1552.0
				if bal >= c_h + 150.0:
					cands.append({"tid": h_tid, "tr": int(hp[0]), "u": int(hp[1]), "w": float(h_spec[1]), "tag": String(h_spec[2])})
		# 空袭补仓：有停机坪、已解锁科研且手头无架次时顺带补空袭
		if pads > 0 and tech and not _airstrikes_ready(tm):
			var pair_air: Array = _recruit_pairs.get(TOOL_AIRSTRIKE, [])
			if pair_air.size() == 2 and bool(rc.call("_can_produce", tm, int(pair_air[0]), int(pair_air[1]))):
				var c_air := float(rc.call("_unit_cost", int(pair_air[0]), int(pair_air[1]), tm)) if rc.has_method("_unit_cost") else 400.0
				if bal >= c_air + 180.0:
					cands.append({"tid": TOOL_AIRSTRIKE, "tr": int(pair_air[0]), "u": int(pair_air[1]), "w": 0.20, "tag": "AIRSTRIKE"})
		if cands.is_empty():
			continue
		var total_w := 0.0
		for cand in cands:
			total_w += float((cand as Dictionary)["w"])
		var roll := randf() * total_w
		var acc := 0.0
		var pick: Dictionary = cands[0]
		for cand2 in cands:
			acc += float((cand2 as Dictionary)["w"])
			if roll <= acc:
				pick = cand2 as Dictionary
				break
		if bool(rc.call("_order_unit", tm, int(pick["tr"]), int(pick["u"]), 0.0)):
			_recruit_team_at[tm] = t
			var ptid := int(pick["tid"])
			if ptid == TOOL_SQ_SF:
				_diag["rec_sf"] += 1
			elif ptid == TOOL_HIND or ptid == TOOL_BLACKHAWK:
				_diag["rec_heli"] += 1
			_log_raw("RECRUIT team=%d -> %s (bal=%.0f)" % [tm, String(pick["tag"]), bal])


## 直升机攒钱锁 + 停机坪（FAC_HELIPAD=3）/科研站（FAC_RESEARCH=2）建造与下单
func _try_heli_budget(tm: int, rc: Node, net: Node, pers: Variant, bal: float, men_cnt: int, pads: int, ac: int) -> bool:
	if men_cnt < 30 or ac > 0 or _is_behind(tm, 5.0) or bool(_ls_on.get(tm, false)):
		_saving_for_heli[tm] = false
		return false
	var may_pad := rc.has_method("_may_build") and bool(rc.call("_may_build", tm, FAC_HELIPAD))
	var hp23: Array = _recruit_pairs.get(TOOL_HIND, [FAC_HELIPAD, VEH_HIND])
	var hp52: Array = _recruit_pairs.get(TOOL_BLACKHAWK, [FAC_HELIPAD, VEH_BLACKHAWK])
	var can23 := rc.has_method("_can_produce") and hp23.size() == 2 and bool(rc.call("_can_produce", tm, int(hp23[0]), int(hp23[1])))
	var can52 := rc.has_method("_can_produce") and hp52.size() == 2 and bool(rc.call("_can_produce", tm, int(hp52[0]), int(hp52[1])))
	# 已有停机坪但双方均被禁飞（例如敌方防空过密 _unit_allowed=false）时，不能再锁死经济攒钱
	var possible := (pads > 0 and (can23 or can52)) or (pads <= 0 and may_pad)
	if not possible:
		_saving_for_heli[tm] = false
		return false
	if pads <= 0 and t < float(_heli_pad_cd.get(tm, 0.0)):
		_saving_for_heli[tm] = false
		return false
	if bal >= HELI_SAVE_MIN:
		_saving_for_heli[tm] = true
	if pads <= 0 and pers != null and is_instance_valid(pers as Object) and rc.has_method("_staking") and rc.has_method("_place_facility"):
		if may_pad and not bool(rc.call("_staking", tm, FAC_HELIPAD)) and bal >= 450.0:
			var pad_ok := bool(rc.call("_place_facility", tm, FAC_HELIPAD, pers))
			_log_raw("RECRUIT team=%d -> HELIPAD(FAC=%d) ok=%s (bal=%.0f)" % [tm, FAC_HELIPAD, str(pad_ok), bal])
			if pad_ok:
				_recruit_team_at[tm] = t
				_diag["rec_pad"] += 1
				return true
			_heli_pad_cd[tm] = t + 45.0
			_saving_for_heli[tm] = false
			return false
	# 若已有停机坪但科研所尚未完成（供空袭与高阶装甲），且余额充裕则顺手补建科研站
	if pads > 0 and not _team_tech_open(net, tm) and pers != null and is_instance_valid(pers as Object):
		if rc.has_method("_may_build") and rc.has_method("_staking") and rc.has_method("_place_facility"):
			if bool(rc.call("_may_build", tm, FAC_RESEARCH)) and not bool(rc.call("_staking", tm, FAC_RESEARCH)) and bal >= 460.0:
				if bool(rc.call("_place_facility", tm, FAC_RESEARCH, pers)):
					_recruit_team_at[tm] = t
					_log_raw("RECRUIT team=%d -> RESEARCH(FAC=%d) ok=true (bal=%.0f)" % [tm, FAC_RESEARCH, bal])
					return true
	if not bool(_saving_for_heli.get(tm, false)):
		return false
	if can23:
		var c23 := float(rc.call("_unit_cost", int(hp23[0]), int(hp23[1]), tm)) if rc.has_method("_unit_cost") else HELI_APACHE_COST
		if bal >= c23 + 150.0:
			var ok23 := bool(rc.call("_order_unit", tm, int(hp23[0]), int(hp23[1]), 0.0))
			_log_raw("HELI buy team=%d HIND (tr=%d u=%d) ok=%s (bal=%.0f cost=%.0f)" % [
				tm, int(hp23[0]), int(hp23[1]), str(ok23), bal, c23])
			_saving_for_heli[tm] = false
			if ok23:
				_recruit_team_at[tm] = t
				_diag["rec_heli"] += 1
			return true
	if can52:
		var c52 := float(rc.call("_unit_cost", int(hp52[0]), int(hp52[1]), tm)) if rc.has_method("_unit_cost") else HELI_UH60_COST
		if bal >= c52 + 150.0 and (men_cnt < 24 or not can23):
			var ok52 := bool(rc.call("_order_unit", tm, int(hp52[0]), int(hp52[1]), 0.0))
			_log_raw("HELI buy team=%d BLACKHAWK (tr=%d u=%d) ok=%s (bal=%.0f cost=%.0f)" % [
				tm, int(hp52[0]), int(hp52[1]), str(ok52), bal, c52])
			_saving_for_heli[tm] = false
			if ok52:
				_recruit_team_at[tm] = t
				_diag["rec_heli"] += 1
			return true
	# 资金未达标：拦截本轮 FOB/低阶单位采购，继续攒钱买直升机
	return true


## 这个班还有没有活人（角色槽里可能还挂着已打光的班）
func _combat_ready(u: Variant) -> bool:
	return is_instance_valid(u) and not bool(u.get("dead")) and not bool(u.get("downed")) and not bool(u.get("retired")) and not bool(u.get("surrendered")) and not bool(u.get("cuffed"))


func _member_body(brain: Variant) -> Node:
	if not is_instance_valid(brain) or not (brain is Node):
		return null
	var body: Variant = brain.get("body")
	if is_instance_valid(body) and body is Node:
		return body as Node
	var cur := brain as Node
	for depth in 4:
		if cur == null:
			break
		if cur.get("hp") != null:
			return cur
		cur = cur.get_parent()
	return null


func _has_live(sq: Variant) -> bool:
	if not is_instance_valid(sq):
		return false
	var members: Variant = sq.get("members")
	if members is Array:
		for brain in members:
			if _combat_ready(_member_body(brain)):
				return true
	return false


func _members_of(sq: Node) -> Array:
	var members: Variant = sq.get("members")
	var out := []
	if members is Array:
		for brain in members:
			var body := _member_body(brain)
			if body != null and not out.has(body):
				out.append(body)
	return out


func _men_count(sq: Node) -> int:
	return _members_of(sq).size()


func _supp_count(sq: Node) -> int:
	var d: Variant = sq.get("suppressing")
	if d is Dictionary:
		return (d as Dictionary).size()
	return 0


func _live(members: Array) -> Array:
	var out := []
	for u in members:
		if _combat_ready(u):
			out.append(u)
	return out


func _leader(sq: Node) -> Variant:
	for k in ["chosen_leader", "leader"]:
		var v: Variant = sq.get(k)
		if v == null or not is_instance_valid(v as Object):
			continue
		var n := v as Node
		var depth := 0
		while n != null and depth < 4:
			if n.get("hp") != null:
				return n
			n = n.get_parent()
			depth += 1
		if n != null:
			return n
	return null


func _grade(u: Variant) -> int:
	if u == null or not is_instance_valid(u as Object):
		return 0
	var r: Variant = (u as Node).get("record")
	if r == null or not is_instance_valid(r as Object):
		return 0
	return int((r as Object).get("grade"))


func _get(o: Variant, key: String) -> Variant:
	if o == null or not is_instance_valid(o as Object):
		return null
	return (o as Object).get(key)


func _coh(sq: Node) -> int:
	if not sq.has_method("cohesion_level"):
		return 50
	return int(sq.call("cohesion_level"))


func _screen_ready(sq: Node) -> bool:
	return sq.has_method("call_screen")


func _dist(sq: Node, at: Vector3) -> float:
	var pp := _node_pos(sq)
	if pp == Vector3.ZERO:
		return 0.0
	return pp.distance_to(at)


var _prof_cache := {}   # uid -> {"d": Dictionary, "at": float}（只读共享，调用方不得修改）


func _profile(uid: int) -> Dictionary:
	# 四维极少变，30 秒缓存；每轮 _auto_plan 两队都会问，省掉扫 soldiers
	var c: Variant = _prof_cache.get(uid)
	if c is Dictionary and t - float((c as Dictionary).get("at", -99.0)) < 30.0:
		return (c as Dictionary)["d"]
	var d := {"aggression": 0.5, "discipline": 0.5, "patience": 0.5, "reaction": 0.5}
	if uid == 0:
		return d
	var g := _game()
	if g == null:
		return d
	var unit: Variant = null
	var arr_u: Variant = g.get("soldiers")
	if not (arr_u is Array):
		return d
	for u in (arr_u as Array):
		if is_instance_valid(u) and (u as Node).get_instance_id() == uid:
			unit = u
			break
	if unit == null:
		return d
	var br: Variant = (unit as Node).get("brain")
	if br == null:
		br = (unit as Node).get_node_or_null("Brain")
	if br == null:
		return d
	for k in d.keys():
		d[k] = clampf(float((br as Object).get(k)), 0.0, 1.0)
	if _prof_cache.size() > 64:
		_prof_cache.clear()
	_prof_cache[uid] = {"d": d, "at": t}
	return d


## 连长四维 -> 战术风格（换帅即换打法）
func _derive_co_style(uid: int, team: int = -1) -> String:
	var p := _profile(uid)
	var aggr := float(p.get("aggression", 0.5))
	var disc := float(p.get("discipline", 0.5))
	var pat := float(p.get("patience", 0.5))
	var reac := float(p.get("reaction", 0.5))
	# 原版军官 disc/pat 普遍 0.9+（实测 0.93/1.00），纯四维会把所有人判成 attrition；
	# 落后时先按战局切抢点：激进 -> 梯队突击，其余 -> 渗透迂回
	if team >= 0 and _is_behind(team, 5.0):
		if aggr >= 0.6:
			return "echelon"
		return "recon_pull"
	if aggr >= 0.75 and disc < 0.85:
		return "echelon"        # 极激进且约束偏低：梯队突击
	if reac >= 0.55 and aggr >= 0.6:
		return "recon_pull"     # 高反应：渗透迂回
	if aggr <= 0.45 and disc >= 0.8:
		return "conservative"   # 高纪律低激进：协同保守
	if pat >= 0.9 and disc >= 0.85:
		return "attrition"      # 高耐心高纪律：弹性消耗
	return "firepower"          # 默认：火力压制


func _co_style(team: int) -> Dictionary:
	var key := String((company[team] as Dictionary).get("style", "firepower"))
	return CO_STYLES.get(key, CO_STYLES["firepower"])


## 供 spectator_hud.gd 铭牌标注：返回 "渗透迂回" 等
func co_style_tag(team: int) -> String:
	return String(_co_style(team).get("tag", ""))


## 暴露给 HUD 的只读指挥官世系接口
func get_lineage(team: int) -> Dictionary:
	return _lineage.get(team, {"co": [], "pl": {}})


func _unit_name_of(uid: int) -> String:
	var nm := _officer_name(uid)
	if nm != "" and nm != "我":
		return nm
	var obj: Variant = instance_from_id(uid)
	if obj != null and is_instance_valid(obj as Object):
		var rec: Variant = (obj as Object).get("record")
		if rec is Dictionary:
			var rn := String((rec as Dictionary).get("name", "")).strip_edges()
			if rn != "":
				return rn
		elif rec is Object and is_instance_valid(rec as Object):
			var rn2 := String((rec as Object).get("name")).strip_edges()
			if rn2 != "":
				return rn2
		return String((obj as Node).name).replace("_", " ")
	return "未知"


func _uid_alive(uid: int) -> bool:
	var obj: Variant = instance_from_id(uid)
	if obj == null or not is_instance_valid(obj as Object):
		return false
	return not bool(_get(obj as Node, "dead")) and not bool(_get(obj as Node, "retired"))


func _uid_captive(uid: int) -> bool:
	var obj: Variant = instance_from_id(uid)
	if obj == null or not is_instance_valid(obj as Object):
		return false
	return bool(_get(obj as Node, "surrendered")) or bool(_get(obj as Node, "cuffed"))


func _uid_in_squads(uid: int, squads: Array) -> bool:
	if uid == 0:
		return false
	for sq in squads:
		if not is_instance_valid(sq):
			continue
		for m in _members_of(sq as Node):
			if is_instance_valid(m) and (m as Node).get_instance_id() == uid:
				return true
	return false


func _end_officer_status(prev_uid: int, promoted_to_co: bool = false) -> String:
	if not _uid_alive(prev_uid):
		return "阵亡"
	if _uid_captive(prev_uid):
		return "被俘"
	if promoted_to_co:
		return "升任连长"
	return "调离"


## 记录连长更替（在 _check_co() 写入 style 后调用）
func _record_co_lineage(team: int, uid: int, deg: bool) -> void:
	var arr: Array = _lineage[team]["co"]
	if not arr.is_empty():
		var prev: Dictionary = arr[arr.size() - 1]
		if uid != 0 and int(prev["uid"]) == uid:
			return
		if float(prev["to"]) < 0.0:
			prev["to"] = t
			prev["status"] = _end_officer_status(int(prev["uid"]), false)
	if uid == 0:
		return
	arr.append({
		"gen": arr.size() + 1,
		"uid": uid,
		"name": _unit_name_of(uid),
		"style": co_style_tag(team),
		"from": t,
		"to": -1.0,
		"status": "在任",
		"deg": deg,
		"caps": 0,
		"pushes": 0,
		"fires": 0,
		"losses": 0,
	})


## 记录排长更替（在 _check_pl() 更新排长 uid 后调用）
func _record_pl_lineage(team: int, pi: int, uid: int, co_promoted: bool = false, new_co_uid: int = 0) -> void:
	var pls: Dictionary = _lineage[team]["pl"]
	if not pls.has(pi):
		if uid == 0:
			return
		pls[pi] = []
	var arr: Array = pls[pi]
	if not arr.is_empty():
		var prev: Dictionary = arr[arr.size() - 1]
		if uid != 0 and int(prev["uid"]) == uid:
			return
		if float(prev["to"]) < 0.0:
			prev["to"] = t
			var co_now := int((company.get(team, {}) as Dictionary).get("uid", 0))
			var is_prom := (co_promoted and int(prev["uid"]) == new_co_uid) or (co_now != 0 and int(prev["uid"]) == co_now)
			prev["status"] = _end_officer_status(int(prev["uid"]), is_prom)
	if uid == 0:
		return
	arr.append({
		"gen": arr.size() + 1,
		"uid": uid,
		"name": _unit_name_of(uid),
		"style": "",
		"from": t,
		"to": -1.0,
		"status": "在任",
		"deg": false,
		"caps": 0,
		"pushes": 0,
		"fires": 0,
		"losses": 0,
	})


## 给当前在任的连长（以及指定排的排长）累加任期战绩
func _add_lineage_stat(team: int, pi: int, key: String, delta: int = 1) -> void:
	if delta <= 0:
		return
	var cos_arr: Array = _lineage.get(team, {}).get("co", [])
	if not cos_arr.is_empty():
		var cur_co: Dictionary = cos_arr[cos_arr.size() - 1]
		if float(cur_co.get("to", -1.0)) < 0.0:
			cur_co[key] = int(cur_co.get(key, 0)) + delta
	if pi >= 0:
		var pls: Dictionary = _lineage.get(team, {}).get("pl", {})
		var parr: Array = pls.get(pi, [])
		if not parr.is_empty():
			var cur_pl: Dictionary = parr[parr.size() - 1]
			if float(cur_pl.get("to", -1.0)) < 0.0:
				cur_pl[key] = int(cur_pl.get(key, 0)) + delta


func _lin_mmss(sec: float) -> String:
	var s := maxi(0, int(sec))
	return "%02d:%02d" % [s / 60, s % 60]


func _append_lineage_line(arr: Array, prefix: String) -> void:
	for e in arr:
		var ed: Dictionary = e
		var tf := _lin_mmss(float(ed.get("from", 0.0)))
		var traw := float(ed.get("to", -1.0))
		var tt := "至今" if traw < 0.0 else _lin_mmss(traw)
		var st := String(ed.get("style", ""))
		var st_txt := " [%s]" % st if st != "" else ""
		var deg_txt := "(退化)" if bool(ed.get("deg", false)) else ""
		_log_buf.append("%s第%d任 %s%s%s (%s-%s) %s [占%d 攻%d 火%d 损%d]" % [
			prefix, int(ed.get("gen", 0)), String(ed.get("name", "未知")), st_txt, deg_txt,
			tf, tt, String(ed.get("status", "")),
			int(ed.get("caps", 0)), int(ed.get("pushes", 0)),
			int(ed.get("fires", 0)), int(ed.get("losses", 0))])


func _append_lineage_report() -> void:
	_log_buf.append("---------- 指挥官更换世系 ----------")
	for tm in _teams():
		_ensure_team_state(tm)
		var tname := _team_label(tm)
		var data: Dictionary = _lineage.get(tm, {})
		var co_list: Array = data.get("co", [])
		_log_buf.append("[%s] 连长世系 (%d任)" % [tname, co_list.size()])
		_append_lineage_line(co_list, "  ")
		var pls: Dictionary = data.get("pl", {})
		var pkeys := pls.keys()
		pkeys.sort()
		for pi in pkeys:
			var parr: Array = pls[pi]
			_log_buf.append("[%s] %d排 排长世系 (%d任)" % [tname, int(pi) + 1, parr.size()])
			_append_lineage_line(parr, "  ")


func _pop(pool: Array, score: Callable) -> Variant:
	var best := 0
	var bv := -INF
	for i in pool.size():
		var sc := float(score.call(pool[i]))
		if sc > bv:
			bv = sc
			best = i
	return pool.pop_at(best)
