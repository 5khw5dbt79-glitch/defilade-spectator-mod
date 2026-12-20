extends Node
## Defilade 观战 HUD v4
## 作者：RyanGevin
##
## 士兵士气（MORALE）/ 点击查看（身体部位 + 战绩 + 军衔）/ 击杀排行榜 + 击杀播报 /
## 世界锚定对话气泡（去重 + 情境化）/ 战术小地图（选中同步）
##
## 只读取游戏内部状态，不改任何游戏逻辑。
## 快捷键：F7 显示 / 隐藏　　Esc 或右键 取消选中

const TAG := "[spec-hud]"
const MOD_AUTHOR := "RyanGevin"
const TICK := 0.12
const RESCAN := 3.5
const BUBBLE_MAX := 12      # 军官对话系统产出密度高；8 条实测仍会满载（73 人同时说话），放到 12
const FEED_MAX := 7
const FEED_LIFE := 90.0
const UNIT_COOL := 7.0

# 以下色值全面对齐原版 HudLook / Dossier（scripts/ui/hud_look.gd + scripts/misc/dossier.gd）
const C_INK := Color(0.955, 0.958, 0.955, 1.0)     # Dossier.INK
const C_DIM := Color(0.77, 0.79, 0.81, 1.0)        # Dossier.DIM
const C_MUTE := Color(0.63, 0.66, 0.70, 1.0)       # Dossier.MUTE
const C_AMBER := Color(0.980, 0.700, 0.360, 1.0)   # HudLook.AMBER / Dossier.WARN
const C_BLUE := Color(0.34, 0.72, 0.95, 1.0)
const C_RED := Color(0.94, 0.47, 0.36, 1.0)
const C_GREEN := Color(0.24, 0.82, 0.38, 1.0)   # Faction.RIBBON[2] 叛军绿
const C_OK := Color(0.50, 0.80, 0.58, 1.0)         # Dossier.CALM
const C_CALM := Color(0.50, 0.80, 0.58, 1.0)
const C_WARN := Color(0.980, 0.700, 0.360, 1.0)
const C_BAD := Color(1.0, 0.50, 0.44, 1.0)         # Dossier.BAD
const C_TRACK := Color(0.024, 0.027, 0.031, 0.52)  # HudLook.WELL
const C_GOLD := Color(0.933, 0.808, 0.557, 1.0)    # HudLook.GOLD
const C_STEEL := Color(0.80, 0.84, 0.88, 1.0)
const C_HEAD := Color(0.933, 0.808, 0.557, 0.92)   # 原版微标题暖金色
# 气泡阵营色竖条（暗底上用，比 C_BLUE/C_RED 更饱和）
const C_BUB_BLUE := Color(0.302, 0.651, 1.0, 1.0)    # #4DA6FF
const C_BUB_RED := Color(0.878, 0.353, 0.278, 1.0)    # #E05A47
const C_BUB_GREEN := Color(0.24, 0.82, 0.38, 1.0)     # #3DD161 叛军

# ---- 材质三档：对齐原版 HudLook.SMOKE / WELL / Dossier.GLASS ----
const MAT_2 := Color(0.068, 0.064, 0.056, 0.64)    # 原版 HudLook 轻烟熏磨砂玻璃（透底清晰）
const MAT_3 := Color(0.078, 0.070, 0.058, 0.72)    # 焦点烟熏玻璃（微暖金底）

# 材质边缘：光打在浮层顶边（HudLook.RIM_HI / HAIR）
const EDGE := Color(1.0, 1.0, 1.0, 0.28)
const C_HAIR := Color(1.0, 1.0, 1.0, 0.16)         # HudLook.HAIR
const C_WELL := Color(0.024, 0.027, 0.031, 0.46)   # HudLook.WELL

# well：进度凹槽。必须比面板底更暗 + 顶部一道内阴影，才有"陷进去"的物理感
const HIT_HOLD := 3.5
const SPEEDS: Array[float] = [0.1, 0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0, 8.0]
const SP_DEFAULT := 4
const VEH_LINES := {
	"hit": ["中弹了！", "挨了一下，还能开。", "右侧中弹！", "穿了！", "报警灯亮了。", "有人打我们！"],
	"spot": ["前面有人。", "右翼有步兵！", "别放他们近身！", "十一点方向，步兵。", "草丛里有动静。"],
	"move": ["拉开点车距。", "慢点，路烂。", "盯紧路边。", "别贴太近。", "看地面，小心雷。"],
	"track": ["履带断了！", "趴窝了，动不了。", "断履了，原地架炮。", "履带飞了，步兵下车！", "动不了了，打烟！"],
	"dry": ["没油了。", "熄火了，油干了。", "油见底了，准备弃车。", "没油了，下车步行。", "干了，趁惯性靠边停。"],
	"era": ["爆反打空了。", "外挂全炸了，倒车！", "侧甲裸了，拉烟！", "没爆反了，小心火箭筒。"],
	"tank": {
		"hit": ["正面挨了一发，火控还在。", "压雷了！炮塔还能转。", "爆反响了，热成像花了一块。",
			"炮塔中弹！切备用镜。", "侧裙板挨了一发，动力没事。"],
		"spot": ["十一点树线，高爆弹！", "墙角有反坦克手，先打掉！", "步兵贴上来了，并列机枪！",
			"二楼窗口有筒子，主炮轰塌！", "步兵跟紧，前面路障我碾过去。"],
		"move": ["正面朝敌。", "盯紧楼顶。", "步兵贴两侧走。", "碾过去。"],
		"era": ["正面爆反空了，倒车拉烟！", "外挂全没了，别硬吃破甲弹。", "侧裙板炸没了，注意左边。"]
	},
	"ifv": {
		"hit": ["侧面挨了导弹！开尾门！", "侧甲中弹，镜子全是灰。", "液压漏了，步兵快下车！",
			"炮塔有点卡，机炮还能打。", "尾门变形了，待会儿用脚踹。"],
		"spot": ["机炮压二楼，步兵下车进壕！", "到树线了，放尾门，散开！", "看见人了，链炮点射。",
			"废墟后头有人，高爆覆盖！", "放尾门！步兵清楼，我架着。"],
		"move": ["跟坦克后头。", "慢点开，掩护步兵。", "别停路口。", "找掩体放人。"],
		"era": ["炮塔爆反空了，倒车！", "外挂炸光了，这铝板扛不住。", "爆反没了，脱离接触。"]
	},
	"apc": {
		"hit": ["胎爆了！轮毂硬开，别停！", "装甲凹进来了，踩油门！", "防弹玻璃全裂了！",
			"顶上武器站坏了，快撤！", "烧起来也得把人送到，别松油门！"],
		"spot": ["全是步兵！机枪扫开！", "有人摸车底，倒车！", "先别开舱门，等清场。",
			"太近了，拉烟倒车！", "十点方向有筒子，避开！"],
		"move": ["送到掩体就撤。", "别在这儿停。", "还有十米，准备开门。", "贴墙根走。"]
	},
	"truck": {
		"hit": ["驾驶室穿了！跳车！", "水箱爆了，弃车！", "油箱漏了，快跳！",
			"方向盘卡死了！", "车厢着火了，后斗快跳！"],
		"spot": ["前面有埋伏，倒车！", "全是敌军，掉头！", "冲不过去，退！", "倒车！前面有枪口！"],
		"move": ["超载了，爬不动。", "慢点，后斗太颠。", "这破路。", "别碰上巡逻队就行。"]
	},
	"technical": {
		"hit": ["挡风玻璃碎了，快拐弯！", "底盘挨了一梭子，快溜！", "爆胎了！抓紧扶手！", "引擎盖掀起来了，撤！"],
		"spot": ["十点方向有人，扫一梭子就跑！", "路口有人，机枪开火！", "别减速，绕着泼水！", "打完这箱就换地方！"],
		"move": ["别停，停下就死。", "绕街区走，别走直线。", "抓稳，急转！", "全速！"]
	},
	"jeep": {
		"hit": ["铁皮全穿了！低头！", "引擎盖冒黑烟了，别停！", "座椅被打穿了！", "踩死油门，快走！"],
		"spot": ["别开火，绕路！", "大股步兵，记坐标，撤！", "暴露了，钻小巷！", "我们是侦察的，别恋战！"],
		"move": ["看一眼就撤。", "盯紧高处。", "保持静默。", "留好退路。"]
	},
	"digger": {
		"hit": ["玻璃碎了，大臂还能动。", "液压管喷油了！降铲斗！", "履带卡碎砖里了。", "拿穿甲弹轰挖机，真有钱……"],
		"spot": ["别打我！车上没枪！", "抬铲斗挡脸！", "我就一开挖机的……", "步兵！有人摸驾驶室了！"],
		"move": ["再挖两铲。", "步兵让让，倒车了。", "履带就这速度。", "把前面那堵墙推了。"]
	},
	"ugv": {
		"hit": ["[链路抖动] 切惯性导航。", "[告警] 左侧传感器离线。", "[底盘受损] 右侧过载，降速。", "[主摄损毁] 切热成像通道。"],
		"spot": ["[锁定] 发现步兵，请求开火。", "[热成像] 前方战壕高热源。", "[武器站] 目标进入射界。", "[告警] 侦测到反坦克武器。"],
		"move": ["[链路正常] 按航点推进。", "[避障] 绕行前方废墟。", "[伴随] 低速跟进步兵。", "[静默] 降速巡航。"]
	},
	"car": {
		"hit": ["别打！老百姓！", "爆胎了！停车举手！", "玻璃炸了，趴下！", "熄火！别踩油门了！"],
		"spot": ["前面打仗了，拐小巷！", "快倒车！", "停路边，别乱动！", "别按喇叭，慢慢退！"],
		"move": ["路全堵死了。", "赶紧离开这片。", "地上全是玻璃。", "早点回家……"]
	}
}
const VEH_COOL := {"truck": 34.0, "car": 46.0, "digger": 46.0, "jeep": 30.0, "technical": 26.0}
# 全图同类事件静音：一个车队同时断履带/爆反打空时，只留一句
const VEH_EVT_SILENT := {"track": 8.0, "dry": 8.0, "era": 8.0, "hit": 3.0}

# 载具名中文映射（有序规则：复合/具体型号必须排在通用词之前，避免 AMMO TRUCK 先命中 truck）
const VEH_WORD_RULES := [
	["ammo truck", "弹药车"], ["ammo", "弹药车"],
	["supply lorry", "补给车"], ["supply", "补给车"],
	["radar", "雷达车"], ["fuel", "油罐车"], ["ambulance", "救护车"],
	["m119", "M119榴弹炮"], ["howitzer", "榴弹炮"],
	["grad", "冰雹火箭炮"], ["bm13", "火箭炮"], ["katyusha", "喀秋莎"],
	["tos", "TOS-1A"], ["scud", "飞毛腿"], ["2s35", "2S35火炮"],
	["t90m", "T-90M坦克"], ["t-90m", "T-90M坦克"],
	["m1a2", "M1A2坦克"], ["abrams", "M1A2坦克"],
	["leopard", "豹2坦克"], ["t90", "T-90坦克"], ["t-90", "T-90坦克"],
	["t72", "T-72坦克"], ["t-72", "T-72坦克"],
	["bridge", "架桥坦克"], ["bridger", "架桥坦克"], ["tank", "坦克"],
	["bradley", "布雷德利"], ["bmp", "BMP步战车"], ["ifv", "步战车"],
	["stryker", "斯特赖克"], ["btr", "BTR装甲车"], ["kozak", "哥萨克-5"],
	["maxxpro", "防雷突击车"], ["mtlb", "MT-LB"], ["m113", "M113装甲车"], ["apc", "装甲车"],
	["air defence", "防空载具"], ["air_defence", "防空载具"], ["airdef", "防空载具"],
	["gepard", "防空载具"], ["zu-23", "防空载具"], ["zu23", "防空载具"], ["sam", "防空载具"],
	["utility", "通用载具"], ["digger", "工程车"], ["excavator", "工程车"],
	["ugv", "无人车"],
	["ka52", "卡-52直升机"], ["ka-52", "卡-52直升机"],
	["apache", "阿帕奇直升机"], ["ah-64", "阿帕奇直升机"], ["ah64", "阿帕奇直升机"],
	["hind", "雌鹿直升机"], ["blackhawk", "黑鹰直升机"], ["uh-60", "黑鹰直升机"],
	["technical", "武装皮卡"], ["jeep", "吉普车"],
	["truck", "卡车"], ["lorry", "卡车"], ["wreck", "残骸"],
	["bus", "巴士"], ["van", "厢车"], ["tractor", "拖拉机"], ["bike", "摩托"],
	["car", "轿车"], ["hull", "车体"]
]

# 军衔名（推定映射，grade 越大越高）
const END_QUOTES := [
	"打完了？",
	"耳鸣了……",
	"清点人数。",
	"还活着。",
	"守住了。",
	"……终于安静了。",
	"看看谁没应声。"
]

const RANKS := [
	"列兵", "上等兵", "下士", "中士", "上士", "准尉", "少尉", "中尉", "上尉", "少校"
]

const CALLSIGN := [
	"VIPER", "HUSK", "BRICK", "SABLE", "DOC", "RANGER", "ANVIL", "CINDER", "HAWK", "PATCH",
	"FROST", "TALON", "GRIT", "MOSS", "SLATE", "KILO", "ECHO", "NOMAD", "REAPER", "SPADE",
	"WRAITH", "DUST", "PINE", "ASH", "FLINT", "CROW", "STORM", "BISHOP", "COLE", "WREN"
]

var _game: Node = null
var _layer: CanvasLayer = null
var _root: Control = null
var _wm_layer: CanvasLayer = null
var _wm_lbl: Label = null
var _top: PanelContainer = null
var _top_lbl: RichTextLabel = null
var _left: PanelContainer = null
var _left_scroll: ScrollContainer = null
var _left_lbl: RichTextLabel = null
var _left_bb_prev := ""
# 左栏阵营 Tab：0=蓝方 1=红方 2=双方。默认不固定，跟随当前观察（选中）单位所在阵营
var _left_tab := 3
var _left_tab_manual := false
var _left_tab_btns: Array = []
var _left_tab_lbl: Label = null
var _top_bb_prev := ""
var _rank_bb_prev := ""
var _rescue_bb_prev := ""
var _feed_bb_prev := ""
var _mini_wrap: PanelContainer = null
var _mini: Control = null
var _rank: PanelContainer = null
var _rank_head_lbl: Label = null
var _rank_lbl: RichTextLabel = null
var _rescue: PanelContainer = null
var _rescue_head_lbl: Label = null
var _rescue_lbl: RichTextLabel = null
var _veterans: Variant

func _aar_on() -> bool:
	return is_instance_valid(_veterans) and bool(_veterans.mgr.offline)


var _feed: PanelContainer = null
var _feed_head_lbl: Label = null
var _feed_lbl: RichTextLabel = null
var _detail: PanelContainer = null
var _hit_flash := {}
var _hp_seen := {}
# ---- 原版 300 宽详情卡（hull_card / squad_card 结构）----
var _detail_wrap: VBoxContainer = null
var _card: Control = null
var _rank_ins_cls: Script = null
var _off_ins_cls: Script = null
var _ins_tried := false
var _last_vm := {}
var _last_photo: Texture2D = null
var _hit_zones: Array = []     # [[Rect2, action, payload], ...] 由 _draw_card 填充
var _ctrl_pill: PanelContainer = null
var _ctrl_icon: ColorRect = null
var _ctrl_lbl: Label = null
var _ctrl_sw: ColorRect = null
var _view_btn: Button = null
var _scope_btn: Button = null
var _pin_btn: Button = null
var _close_btn: Button = null
var _top_row_cls: Script = null
var _scope_view_cls: Script = null
var _sel_pin := false
var _sel_frozen := false
var _veh_stats_open := false
var _call0_cache := {}
var _radar_node: Node = null
var _radar_at := -99.0
# 底部班组弹药条（图 2 左下）
var _ammo_wrap: PanelContainer = null
var _ammo_paint: Control = null
var _ammo_closed_name := ""
# ---- 面板拖动与单块显隐 ----
const PANE_CFG := "user://spec_hud_layout.cfg"
var _drag_pane: Control = null
var _drag_key := ""
var _drag_off := Vector2.ZERO
var _pane_pinned := {}        # key -> true（用户手动摆过，_layout 不再覆盖）
var _pane_nodes := {}         # key -> Control
var _pane_vis := {
	"top": true,
	"left": true,
	"mini": true,
	"rank": true,
	"rescue": true,
	"feed": true,
	"radio": true,
	"orders": true,
}
var _show_tac := true
var _radio_mod: RefCounted = null
var _radio_wrap: PanelContainer = null
var _orders_mod: RefCounted = null
var _orders_wrap: PanelContainer = null
var _pane_menu: PanelContainer = null
var _pane_menu_btn: Button = null
var _pane_menu_btns := {}
var _ui_restore_btn: Button = null
var _photo_cache := {}
var _bub: Control = null
var _hint: Label = null

var _t := 0.0
var _acc := 0.0
var _rescan_at := 0.0
var _blue: Array = []
var _red: Array = []
var _green: Array = []
var _veh: Array = []
# _blue + _red + _green 的共享视图：每 tick 重建一次，避免 _all_units() 每次调用都新建 200 元素数组
var _all: Array = []
# 每 tick 刷新的单位状态快照：小地图每帧都要读，不能每帧都去反射/跨脚本调用
var _mind_c := {}     # uid -> 士气值（官方 MORALE）
var _live_c := {}     # uid -> 存活
var _down_c := {}     # uid -> 倒地
var _sur_c := {}      # uid -> 投降/被俘
var _nm_c := {}       # uid -> 单位名（省掉每帧 String(name) 分配）
var _team_c := {}     # uid -> 0=蓝 1=红 2=叛军/队2，代替线性查找
var _unit_map := {}   # 单位名 -> Node（O(1) 查找）
var _red_set := {}    # Node -> true（O(1) 判红方）
var _green_set := {}  # Node -> true（O(1) 判叛军/队2）
var _veh_set := {}    # Node -> true（O(1) 判载具）
var _veh_bags := {}   # 载具台词洗牌袋
var _veh_bag_last := {}
var _prev := {}
var _bubbles: Array = []
var _bub_sb: StyleBoxFlat = null   # 气泡底框复用实例，避免每帧 new
var _feed_rows: Array = []
var _world := Rect2(-160.0, -160.0, 320.0, 320.0)
var _bounds_ok := false
var _bounds_at := -99.0
var _shown := true
var _selfcheck_at := -1.0
var _selfcheck_done := false
var _names := {}
var _points: Array = []
var _points_at := -1.0
var _sel: Node = null
var _conq: Node = null
var _conq_at := 0.0
var _conq_probe := {}    # 方法名 -> 是否零参可调（带参的直接调会刷错）
var _intent := ""
var _intent_at := -99.0
# 无据点模式的几何兜底：红蓝重心方位 + 间距 + 近距接触人数（1 秒刷新）
var _front := ""
var _front_at := -99.0
# 班组标记（F3）：给选中单位所在班的所有人画准星括号，可开关
var _marks := false
# 阵营描边（3D Fresnel 轮廓 + UI 阵营描边）：可开关
var _outline_on := true
var _ol_shader: Shader = null
var _ol_mats := {}          # key -> ShaderMaterial
var _ol_unit_state := {}    # uid -> state string ("b"/"r"/"bs"/"rs"/"0")
var _ol_applied := {}       # mi_id -> {"mi": MeshInstance3D, "mat": Material, "prev": Material}
var _ol_mesh_cache := {}    # uid -> Array[MeshInstance3D]（避免重复全子树 find_children）
# 战略层：战壕 / 补给线 / FOB / 哨站（6 秒刷新，全部只读）
const STRAT_REFRESH := 6.0
var _strat_at := -99.0
var _st_fob: Array = []
var _st_post: Array = []
var _st_trench: Array = []
var _st_trench_pts: Array = []
var _st_link: Array = []
var _st_fac: Array = []
var _st_convoy: Array = []
var _show_trench := true
var _show_supply := true
var _show_post := true
var _btn_trench: Button = null
var _btn_supply: Button = null
var _btn_post: Button = null
var _indoor := {}        # uid -> 头顶是否有天花板（物理帧里轮流探测）
var _ind_probe := 0
# ---- 观战指挥面板（合兵强攻 / 集结 / 援选中 / 交还AI）----
var _cmd_bar: PanelContainer = null
var _upd_lbl: Label = null
var _cmd_open := false
var _cmd_team := 0
var _cmd_pick := ""          # "" | "mass_attack" | "rally" | "sel_attack"
var _cmd_active := {}        # {"team":int,"mode":String,"pos":Vector3,"until":float,"next_at":float,"sq_n":int,"vh_n":int,"label":String}
var _cmd_team_btn: Button = null
var _cmd_atk_btn: Button = null
var _cmd_rally_btn: Button = null
var _cmd_sel_btn: Button = null
var _cmd_rel_btn: Button = null
var _cmd_flag_btns: Array = []
var _cmd_st_lbl: Label = null
var _cmd_note := ""
var _cmd_note_until := -1.0
var _method_meta_cache := {}
var _prop_meta_cache := {}
var _const_cache := {}
var _spec_new_ver := ""
var _spec_upd_urls: Array[String] = []
var _spec_upd_idx := 0
var _spec_upd_http: HTTPRequest = null
var _spec_local_ver := ""
var _spec_local_stamp := ""
var _spec_local_rel := ""
# 观战性能模式（F5）：关单位阴影 / 关后处理 / 降 3D 渲染分辨率；全部可还原
var _perf_mode := false
var _pm_shadow := {}
var _pm_env := {}
var _pm_light := {}
var _pm_light_ref: DirectionalLight3D = null
var _pm_env_ref: WorldEnvironment = null
var _pm_scale := -1.0
var _bub_drawn_ver := -1
var _last_cam_xf := Transform3D.IDENTITY
# 60 秒态势趋势（小地图下方两条迷你曲线）
const TREND_N := 60
var _trend: Control = null
var _tr_acc := 0.0
var _tr_ma := PackedFloat32Array()
var _tr_md := PackedFloat32Array()
var _tr_ca := PackedFloat32Array()
var _tr_cd := PackedFloat32Array()
var _tr_prev_da := 0
var _tr_prev_dd := 0
# 局末战报
var _summary: PanelContainer = null
var _sum_head: RichTextLabel = null
var _sum_blue: RichTextLabel = null
var _sum_red: RichTextLabel = null
var _sum_green: RichTextLabel = null
var _sum_foot: RichTextLabel = null
var _sum_shown := false
var _lin_panel: PanelContainer = null
var _lin_close_btn: Button = null
var _lin_rtl_0: RichTextLabel = null
var _lin_rtl_1: RichTextLabel = null
var _lin_refresh_at := -99.0
var _match_t0 := 0.0
var _sel_name := ""
var _sur: Variant = null
var _vmax := {}
var _vkind := {}
var _vmax_kind := {}
var _compact := false
var _free_drag := false
var _free_cam := false
var _free_cam_node: Camera3D = null
var _van_cam: Camera3D = null
var _fc_yaw := 0.0
var _fc_pitch := -0.6
var _fc_speed := 28.0
var _fc_look_drag := false
var _fc_look_btn := 0
var _fc_drag_moved := 0.0
var _fc_drag_pos := Vector2.ZERO
var _fc_mouse_lock := false
var _fc_follow_prev := Vector3.INF
var _post_cam_hook: Node = null
var _tp_target_id := 0
var _tp_yaw := 0.0
var _tp_pitch := -0.19
var _tp_dist := 3.2
var _tp_pos := Vector3.ZERO
var _tp_has_pos := false
var _tp_manual := false
var _tp_look_drag := false
var _tp_look_btn := 0
var _tp_drag_moved := 0.0
var _tp_last_mode := 0
const CAM_MIN_GROUND_H := 1.25  # 相机最低离地高度（米），彻底防钻地
const CAM_WALL_MARGIN  := 0.40  # 撞墙时往回缩的安全边距
var _show_range := true
var _range_mi: MeshInstance3D = null
var _range_mesh: ImmediateMesh = null
var _range_mat: StandardMaterial3D = null
var _range_last_uid := 0
var _range_last_pos := Vector3.INF
var _range_last_r := -1.0
var _range_last_at := -99.0
# 专注模式（F3）：只保留选中班 + 30m 内敌人，其余用 geometry transparency 压暗
var _my_kills := {}
const HEAT_N := 8
var _my_hulls := {}                 # 自己归因的毁车数（原生 record.hulls 不可靠时兜底）
var _heat := PackedFloat32Array()   # 8×8 交火热力，开火事件累加、每 tick 衰减
var _squads := []
var _chat_at := 6.0
var _said_by := {}
var _last_downs := {}
var _pending := {}
var _ko_notified := {}
var _tic := ""
var _dlg: Variant = null
var _dlg_on := true
var _drone_show := false
var _queue: Array = []
var _ui_acc := 0.0
var _bub_sorted: Array = []
var _bub_ver := 0
var _bub_sorted_ver := -1
var _fired_seen := {}
var _fired_at := {}
var _perf_tick_us := 0.0
var _perf_tick_max := 0.0
var _perf_n := 0
var _perf_mon := preload("res://Defilade-spectator/perf_monitor.gd").new()
var _mini_at := 0.0
var _bub_at := 0.0
var _state_at := 0.0
var _layout_at := 0.0
var _ids_prev := {}
var _reset_at := -99.0
var _downs_prev := 0
var _sp_idx := SP_DEFAULT
var _sp_active := false
var _sp_ext := false
var _sp_base_phys := 8
var _sp_check_at := 0.0
var _map_drag := false
var _cam_target := Vector3.ZERO
var _cam_pull := false
var _cam_keys: Array = []
var _cam_probed := false
var _cam_look_arg := 0        # 0=未知/无, 3=Vector3, 2=Vector2
var _cam_pivot: Node3D = null
var _cam_hold := -1.0
var _mini_hover_txt := ""
var _veh_kind_names: Array = []
var _veh_kind_loaded := false
var _was_match_over := false
var _arena_id := 0
var _was_backdrop := false
# 「跟随观察」的持续跟随目标。原实现设 _cam_pull=true 后再没复位，
# 相机会被永久锁死在一个静态点，既跟不上人也不能再自由移动。
var _cam_follow: Node = null
var _card_acc := 0.0
var _ammo_acc := 0.0
var _sq_leader := {}
# 班号缓存：uid -> 班序号（0 起）。红方实测 callsign 全为 0，不能直接用，
# 必须走 _group_squads 的 use_cs 守卫（callsign 无区分度时按队内序号编号）。
var _sq_no := {}
# 班组抽屉：默认收起，点标题展开；选中单位所在班组自动展开
var _sq_open := {}

func _sq_key(title: String, cs: int) -> String:
	return "%s:%d" % [title, cs]

func _sq_is_open(title: String, cs: int, units: Array) -> bool:
	if _sel != null and units.has(_sel):
		return true
	return bool(_sq_open.get(_sq_key(title, cs), false))
# 指挥链（纯显示推导）：连长 = 全队军衔最高的活班长，排长 = 每 4 班内军衔最高的活班长
const PLAT_SIZE := 4
var _duty := {}          # uid -> "" / "班长" / "排长" / "连长"
var _cmd_chain := {}     # team -> {"co": uid, "co_men": int, "platoons": {pi: {...}}}
var _prev_cmd_uid := {}  # "co_0" / "pl_0_1" -> uid（用于继任播报）
var _van_probed := false
var _van_sig: Array = []
var _van_state := "?"
var _van_try_at := -1.0
var _van_chk_at := -1.0
var _van_try_serial := 0
var _van_try_ret := "?"
var _van_base := 0
var _van_path := ""
var _veh_prev := {}
var _veh_ev_at := {}
var _dump_n := 0
var _dump_empty := 0
var _dump_seen := {}


# ------------------------------------------------------------------ 自绘控件

# 战术底图按逻辑帧绘制。镜头层独立刷新，不重复生成战壕、补给线和单位标签。
class MapLens:
	extends Control
	var hud: Node
	func _draw() -> void:
		if is_instance_valid(hud):
			hud.call("_draw_map_lens", self)

var _lens: Control
var _lens_at := -1.0
var _lens_fov := -1.0
var _hover_at := -1.0
var _draw_bounds := Rect2()
var _draw_frame := Rect2()
var _map_us := 0
var _map_count := 0
var _map_max_us := 0
var _strat_max_us := 0
var _fp_id := 0
var _fp_rot := Quaternion.IDENTITY
var _fp_fov := 74.0
var _fp_steady := true

# 在主场景入树之前挂接。只保留相关节点，按场景过滤并回收失效引用。
const WATCHED := {
	"capture_post.gd": true, "fob.gd": true, "outpost_block.gd": true,
	"facility.gd": true, "trench_runs.gd": true, "supply_net.gd": true,
	"rts_radar.gd": true, "rts_conquest.gd": true,
	"rts_commander.gd": true, "vehicle.gd": true,
}
var _scene_index := {}

func _index_added(n: Node) -> void:
	var sc := n.get_script() as Script
	if sc == null:
		return
	var key := sc.resource_path.get_file()
	if not WATCHED.has(key):
		return
	if not _scene_index.has(key):
		_scene_index[key] = {}
	_scene_index[key][n.get_instance_id()] = n

func indexed_nodes(root_node: Node, path: String, cap: int) -> Array:
	var out := []
	if not is_instance_valid(root_node):
		return out
	var bucket: Dictionary = _scene_index.get(path.get_file(), {})
	for id in bucket.keys():
		var n: Variant = bucket[id]
		if not is_instance_valid(n) or not n.is_inside_tree() or n.is_queued_for_deletion():
			bucket.erase(id)
			continue
		if out.size() < cap and (n == root_node or root_node.is_ancestor_of(n)) and _script_of(n).ends_with(path):
			out.append(n)
	return out
class MinimapPaint:
	extends Control
	var hud: Node = null

	func _draw() -> void:
		if hud != null:
			var start := Time.get_ticks_usec()
			hud.call("_paint_minimap", self)
			hud.call("_map_timing", Time.get_ticks_usec() - start)

	func _gui_input(event: InputEvent) -> void:
		if hud != null:
			hud.call("_minimap_input", self, event)


class BubblePaint:
	extends Control
	var hud: Node = null

	func _draw() -> void:
		if hud != null:
			var t0 := Time.get_ticks_usec()
			hud.call("_paint_bubbles", self)
			var pm: Variant = hud.get("_perf_mon")
			if pm != null:
				pm.call("end", "bubble", t0)


class TrendPaint:
	extends Control
	var hud: Node = null

	func _draw() -> void:
		if hud != null:
			hud.call("_paint_trend", self)


class CardPaint:
	extends Control
	var hud: Node = null

	func _draw() -> void:
		if hud != null:
			var t0 := Time.get_ticks_usec()
			hud.call("_draw_card", self)
			var pm: Variant = hud.get("_perf_mon")
			if pm != null:
				pm.call("end", "card", t0)

	func _gui_input(ev: InputEvent) -> void:
		if hud != null:
			hud.call("_card_input", self, ev)


class AmmoPaint:
	extends Control
	var hud: Node = null

	func _draw() -> void:
		if hud != null:
			hud.call("_paint_ammo", self)


## 复刻原版 HudLook.hair() 两端渐隐分割线
class HairPaint:
	extends Control

	func _init() -> void:
		custom_minimum_size = Vector2(0.0, 3.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func _draw() -> void:
		var w := size.x
		if w < 12.0:
			return
		var y := 1.0
		var m0 := lerpf(0.0, w, 0.09)
		var m1 := lerpf(0.0, w, 0.91)
		var k := Color(1.0, 1.0, 1.0, 0.16)
		var z := Color(1.0, 1.0, 1.0, 0.0)
		draw_polyline_colors(
			PackedVector2Array([Vector2(0.0, y), Vector2(m0, y), Vector2(m1, y), Vector2(w, y)]),
			PackedColorArray([z, k, k, z]), 1.0
		)


## 在 game._process(priority=0) 之后修正原版 UnitCam 第三人称过肩机位与鼠标环绕
class PostCamHook:
	extends Node
	var hud: Node = null

	func _process(delta: float) -> void:
		if hud != null and is_instance_valid(hud):
			hud.call("_post_unit_cam_tick", delta)


# ------------------------------------------------------------------ 生命周期

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_post_cam_hook = PostCamHook.new()
	(_post_cam_hook as PostCamHook).hud = self
	_post_cam_hook.process_mode = Node.PROCESS_MODE_ALWAYS
	_post_cam_hook.process_priority = 100
	add_child(_post_cam_hook)
	_sp_base_phys = Engine.max_physics_steps_per_frame
	_sp_ext = FileAccess.file_exists(
		OS.get_executable_path().get_base_dir().path_join("Defilade-speed/speed_patch.gd"))
	if get_tree() != null:
		get_tree().node_added.connect(_index_added)
		get_tree().root.set_meta("spec_hud", self)
	_build()
	_spec_upd_init()
	_dump_native_hotkeys()
	print("%s v4 loaded (by %s | F7 hide / F6 compact / click a man / speed %s)" % [
		TAG, MOD_AUTHOR, "external" if _sp_ext else "native"])


func _dump_native_hotkeys() -> void:
	var used := PackedStringArray()
	for act in InputMap.get_actions():
		var aname := String(act)
		if aname.begins_with("ui_"):
			continue
		for ev in InputMap.action_get_events(act):
			if ev is InputEventKey:
				used.append("%s=%s" % [aname, (ev as InputEventKey).as_text_physical_keycode()])
	print("%s native keys: %s" % [TAG, ", ".join(used)])


func _toggle_perf() -> void:
	_perf_mode = not _perf_mode
	if _perf_mode:
		_apply_perf()
	else:
		_restore_perf()
	if _hint != null:
		_hint.text = _hint_text()


func _apply_perf() -> void:
	# 1) 单位/载具网格不投射阴影（170 具骨骼角色投影是最大的重复绘制来源）
	_pm_shadow.clear()
	var arr: Array = []
	arr.append_array(_blue)
	arr.append_array(_red)
	arr.append_array(_veh)
	for u in arr:
		if not _ok(u):
			continue
		for m in (u as Node).find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			if mi == null or not is_instance_valid(mi):
				continue
			if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				continue
			_pm_shadow[mi] = mi.cast_shadow
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 2) 平行光阴影距离收紧（不是关死，建筑还留影子）
	_pm_light.clear()
	_pm_light_ref = _find_light()
	if _pm_light_ref != null and is_instance_valid(_pm_light_ref):
		_pm_light["dist"] = _pm_light_ref.directional_shadow_max_distance
		_pm_light_ref.directional_shadow_max_distance = 80.0
	# 3) 关掉最贵的后处理
	_pm_env.clear()
	_pm_env_ref = _find_world_env()
	if _pm_env_ref != null and is_instance_valid(_pm_env_ref) and _pm_env_ref.environment != null:
		var e := _pm_env_ref.environment
		for k in ["ssao_enabled", "ssil_enabled", "sdfgi_enabled", "volumetric_fog_enabled", "glow_enabled"]:
			var v: Variant = e.get(k)
			if v is bool:
				_pm_env[k] = bool(v)
				e.set(k, false)
	# 4) 只降 3D 渲染分辨率，HUD（CanvasLayer）保持原生清晰
	var vp := get_viewport()
	if vp != null:
		_pm_scale = vp.scaling_3d_scale
		vp.scaling_3d_scale = 0.8


func _restore_perf() -> void:
	for mi in _pm_shadow.keys():
		if mi != null and is_instance_valid(mi):
			(mi as MeshInstance3D).cast_shadow = int(_pm_shadow[mi])
	_pm_shadow.clear()
	if _pm_light_ref != null and is_instance_valid(_pm_light_ref) and _pm_light.has("dist"):
		_pm_light_ref.directional_shadow_max_distance = float(_pm_light["dist"])
	_pm_light.clear()
	_pm_light_ref = null
	if _pm_env_ref != null and is_instance_valid(_pm_env_ref) and _pm_env_ref.environment != null:
		var e := _pm_env_ref.environment
		for k in _pm_env.keys():
			e.set(String(k), bool(_pm_env[k]))
	_pm_env.clear()
	_pm_env_ref = null
	var vp := get_viewport()
	if vp != null and _pm_scale > 0.0:
		vp.scaling_3d_scale = _pm_scale
	_pm_scale = -1.0


func _find_light() -> DirectionalLight3D:
	var roots := _perf_roots()
	for r in roots:
		for n in (r as Node).find_children("*", "DirectionalLight3D", true, false):
			if n is DirectionalLight3D and is_instance_valid(n):
				return n as DirectionalLight3D
	return null


func _find_world_env() -> WorldEnvironment:
	var roots := _perf_roots()
	for r in roots:
		for n in (r as Node).find_children("*", "WorldEnvironment", true, false):
			if n is WorldEnvironment and is_instance_valid(n):
				return n as WorldEnvironment
	return null


func _perf_roots() -> Array:
	# 灯光和环境通常是 game 的兄弟节点，光从 _game 往下找会漏
	var out: Array = []
	if _game != null and is_instance_valid(_game):
		out.append(_game)
	var tr := get_tree()
	if tr != null:
		var cs := tr.current_scene
		if cs != null and is_instance_valid(cs) and cs != _game:
			out.append(cs)
		if tr.root != null and is_instance_valid(tr.root):
			out.append(tr.root)
	return out


func _physics_process(_delta: float) -> void:
	# 只在物理帧里能查空间状态，所以楼内判定放这儿，每帧只探 8 个兵轮流走。
	# 结果给 dialogue_manager 的 INDOOR_HIGH 池用（关闭对话/隐藏 HUD 时休眠省射线开销）。
	if not _shown or not _dlg_on or _game == null or not is_instance_valid(_game):
		return
	var n := _all.size()
	if n == 0:
		return
	var probes := mini(8, n)
	for k in probes:
		var idx := (_ind_probe + k) % n
		var u: Node = _all[idx]
		if u == null or not is_instance_valid(u) or not (u is Node3D):
			continue
		_indoor[u.get_instance_id()] = _ceiling_above(u as Node3D)
	_ind_probe = (_ind_probe + probes) % n


func _ceiling_above(n3: Node3D) -> bool:
	var w := n3.get_world_3d()
	if w == null:
		return false
	var space := w.direct_space_state
	if space == null:
		return false
	var from := n3.global_position + Vector3(0.0, 1.7, 0.0)
	var to := from + Vector3(0.0, 3.2, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collide_with_areas = false
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return false
	var col: Variant = hit.get("collider", null)
	# 楼上的人/车不算天花板
	if col is CharacterBody3D or col is RigidBody3D:
		return false
	return true


func is_indoor(u: Node) -> bool:
	if u == null or not is_instance_valid(u):
		return false
	return bool(_indoor.get(u.get_instance_id(), false))


func _process(delta: float) -> void:
	if _game == null or not is_instance_valid(_game):
		_game = _find_game()
		if _game == null:
			if _layer != null:
				_layer.visible = false
			return
		_on_match()
	else:
		var ar_v: Variant = _game.get("arena")
		var aid_now := (ar_v as Object).get_instance_id() if (ar_v != null and is_instance_valid(ar_v as Object)) else 0
		var bd_now := _flag(_game, "_menu_backdrop")
		if (aid_now != 0 and _arena_id != 0 and aid_now != _arena_id) or (_was_backdrop and not bd_now):
			_on_match()
		else:
			if aid_now != 0 and _arena_id == 0:
				_arena_id = aid_now
			_was_backdrop = bd_now
	if _shown and not _layer.visible:
		_layer.visible = true
	var rdt := delta
	var ts := Engine.time_scale
	if ts > 0.01 and not is_equal_approx(ts, 1.0):
		rdt = delta / ts
	_t += rdt
	_acc += rdt
	_sp_tick()
	_van_tick()
	if _map_drag and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_map_drag = false
		_cam_pull = false
		_cam_follow = null
	_follow_tick()
	# 详情卡与弹药条按动态降频刷新（满帧 10Hz / 6.7Hz）
	var c_gap := _perf_mon.card_gap() if _perf_mon != null else 0.10
	_card_acc += rdt
	if _card_acc >= c_gap:
		_card_acc = 0.0
		if _detail_wrap != null and (_detail_wrap as Control).visible and _card != null:
			_card.queue_redraw()
	var a_gap := _perf_mon.ammo_gap() if _perf_mon != null else 0.15
	_ammo_acc += rdt
	if _ammo_acc >= a_gap:
		_ammo_acc = 0.0
		if _ammo_wrap != null and (_ammo_wrap as Control).visible and _ammo_paint != null:
			_ammo_paint.queue_redraw()
	if _free_cam:
		_free_cam_tick(rdt)
	elif (_cam_pull or _t < _cam_hold) and _native_unit_view_mode() == 0 and not _native_scope_active():
		_pull_camera()
		_cam_push_focus(_cam_target.x, _cam_target.z)
	if _acc >= TICK:
		_acc = 0.0
		var tu0 := Time.get_ticks_usec()
		_tick()
		var tu1 := Time.get_ticks_usec()
		var dtu := float(tu1 - tu0)
		_perf_tick_us += dtu
		if dtu > _perf_tick_max:
			_perf_tick_max = dtu
		_perf_n += 1
		if _perf_mon != null:
			_perf_mon.add_sample("tick", dtu)
	# 画面层跟随渲染帧：气泡/脚底圈/小地图视野框要跟镜头走，不能等 0.16s 的逻辑帧
	_tick_range_ring()
	_age_bubbles(rdt)
	_drag_tick()
	if _shown and _bub != null:
		var b_dirty := (_bub_ver != _bub_drawn_ver)
		var b_gap := _perf_mon.bubble_gap() if _perf_mon != null else 0.04
		if b_dirty or (_t >= _bub_at and (not _bubbles.is_empty() or _sel != null or not _cmd_active.is_empty() or _cmd_pick != "")):
			_bub_drawn_ver = _bub_ver
			_bub_at = _t + b_gap
			_bub.queue_redraw()
	if _shown and _lens != null and _lens.is_visible_in_tree() and _t >= _lens_at:
		_lens_at = _t + (_perf_mon.lens_gap() if _perf_mon != null else (0.06 if _perf_mode else 0.032))
		var cam0 := _camera()
		if cam0 != null and (cam0.global_transform != _last_cam_xf or _lens_fov != cam0.fov):
			_last_cam_xf = cam0.global_transform
			_lens_fov = cam0.fov
			_lens.queue_redraw()
	_tick_lineage_panel(_t)
	if _perf_mon != null:
		var ch_p: Variant = _chain()
		var ch_ms := 0.0
		if ch_p != null and is_instance_valid(ch_p as Object):
			var cpv: Variant = (ch_p as Object).get("_last_proc_us")
			if cpv != null:
				ch_ms = float(cpv) / 1000.0
				(ch_p as Object).set("_last_proc_us", 0.0)
		var is_paused := get_tree() != null and get_tree().paused
		_perf_mon.step_frame(rdt, _t, _perf_mode, is_paused, Vector4i(_blue.size(), _red.size(), _green.size(), _veh.size()), ch_ms)

	if _selfcheck_at >= 0.0 and _t >= _selfcheck_at:
		_selfcheck_at = _t + 60.0
		_selfcheck()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _fc_look_drag or _fc_mouse_lock:
			_fc_look_drag = false
			_fc_look_btn = 0
			_fc_mouse_lock = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if _tp_look_drag:
			_end_tp_look_drag()


func _input(event: InputEvent) -> void:
	if _fp_input(event):
		get_viewport().set_input_as_handled()
		return
	if _tp_look_drag:
		if event is InputEventMouseMotion:
			var mm_tp := event as InputEventMouseMotion
			_tp_drag_moved += mm_tp.relative.length()
			_tp_apply_look(mm_tp.relative)
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton:
			var mb_tp := event as InputEventMouseButton
			if not mb_tp.pressed and mb_tp.button_index == _tp_look_btn:
				var quick_tp := (_tp_look_btn == MOUSE_BUTTON_RIGHT and _tp_drag_moved < 5.0)
				_end_tp_look_drag()
				if quick_tp:
					_tp_manual = false
				get_viewport().set_input_as_handled()
				return
	if not _free_cam or _game == null:
		return
	if _fc_mouse_lock:
		if event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			_fc_apply_look(mm.relative)
			get_viewport().set_input_as_handled()
			return
		if event is InputEventKey:
			var ke_lock := event as InputEventKey
			if ke_lock.pressed and not ke_lock.echo:
				if ke_lock.keycode == KEY_V or ke_lock.keycode == KEY_ESCAPE:
					_set_fc_mouse_lock(false)
					get_viewport().set_input_as_handled()
					return
				if ke_lock.keycode == KEY_C and ke_lock.alt_pressed and not ke_lock.ctrl_pressed:
					_set_free_cam(false)
					get_viewport().set_input_as_handled()
					return
				# 截屏/系统热键放行前主动释放鼠标捕获，避免 Steam F12 或 Win+Shift+S 卡住
				if ke_lock.keycode == KEY_F12 or ke_lock.keycode == KEY_PRINT or ke_lock.keycode == KEY_META:
					_set_fc_mouse_lock(false)
					return
		if event is InputEventMouseButton:
			var mb_lock := event as InputEventMouseButton
			if mb_lock.pressed and (mb_lock.button_index == MOUSE_BUTTON_WHEEL_UP or mb_lock.button_index == MOUSE_BUTTON_WHEEL_DOWN):
				_fc_step_speed(1.18 if mb_lock.button_index == MOUSE_BUTTON_WHEEL_UP else 0.85)
				get_viewport().set_input_as_handled()
				return
	elif _fc_look_drag:
		if event is InputEventMouseMotion:
			var mm2 := event as InputEventMouseMotion
			_fc_drag_moved += mm2.relative.length()
			_fc_apply_look(mm2.relative)
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton:
			var mb_rel := event as InputEventMouseButton
			if not mb_rel.pressed and mb_rel.button_index == _fc_look_btn:
				var quick_right := (_fc_look_btn == MOUSE_BUTTON_RIGHT and _fc_drag_moved < 5.0)
				_end_fc_look_drag()
				if quick_right and (_sel != null or _sel_frozen):
					_clear_sel(false)
				get_viewport().set_input_as_handled()
				return


func _ui_hotkey_blocked() -> bool:
	var vp := get_viewport()
	if vp != null:
		var fo := vp.gui_get_focus_owner()
		if fo is LineEdit or fo is TextEdit:
			return true
	if _game != null and is_instance_valid(_game):
		for prop in ["pause_menu", "tester_menu", "menu", "army_menu", "force_menu", "loadout_menu"]:
			var m: Variant = _game.get(prop)
			if m == null or not is_instance_valid(m as Object):
				continue
			if m is CanvasItem and (m as CanvasItem).visible:
				return true
			if m is CanvasLayer and (m as CanvasLayer).visible:
				return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		if _summary != null and _summary.visible and (ke.keycode == KEY_SPACE or ke.keycode == KEY_ESCAPE):
			_summary.visible = false
			get_viewport().set_input_as_handled()
			return
		if ke.keycode != KEY_ESCAPE and _ui_hotkey_blocked():
			return
		if _toggle_lineage_key(ke):
			get_viewport().set_input_as_handled()
			return
		if ke.keycode == KEY_U and _game != null and not ke.ctrl_pressed and not ke.alt_pressed:
			_toggle_pane_menu()
			get_viewport().set_input_as_handled()
			return
		if ke.keycode == KEY_F2:
			_reset_panes()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F3:
			_marks = not _marks
			if _bub != null:
				_bub.queue_redraw()
			if _hint != null:
				_hint.text = _hint_text()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F5:
			_toggle_perf()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F7:
			_shown = not _shown
			if _layer != null:
				_layer.visible = _shown and _game != null
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F6:
			_compact = not _compact
			_layout()
			if _hint != null:
				_hint.text = _hint_text()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F8:
			_dlg_on = not _dlg_on
			if _dlg != null:
				_dlg.set_enabled(_dlg_on)
			if not _dlg_on:
				_bubbles.clear()
				_queue.clear()
				if _bub != null:
					_bub.queue_redraw()
			if _hint != null:
				_hint.text = _hint_text()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_MINUS or ke.keycode == KEY_KP_SUBTRACT or ke.keycode == KEY_BRACKETLEFT:
			if _sp_step(-1):
				get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_EQUAL or ke.keycode == KEY_PLUS or ke.keycode == KEY_KP_ADD or ke.keycode == KEY_BRACKETRIGHT:
			if _sp_step(1):
				get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F9:
			_toggle_native()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_C and ke.alt_pressed and not ke.ctrl_pressed:
			_toggle_free_cam()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_V and _free_cam:
			_set_fc_mouse_lock(not _fc_mouse_lock)
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_V and not ke.alt_pressed and not ke.ctrl_pressed and not _free_cam:
			if _cycle_unit_view():
				get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_T and not ke.alt_pressed and not ke.ctrl_pressed:
			if _toggle_scope_view():
				get_viewport().set_input_as_handled()
		elif _free_cam and (ke.keycode == KEY_W or ke.keycode == KEY_S or ke.keycode == KEY_A or ke.keycode == KEY_D or ke.keycode == KEY_Q or ke.keycode == KEY_E or ke.keycode == KEY_UP or ke.keycode == KEY_DOWN or ke.keycode == KEY_LEFT or ke.keycode == KEY_RIGHT):
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F1:
			_free_drag = not _free_drag
			if _hint != null:
				_hint.text = _hint_text()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F10:
			_van_dump()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_F11:
			_drone_show = not _drone_show
			if _dlg != null:
				_dlg.set_drone(_drone_show)
			if _hint != null:
				_hint.text = _hint_text()
			get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_BACKSPACE or ke.keycode == KEY_KP_0:
			if _sp_set(SP_DEFAULT):
				get_viewport().set_input_as_handled()
		elif ke.keycode == KEY_ESCAPE:
			if _native_scope_active():
				_close_native_scope()
				get_viewport().set_input_as_handled()
			elif _native_unit_view_mode() != 0:
				_stop_native_unit_cam()
				_render_detail()
				_render_top()
				get_viewport().set_input_as_handled()
			elif _free_cam:
				_set_free_cam(false)
				get_viewport().set_input_as_handled()
			elif _pane_menu != null and _pane_menu.visible:
				_close_pane_menu()
				get_viewport().set_input_as_handled()
			elif _lin_panel != null and _lin_panel.visible:
				_lin_panel.visible = false
				_refresh_pane_menu()
				get_viewport().set_input_as_handled()
			elif _orders_mod != null and bool(_orders_mod.call("is_picking")):
				_orders_mod.call("cancel_pick")
				get_viewport().set_input_as_handled()
			elif _orders_mod != null and bool(_orders_mod.call("radial_visible")):
				_orders_mod.call("close_radial")
				get_viewport().set_input_as_handled()
			elif _cmd_pick != "":
				_cmd_set_pick("")
				get_viewport().set_input_as_handled()
			elif _sel != null or _sel_frozen:
				_clear_sel(true)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if _orders_mod != null and bool(_orders_mod.call("is_picking")):
			if mb.button_index == MOUSE_BUTTON_RIGHT:
				_orders_mod.call("cancel_pick")
				get_viewport().set_input_as_handled()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				var wpos_o: Variant = _screen_to_world(mb.position)
				if wpos_o is Vector3:
					_orders_mod.call("handle_pick_world", wpos_o as Vector3)
					get_viewport().set_input_as_handled()
					return
		if _orders_mod != null and bool(_orders_mod.call("radial_visible")):
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_orders_mod.call("close_radial")
				get_viewport().set_input_as_handled()
				return
		if _cmd_pick != "":
			if mb.button_index == MOUSE_BUTTON_RIGHT:
				_cmd_set_pick("")
				get_viewport().set_input_as_handled()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				var wpos: Variant = _screen_to_world(mb.position)
				if wpos is Vector3:
					var pm := _cmd_pick
					_cmd_set_pick("")
					_issue_mass_order(_cmd_team, pm, wpos as Vector3)
					get_viewport().set_input_as_handled()
					return
		if _free_cam:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_fc_step_speed(1.18)
				get_viewport().set_input_as_handled()
				return
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_fc_step_speed(0.85)
				get_viewport().set_input_as_handled()
				return
			if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
				_fc_look_drag = true
				_fc_look_btn = mb.button_index
				_fc_drag_moved = 0.0
				_fc_drag_pos = mb.position
				get_viewport().set_input_as_handled()
				return
		if _native_unit_view_mode() == 2:
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_tp_step_dist(-0.45)
				get_viewport().set_input_as_handled()
				return
			if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_tp_step_dist(0.45)
				get_viewport().set_input_as_handled()
				return
			if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
				_tp_look_drag = true
				_tp_look_btn = mb.button_index
				_tp_drag_moved = 0.0
				get_viewport().set_input_as_handled()
				return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_pick_at(mb.position)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if (_sel != null or _sel_frozen) and not mb.shift_pressed:
				_clear_sel(false)
			elif mb.shift_pressed and _orders_mod != null and not _free_cam and _native_unit_view_mode() != 2 \
					and bool(_orders_mod.call("can_issue_orders")):
				# 3D 战场须按住 Shift+右键才弹任务单指令环，避免误触抢占原版右键拖镜头与手操移动
				var rwpos: Variant = _screen_to_world(mb.position)
				if rwpos is Vector3:
					_orders_mod.call("show_radial", mb.position, rwpos as Vector3)
					get_viewport().set_input_as_handled()


func _chain() -> Variant:
	var tree := get_tree()
	if tree == null:
		return null
	if not tree.root.has_meta("command_chain"):
		return null
	return tree.root.get_meta("command_chain")


## 连长战术风格标签（旧版 CommandChain 无此方法时静默返回空串）
func _co_style_of(team: int) -> String:
	var ch: Variant = _chain()
	if ch != null and is_instance_valid(ch as Object) and (ch as Object).has_method("co_style_tag"):
		return String((ch as Object).call("co_style_tag", team))
	return ""


func _find_game() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var cur := tree.current_scene
	if cur != null and cur.get("pause_menu") != null:
		return cur
	for child in tree.root.get_children():
		if child != null and child.get("pause_menu") != null:
			return child
	return null


func _check_new_match() -> void:
	var mo := _flag(_game, "match_over") if _game != null else false
	if _was_match_over and not mo:
		_was_match_over = false
		_reset_at = _t
		_on_match()
		return
	_was_match_over = mo
	if _t - _reset_at < 3.0:
		return
	var cur := {}
	for u in _blue:
		cur[u.get_instance_id()] = 1
	for u in _red:
		cur[u.get_instance_id()] = 1
	if cur.size() < 6:
		_ids_prev = cur
		_downs_prev = 0
		return
	# 信号二：全场击倒总数从非零归零（节点被复用重开时 id 不变）
	var dsum := 0
	for u in _blue:
		dsum += int(_rec(u, "downs", 0.0))
	for u in _red:
		dsum += int(_rec(u, "downs", 0.0))
	if _downs_prev > 0 and dsum == 0:
		_downs_prev = 0
		_reset_at = _t
		_ids_prev = cur
		_on_match()
		return
	_downs_prev = dsum
	if _ids_prev.size() >= 6:
		var same := 0
		for k in cur.keys():
			if _ids_prev.has(k):
				same += 1
		if same == 0:
			_ids_prev = cur
			_reset_at = _t
			_on_match()
			return
	_ids_prev = cur


func _on_match() -> void:
	_blue.clear()
	_red.clear()
	_green.clear()
	_veh.clear()
	_veh_prev.clear()
	_veh_ev_at.clear()
	_my_hulls.clear()
	_tr_acc = 0.0
	_tr_ma.clear()
	_tr_md.clear()
	_tr_ca.clear()
	_tr_cd.clear()
	_tr_prev_da = 0
	_tr_prev_dd = 0
	_sum_shown = false
	_match_t0 = _t
	_cmd_pick = ""
	_cmd_active.clear()
	_refresh_cmd_bar()
	if _summary != null:
		_summary.visible = false
	if _veterans != null and is_instance_valid(_veterans):
		var aar_r: Variant = _veterans.get("aar")
		if aar_r != null and is_instance_valid(aar_r as Object) and (aar_r as Object).has_method("reset_match"):
			(aar_r as Object).call("reset_match")
	_lin_refresh_at = -99.0
	if _lin_panel != null and _lin_panel.visible:
		_refresh_lineage_panel()
	_heat.resize(HEAT_N * HEAT_N)
	_heat.fill(0.0)
	_conq = null
	_conq_at = 0.0
	_conq_probe.clear()
	_intent = ""
	_intent_at = -99.0
	_front = ""
	_front_at = -99.0
	_indoor.clear()
	_ind_probe = 0
	_prev.clear()
	_fired_seen.clear()
	_fired_at.clear()
	_hit_flash.clear()
	_hp_seen.clear()
	_bubbles.clear()
	_feed_rows.clear()
	_names.clear()
	_said_by.clear()
	_pending.clear()
	_last_downs.clear()
	_ko_notified.clear()
	_queue.clear()
	_vmax.clear()
	_vkind.clear()
	_vmax_kind.clear()
	_my_kills.clear()
	_left_bb_prev = ""
	_top_bb_prev = ""
	_rank_bb_prev = ""
	_rescue_bb_prev = ""
	_feed_bb_prev = ""
	if _radio_mod != null:
		_radio_mod.call("reset")
	if _orders_mod != null:
		_orders_mod.call("reset")
	_clear_outlines()
	_squads.clear()
	_sq_leader.clear()
	_draw_bounds = Rect2()
	_draw_frame = Rect2()
	_map_drag = false
	_fp_id = 0
	_hover_at = -1.0
	_lens_at = -1.0
	_all.clear()
	_bounds_ok = false
	_bounds_at = -99.0
	_points.clear()
	_points_at = -1.0
	_sel = null
	_sel_name = ""
	_sel_pin = false
	_sel_frozen = false
	_veh_stats_open = false
	_ammo_closed_name = ""
	_clear_range_ring()
	_set_free_cam(false)
	if _free_cam_node != null and is_instance_valid(_free_cam_node):
		_free_cam_node.queue_free()
	_free_cam_node = null
	_van_cam = null
	_call0_cache.clear()
	_radar_node = null
	_radar_at = -99.0
	_st_fob.clear()
	_st_post.clear()
	_st_trench.clear()
	_st_trench_pts.clear()
	_st_link.clear()
	_st_fac.clear()
	_st_convoy.clear()
	_strat_at = -99.0
	_cmd_chain.clear()
	_prev_cmd_uid.clear()
	_last_vm.clear()
	_last_photo = null
	_cam_follow = null
	_cam_pull = false
	_cam_hold = -1.0
	_cam_keys.clear()
	_cam_probed = false
	_cam_look_arg = 0
	_cam_pivot = null
	_mini_hover_txt = ""
	_was_match_over = false
	_sur_c.clear()
	_unit_map.clear()
	_red_set.clear()
	_green_set.clear()
	_veh_set.clear()
	_veh_bags.clear()
	_veh_bag_last.clear()
	_sq_open.clear()
	_tic = ""
	_sur = _game.get("surrender")
	if _game != null and is_instance_valid(_game):
		_game.set_meta("spec_hud", self)
		var ar0: Variant = _game.get("arena")
		_arena_id = (ar0 as Object).get_instance_id() if (ar0 != null and is_instance_valid(ar0 as Object)) else 0
		_was_backdrop = _flag(_game, "_menu_backdrop")
	else:
		_arena_id = 0
		_was_backdrop = false
	if _dlg == null:
		var scr: Variant = load("res://Defilade-spectator/dialogue_manager.gd")
		if scr != null and scr is GDScript:
			_dlg = (scr as GDScript).new()
	if _dlg != null:
		_dlg.reset()
		_dlg.set_enabled(_dlg_on)
		print("%s dialogue manager ready" % TAG)
	else:
		push_warning("%s dialogue manager FAILED to load" % TAG)
	if _dlg != null:
		_dlg.set_drone(_drone_show)
	var ch0: Variant = _chain()
	if ch0 != null and (ch0 as Object).has_method("reset_match"):
		(ch0 as Object).call("reset_match")
	_selfcheck_done = false
	_selfcheck_at = _t + 4.0
	_rescan_at = _t + 0.8
	if _layer != null:
		_layer.visible = _shown
	_chat_at = _t + 6.0
	_ui_acc = 0.0
	_reset_at = _t
	_scan(true)
	if _detail_wrap != null:
		(_detail_wrap as Control).visible = false
	_render_top()
	_render_left()
	_render_rank()
	_render_rescue()
	_render_feed()


# ------------------------------------------------------------------ UI 构建

# ---- 组件几何与状态：取自原版 hud_look.gd 的实测常量 ----
# R_PANE=7 / R_TILE=4 / R_CAP=3 / PAD=7.0，状态 PLAIN/QUIET/ON/HOLD/HOT/DEAD
const R_PANE := 7      # 实测 hud_look.gd 的 R_PANE=7（组件规范值）
# ---- hull_card.gd 实测布局常量（自绘卡片按这些坐标画）----
const HC_W := 300.0
const HC_PAD := 16.0
const HC_PHOTO_W := 160.0
const HC_PHOTO_H := 104.0
const HC_PLAN_W := 64.0
const HC_PLAN_H := 30.0
const PAD := 7.0
# 栅格：三列同宽 + 统一间距。原来左 252 / 右 226 / 右侧列从 sz.x-236 起，右边界是三条虚线
const COL_W := 252.0
const GUTTER := 12.0
const EDGE_M := 10.0
const ST_PLAIN := 0
const ST_QUIET := 1
const ST_ON := 2
const ST_HOLD := 3
const ST_HOT := 4
const ST_DEAD := 5
const ST_MODULE := 6           # 右侧战术模块：HudLook 统一玻璃边
# 右侧四块（小地图 / 击杀榜 / 救援榜 / 击杀播报）的共用参数
const EDGE_SOFT := Color(1.0, 1.0, 1.0, 0.12)   # 原版 HudLook.TILE_RIM 微亮轮廓
const MINI_IN := COL_W - 12.0                        # _mini_wrap 内宽（面板 px=6 两侧）
const MOD_IN := COL_W - 18.0                         # 文字面板内宽（面板 px=9 两侧）
const R_GAP := 6.0                                   # 右侧列统一纵向间距

var _pane_cache := {}


func _pane_sb(state: int, px: float, py: float, mb: float = -1.0) -> StyleBoxFlat:
	# 样式盒按 (状态, 内边距) 缓存，切状态时只换引用，不产生垃圾
	if mb < 0.0:
		mb = py
	var key := "%d|%.0f|%.0f|%.0f" % [state, px, py, mb]
	var hit: Variant = _pane_cache.get(key)
	if hit != null:
		return hit as StyleBoxFlat
	var sb := StyleBoxFlat.new()
	var bg: Color = MAT_2
	var ecol := Color(0, 0, 0, 0)
	var etop := 0
	var eall := 0
	match state:
		ST_PLAIN:
			bg = MAT_2
			ecol = Color(1.0, 1.0, 1.0, 0.08)
			eall = 1
		ST_QUIET:
			bg = MAT_2
			ecol = EDGE_SOFT
			eall = 1
		ST_ON:
			bg = MAT_3
			ecol = Color(1.0, 1.0, 1.0, 0.16)
			etop = 1
			eall = 1
		ST_HOLD:
			bg = Color(0.118, 0.090, 0.043, 0.78)
			ecol = Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.78)
			eall = 1
		ST_HOT:
			bg = Color(0.137, 0.082, 0.035, 0.84)
			ecol = Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.90)
			eall = 1
		ST_DEAD:
			bg = Color(0.024, 0.027, 0.031, 0.56)
			ecol = Color(1.0, 1.0, 1.0, 0.08)
			eall = 1
		ST_MODULE:
			bg = MAT_2
			ecol = EDGE_SOFT
			eall = 1
			etop = 1
	sb.bg_color = bg
	sb.border_color = ecol
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0.0, 3.0)
	sb.corner_detail = 6
	sb.bg_color = bg
	sb.border_color = ecol
	if eall > 0:
		sb.set_border_width_all(eall)
		if etop > 0:
			sb.border_width_top = etop
	else:
		sb.border_width_top = etop
		sb.border_width_left = 0
		sb.border_width_right = 0
		sb.border_width_bottom = 0
	sb.corner_radius_top_left = R_PANE
	sb.corner_radius_top_right = R_PANE
	sb.corner_radius_bottom_left = R_PANE
	sb.corner_radius_bottom_right = R_PANE
	sb.content_margin_left = px
	sb.content_margin_right = px
	sb.content_margin_top = py
	sb.content_margin_bottom = mb
	_pane_cache[key] = sb
	return sb


func _set_state(p: PanelContainer, state: int, px: float, py: float, mb: float = -1.0) -> void:
	# 状态没变就不写：add_theme_stylebox_override 每次都会发 THEME_CHANGED 并重算最小尺寸
	if p == null or not is_instance_valid(p):
		return
	if int(p.get_meta("pane_st", -1)) == state:
		return
	p.set_meta("pane_st", state)
	p.add_theme_stylebox_override("panel", _pane_sb(state, px, py, mb))


func _make_rtl(size: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	r.add_theme_color_override("default_color", C_INK)
	return r


## 右侧战术模块的文字标签：锁死内宽 + 允许折行
## _make_rtl 默认 AUTOWRAP_OFF，一条长击杀播报会把面板最小宽度顶大，
## 四块外框就不齐了（实测目前是 252/252/252，但长名字+长武器名随时可能顶开）
func _fix_mod_w(r: RichTextLabel) -> void:
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.custom_minimum_size = Vector2(MOD_IN, 0)


func _panel(px: float, py: float, w: float, state: int = ST_QUIET, mb: float = -1.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _pane_sb(state, px, py, mb))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(w, 0)
	return p


func _build() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "DefiladeSpectatorHUD"
	_layer.layer = 60
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_layer.visible = false
	add_child(_layer)

	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_root)

	_bub = BubblePaint.new()
	(_bub as BubblePaint).hud = self
	_bub.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bub)

	# 屏幕左下角常驻半透明作者水印（独立画布层，不抢点击且受面板遮盖）
	_wm_layer = CanvasLayer.new()
	_wm_layer.name = "DefiladeWatermark"
	_wm_layer.layer = 58
	_wm_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_wm_layer)
	_wm_lbl = Label.new()
	_wm_lbl.text = "Defilade Spectator Mod · by " + MOD_AUTHOR
	_wm_lbl.add_theme_font_size_override("font_size", 11)
	_wm_lbl.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98, 0.34))
	_wm_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.38))
	_wm_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_wm_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_wm_lbl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_wm_lbl.offset_left = 12.0
	_wm_lbl.offset_bottom = -6.0
	_wm_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wm_layer.add_child(_wm_lbl)

	_top = _panel(12.0, 6.0, 0.0, ST_ON)
	_root.add_child(_top)
	_top_row_cls = _resolve_cls_script("TopRow", [
		"res://scripts/ui/top_row.gd",
		"res://scripts/core/top_row.gd",
		"res://scripts/misc/top_row.gd",
	])
	if _top_row_cls != null:
		for md_tr in _top_row_cls.get_script_method_list():
			if typeof(md_tr) == TYPE_DICTIONARY and String((md_tr as Dictionary).get("name", "")) == "fence":
				_top_row_cls.call("fence", _top)
				break
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 6)
	trow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(trow)
	_top_lbl = _make_rtl(10)
	_top_lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	_top_lbl.meta_clicked.connect(_on_top_meta)
	trow.add_child(_top_lbl)
	_pane_menu_btn = _make_chip_btn("面板", "选择显示或关闭各块 UI 面板 (U) · by " + MOD_AUTHOR, false, _toggle_pane_menu)
	trow.add_child(_pane_menu_btn)
	trow.add_child(_make_chip_btn("世系", "显示/关闭指挥官世系图 (Alt+L)", false, _toggle_lineage_panel))
	trow.add_child(_make_chip_btn("×", "关闭顶部信息栏（可从右下角 UI 按钮或按 U 打开）", false, _set_pane_visible.bind("top", false)))

	_cmd_bar = _panel(8.0, 4.0, 0.0, ST_ON)
	_cmd_bar.visible = _cmd_open
	_root.add_child(_cmd_bar)
	# 更新提示角标：原先常驻顶部主条占着中轴黄金位，挪到左上角单独一行
	_upd_lbl = Label.new()
	_upd_lbl.add_theme_font_size_override("font_size", 10)
	_upd_lbl.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35, 0.92))
	_upd_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_upd_lbl.visible = false
	_root.add_child(_upd_lbl)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 4)
	crow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cmd_bar.add_child(crow)
	var ctitle := Label.new()
	ctitle.text = "指挥"
	ctitle.tooltip_text = "Defilade 观战指挥 Mod · by " + MOD_AUTHOR
	ctitle.add_theme_font_size_override("font_size", 9)
	ctitle.add_theme_color_override("font_color", C_DIM)
	ctitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crow.add_child(ctitle)
	_cmd_team_btn = _make_chip_btn("蓝方", "切换要指挥的阵营（支持2/3阵营循环）", true, _cmd_toggle_team)
	crow.add_child(_cmd_team_btn)
	_cmd_atk_btn = _make_chip_btn("合兵攻点", "点击后在地面或小地图选一处，召集全部作战班组与战车合兵强攻", false, _cmd_toggle_pick.bind("mass_attack"))
	crow.add_child(_cmd_atk_btn)
	_cmd_rally_btn = _make_chip_btn("集结", "点击后在地面或小地图选一处，集结部队与装甲防线", false, _cmd_toggle_pick.bind("rally"))
	crow.add_child(_cmd_rally_btn)
	_cmd_flag_btns.clear()
	for fi in 3:
		var fl_name := String.chr(65 + fi)
		var fb := _make_chip_btn("攻" + fl_name, "一键合兵攻打 %s 点" % fl_name, false, _cmd_attack_flag.bind(fi))
		fb.visible = false
		crow.add_child(fb)
		_cmd_flag_btns.append(fb)
	_cmd_sel_btn = _make_chip_btn("援选中", "令所选阵营主力合兵驰援/强攻当前选中目标所在位置", false, _cmd_reinforce_sel)
	crow.add_child(_cmd_sel_btn)
	_cmd_rel_btn = _make_chip_btn("交还AI", "停止当前合兵强制指令，交还原生指挥官自由行动", false, _release_command)
	crow.add_child(_cmd_rel_btn)
	_cmd_st_lbl = Label.new()
	_cmd_st_lbl.text = "待命"
	_cmd_st_lbl.add_theme_font_size_override("font_size", 9)
	_cmd_st_lbl.add_theme_color_override("font_color", C_DIM)
	_cmd_st_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crow.add_child(_cmd_st_lbl)
	crow.add_child(_make_chip_btn("×", "关闭指挥控制条", false, _close_cmd_bar))

	_left = _panel(9.0, 7.0, COL_W)
	_root.add_child(_left)
	# 面板内改成竖排：上面一行阵营 Tab，下面才是滚动区
	var lcol := VBoxContainer.new()
	lcol.add_theme_constant_override("separation", 4)
	lcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left.add_child(lcol)
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 3)
	tab_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lcol.add_child(tab_row)
	_left_tab_btns.clear()
	var tab_names := ["蓝方", "红方", "叛军", "双方"]
	for ti in 4:
		var tb := _make_chip_btn(tab_names[ti], "只展开%s（再点一次当前项回到「跟随观察阵营」）" % tab_names[ti],
			false, _set_left_tab.bind(ti))
		if ti == 2:
			tb.visible = false
		tab_row.add_child(tb)
		_left_tab_btns.append(tb)
	_left_tab_lbl = Label.new()
	_left_tab_lbl.text = "跟随"
	_left_tab_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_tab_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_left_tab_lbl.add_theme_font_size_override("font_size", 9)
	_left_tab_lbl.add_theme_color_override("font_color", C_DIM)
	_left_tab_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tab_row.add_child(_left_tab_lbl)
	tab_row.add_child(_make_chip_btn("×", "关闭左栏部队面板", false, _set_pane_visible.bind("left", false)))
	lcol.add_child(HairPaint.new())
	_left_scroll = ScrollContainer.new()
	_left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_left_scroll.follow_focus = false
	_left_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	_left_scroll.custom_minimum_size = Vector2(COL_W - 18.0, 60.0)
	lcol.add_child(_left_scroll)
	_left_lbl = _make_rtl(10)
	_left_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
	_left_lbl.meta_clicked.connect(_on_left_meta)
	_left_scroll.add_child(_left_lbl)

	_mini_wrap = _panel(6.0, 6.0, COL_W, ST_MODULE)
	_root.add_child(_mini_wrap)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini_wrap.add_child(col)
	var mm_bar := HBoxContainer.new()
	mm_bar.add_theme_constant_override("separation", 3)
	mm_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(mm_bar)
	var mm_head := Label.new()
	mm_head.text = "战术地图"
	mm_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mm_head.add_theme_font_size_override("font_size", 9)
	mm_head.add_theme_color_override("font_color", C_DIM)
	mm_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mm_bar.add_child(mm_head)
	_btn_trench = _make_chip_btn("壕", "显示/隐藏战壕", _show_trench, _toggle_layer.bind("trench"))
	_btn_supply = _make_chip_btn("补", "显示/隐藏补给线", _show_supply, _toggle_layer.bind("supply"))
	_btn_post = _make_chip_btn("哨", "显示/隐藏前哨与设施", _show_post, _toggle_layer.bind("post"))
	mm_bar.add_child(_btn_trench)
	mm_bar.add_child(_btn_supply)
	mm_bar.add_child(_btn_post)
	mm_bar.add_child(_make_chip_btn("×", "关闭战术地图", false, _set_pane_visible.bind("mini", false)))
	col.add_child(HairPaint.new())
	_mini = MinimapPaint.new()
	(_mini as MinimapPaint).hud = self
	# 正方形画布：原版 field_radar 也是 264×264（矩形雷达，不是菱形）
	# 宽度必须等于面板内宽 MINI_IN（面板 px=6 两侧）：原来按 COL_W-2×PAD 算成 238，
	# 和下面的折线图（COL_W-12=240）差 2px，两块外框看着不对齐
	_mini.custom_minimum_size = Vector2(MINI_IN, MINI_IN)
	_mini.mouse_filter = Control.MOUSE_FILTER_STOP
	_mini.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_mini.mouse_exited.connect(_on_mini_exit)
	_mini.clip_contents = true
	col.add_child(_mini)
	_lens = MapLens.new()
	(_lens as MapLens).hud = self
	_lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini.add_child(_lens)
	_lens.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_trend = TrendPaint.new()
	(_trend as TrendPaint).hud = self
	_trend.custom_minimum_size = Vector2(MINI_IN, 34)
	_trend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_trend)

	_rank = _panel(9.0, 7.0, COL_W, ST_MODULE)
	_root.add_child(_rank)
	_rank_lbl = _make_rtl(10)
	_fix_mod_w(_rank_lbl)
	_rank_lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	_rank_lbl.meta_clicked.connect(_on_rank_click)
	_rank_head_lbl = _wrap_mod_header(_rank, "击杀榜", "rank", _rank_lbl)

	_rescue = _panel(9.0, 7.0, COL_W, ST_MODULE)
	_root.add_child(_rescue)
	_rescue_lbl = _make_rtl(10)
	_fix_mod_w(_rescue_lbl)
	_rescue_lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	_rescue_lbl.meta_clicked.connect(_on_rank_click)
	_rescue_head_lbl = _wrap_mod_header(_rescue, "救援榜", "rescue", _rescue_lbl)

	_feed = _panel(9.0, 7.0, COL_W, ST_MODULE)
	_feed.custom_minimum_size = Vector2(COL_W, 86.0)
	_root.add_child(_feed)
	_feed_lbl = _make_rtl(10)
	_fix_mod_w(_feed_lbl)
	_feed_lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	_feed_lbl.meta_clicked.connect(_on_rank_click)
	_feed_head_lbl = _wrap_mod_header(_feed, "击杀播报", "feed", _feed_lbl)

	# ============ 详情卡：按原版 hull_card / squad_card 的 300 宽结构重建 ============
	# 实测常量：PAD=16 / PHOTO=(160,104) / PLAN=(64,30) / ROW_H=20 / CREW_H=18
	#           STATUS_H=26 / STATS_Y=126 / STATS_Y_BARE=92 / CELL_PITCH=5.0
	const CARD_W := 300.0
	const CARD_H := 308.0

	_detail_wrap = VBoxContainer.new()
	_detail_wrap.add_theme_constant_override("separation", 6)
	(_detail_wrap as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_wrap.visible = false
	_root.add_child(_detail_wrap)

	# --- 顶部独立胶囊条：原版「直接控制」位，观战改为「跟随观察」开关（可点击切换） ---
	_ctrl_pill = PanelContainer.new()
	_ctrl_pill.add_theme_stylebox_override("panel", _pane_sb(ST_ON, 10.0, 5.0))
	_ctrl_pill.custom_minimum_size = Vector2(CARD_W, 0)
	_ctrl_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	_ctrl_pill.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_ctrl_pill.gui_input.connect(_on_pill_input)
	_detail_wrap.add_child(_ctrl_pill)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 7)
	prow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ctrl_pill.add_child(prow)
	_ctrl_icon = ColorRect.new()
	_ctrl_icon.color = Color(0.62, 0.66, 0.70, 0.62)
	_ctrl_icon.custom_minimum_size = Vector2(13, 13)
	_ctrl_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prow.add_child(_ctrl_icon)
	_ctrl_lbl = Label.new()
	_ctrl_lbl.text = "跟随观察"
	_ctrl_lbl.add_theme_font_size_override("font_size", 11)
	_ctrl_lbl.add_theme_color_override("font_color", Color(0.86, 0.88, 0.90, 0.95))
	_ctrl_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prow.add_child(_ctrl_lbl)
	var psp := Control.new()
	psp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	psp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prow.add_child(psp)
	_ctrl_sw = ColorRect.new()
	_ctrl_sw.color = Color(0.024, 0.027, 0.031, 0.65)
	_ctrl_sw.custom_minimum_size = Vector2(20, 12)
	_ctrl_sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prow.add_child(_ctrl_sw)
	_view_btn = _make_chip_btn("视角", "切换原版第一人称 / 越肩第三人称跟随视角 (V)", false, _cycle_unit_view)
	prow.add_child(_view_btn)
	_scope_btn = _make_chip_btn("瞄具", "切入狙击小组热成像瞄准镜视角 (T)", false, _toggle_scope_view)
	_scope_btn.visible = false
	prow.add_child(_scope_btn)
	_pin_btn = _make_chip_btn("常驻", "锁定卡片不被误点地面关掉", false, _on_pin_press)
	prow.add_child(_pin_btn)
	_close_btn = _make_chip_btn("×", "关闭选中详情卡 (Esc)", false, _on_close_press)
	prow.add_child(_close_btn)

	# --- 主卡（容器内边距设 0，让 _card 独占完整 300 宽，对齐原版 hull_card.gd） ---
	_detail = _panel(0.0, 0.0, CARD_W, ST_ON, 0.0)
	# 注意：这里不能设 visible=false。VBoxContainer 计算最小尺寸时会跳过
	# 不可见子节点，_detail_wrap 就只撑到顶部胶囊的高度，卡片会被压成 0 高。
	# 显隐统一由 _detail_wrap 控制。
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_wrap.add_child(_detail)
	# 原版 hull_card / squad_card 都是自绘 Control（_draw 一次画完），
	# 不是用 Label 拼的。这里照它的模型来：一个 Control + 一个 _draw，
	# 数据在绘制时现取，不走控件树的布局/可见性链。
	_card = CardPaint.new()
	(_card as CardPaint).hud = self
	_card.custom_minimum_size = Vector2(CARD_W, CARD_H)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_detail.add_child(_card)

	# 底部班组弹药条：图 2 左下那块（竖条 + 兵种字 + 补给状态）
	_ammo_wrap = _panel(9.0, 7.0, COL_W, ST_QUIET)
	_ammo_wrap.visible = false
	_root.add_child(_ammo_wrap)
	var aw_col := VBoxContainer.new()
	aw_col.add_theme_constant_override("separation", 2)
	aw_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ammo_wrap.add_child(aw_col)
	var aw_bar := HBoxContainer.new()
	aw_bar.add_theme_constant_override("separation", 4)
	aw_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aw_col.add_child(aw_bar)
	var aw_lbl := Label.new()
	aw_lbl.text = "载具弹药与状态"
	aw_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	aw_lbl.add_theme_font_size_override("font_size", 9)
	aw_lbl.add_theme_color_override("font_color", C_DIM)
	aw_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aw_bar.add_child(aw_lbl)
	aw_bar.add_child(_make_chip_btn("×", "关闭载具武器栏", false, _close_ammo_panel))
	aw_col.add_child(HairPaint.new())
	_ammo_paint = AmmoPaint.new()
	(_ammo_paint as AmmoPaint).hud = self
	_ammo_paint.custom_minimum_size = Vector2(COL_W - 18.0, 78)
	_ammo_paint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aw_col.add_child(_ammo_paint)

	if ResourceLoader.exists("res://Defilade-spectator/hud_radio.gd"):
		var rsc := load("res://Defilade-spectator/hud_radio.gd") as Script
		if rsc != null and rsc.can_instantiate():
			var rm: Variant = rsc.new()
			if rm is RefCounted:
				_radio_mod = rm as RefCounted
				_radio_wrap = _radio_mod.call("build_ui", self, _root, HairPaint) as PanelContainer

	if ResourceLoader.exists("res://Defilade-spectator/hud_orders_panel.gd"):
		var osc := load("res://Defilade-spectator/hud_orders_panel.gd") as Script
		if osc != null and osc.can_instantiate():
			var om: Variant = osc.new()
			if om is RefCounted:
				_orders_mod = om as RefCounted
				_orders_wrap = _orders_mod.call("build_ui", self, _root, HairPaint) as PanelContainer

	# 局末战报卡（半屏居中，最后创建保证压在最上层）
	_summary = _panel(16.0, 12.0, 560.0, ST_HOT)
	_summary.visible = false
	_root.add_child(_summary)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 9)
	_hint.add_theme_color_override("font_color", C_DIM)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.text = _hint_text()
	_root.add_child(_hint)
	var scol := VBoxContainer.new()
	scol.add_theme_constant_override("separation", 8)
	scol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary.add_child(scol)
	var sum_bar := HBoxContainer.new()
	sum_bar.add_theme_constant_override("separation", 6)
	sum_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scol.add_child(sum_bar)
	var sum_lbl := Label.new()
	sum_lbl.text = "战局结算 · by " + MOD_AUTHOR
	sum_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sum_lbl.add_theme_font_size_override("font_size", 10)
	sum_lbl.add_theme_color_override("font_color", C_DIM)
	sum_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sum_bar.add_child(sum_lbl)
	sum_bar.add_child(_make_chip_btn("×", "关闭战报 (Space / Esc)", false, _close_summary_panel))
	_sum_head = _make_rtl(12)
	scol.add_child(_sum_head)
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 18)
	srow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scol.add_child(srow)
	_sum_blue = _make_rtl(10)
	_sum_blue.custom_minimum_size = Vector2(255, 0)
	srow.add_child(_sum_blue)
	_sum_red = _make_rtl(10)
	_sum_red.custom_minimum_size = Vector2(255, 0)
	srow.add_child(_sum_red)
	_sum_green = _make_rtl(10)
	_sum_green.custom_minimum_size = Vector2(220, 0)
	_sum_green.visible = false
	srow.add_child(_sum_green)
	_sum_foot = _make_rtl(10)
	scol.add_child(_sum_foot)

	# 全部常驻面板可拖动（左键按住空白处拖，点 url 仍然是点击）
	_make_draggable(_top, "top")
	_make_draggable(_cmd_bar, "cmd")
	_make_draggable(_left, "left")
	_make_draggable(_mini_wrap, "mini")
	_make_draggable(_rank, "rank")
	_make_draggable(_rescue, "rescue")
	_make_draggable(_feed, "feed")
	_make_draggable(_ammo_wrap, "ammo")
	_make_draggable(_detail_wrap, "detail")
	_make_draggable(_summary, "summary")
	# 文字区也接：普通左键仍是点击，Ctrl+左键才拖（见 _on_pane_gui_input）
	_make_draggable(_top_lbl, "top", _top)
	_make_draggable(_left_lbl, "left", _left)
	_make_draggable(_rank_lbl, "rank", _rank)
	_make_draggable(_rescue_lbl, "rescue", _rescue)
	_make_draggable(_feed_lbl, "feed", _feed)
	_build_lineage_panel()
	_build_pane_menu()
	_load_panes()


func _clamp_pane(c: Control, sz: Vector2) -> void:
	if c == null or not is_instance_valid(c) or not c.visible or sz.x < 120.0 or sz.y < 120.0:
		return
	var cw := maxf(c.size.x, c.get_combined_minimum_size().x)
	var ch := maxf(c.size.y, c.get_combined_minimum_size().y)
	var vis_w := minf(cw, maxf(sz.x - 16.0, 40.0))
	var vis_h := minf(ch, maxf(sz.y - 16.0, 32.0))
	var nx := clampf(c.position.x, 4.0, maxf(sz.x - vis_w - 4.0, 4.0))
	var ny := clampf(c.position.y, 4.0, maxf(sz.y - vis_h - 4.0, 4.0))
	if absf(nx - c.position.x) > 0.5 or absf(ny - c.position.y) > 0.5:
		c.position = Vector2(nx, ny)


func _place(p: Control, key: String, pos: Vector2) -> void:
	# 用户拖过的面板不再被 _layout 覆盖
	if p == null or not is_instance_valid(p):
		return
	if _pane_pinned.has(key):
		return
	p.position = pos


func _make_draggable(p: Control, key: String, target: Control = null) -> void:
	# p = 事件源（可能是面板里的 RichTextLabel），target = 真正被移动的面板
	if p == null or not is_instance_valid(p):
		return
	var tg: Control = p if target == null else target
	_pane_nodes[key] = tg
	# RichTextLabel（尤其是滚动区里的 _left_lbl）保持 MOUSE_FILTER_PASS，既能点 url 又能把滚轮传给 ScrollContainer
	if not (p is RichTextLabel and p.mouse_filter == Control.MOUSE_FILTER_PASS):
		p.mouse_filter = Control.MOUSE_FILTER_STOP
	if not p.gui_input.is_connected(_on_pane_gui_input):
		p.gui_input.connect(_on_pane_gui_input.bind(p, tg, key))


func _on_pane_gui_input(ev: InputEvent, src: Control, target: Control, key: String) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			# RichTextLabel 上普通左键留给 url 点击（选人 / 展开班组），
			# 要拖它得按住 Ctrl，否则观战时想点人就会把面板拖歪
			if src is RichTextLabel and not mb.ctrl_pressed and not _free_drag:
				return
			if src == _left and not mb.ctrl_pressed and not _free_drag and _left_scroll != null and _left_scroll.get_rect().has_point(mb.position):
				return
			_drag_pane = target
			_drag_key = key
			_drag_off = target.position - _root.get_global_mouse_position()
			src.accept_event()
		else:
			# 仅在真正处于面板拖拽状态时才吃掉松手事件，否则会吞掉 RichTextLabel 的 meta_clicked
			if _drag_pane == null:
				return
			_end_drag()
			src.accept_event()


func _end_drag() -> void:
	if _drag_pane == null:
		return
	var k := _drag_key
	_drag_pane = null
	_drag_key = ""
	if _pane_pinned.has(k):
		_save_panes()


func _drag_tick() -> void:
	# 位置在渲染帧里跟鼠标走：拖出面板范围、拖到别的控件上都不会断
	if _drag_pane == null:
		return
	if not is_instance_valid(_drag_pane):
		_drag_pane = null
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_end_drag()
		return
	_drag_pane.position = _root.get_global_mouse_position() + _drag_off
	_pane_pinned[_drag_key] = true


func _save_panes() -> void:
	var cf := ConfigFile.new()
	for k in _pane_pinned.keys():
		var pv: Variant = _pane_nodes.get(k, null)
		if pv == null or not is_instance_valid(pv as Object):
			continue
		var c := pv as Control
		cf.set_value("panes", String(k), [c.position.x, c.position.y])
	for k in _pane_vis.keys():
		cf.set_value("vis", String(k), bool(_pane_vis[k]))
	cf.save(PANE_CFG)


func _load_panes() -> void:
	var cf := ConfigFile.new()
	if cf.load(PANE_CFG) != OK:
		return
	for k in _pane_nodes.keys():
		if not cf.has_section_key("panes", String(k)):
			continue
		var v: Variant = cf.get_value("panes", String(k), null)
		if not (v is Array) or (v as Array).size() < 2:
			continue
		var c := _pane_nodes[k] as Control
		if c == null or not is_instance_valid(c):
			continue
		c.position = Vector2(float((v as Array)[0]), float((v as Array)[1]))
		_pane_pinned[String(k)] = true
	if cf.has_section("vis"):
		for k in _pane_vis.keys():
			if cf.has_section_key("vis", String(k)):
				_pane_vis[k] = bool(cf.get_value("vis", String(k), true))
		_apply_pane_vis()
		_refresh_pane_menu()


func _reset_panes() -> void:
	_pane_pinned.clear()
	for k in _pane_vis.keys():
		_pane_vis[k] = true
	_apply_pane_vis()
	_refresh_pane_menu()
	var cf := ConfigFile.new()
	cf.save(PANE_CFG)   # 存空文件，等于清掉自定义位置与显隐状态
	if _hint != null:
		_hint.text = _hint_text()
	_layout()


func _native_top_avoid_y() -> float:
	# 动态避让原版 v0.1.250 ConquestHud (TOP=12, H=50 -> 62；前线模式 TOP_FRONT=62 -> 112) 与 ThreeSidesHud (TOP=12, H=24 -> 36)
	var avoid := 44.0
	var cq := _conq_node()
	if cq != null and is_instance_valid(cq):
		var hud_v: Variant = cq.get("hud")
		if hud_v is Node and is_instance_valid(hud_v as Object):
			var plate_v: Variant = (hud_v as Object).get("_plate")
			if plate_v is Control and is_instance_valid(plate_v as Object) and (plate_v as Control).visible:
				var top_v: Variant = (hud_v as Object).get("top")
				var top_y := float(top_v) if (top_v is int or top_v is float) else 12.0
				avoid = maxf(avoid, top_y + 56.0)
	if _game != null and is_instance_valid(_game):
		var ts_hud := _game.get_node_or_null("ThreeSidesHud")
		if ts_hud != null and is_instance_valid(ts_hud):
			var st_v: Variant = ts_hud.get("_strip")
			if st_v is Control and is_instance_valid(st_v as Object) and (st_v as Control).visible:
				avoid = maxf(avoid, 42.0)
		var g_hud: Variant = _game.get("hud")
		if g_hud is Node and is_instance_valid(g_hud as Object):
			var tb := (g_hud as Node).get_node_or_null("TownBanner")
			if tb is Control and is_instance_valid(tb as Object) and (tb as Control).visible:
				avoid = maxf(avoid, (tb as Control).position.y + maxf((tb as Control).size.y, 24.0) + 4.0)
	return avoid


func _layout() -> void:
	if _root == null:
		return
	var sz := _root.size
	if sz.x < 10.0:
		return
	# 顶栏避让原版计分板与左侧 TopRow 按钮，右侧避让固定 COL_W 列
	var TOP_Y := _native_top_avoid_y()
	var top_end_y := TOP_Y
	if _top != null and _top.visible:
		var tw := _top.size.x
		var tx := (sz.x - tw) * 0.5
		var guard := sz.x - COL_W - EDGE_M
		if tw <= 0.0 or tx < 10.0 or tx + tw > guard - 12.0:
			tx = 10.0
		_place(_top, "top", Vector2(tx, TOP_Y))
		if _upd_lbl != null and _upd_lbl.visible:
			var ux := EDGE_M
			if tx <= 10.5:
				ux = tx + maxf(_top.size.x, 40.0) + 10.0
			_upd_lbl.position = Vector2(ux, TOP_Y)
		top_end_y = TOP_Y + maxf(_top.size.y, 24.0)
	elif _upd_lbl != null and _upd_lbl.visible:
		_upd_lbl.position = Vector2(EDGE_M, TOP_Y)
	if _cmd_bar != null and _cmd_bar.visible:
		var guard2 := sz.x - COL_W - EDGE_M
		var cw := _cmd_bar.size.x
		var cx_cmd := (sz.x - cw) * 0.5
		if cw <= 0.0 or cx_cmd < 10.0 or cx_cmd + cw > guard2 - 12.0:
			cx_cmd = 10.0
		var cmd_y := top_end_y + (5.0 if _top != null and _top.visible else 0.0)
		_place(_cmd_bar, "cmd", Vector2(cx_cmd, cmd_y))
		top_end_y = cmd_y + maxf(_cmd_bar.size.y, 22.0)
	var ly := top_end_y + (6.0 if top_end_y > TOP_Y + 0.5 else 0.0)
	if _left != null and _left.visible:
		_place(_left, "left", Vector2(10.0, ly))
	var left_w := _left.size.x if (_left != null and _left.visible) else 0.0
	var rx := maxf(EDGE_M + left_w + GUTTER, sz.x - COL_W - EDGE_M)
	var y := 8.0
	if _mini_wrap != null and _mini_wrap.visible:
		_place(_mini_wrap, "mini", Vector2(rx, y))
		y += _mini_wrap.size.y + R_GAP
	if _rank != null and _rank.visible:
		_place(_rank, "rank", Vector2(rx, y))
		y += _rank.size.y + R_GAP
	if _rescue != null and _rescue.visible:
		_place(_rescue, "rescue", Vector2(rx, y))
		y += _rescue.size.y + R_GAP
	if _feed != null and _feed.visible:
		_place(_feed, "feed", Vector2(rx, y))
	# 左下角被原生指令条占着，挪到右下角
	if _hint != null:
		_hint.text = _hint_text()
		var hw := maxf(_hint.size.x, _hint.get_minimum_size().x)
		_hint.position = Vector2(maxf(sz.x - hw - 10.0, 10.0), sz.y - 18.0)
	if _wm_lbl != null and is_instance_valid(_wm_lbl):
		var wh := maxf(_wm_lbl.size.y, _wm_lbl.get_minimum_size().y)
		_wm_lbl.position = Vector2(12.0, maxf(sz.y - wh - 6.0, 6.0))
	if _ui_restore_btn != null:
		var need_restore := not bool(_pane_vis.get("top", true))
		_ui_restore_btn.visible = need_restore
		if need_restore:
			var rbw := maxf(_ui_restore_btn.size.x, _ui_restore_btn.get_combined_minimum_size().x)
			_ui_restore_btn.position = Vector2(maxf(sz.x - rbw - 10.0, 10.0), sz.y - 40.0)
	if _pane_menu != null and _pane_menu.visible and not _pane_pinned.has("pane_menu"):
		var mw := maxf(_pane_menu.size.x, _pane_menu.get_combined_minimum_size().x)
		var mh := maxf(_pane_menu.size.y, _pane_menu.get_combined_minimum_size().y)
		var mx := clampf((sz.x - mw) * 0.5, 10.0, maxf(sz.x - mw - 10.0, 10.0))
		var my := top_end_y + 6.0 if (_top != null and _top.visible) else maxf(sz.y - mh - 46.0, 44.0)
		if _top != null and _top.visible and _pane_menu_btn != null and is_instance_valid(_pane_menu_btn):
			var bpos := _pane_menu_btn.global_position
			if bpos.x > 0.0:
				mx = clampf(bpos.x + _pane_menu_btn.size.x - mw, 10.0, maxf(sz.x - mw - 10.0, 10.0))
				my = _top.position.y + _top.size.y + 4.0
		_pane_menu.position = Vector2(mx, my)
	if _summary != null and _summary.visible:
		var sw := maxf(_summary.size.x, _summary.get_combined_minimum_size().x)
		var sh := maxf(_summary.size.y, _summary.get_combined_minimum_size().y)
		_summary.position = Vector2(maxf((sz.x - sw) * 0.5, 8.0), maxf((sz.y - sh) * 0.5, 8.0))
	if _ammo_wrap != null and (_ammo_wrap as Control).visible:
		var aw := _ammo_wrap as Control
		# 原生左下指令条与 Radio 按钮占着 y=824..884，默认放左下并让 _fit_left_height 给它留足上方空间
		var ay := maxf(sz.y - maxf(aw.size.y, aw.get_combined_minimum_size().y) - 76.0, 44.0)
		_place(_ammo_wrap, "ammo", Vector2(EDGE_M, ay))
	if _radio_wrap != null and _radio_wrap.visible:
		var rh := maxf(_radio_wrap.size.y, _radio_wrap.get_combined_minimum_size().y)
		var rw := maxf(_radio_wrap.size.x, _radio_wrap.get_combined_minimum_size().x)
		var rx_rad := clampf(EDGE_M + COL_W + 12.0, EDGE_M, maxf(sz.x - rw - EDGE_M, EDGE_M))
		var ry_rad := maxf(sz.y - rh - 36.0, 44.0)
		_place(_radio_wrap, "radio", Vector2(rx_rad, ry_rad))
	if _orders_wrap != null and _orders_wrap.visible:
		var oh := maxf(_orders_wrap.size.y, _orders_wrap.get_combined_minimum_size().y)
		var ow := maxf(_orders_wrap.size.x, _orders_wrap.get_combined_minimum_size().x)
		var base_ox := EDGE_M + COL_W + 12.0
		if _radio_wrap != null and _radio_wrap.visible:
			base_ox += maxf(_radio_wrap.size.x, _radio_wrap.get_combined_minimum_size().x) + 8.0
		var ox := clampf(base_ox, EDGE_M, maxf(sz.x - ow - EDGE_M, EDGE_M))
		var oy := maxf(sz.y - oh - 36.0, 44.0)
		if base_ox + ow > sz.x - COL_W - EDGE_M * 2.0 and _radio_wrap != null and _radio_wrap.visible:
			var rtop := maxf(sz.y - maxf(_radio_wrap.size.y, _radio_wrap.get_combined_minimum_size().y) - 36.0, 44.0)
			ox = clampf(EDGE_M + COL_W + 12.0, EDGE_M, maxf(sz.x - ow - EDGE_M, EDGE_M))
			oy = maxf(rtop - oh - 8.0, 44.0)
		_place(_orders_wrap, "orders", Vector2(ox, oy))
	_fit_left_height(sz)
	if _detail_wrap != null and (_detail_wrap as Control).visible:
		# 兜底：RichTextLabel 的最小尺寸是异步算的，渲染那一帧可能还没更新。
		# 每 tick 检查一次，小了就按最小尺寸撑回来（否则卡片会被裁成一条）。
		var wc := _detail_wrap as Control
		if wc.size.y < wc.get_combined_minimum_size().y or wc.size.x < wc.get_combined_minimum_size().x:
			wc.reset_size()
		var dw := wc.size.x
		var dh := (_detail_wrap as Control).size.y
		# 默认靠右下角停靠：高竖卡放屏幕正下方会挡住观战焦点区
		# （拖过的用户不受影响，_place 会尊重 _pane_pinned）
		var dy := maxf(sz.y - dh - 40.0, 44.0)
		if not _pane_pinned.has("detail"):
			wc.position = Vector2(
				clampf(sz.x - dw - EDGE_M, 276.0, maxf(276.0, sz.x - dw - 12.0)), dy)
	for pk in _pane_nodes.keys():
		var pv: Variant = _pane_nodes[pk]
		if pv == null or not is_instance_valid(pv as Object):
			continue
		var pc := pv as Control
		if pc == _drag_pane:
			continue
		_clamp_pane(pc, sz)


# ------------------------------------------------------------------ 数据采集

func _script_of(n: Node) -> String:
	if n == null or not is_instance_valid(n):
		return ""
	var sc: Variant = n.get_script()
	if sc == null:
		return ""
	return String((sc as Script).resource_path)


func _ok(u: Variant) -> bool:
	return u != null and is_instance_valid(u as Object)


func _scan(full: bool) -> void:
	if _game == null or not is_instance_valid(_game):
		return
	if full:
		_blue.clear()
		_red.clear()
		_green.clear()
		_veh.clear()
		_veh_prev.clear()
		_veh_ev_at.clear()
		_collect(_game, 0)
		_blue.sort_custom(func(a, b): return String(a.name) < String(b.name))
		_red.sort_custom(func(a, b): return String(a.name) < String(b.name))
		_green.sort_custom(func(a, b): return String(a.name) < String(b.name))
		_veh.sort_custom(func(a, b):
			var ka := _veh_key(a)
			var kb := _veh_key(b)
			if ka != kb:
				return ka < kb
			return String(a.name) < String(b.name)
		)
		for i in _blue.size():
			_name_for(_blue[i], i)
		for i in _red.size():
			_name_for(_red[i], i)
		for i in _green.size():
			_name_for(_green[i], i)
		_sur = _game.get("surrender")
		if _sel_name != "" and (_sel == null or not is_instance_valid(_sel)):
			var refound := _find_unit(_sel_name)
			if refound != null:
				_sel = refound
				_sel_frozen = false
	_prune_unit_arr(_blue)
	_prune_unit_arr(_red)
	_prune_unit_arr(_green)
	_prune_unit_arr(_veh)
	if _sel != null and not _ok(_sel):
		if _sel_name != "" and not _last_vm.is_empty() and (_sel_pin or bool(_last_vm.get("veh", false))):
			_sel = null
			_sel_frozen = true
			_stop_follow()
		else:
			_sel = null
			_sel_name = ""
			_sel_frozen = false
			_sel_pin = false


func _prune_unit_arr(arr: Array) -> void:
	var w := 0
	for i in arr.size():
		var u: Variant = arr[i]
		if _ok(u):
			if w != i:
				arr[w] = u
			w += 1
	if w < arr.size():
		arr.resize(w)


func _select_unit(u: Node) -> void:
	if u == null or not _ok(u):
		return
	var changed := (_sel != u)
	_sel = u
	_sel_name = String(u.name)
	_sel_frozen = false
	if changed:
		_ammo_closed_name = ""
	if _veh.has(u):
		_sel_pin = true
	elif changed:
		_veh_stats_open = false
	if changed and not _free_cam and not _native_scope_active() and u is Node3D and is_instance_valid(_game):
		var uv_now := _native_unit_view_mode()
		if uv_now in [1, 2] and _game.has_method("cycle_unit_view") and _is_live(u):
			var controller: Variant = _game.get("_unit_cam")
			if _unit_camera_target(controller) != u:
				_game.call("cycle_unit_view", u)
				if uv_now == 2 and _native_unit_view_mode() == 1 and _unit_camera_target(_game.get("_unit_cam")) == u:
					_game.call("cycle_unit_view", u)
			_fp_id = 0
			_tp_target_id = 0
			_tp_has_pos = false
			_tp_manual = false
	_render_detail()
	_render_ammo()
	if _shown and _bub != null:
		_bub.queue_redraw()
	if _shown and _mini != null:
		_mini.queue_redraw()
	_tick_outlines()


func _clear_sel(force: bool = false) -> void:
	if not force and _sel_pin:
		return
	_stop_native_unit_cam()
	_close_native_scope()
	_sel = null
	_sel_name = ""
	_sel_frozen = false
	_sel_pin = false
	_veh_stats_open = false
	_ammo_closed_name = ""
	_stop_follow()
	_render_detail()
	_render_ammo()
	if _shown and _bub != null:
		_bub.queue_redraw()
	if _shown and _mini != null:
		_mini.queue_redraw()
	_tick_outlines()


func _make_chip_btn(txt: String, tip: String, on: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 9)
	b.pressed.connect(cb)
	_style_chip_btn(b, on)
	return b


func _style_chip_btn(b: Button, on: bool, force_col: Color = Color(-1, 0, 0, 0)) -> void:
	if b == null or not is_instance_valid(b):
		return
	var state_tag := "%d|%s" % [1 if on else 0, force_col.to_html(true) if force_col.r >= 0.0 else "def"]
	if String(b.get_meta("chip_st", "")) == state_tag:
		return
	b.set_meta("chip_st", state_tag)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.118, 0.090, 0.043, 0.78) if on else Color(0.024, 0.027, 0.031, 0.56)
	sb.border_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.86) if on else Color(1.0, 1.0, 1.0, 0.14)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.corner_detail = 4
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	var sb_h := sb.duplicate() as StyleBoxFlat
	sb_h.bg_color = Color(0.10, 0.106, 0.112, 0.72) if not on else sb.bg_color.lightened(0.12)
	sb_h.border_color = Color(1.0, 1.0, 1.0, 0.42) if not on else sb.border_color.lightened(0.14)
	var sb_p := sb.duplicate() as StyleBoxFlat
	sb_p.bg_color = sb.bg_color.darkened(0.12)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb_h)
	b.add_theme_stylebox_override("pressed", sb_p)
	var fcol := force_col if force_col.r >= 0.0 else (C_GOLD if on else C_DIM)
	b.add_theme_color_override("font_color", fcol)
	b.add_theme_color_override("font_hover_color", fcol.lightened(0.15))
	b.add_theme_color_override("font_pressed_color", fcol)


func _toggle_layer(kind: String) -> void:
	match kind:
		"trench":
			_show_trench = not _show_trench
			_style_chip_btn(_btn_trench, _show_trench)
		"supply":
			_show_supply = not _show_supply
			_style_chip_btn(_btn_supply, _show_supply)
		"post":
			_show_post = not _show_post
			_style_chip_btn(_btn_post, _show_post)
	if _shown and _mini != null:
		_mini.queue_redraw()


func _on_pin_press() -> void:
	_sel_pin = not _sel_pin
	_render_detail()


func _on_close_press() -> void:
	_clear_sel(true)


func _find_unit(nm: String) -> Node:
	var hit: Variant = _unit_map.get(nm, null)
	if hit != null and _ok(hit):
		return hit as Node
	for u in _all_units():
		if _ok(u) and String(u.name) == nm:
			return u
	for v in _veh:
		if _ok(v) and String((v as Node).name) == nm:
			return v as Node
	return null


func _collect(n: Node, depth: int) -> void:
	if n == null or not is_instance_valid(n):
		return
	var sp := _script_of(n)
	if sp.ends_with("units/soldier.gd"):
		var nm := String(n.name)
		if nm.begins_with("BLUE_"):
			_blue.append(n)
			_hook_ko_signals(n)
		elif nm.begins_with("RED_"):
			_red.append(n)
			_hook_ko_signals(n)
		elif nm.begins_with("REBELS_") or nm.begins_with("GREEN_") or int(_num(n, "team", -1.0)) == 2:
			_green.append(n)
			_hook_ko_signals(n)
		else:
			var stm := int(_num(n, "team", -1.0))
			if stm == 0:
				_blue.append(n)
				_hook_ko_signals(n)
			elif stm == 1:
				_red.append(n)
				_hook_ko_signals(n)
		return
	if sp.ends_with("vehicles/vehicle.gd"):
		_veh.append(n)
		var vk := String(n.name)
		var vhp := _num(n, "hp", -1.0)
		if vhp > float(_vmax.get(vk, 0.0)):
			_vmax[vk] = vhp
		var kd := _veh_word(_veh_raw(n))
		_vkind[vk] = kd
		if vhp > float(_vmax_kind.get(kd, 0.0)):
			_vmax_kind[kd] = vhp
		return
	if depth >= 2:
		return
	for c in n.get_children():
		_collect(c, depth + 1)


func _name_for(u: Node, idx: int) -> void:
	var key := String(u.name)
	if _names.has(key):
		return
	var rec := _rec_obj(u)
	var nm := ""
	if rec != null:
		for k in ["last", "first", "surname", "nick"]:
			var v: Variant = rec.get(k)
			if v is String and String(v).strip_edges() != "":
				nm = String(v).strip_edges()
				break
	if nm == "":
		nm = CALLSIGN[idx % CALLSIGN.size()]
		if idx >= CALLSIGN.size():
			nm += str(idx / CALLSIGN.size())
	_names[key] = nm
	u.set_meta("spec_name", nm)


func _cname(u: Node) -> String:
	if u.has_meta("spec_name"):
		return String(u.get_meta("spec_name"))
	return String(u.name)


func _rec_obj(u: Node) -> Object:
	if not _ok(u):
		return null
	var r: Variant = u.get("record")
	if r != null and is_instance_valid(r as Object):
		return r as Object
	return null


func _rec(u: Node, key: String, def: float) -> float:
	var o := _rec_obj(u)
	if o == null:
		return def
	var v: Variant = o.get(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return def


func _rec_s(u: Node, key: String) -> String:
	var o := _rec_obj(u)
	if o == null:
		return ""
	var v: Variant = o.get(key)
	if v is String:
		return String(v)
	return ""


func _cls_raw_of(u: Node) -> String:
	var t := _rec_s(u, "trade")
	if t != "":
		return t
	t = _rec_s(u, "role")
	if t != "":
		return t
	t = _rec_s(u, "cls")
	if t != "":
		return t
	var cv: Variant = u.get("cls")
	if cv is String or cv is StringName:
		var s := String(cv).strip_edges()
		if s != "":
			return s
	elif cv is Object and is_instance_valid(cv as Object):
		var co := cv as Object
		for k in ["word", "name", "id", "key", "kind", "role", "trade", "code", "resource_name"]:
			var v: Variant = co.get(k)
			if v is String or v is StringName:
				var s2 := String(v).strip_edges()
				if s2 != "":
					return s2
		var rp: Variant = co.get("resource_path")
		if rp is String and String(rp) != "":
			return String(rp).get_file().get_basename()
	return ""


func _role_of(u: Node) -> String:
	var raw := _cls_raw_of(u)
	var low := raw.to_lower()
	if low != "":
		if low.contains("marksman") or low.contains("sniper") or low.contains("精确") or low.contains("狙"):
			return "精确射手"
		if low.contains("manpad") or low.contains("防空"):
			return "防空兵"
		if low.contains("atgm") or low.contains("anti") or low.contains("反坦克"):
			return "反坦克手"
		if low.contains("rpg") or low.contains("rocket") or low.contains("火箭"):
			return "火箭兵"
		if low.contains("mortar") or low.contains("迫击"):
			return "迫击炮手"
		if low.contains("drone") or low.contains("无人机"):
			return "无人机手"
		if low.contains("medevac") or low.contains("medic") or low.contains("医"):
			return "医疗兵"
		if low.contains("engineer") or low.contains("sapper") or low.contains("工兵"):
			return "工兵"
		if low.contains("recon") or low.contains("scout") or low.contains("侦察"):
			return "侦察兵"
		if low.contains("gunner") or low.contains("machine") or low.contains("lmg") or low.contains("pkm") or low.contains("mg") or low.contains("机枪"):
			return "机枪手"
		if low.contains("rifle") or low.contains("步枪"):
			return "步枪兵"
		if raw.length() > 8:
			return raw.substr(0, 8)
		return raw
	if _truthy(u.get("manpads")):
		return "防空兵"
	if _truthy(u.get("atgm_team")):
		return "反坦克手"
	if _truthy(u.get("mortar_team")):
		return "迫击炮手"
	if _truthy(u.get("recon_team")):
		return "侦察兵"
	if _truthy(u.get("drone_op")):
		return "无人机手"
	if _truthy(u.get("_rpg")) or _num(u, "rockets", 0.0) > 0.0:
		return "火箭兵"
	if _truthy(u.get("_pkm_gun")):
		return "机枪手"
	if _truthy(u.get("aid")):
		return "医疗兵"
	var lead: Variant = u.get("is_leader")
	if lead is bool and bool(lead):
		return "班长"
	return "步枪兵"


func _hp(u: Node) -> float:
	var v: Variant = u.get("hp")
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return clampf(float(v), 0.0, 100.0)
	return 0.0


func _num(u: Node, key: String, def: float) -> float:
	var v: Variant = u.get(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return def


## 弹药：节点字段优先，节点没有就回落 record（squad.members 可能是代理节点）
func _ammo_of(u: Node) -> float:
	var v: Variant = u.get("ammo")
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return maxf(_rec(u, "ammo", 0.0), 0.0)


func _spare_of(u: Node) -> float:
	var v: Variant = u.get("spare_mags")
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return maxf(_rec(u, "spare_mags", 0.0), 0.0)


func _flag(u: Node, key: String) -> bool:
	var v: Variant = u.get(key)
	if v is bool:
		return bool(v)
	return false


# 士气：优先 Surrender.despair_of（0..8，8 = 崩溃），退回 nerve
# 带 per-tick 缓存：despair_of 是跨脚本 call，小地图每帧对 200 人调一次太贵
func _mind(u: Node) -> float:
	if not _ok(u):
		return 0.0
	var c: Variant = _mind_c.get(u.get_instance_id())
	if c != null:
		return float(c)
	return _mind_raw(u)


func _mind_raw(u: Node) -> float:
	if not _ok(u):
		return 0.0
	if _sur != null and is_instance_valid(_sur as Object):
		var so := _sur as Object
		if so.has_method("despair_of"):
			var d: Variant = so.call("despair_of", u)
			if typeof(d) == TYPE_FLOAT or typeof(d) == TYPE_INT:
				return clampf((1.0 - float(d) / 8.0) * 100.0, 0.0, 100.0)
	var n := _num(u, "nerve", -1.0)
	if n < 0.0:
		n = _num(u, "steady_rate", -1.0)
	if n < 0.0:
		return 60.0
	if n <= 1.35:
		return clampf(n * 100.0, 0.0, 100.0)
	if n <= 8.5:
		return clampf((1.0 - n / 8.0) * 100.0, 0.0, 100.0)
	return clampf(n, 0.0, 100.0)


func _mood_word(m: float) -> String:
	if m >= 75.0:
		return "坚定"
	if m >= 48.0:
		return "稳住"
	if m >= 26.0:
		return "动摇"
	return "崩溃"


func _mood_col(m: float) -> Color:
	if m >= 75.0:
		return C_OK
	if m >= 48.0:
		return C_CALM
	if m >= 26.0:
		return C_WARN
	return C_BAD


func _rank_name(g: int) -> String:
	if g < 0:
		return "—"
	if g < RANKS.size():
		return String(RANKS[g])
	return "G%d" % g


func _state_of(u: Node) -> String:
	if _flag(u, "dead"):
		return "阵亡"
	if _flag(u, "retired"):
		return "撤退"
	if _flag(u, "surrendered") or _flag(u, "cuffed"):
		return "投降"
	if _flag(u, "downed"):
		return "倒地"
	if _num(u, "suppression", 0.0) > 0.6:
		return "遭压制"
	return "在场"


func _is_live(u: Node) -> bool:
	return not _flag(u, "dead") and not _flag(u, "retired")


# ------------------------------------------------------------------ 每帧刷新

func _tick() -> void:
	if _t >= _rescan_at:
		_rescan_at = _t + RESCAN
		var sc0 := Time.get_ticks_usec()
		_scan(true)
		if _perf_mon != null:
			_perf_mon.end("scan_full", sc0)
		_refresh_squads()
		_tick_leaders()
		_check_new_match()
	else:
		var sc1 := Time.get_ticks_usec()
		_scan(false)
		if _perf_mon != null:
			_perf_mon.end("scan_fast", sc1)
	if _game != null and is_instance_valid(_game):
		# 桥给 dialogue_manager 读楼内判定；改用 has_meta 避免无键时 get_meta 刷引擎错误
		if not _game.has_meta("spec_hud") or not is_instance_valid(_game.get_meta("spec_hud") as Object):
			_game.set_meta("spec_hud", self)
	_rebuild_all()
	if _shown and _t >= _state_at:
		_state_at = _t + (0.30 if _perf_mode else 0.18)
		_refresh_state_cache()
	if _shown and _t >= _layout_at:
		_layout_at = _t + 0.30
		_layout()
	_tick_outlines()
	_tick_command()
	_tick_kills()
	_tick_heat()
	_tick_trend()
	var strat_start := Time.get_ticks_usec()
	_refresh_strategic()
	_strat_max_us = maxi(_strat_max_us, Time.get_ticks_usec() - strat_start)
	_tick_hits()
	_tick_veh_talk()
	_tick_dialogue()
	_tick_bubbles()
	if _radio_mod != null:
		_radio_mod.call("tick", _chain(), _left_tab_eff())
	if _orders_mod != null:
		_orders_mod.call("tick", _chain(), _left_tab_eff())
	_ui_acc += TICK
	var n_all := _blue.size() + _red.size() + _green.size()
	var ui_gap := _perf_mon.ui_gap(n_all) if _perf_mon != null else (0.70 if n_all > 130 else (0.52 if n_all > 90 else 0.32))
	if _ui_acc >= ui_gap:
		# F7 隐藏或单块面板关闭时跳过：避免在不可见时浪费 BBCode 与反射扫描
		_ui_acc = 0.0
		if _shown:
			if _top != null and _top.visible:
				_render_top()
			if _left != null and _left.visible:
				_render_left()
			_render_ammo()
			if _rank != null and _rank.visible:
				_render_rank()
			if _rescue != null and _rescue.visible:
				_render_rescue()
			if _feed != null and _feed.visible:
				_render_feed()
			_render_detail()
	_check_summary()
	if _shown and _mini != null and _mini_wrap != null and _mini_wrap.visible and _t >= _mini_at:
		_mini_at = _t + (_perf_mon.minimap_gap() if _perf_mon != null else 0.32)
		_mini.queue_redraw()
	# 气泡层改到 _process 跟随渲染帧（见 _age_bubbles / _bub.queue_redraw）
	# 详情卡身体图改到 _process 跟随渲染帧


func _resolve_hit_actor(raw: Variant) -> Node:
	var cur: Variant = raw
	for _hop in range(4):
		if cur == null or not is_instance_valid(cur as Object):
			return null
		if _veh.has(cur) or _blue.has(cur) or _red.has(cur) or _green.has(cur):
			return cur as Node
		var nxt: Variant = null
		for key in ["shooter", "thrower", "operator"]:
			var v_o: Variant = (cur as Object).get(key)
			if v_o != null and is_instance_valid(v_o as Object) and v_o != cur:
				nxt = v_o
				break
		if nxt == null:
			break
		cur = nxt
	return null


func _take_veh_killer(v: Node) -> Node:
	if not (v is Node3D):
		return null
	var vteam := int(_num(v, "team", -1.0))
	var by_node := _resolve_hit_actor(v.get("hit_by"))
	if by_node != null and _ok(by_node) and by_node != v:
		if vteam < 0 or int(_num(by_node, "team", -2.0)) != vteam:
			return by_node
	# 兜底：找 4.5s 内开过火的最近敌方士兵或作战载具（不用根朝向点积，炮塔/俯身都会偏）
	var vpos := (v as Node3D).global_position
	var best: Node = null
	var bd := 1e9
	var cands: Array = []
	cands.append_array(_all_units())
	cands.append_array(_veh)
	for u in cands:
		if not _ok(u) or not (u is Node3D) or u == v:
			continue
		if _veh.has(u):
			if _flag(u, "dressing") or _flag(u, "dead") or _num(u, "hp", 1.0) <= 0.0:
				continue
		elif not _is_live(u):
			continue
		if vteam >= 0 and int(_num(u, "team", -2.0)) == vteam:
			continue
		var nm := String((u as Node).name)
		if not _fired_at.has(nm) or _t - float(_fired_at[nm]) > 4.5:
			continue
		var d := (u as Node3D).global_position.distance_squared_to(vpos)
		if d > 250000.0:
			continue
		if d < bd:
			bd = d
			best = u as Node
	return best


func _check_summary() -> void:
	if _summary == null or _sum_head == null or _game == null:
		return
	var teams := _teams()
	var n_t := teams.size()
	var ab := _alive(_blue)
	var ar := _alive(_red)
	var ag := _alive(_green)
	var mo := _flag(_game, "match_over")
	if _sum_shown:
		return
	var alive_sides := (1 if ab > 0 else 0) + (1 if ar > 0 else 0) + (1 if (n_t >= 3 and ag > 0) else 0)
	if not mo and (_blue.size() < 3 or _red.size() < 3 or alive_sides > 1):
		return
	_sum_shown = true
	var win_tm := 0 if ab >= ar else 1
	if n_t >= 3 and ag > maxi(ab, ar):
		win_tm = 2
	if mo:
		var wv := int(_num(_game, "winner", -1.0))
		if wv >= 0 and wv < n_t:
			win_tm = wv
		else:
			var tk := _tickets()
			if tk.size() >= 2:
				var best_i := 0
				var best_v := int(tk[0])
				for ti in range(1, mini(tk.size(), n_t)):
					if int(tk[ti]) > best_v:
						best_v = int(tk[ti])
						best_i = ti
				win_tm = best_i
	var dur := int(maxf(_t - _match_t0, 1.0))
	var reason := ""
	var wrv: Variant = _game.get("win_reason")
	if wrv is String and String(wrv).strip_edges() != "":
		reason = String(wrv).strip_edges()
	# 优先使用独立优化版赛后战报模块（含战区称号、MVP、全量车组/阵亡精锐榜、王牌/阵亡纪念与自动归档）
	if _veterans != null and is_instance_valid(_veterans):
		var aar_mod: Variant = _veterans.get("aar")
		if aar_mod != null and is_instance_valid(aar_mod as Object) and (aar_mod as Object).has_method("show_report"):
			var aar_d := _build_aar_payload(n_t, win_tm, dur, reason)
			(aar_mod as Object).call("show_report", aar_d)
			if _veterans.has_method("sync"):
				_veterans.call("sync")
			return
	var win_txt := _cap("%s 胜" % _team_label(win_tm), _team_color(win_tm), 0.22)
	var mins := dur / 60
	var secs := dur % 60
	var reason_s := (" · " + reason) if reason != "" else ""
	var kd_s := "%d : %d" % [_team_downs(_blue), _team_downs(_red)]
	var sv_s := "%d : %d" % [ab, ar]
	if n_t >= 3:
		kd_s += " : %d" % _team_downs(_green)
		sv_s += " : %d" % ag
	_sum_head.text = "[center][b][font_size=15]战局结束 · %s[/font_size][/b]\n[color=#7e93a4]时长 %02d:%02d%s   ·   总击倒 %s   ·   幸存 %s[/color][/center]" % [
		win_txt, mins, secs, reason_s, kd_s, sv_s
	]
	_sum_blue.text = _sum_top5(_team_label(0), _team_color(0), _blue)
	_sum_red.text = _sum_top5(_team_label(1), _team_color(1), _red)
	if _sum_green != null:
		_sum_green.visible = n_t >= 3
		if n_t >= 3:
			_sum_green.text = _sum_top5(_team_label(2), _team_color(2), _green)
	_summary.custom_minimum_size = Vector2(740.0 if n_t >= 3 else 560.0, 0.0)
	var q := String(END_QUOTES[randi() % END_QUOTES.size()])
	_sum_foot.text = "[center][color=#9ab0c0]「%s」[/color]\n[color=#4f5f6c]按 Space 或 Esc 关闭战报[/color][/center]" % q
	_summary.visible = true
	_summary.reset_size()
	_layout()


func _build_aar_payload(n_t: int, win_tm: int, dur_s: int, reason: String) -> Dictionary:
	var labels: Array = []
	var hexes: Array = []
	var alive_c: Array = []
	var lost_m: Array = []
	var lost_h: Array = []
	var fb_entries: Array = []
	for ti in range(n_t):
		labels.append(_team_label(ti))
		hexes.append(_team_hex(ti))
		var t_arr := _team_arr(ti)
		alive_c.append(_alive(t_arr))
		lost_m.append(0)
		lost_h.append(0)
		for u in t_arr:
			if not _ok(u):
				continue
			var d := _kills_of(u)
			var h := maxi(int(_rec(u, "hulls", 0.0)), int(_my_hulls.get(String(u.name), 0)))
			var rv := int(_rec(u, "revives", 0.0))
			var gr := int(_rec(u, "grade", 0.0))
			fb_entries.append({
				"team": ti,
				"rank": _rank_name(gr),
				"grade": gr,
				"label": _cname(u),
				"is_ace": gr >= 3 or d >= 5 or h >= 2,
				"alive": not _flag(u, "dead") and not _flag(u, "retired"),
				"downs": d,
				"hulls": h,
				"revives": rv,
				"captures": int(_rec(u, "captures", 0.0)),
				"score": d + h * 4 + rv * 2 + gr * 2,
				"deed": "",
			})
	var cq_a := _conq_node()
	if cq_a != null:
		var lo_v: Variant = cq_a.get("lost")
		if lo_v is Array:
			var la := lo_v as Array
			for ti in range(mini(n_t, la.size())):
				if la[ti] is Dictionary:
					lost_m[ti] = int((la[ti] as Dictionary).get("men", 0))
					lost_h[ti] = int((la[ti] as Dictionary).get("hulls", 0))
	var vmgr: Variant = _veterans.get("mgr") if (_veterans != null and is_instance_valid(_veterans)) else null
	return {
		"game": _game,
		"vet_mgr": vmgr,
		"n_teams": n_t,
		"win_team": win_tm,
		"duration_s": dur_s,
		"win_reason": reason,
		"tickets": _tickets(),
		"alive_counts": alive_c,
		"lost_men": lost_m,
		"lost_hulls": lost_h,
		"team_labels": labels,
		"team_hexes": hexes,
		"fallback_entries": fb_entries,
	}


func _open_aar_summary() -> void:
	_close_pane_menu()
	if _veterans == null or not is_instance_valid(_veterans):
		return
	var aar_mod: Variant = _veterans.get("aar")
	if aar_mod == null or not is_instance_valid(aar_mod as Object):
		return
	if bool((aar_mod as Object).call("has_report")):
		(aar_mod as Object).call("reopen")
		return
	var n_t := _teams().size()
	var tk := _tickets()
	var lead_tm := 0
	if tk.size() >= 2:
		var best_v := int(tk[0])
		for ti in range(1, mini(tk.size(), n_t)):
			if int(tk[ti]) > best_v:
				best_v = int(tk[ti])
				lead_tm = ti
	var dur_s := int(maxf(_t - _match_t0, 1.0))
	(aar_mod as Object).call("show_report", _build_aar_payload(n_t, lead_tm, dur_s, "实时战况快照"))


func _sum_top5(title: String, col: Color, arr: Array) -> String:
	var rows: Array = []
	for u in arr:
		if not _ok(u):
			continue
		var d := _kills_of(u)
		var h := maxi(int(_rec(u, "hulls", 0.0)), int(_my_hulls.get(String(u.name), 0)))
		var rv := int(_rec(u, "revives", 0.0))
		rows.append({"u": u, "d": d, "h": h, "r": rv, "score": d + h * 3 + rv * 2})
	rows.sort_custom(func(a, b): return int(a["score"]) > int(b["score"]))
	var out := "[color=#%s][b]%s TOP 5[/b][/color]\n[color=#5b6b7a]     击倒 毁车 救起[/color]\n" % [col.to_html(false), title]
	var n := mini(rows.size(), 5)
	for i in n:
		var r: Dictionary = rows[i]
		var u: Node = r["u"]
		out += "[color=#7e93a4]%d.[/color] [b]%2d[/b]   %2d   %2d  [color=#%s]%s[/color] [color=#5b6b7a]%s[/color]\n" % [
			i + 1, int(r["d"]), int(r["h"]), int(r["r"]),
			col.to_html(false), _cname(u).substr(0, 8), _rank_name(int(_rec(u, "grade", 0.0)))
		]
	if n == 0:
		out += "[color=#44525e]无记录[/color]\n"
	return out


# ---- 交火热力图（8×8，开火事件加权，~5s 自然衰减） ----

func _tick_heat() -> void:
	if _heat.size() != HEAT_N * HEAT_N:
		_heat.resize(HEAT_N * HEAT_N)
		_heat.fill(0.0)
		return
	for i in _heat.size():
		if _heat[i] > 0.01:
			_heat[i] *= 0.935
		else:
			_heat[i] = 0.0


func _heat_add(u: Variant, weight: float = 1.0) -> void:
	if not (u is Node3D) or _heat.size() != HEAT_N * HEAT_N:
		return
	var wb := _map_bounds()
	if wb.size.x < 1.0 or wb.size.y < 1.0:
		return
	var p := (u as Node3D).global_position
	var gx := clampi(int((p.x - wb.position.x) / wb.size.x * float(HEAT_N)), 0, HEAT_N - 1)
	var gz := clampi(int((p.z - wb.position.y) / wb.size.y * float(HEAT_N)), 0, HEAT_N - 1)
	var idx := gz * HEAT_N + gx
	_heat[idx] = minf(_heat[idx] + weight, 9.0)


func _tick_trend() -> void:
	_tr_acc += TICK
	if _tr_acc < 1.0:
		return
	_tr_acc -= 1.0
	_tr_ma = _tr_push(_tr_ma, _avg_mind(_blue))
	_tr_md = _tr_push(_tr_md, _avg_mind(_red))
	# 蓝方减员 = 红方击倒增量
	var da := _team_downs(_red)
	var dd := _team_downs(_blue)
	_tr_ca = _tr_push(_tr_ca, float(maxi(da - _tr_prev_da, 0)))
	_tr_cd = _tr_push(_tr_cd, float(maxi(dd - _tr_prev_dd, 0)))
	_tr_prev_da = da
	_tr_prev_dd = dd
	if _trend != null:
		_trend.queue_redraw()


func _tr_push(buf: PackedFloat32Array, v: float) -> PackedFloat32Array:
	# PackedFloat32Array 是值传递：必须把改完的数组返回去给成员重新赋值，
	# 只写 buf.append(v) 然后丢掉返回值，缓冲永远是空的。
	buf.append(v)
	while buf.size() > TREND_N:
		buf.remove_at(0)
	return buf


func _paint_trend(c: Control) -> void:
	var sz := c.size
	if sz.x < 40.0 or sz.y < 14.0:
		return
	var half := (sz.x - 8.0) * 0.5
	_draw_spark(c, Rect2(0.0, 0.0, half, sz.y), _tr_ma, _tr_md, 100.0, "士气")
	var cmax := 3.0
	for v in _tr_ca:
		cmax = maxf(cmax, v)
	for v in _tr_cd:
		cmax = maxf(cmax, v)
	_draw_spark(c, Rect2(half + 8.0, 0.0, half, sz.y), _tr_ca, _tr_cd, cmax, "减员")


func _draw_spark(c: Control, r: Rect2, ba: PackedFloat32Array, bd: PackedFloat32Array, vmax: float, title: String) -> void:
	c.draw_rect(r, Color(0.035, 0.050, 0.062, 0.90))
	c.draw_rect(r, Color(0.16, 0.21, 0.26, 0.65), false, 1.0)
	_draw_text(c, r.position + Vector2(3.0, 9.0), title, 8, Color(0.50, 0.58, 0.65, 0.85))
	var n := ba.size()
	if n < 2 or bd.size() < 2:
		return
	var pad_t := 11.0
	var h := maxf(r.size.y - pad_t - 2.0, 4.0)
	var pa := PackedVector2Array()
	var pd := PackedVector2Array()
	for i in n:
		var x := r.position.x + 2.0 + (r.size.x - 4.0) * float(i) / float(maxi(n - 1, 1))
		var ya := r.end.y - 2.0 - clampf(ba[i] / vmax, 0.0, 1.0) * h
		var yd := r.end.y - 2.0 - clampf(bd[i] / vmax, 0.0, 1.0) * h
		pa.append(Vector2(x, ya))
		pd.append(Vector2(x, yd))
	c.draw_polyline(pa, C_BLUE, 1.2, true)
	c.draw_polyline(pd, C_RED, 1.2, true)


# ---- 击杀事件配对：record.downs 增量 + 倒地变化 ----

func _veh_raw_downs(v: Node) -> int:
	var downs := int(_rec(v, "downs", 0.0))
	for sl in _veh_crew_slots(v):
		var sd := sl as Dictionary
		var cn: Node = sd.get("node", null)
		var rr: Variant = sd.get("rec", null)
		var cd := 0
		if cn != null and is_instance_valid(cn):
			cd = int(_rec(cn, "downs", 0.0))
		if rr != null:
			cd = maxi(cd, int(_rec_read_num(rr, "downs", 0.0)))
		downs += cd
	return downs


func _hook_ko_signals(u: Node) -> void:
	if u == null or not is_instance_valid(u):
		return
	if u.has_signal("went_down") and not u.is_connected("went_down", _on_unit_went_down):
		u.connect("went_down", _on_unit_went_down)
	if u.has_signal("died") and not u.is_connected("died", _on_unit_died):
		u.connect("died", _on_unit_died)


func _on_unit_went_down(who: Node) -> void:
	_record_ko_event(who, false)


func _on_unit_died(who: Node) -> void:
	_record_ko_event(who, true)


func _collect_downs_deltas() -> void:
	# 收集载具乘员与步兵的击倒数增量（实时信号触发与定时轮询共用）
	for v_k in _veh:
		if not _ok(v_k):
			continue
		var vn := v_k as Node
		var vnm := String(vn.name)
		if not _flag(vn, "dressing"):
			var vds := _veh_raw_downs(vn)
			var vlast := int(_last_downs.get(vnm, vds))
			if vds > vlast:
				_pending[vnm] = int(_pending.get(vnm, 0)) + (vds - vlast)
			_last_downs[vnm] = vds
	for u in _all_units():
		if not _ok(u):
			continue
		var nm := String(u.name)
		var d := int(_rec(u, "downs", 0.0))
		var last: int = int(_last_downs.get(nm, d))
		if d > last:
			_pending[nm] = int(_pending.get(nm, 0)) + (d - last)
		_last_downs[nm] = d


func _record_ko_event(u: Node, is_death_sig: bool) -> void:
	if _aar_on():
		return
	if not _ok(u) or _flag(u, "retired"):
		return
	var uid: int = u.get_instance_id()
	if _ko_notified.has(uid):
		return
	_ko_notified[uid] = true
	var nm := String(u.name)
	if not _names.has(nm):
		_name_for(u, _blue.size() + _red.size() + _green.size())
	var old: Dictionary = _prev.get(nm, {})
	old["ko"] = true
	_prev[nm] = old
	_collect_downs_deltas()
	var only_dead := is_death_sig or (_flag(u, "dead") and not _flag(u, "downed"))
	var killer := _take_killer(u)
	if killer != null:
		_push_feed(killer, u, "击杀" if only_dead else "击倒")
	else:
		_push_feed(null, u, "阵亡" if only_dead else "被击倒")


func _tick_kills() -> void:
	# 1) 收集击倒数增量（载具乘员击倒 + 士兵击倒 + 双方开火时间戳）
	if not _aar_on():
		_collect_downs_deltas()
	for v_k in _veh:
		if not _ok(v_k):
			continue
		var vn := v_k as Node
		var vnm := String(vn.name)
		var vfa := _num(vn, "fired_at", -1.0)
		if vfa > 0.0:
			if not _fired_seen.has(vnm):
				_fired_seen[vnm] = vfa
			elif vfa != float(_fired_seen[vnm]):
				_fired_at[vnm] = _t
				_fired_seen[vnm] = vfa
				_heat_add(v_k, 1.8)
	for u in _all_units():
		if not _ok(u):
			continue
		var nm := String(u.name)
		# 开火时间戳：用来判断"谁刚刚扣的扳机"，比单纯比距离准
		var fms := _num(u, "fired_ms", -1.0)
		if fms >= 0.0:
			if not _fired_seen.has(nm):
				_fired_seen[nm] = fms
			elif fms != float(_fired_seen[nm]):
				_fired_at[nm] = _t
				_fired_seen[nm] = fms
				_heat_add(u, 1.0)
	if _aar_on():
		return
	# 2) 轮询兜底 + 救起清理：若士兵被救起则清除 _ko_notified，下次倒地仍可播报
	for u in _all_units():
		if not _ok(u):
			continue
		var un := u as Node
		var uid: int = un.get_instance_id()
		var nm := String(un.name)
		var is_down := _flag(un, "downed")
		var is_dead := _flag(un, "dead")
		var cur := is_down or is_dead
		if not cur:
			_ko_notified.erase(uid)
			continue
		if _ko_notified.has(uid):
			continue
		var old: Dictionary = _prev.get(nm, {"ko": cur, "downed": is_down})
		var was := bool(old.get("ko", old.get("downed", cur)))
		if not was:
			_record_ko_event(un, is_dead and not is_down)
	# 3) 过期清理
	for i in range(_feed_rows.size() - 1, -1, -1):
		if _t - float(_feed_rows[i]["t"]) > FEED_LIFE:
			_feed_rows.remove_at(i)


func _eye_pos_of(u: Node) -> Vector3:
	if u.has_method("eye_position"):
		var ev: Variant = u.call("eye_position")
		if ev is Vector3:
			return ev as Vector3
	if u is Node3D:
		return (u as Node3D).global_position + Vector3(0.0, 1.45, 0.0)
	return Vector3.ZERO


func _take_killer(victim: Node) -> Node:
	var best: Node = null
	var vpos := Vector3.ZERO
	if victim is Node3D:
		vpos = (victim as Node3D).global_position
	var vteam := int(_num(victim, "team", -1.0))
	var dfrom_v: Variant = victim.get("downed_from")
	var has_dfrom := dfrom_v is Vector3 and (dfrom_v as Vector3) != Vector3.INF and (dfrom_v as Vector3).length_squared() < 1e9
	var dfrom := (dfrom_v as Vector3) if has_dfrom else Vector3.ZERO

	# 1) 优先用原版 soldier.downed_from 精确眼位匹配 pending 中的枪手
	var keys := _pending.keys()
	if has_dfrom:
		var exact_bd := 3.5
		for k in keys:
			if int(_pending[k]) <= 0:
				continue
			var ku := _find_unit(String(k))
			if ku == null or not _ok(ku) or ku == victim or _veh.has(ku):
				continue
			if vteam >= 0 and int(_num(ku, "team", -2.0)) == vteam:
				continue
			var ed := _eye_pos_of(ku).distance_to(dfrom)
			if ed < exact_bd:
				exact_bd = ed
				best = ku
		if best != null:
			var bn0 := String(best.name)
			_pending[bn0] = int(_pending.get(bn0, 1)) - 1
			_my_kills[bn0] = int(_my_kills.get(bn0, 0)) + 1
			return best
		# downs 尚未在同帧加到时，直接按 downed_from 找 2.2m 内敌兵
		var dir_best: Node = null
		var dir_bd := 2.2
		for u in _all_units():
			if not _ok(u) or u == victim:
				continue
			if vteam >= 0 and int(_num(u, "team", -2.0)) == vteam:
				continue
			var ed2 := _eye_pos_of(u).distance_to(dfrom)
			if ed2 < dir_bd:
				dir_bd = ed2
				dir_best = u
		if dir_best != null:
			var dn := String(dir_best.name)
			_my_kills[dn] = int(_my_kills.get(dn, 0)) + 1
			return dir_best

	# 2) 通用 pending 匹配（含载具火力、爆炸物、远距狙击；移除错误的 -basis.z 朝向过滤）
	var best_score := 1e9
	for k in keys:
		if int(_pending[k]) <= 0:
			continue
		var kk: String = String(k)
		var ku := _find_unit(kk)
		if ku == null or not _ok(ku) or ku == victim:
			continue
		if vteam >= 0 and int(_num(ku, "team", -2.0)) == vteam:
			continue
		var has_fire := _fired_at.has(kk)
		var age_fire := (_t - float(_fired_at[kk])) if has_fire else 999.0
		if has_fire and age_fire > 6.5:
			continue
		var d := 0.0
		if ku is Node3D:
			d = (ku as Node3D).global_position.distance_to(vpos)
		if d > 900.0:
			continue
		if not has_fire and d > 180.0:
			continue
		var score := d + (0.0 if age_fire <= 4.5 else 180.0)
		if _veh.has(ku) and not has_dfrom:
			score -= 35.0
		if score < best_score:
			best_score = score
			best = ku
	if best != null:
		var bn := String(best.name)
		_pending[bn] = int(_pending.get(bn, 1)) - 1
		_my_kills[bn] = int(_my_kills.get(bn, 0)) + 1
	return best


# 班组归属：把 game.squads 的成员映射到 callsign（顶层显示用）
func _refresh_squads() -> void:
	# 不要清空各面板 *_bb_prev 缓存：渲染函数会自行做字符串 diff，全清会导致每秒强行重排所有 RichTextLabel！
	# 也不要清空 _sq_leader：否则换班长检测失效且每秒重复构建。
	_squads.clear()
	if _game == null:
		return
	var sq: Variant = _game.get("squads")
	if not (sq is Array):
		return
	var live_sq_ids := {}
	for s in (sq as Array):
		if s == null or not is_instance_valid(s as Object):
			continue
		var node := s as Node
		live_sq_ids[node.get_instance_id()] = true
		var team := int(_num(node, "team", -1.0))
		var cs := int(_num(node, "callsign", 0.0))
		var mem: Variant = node.get("members")
		var arr: Array = []
		if mem is Array:
			for m in (mem as Array):
				if m != null and is_instance_valid(m as Object):
					arr.append(m)
		_squads.append({"team": team, "cs": cs, "members": arr, "node": node})
	for sk in _sq_leader.keys():
		if not live_sq_ids.has(sk):
			_sq_leader.erase(sk)
	# 班组编号只随 RESCAN 刷新（3.5s 一次），不再在 0.16s 高频 _refresh_state_cache 里重复遍历 150 人
	_rebuild_sq_no()


func _squad_node_of(u: Node) -> Node:
	var b: Node = u.get_node_or_null("Brain")
	if b != null:
		var sv: Variant = b.get("squad")
		if sv != null and is_instance_valid(sv as Object) and sv is Node:
			return sv as Node
	for s in _squads:
		var arr: Array = s["members"]
		if arr.has(u):
			var n: Variant = s.get("node", null)
			if n != null and is_instance_valid(n as Object):
				return n as Node
			return null
	return null


func _leader_of(sq: Node) -> Node:
	if sq == null or not is_instance_valid(sq):
		return null
	for k in ["chosen_leader", "leader"]:
		var v: Variant = sq.get(k)
		if v != null and is_instance_valid(v as Object) and v is Node:
			return _as_soldier(v as Node)
	return null


func _as_soldier(n: Node) -> Node:
	# chosen_leader 有时指向士兵旗下的 Brain（AI 子节点），名字就成了 "Brain"。
	# 向上找带 hp 的节点——那才是士兵根节点。
	var cur: Node = n
	var depth := 0
	while cur != null and depth < 4:
		if cur.get("hp") != null:
			return cur
		cur = cur.get_parent()
		depth += 1
	return n


func _cohesion_of(sq: Node) -> float:
	if sq == null or not is_instance_valid(sq):
		return -1.0
	if sq.has_method("cohesion_level"):
		var v: Variant = sq.call("cohesion_level")
		if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
			var f := float(v)
			# squad.gd 的 cohesion_level() 实测返回 0..4 档位（对应 COHESION_AT[5]），
			# 原实现仅对 <=1.5 乘 100 导致 1 档变成 100%、2~4 档反而显示成 2~4% 红色。
			if f >= 0.0 and f <= 4.5:
				return clampf(f * 25.0, 0.0, 100.0)
			return clampf(f, 0.0, 100.0)
	return -1.0


func _truthy(v: Variant) -> bool:
	if v == null:
		return false
	var t := typeof(v)
	if t == TYPE_BOOL:
		return bool(v)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return float(v) > 0.0
	if t == TYPE_OBJECT:
		return is_instance_valid(v as Object)
	return false


func _squad_state(sq: Node) -> String:
	if sq == null or not is_instance_valid(sq):
		return ""
	# 只显示最紧急的一个，避免组标题撑破面板
	if _truthy(sq.get("rescuer")) or _truthy(sq.get("force_rescue")):
		return "[color=#f87171]求援[/color]"
	if _truthy(sq.get("escort")) or _truthy(sq.get("player_rescue")):
		return "[color=#fbbf24]护送[/color]"
	if _truthy(sq.get("rope_wanted")):
		return "[color=#a3e635]要绳[/color]"
	if _truthy(sq.get("suppressing")) or _truthy(sq.get("enemy_pinned")):
		return "[color=#fb923c]压制[/color]"
	if _truthy(sq.get("breach")) or _truthy(sq.get("breach_at")):
		return "[color=#38bdf8]破门[/color]"
	if _truthy(sq.get("council")):
		return "[color=#c4b5fd]商议[/color]"
	return ""


func _refresh_duty() -> void:
	_duty.clear()
	_cmd_chain.clear()
	# command_chain 挂载时直接读它的指挥链：排号稳定、含残局合编，
	# 继任播报也由它负责，这里不再重算一遍也不再重复推战报
	var ch := _chain()
	if ch != null:
		var cd: Variant = ch.get("duty")
		if cd is Dictionary:
			for k in (cd as Dictionary).keys():
				_duty[k] = (cd as Dictionary)[k]
		var cc: Variant = ch.get("chains")
		if cc is Dictionary:
			for tk in (cc as Dictionary).keys():
				var src: Dictionary = (cc as Dictionary)[tk]
				var pls: Dictionary = src.get("platoons", {})
				var out_pl := {}
				for pi in pls.keys():
					var pd: Dictionary = pls[pi]
					var sqs: Variant = pd.get("squads", [])
					out_pl[pi] = {
						"uid": int(pd.get("uid", 0)),
						"men": int(pd.get("men", 0)),
						# HUD 侧要的是班数，chain 侧存的是班节点数组
						"squads": (sqs as Array).size() if sqs is Array else 0,
					}
				_cmd_chain[tk] = {
					"co": int(src.get("co", 0)),
					"co_men": int(src.get("co_men", 0)),
					"formation":src.get("formation",{}),
					"summary":str(ch.call("formation_summary",int(tk))) if ch.has_method("formation_summary") else "",
					"platoons": out_pl,
				}
		return
	var teams := [[0, _blue], [1, _red]]
	for pair in teams:
		var tm: int = int(pair[0])
		var arr: Array = pair[1]
		var plat: Dictionary = {}
		var plat_men: Dictionary = {}
		var plat_sq: Dictionary = {}
		var team_best := -1
		var team_uid := 0
		var live_cnt := 0
		var sq_seen := {}
		var fb_best := -1
		var fb_uid := 0
		var obj_map := {}
		for u in arr:
			if not _ok(u):
				continue
			var uid: int = u.get_instance_id()
			obj_map[uid] = u
			var alive_ok := _is_live(u) and not _flag(u, "surrendered") and not _flag(u, "cuffed")
			if not alive_ok:
				continue
			live_cnt += 1
			var cs := _callsign_of(u)
			var pi := 0
			if cs >= 0:
				pi = int(cs / PLAT_SIZE)
			plat_men[pi] = int(plat_men.get(pi, 0)) + 1
			if cs >= 0 and not sq_seen.has(cs):
				sq_seen[cs] = true
				plat_sq[pi] = int(plat_sq.get(pi, 0)) + 1
			var g := int(_rec(u, "grade", 0.0))
			if g > fb_best:
				fb_best = g
				fb_uid = uid
			if not _flag(u, "is_leader"):
				continue
			_duty[uid] = "班长"
			if g > team_best:
				team_best = g
				team_uid = uid
			var bv: Variant = plat.get(pi, null)
			if bv == null or g > int((bv as Array)[0]):
				plat[pi] = [g, uid]
		if team_uid == 0 and fb_uid != 0:
			team_uid = fb_uid
		var pl_info := {}
		for pi in plat.keys():
			var pu: int = int((plat[pi] as Array)[1])
			var men_n := int(plat_men.get(pi, 0))
			var sq_n := int(plat_sq.get(pi, 1))
			if pu != team_uid and String(_duty.get(pu, "")) == "班长":
				_duty[pu] = "排长"
			pl_info[pi] = {"uid": pu, "men": men_n, "squads": sq_n}
			var pk := "pl_%d_%d" % [tm, int(pi)]
			var prev_pl := int(_prev_cmd_uid.get(pk, 0))
			if _t > 10.0 and prev_pl != 0 and pu != 0 and pu != prev_pl and pu != team_uid:
				var nu: Variant = obj_map.get(pu, null)
				if nu != null and _ok(nu):
					_push_feed_cmd(nu as Node, "%d排排长" % (int(pi) + 1), tm)
			if pu != 0:
				_prev_cmd_uid[pk] = pu
		if team_uid != 0:
			_duty[team_uid] = "连长"
			var ck := "co_%d" % tm
			var prev_co := int(_prev_cmd_uid.get(ck, 0))
			if _t > 10.0 and prev_co != 0 and team_uid != prev_co:
				var nco: Variant = obj_map.get(team_uid, null)
				if nco != null and _ok(nco):
					_push_feed_cmd(nco as Node, "连长", tm)
			_prev_cmd_uid[ck] = team_uid
		_cmd_chain[tm] = {"co": team_uid, "co_men": live_cnt, "platoons": pl_info}


func _push_feed_cmd(u: Node, title: String, team: int) -> void:
	if u == null or not _ok(u):
		return
	var col: Color = _team_color(team)
	_feed_rows.append({
		"t": _t, "k": title, "kid": String(u.name), "v": _cname(u), "vid": String(u.name),
		"w": "接任", "how": "", "kc": C_GOLD, "vc": col, "has": true, "kind": "cmd"
	})
	while _feed_rows.size() > FEED_MAX:
		_feed_rows.remove_at(0)


func _rebuild_sq_no() -> void:
	_sq_no.clear()
	for arr in [_blue, _red, _green]:
		for sqd in _group_squads(arr):
			var cs := int(sqd.get("cs", -1))
			if cs < 0:
				continue
			for m in (sqd.get("units", []) as Array):
				if m != null and is_instance_valid(m):
					_sq_no[m.get_instance_id()] = cs


func _callsign_of(u: Node) -> int:
	# 优先用 _rebuild_sq_no 给出的队内序号：原生 callsign 在同一队里可能全部相同
	# （实测红方 4 个班 cs 全是 0），直接用会让班号、排号、详情卡"建制"全部塌成 1。
	var hit: Variant = _sq_no.get(u.get_instance_id(), null)
	if hit != null:
		return int(hit)
	var sq := _squad_node_of(u)
	if sq == null or not is_instance_valid(sq):
		return -1
	var v: Variant = sq.get("callsign")
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return int(v)
	return -1


func _group_squads(arr: Array) -> Array:
	# 一次遍历收集（士兵, 所属班），顺便看 callsign 有没有区分度
	var pairs: Array = []
	var cs_set := {}
	for u in arr:
		if not _ok(u):
			continue
		var sq0 := _squad_node_of(u)
		pairs.append([u, sq0])
		if sq0 != null and is_instance_valid(sq0):
			cs_set[int(_num(sq0, "callsign", -999.0))] = 1
	var use_cs := cs_set.size() > 1
	var seq := {}
	var order: Array = []
	var map := {}
	for p in pairs:
		var u: Node = p[0]
		var sq: Variant = p[1]
		var key := 0
		if sq != null and is_instance_valid(sq as Object):
			key = (sq as Node).get_instance_id()
		if not map.has(key):
			var team := int(_num(u, "team", -1.0))
			var cs := -1
			if sq != null and is_instance_valid(sq as Object):
				cs = int(_num(sq as Node, "callsign", -1.0))
			if not use_cs:
				cs = int(seq.get(team, 0))
				seq[team] = cs + 1
			map[key] = {"node": sq, "cs": cs, "units": []}
			order.append(key)
		map[key]["units"].append(u)
	var out: Array = []
	for k in order:
		out.append(map[k])
	out.sort_custom(func(a, b):
		var ca: int = int(a["cs"])
		var cb: int = int(b["cs"])
		if ca < 0:
			ca = 99
		if cb < 0:
			cb = 99
		return ca < cb
	)
	return out


func _tick_leaders() -> void:
	for s in _squads:
		var sq: Variant = s.get("node", null)
		if sq == null or not is_instance_valid(sq as Object):
			continue
		var node := sq as Node
		var key := node.get_instance_id()
		var l := _leader_of(node)
		var lid := 0
		var ln := ""
		if l != null and _ok(l):
			lid = l.get_instance_id()
			ln = _cname(l)
		if not _sq_leader.has(key):
			_sq_leader[key] = lid
			continue
		var old: int = int(_sq_leader[key])
		_sq_leader[key] = lid
		if lid != 0 and old != 0 and lid != old and ln != "":
			_push_feed_leader(ln, node)


func _push_feed_leader(nm: String, sq: Node) -> void:
	var team := clampi(int(_num(sq, "team", 0.0)), 0, 2)
	var col: Color = _team_color(team)
	_feed_rows.append({
		"t": _t, "k": "", "v": nm, "w": "接替指挥", "how": "",
		"kc": col, "vc": col, "has": false, "kind": "leader"
	})
	while _feed_rows.size() > FEED_MAX:
		_feed_rows.remove_at(0)


func _squad_tag(u: Node) -> String:
	var cs := _callsign_of(u)
	if cs < 0:
		return ""
	var team := int(_num(u, "team", -1.0))
	if team < 0:
		team = _team_of(u)
	return "%d-%d" % [team + 1, cs + 1]


func _on_left_meta(meta: Variant) -> void:
	var m := String(meta)
	if m.begins_with("sq:"):
		# sq:蓝方:3
		var parts := m.substr(3).split(":")
		if parts.size() >= 2:
			var k := "%s:%s" % [parts[0], parts[1]]
			_sq_open[k] = not bool(_sq_open.get(k, false))
			_render_left()
			call_deferred("_fit_left_now")
		return
	if m.begins_with("veh:"):
		var vnm := m.substr(4)
		_on_rank_click(vnm)
		return
	_on_rank_click(meta)


func _jump_to_unit(u: Node) -> void:
	if u == null or not _ok(u):
		return
	var target_node: Node3D = null
	if u is Node3D:
		target_node = u as Node3D
	else:
		var cv: Variant = u.get("carrier")
		if cv is Node3D and is_instance_valid(cv as Object):
			target_node = cv as Node3D
	if target_node == null:
		return
	if _native_unit_view_mode() != 0 or _native_scope_active():
		return
	if _cam_follow != null and _cam_follow != u:
		_cam_follow = null
	var wp := target_node.global_position
	if _free_cam:
		_fc_focus_point(wp, 16.0, 9.0)
		return
	_cam_target = Vector3(wp.x, 0.0, wp.z)
	_cam_probe()
	_pull_camera()
	_cam_push_focus(_cam_target.x, _cam_target.z)
	if _cam_follow != u:
		_cam_hold = _t + 0.35


func _on_rank_click(meta: Variant) -> void:
	var nm := String(meta)
	var u := _find_unit(nm)
	if u != null and _ok(u):
		_select_unit(u)
		_jump_to_unit(u)


func _shot_word(u: Node) -> String:
	var k := int(_num(u, "last_shot_kind", -1.0))
	match k:
		0:
			return "步枪"
		1:
			return "机枪"
		2:
			return "手榴弹"
		3:
			return "火箭"
		4:
			return "狙击"
		_:
			return "枪械"


func _push_feed(killer: Node, victim: Node, word: String) -> void:
	var kn := "?"
	var kid := ""
	if not _veh.has(victim) and _ok(victim) and not _names.has(String(victim.name)):
		_name_for(victim, _blue.size() + _red.size() + _green.size())
	var vn := _veh_name(victim) if _veh.has(victim) else _cname(victim)
	var vid := String(victim.name) if _ok(victim) else ""
	var how := "未知"
	var kc: Color = C_DIM
	var vc: Color = _team_color(_team_of(victim)) if _ok(victim) else C_BLUE
	if killer != null and _ok(killer):
		if not _veh.has(killer) and not _names.has(String(killer.name)):
			_name_for(killer, _blue.size() + _red.size() + _green.size())
		kn = _veh_name(killer) if _veh.has(killer) else _cname(killer)
		kid = String(killer.name)
		kc = _team_color(_team_of(killer))
		if _veh.has(killer):
			how = "载具火力"
		else:
			how = _shot_word(killer)
	var dist := 0
	if killer != null and _ok(killer) and killer is Node3D and victim is Node3D:
		dist = int(round((killer as Node3D).global_position.distance_to((victim as Node3D).global_position)))
	_feed_rows.append({
		"t": _t, "k": kn, "kid": kid, "v": vn, "vid": vid, "w": word, "how": how, "dist": dist,
		"kc": kc, "vc": vc, "has": killer != null
	})
	while _feed_rows.size() > FEED_MAX:
		_feed_rows.remove_at(0)


# ---- 气泡 ----

func _tick_hits() -> void:
	for u in _all_units():
		if not _ok(u):
			continue
		var uid: int = u.get_instance_id()
		var hp := _hp(u)
		var old: float = float(_hp_seen.get(uid, hp))
		if hp < old - 0.5:
			var z := _hit_zone(u)
			if z != "":
				_hit_flash[uid] = {"z": z, "t": _t}
		_hp_seen[uid] = hp
	if _hit_flash.size() > 48:
		for k in _hit_flash.keys():
			var f: Dictionary = _hit_flash[k]
			if _t - float(f.get("t", -99.0)) > HIT_HOLD + 4.0:
				_hit_flash.erase(k)


func _can_call0(o: Variant, m: String) -> bool:
	if o == null or not (o is Object):
		return false
	var obj := o as Object
	if not is_instance_valid(obj) or not obj.has_method(m):
		return false
	var sc: Variant = obj.get_script()
	var sid: String = obj.get_class()
	if sc is Object and is_instance_valid(sc as Object):
		sid = str((sc as Object).get_instance_id())
	var ck := "%s:%s" % [sid, m]
	if _call0_cache.has(ck):
		return bool(_call0_cache[ck])
	var ok := false
	for md in obj.get_method_list():
		if typeof(md) != TYPE_DICTIONARY:
			continue
		var d := md as Dictionary
		if String(d.get("name", "")) != m:
			continue
		var args: Variant = d.get("args", [])
		var defs: Variant = d.get("default_args", [])
		var argc := (args as Array).size() if args is Array else 0
		var defc := (defs as Array).size() if defs is Array else 0
		ok = (argc - defc <= 0)
		break
	_call0_cache[ck] = ok
	return ok


func _call0(o: Variant, m: String, def: Variant = null) -> Variant:
	if not _can_call0(o, m):
		return def
	return (o as Object).call(m)


func _call0_b(o: Variant, m: String, def: bool = false) -> bool:
	var v: Variant = _call0(o, m, null)
	if v == null:
		return def
	if v is bool:
		return bool(v)
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return float(v) > 0.0
	return def


func _call0_f(o: Variant, m: String, def: float = 0.0) -> float:
	var v: Variant = _call0(o, m, null)
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return float(v)
	return def


func _call0_s(o: Variant, m: String, def: String = "") -> String:
	var v: Variant = _call0(o, m, null)
	if v is String or v is StringName:
		var s := String(v).strip_edges()
		if s != "":
			return s
	return def


func _veh_track_info(v: Node) -> Dictionary:
	var tl := false
	var tr := false
	var tg: Variant = v.get("track_gone")
	if tg is Array:
		var arr := tg as Array
		if arr.size() > 0:
			tl = _truthy(arr[0])
		if arr.size() > 1:
			tr = _truthy(arr[1])
	elif _truthy(tg):
		tl = true
		tr = true
	var tdead := _flag(v, "tracks_dead")
	var shed := int(_num(v, "_shed_side", -1.0)) >= 0 or _call0_b(v, "shedding", false)
	return {
		"left": tl,
		"right": tr,
		"any": tl or tr or tdead,
		"dead": tdead,
		"shed": shed
	}


func _veh_tyre_bad(v: Node) -> int:
	var tv: Variant = v.get("tyres_gone")
	if tv is Array:
		var cnt := 0
		for x in (tv as Array):
			if _truthy(x):
				cnt += 1
		return cnt
	if typeof(tv) == TYPE_INT or typeof(tv) == TYPE_FLOAT:
		return maxi(0, int(tv))
	return 0


func _veh_is_wheeled(v: Node, vk: String) -> bool:
	if _call0_b(v, "is_mrap", false) or _call0_b(v, "is_jeep", false):
		return true
	if vk == "truck" or vk == "technical" or vk == "jeep" or vk == "car":
		return true
	var nm := _veh_name(v)
	var raw := _veh_raw(v).to_lower()
	if nm.contains("斯特赖克") or nm.contains("哥萨克") or nm.contains("防雷") or nm.contains("BTR"):
		return true
	if raw.contains("stryker") or raw.contains("btr") or raw.contains("kozak") or raw.contains("maxxpro") or raw.contains("technical") or raw.contains("lorry") or raw.contains("truck") or raw.contains("jeep"):
		return true
	if vk == "artillery" and (raw.contains("grad") or raw.contains("katyusha") or raw.contains("bm13") or raw.contains("scud") or nm.contains("冰雹") or nm.contains("喀秋莎") or nm.contains("飞毛腿")):
		return true
	return false


func _veh_kind_of(v: Node) -> String:
	if v.get("heli") != null and is_instance_valid(v.get("heli") as Object):
		return "heli"
	if _call0_b(v, "is_digger", false):
		return "digger"
	if _call0_b(v, "is_tank", false):
		return "tank"
	if _call0_b(v, "is_ifv", false):
		return "ifv"
	if _call0_b(v, "is_ugv", false):
		return "ugv"
	if _call0_b(v, "is_battery", false):
		return "artillery"
	if _call0_b(v, "is_jeep", false):
		return "jeep"
	if _call0_b(v, "is_mrap", false) or _call0_b(v, "is_apc", false):
		return "apc"
	if _call0_b(v, "is_logistics", false):
		return "truck"
	var nm := _veh_name(v)
	var raw := _veh_raw(v).to_lower()
	if nm.contains("坦克") or raw.contains("leopard") or raw.contains("m1a2") or raw.contains("abrams") or raw.contains("t90") or raw.contains("t72") or raw.contains("tank"):
		return "tank"
	if nm.contains("防空") or raw.contains("airdef") or raw.contains("air_def") or raw.contains("sam") or raw.contains("gepard"):
		return "apc"
	if nm.contains("步战") or nm.contains("布雷德利") or raw.contains("bradley") or raw.contains("bmp") or raw.contains("ifv"):
		return "ifv"
	if nm.contains("装甲") or nm.contains("斯特赖克") or nm.contains("哥萨克") or nm.contains("防雷") or nm.contains("MT-LB") or nm.contains("通用载具") or raw.contains("apc") or raw.contains("btr") or raw.contains("stryker") or raw.contains("kozak") or raw.contains("maxxpro") or raw.contains("mtlb") or raw.contains("m113"):
		return "apc"
	if nm.contains("榴弹炮") or nm.contains("火箭炮") or nm.contains("喀秋莎") or nm.contains("飞毛腿") or nm.contains("火炮") or nm.contains("TOS"):
		return "artillery"
	if nm.contains("皮卡") or raw.contains("technical"):
		return "technical"
	if nm.contains("卡车") or nm.contains("弹药") or nm.contains("补给") or nm.contains("雷达") or nm.contains("油罐") or nm.contains("救护") or raw.contains("truck") or raw.contains("lorry"):
		return "truck"
	if nm.contains("吉普") or raw.contains("jeep"):
		return "jeep"
	if nm.contains("挖掘") or nm.contains("工程") or raw.contains("digger") or raw.contains("excavator"):
		return "digger"
	if nm.contains("无人") or raw.contains("ugv"):
		return "ugv"
	if nm.contains("直升机") or nm.contains("雌鹿") or nm.contains("黑鹰") or nm.contains("卡-52") or nm.contains("阿帕奇") or raw.contains("ka52") or raw.contains("apache"):
		return "heli"
	if nm.contains("轿车") or nm.contains("巴士") or nm.contains("厢车"):
		return "car"
	return ""


func _veh_lines(kind: String, ev: String) -> Array:
	# 隐藏内容：无人机激活时，才混入防无人机反应
	if _dlg != null and bool(_dlg.drone_ready()) and randf() < 0.45:
		if kind == "tank" and ev == "hit":
			return ["顶棚格栅挡住了一发FPV！震得耳朵嗡嗡响，火控还能用！"]
		if kind == "technical" and ev == "spot":
			return ["十点钟低空有侦察鸟！车斗机枪仰起来，打曳光弹扫下来！"]
		if kind == "ifv" and ev == "move":
			return ["炮手留意低空，别让穿越机摸到咱们发动机舱盖上！"]
	if kind != "":
		var by_kind: Variant = VEH_LINES.get(kind, null)
		if typeof(by_kind) == TYPE_DICTIONARY:
			var arr: Array = (by_kind as Dictionary).get(ev, [])
			if not arr.is_empty():
				return arr
	var gen: Array = VEH_LINES.get(ev, [])
	return gen


func _veh_can_talk(v: Node, hp: float) -> bool:
	if hp <= 0.0 or _flag(v, "dead") or _flag(v, "dressing"):
		return false
	if _num(v, "retired", 0.0) > 0.0:
		return false
	var kd := _veh_kind_of(v)
	# 无人车本来就没有乘员，不作空车判定
	if kd == "ugv":
		return true
	var cr: Node = v.get_node_or_null("Crew")
	if cr != null and cr.get_child_count() <= 0:
		return false
	return true


func _enemy_infantry_near(v: Node, r: float) -> bool:
	if not (v is Node3D):
		return false
	var vt := int(_num(v, "team", -1.0))
	var vp := (v as Node3D).global_position
	for u in _all_units():
		if not _ok(u) or not (u is Node3D) or not _is_live(u):
			continue
		if int(_num(u, "team", -2.0)) == vt:
			continue
		if (u as Node3D).global_position.distance_squared_to(vp) < r * r:
			return true
	return false


func _veh_bag_pick(key: String, n: int) -> int:
	if n <= 1:
		return 0
	var bag: Array = _veh_bags.get(key, [])
	if bag.is_empty() or bag.size() != n:
		bag = []
		for i in n:
			bag.append(i)
		bag.shuffle()
		var last := int(_veh_bag_last.get(key, -1))
		if n > 1 and int(bag[0]) == last:
			var f0: Variant = bag.pop_front()
			bag.append(f0)
		_veh_bags[key] = bag
	var idx := int(bag.pop_front())
	_veh_bags[key] = bag
	_veh_bag_last[key] = idx
	return clampi(idx, 0, n - 1)


func _veh_say(v: Node, ev: String, allow_dead: bool = false) -> void:
	if not _shown or not _dlg_on or not _ok(v) or not (v is Node3D):
		return
	if not allow_dead:
		var hp0 := _num(v, "hp", 1.0)
		if hp0 <= 0.0 or not _veh_can_talk(v, hp0):
			return
		# 全图同类事件静音：整条街的车同时断履带/爆反打空，只留一句，别把气泡位占满
		var sil := float(VEH_EVT_SILENT.get(ev, 0.0))
		if sil > 0.0 and _t - float(_veh_ev_at.get(ev, -999.0)) < sil:
			return
		_veh_ev_at[ev] = _t
	var kd := _veh_kind_of(v)
	var bank := _veh_lines(kd, ev)
	if bank.is_empty():
		return
	var line := String(bank[_veh_bag_pick(kd + "_" + ev, bank.size())])
	var who := _veh_name(v)
	if who.length() > 7:
		who = who.substr(0, 7)
	var col: Color = C_DIM
	if kd == "ugv":
		col = Color(0.62, 0.78, 0.90, 1.0)
	elif kd == "car":
		col = Color(0.74, 0.68, 0.58, 1.0)
	var tag := "车组"
	if kd == "ugv":
		tag = "操作员"
	_say(v, line, col, 1, false, who + tag)


func _tick_veh_talk() -> void:
	for v in _veh:
		if not _ok(v) or not (v is Node3D):
			continue
		if _flag(v, "dressing"):
			continue
		var id: int = v.get_instance_id()
		var hp := _num(v, "hp", 0.0)
		var vdead := _flag(v, "dead")
		var pos: Vector3 = (v as Node3D).global_position
		var old: Dictionary = _veh_prev.get(id, {})
		var trk := _veh_track_info(v)
		var tg := bool(trk.get("any", false))
		var fd := _truthy(v.get("fuel_dry"))
		var kd := _veh_kind_of(v)
		var era := false
		if kd == "tank" or kd == "ifv":
			era = _truthy(v.get("era_spent"))
		if not _veh_can_talk(v, hp):
			# 残骸 / 空车：hp 从正数跌到 <=0 或 dead 刚翻为 true 的那一帧记一次击毁归因，
			# 之后 _veh_prev.erase 保证只算一次；喊话仍受 8s 静音限制
			if not old.is_empty():
				var ohp: float = float(old.get("hp", hp))
				var odead: bool = bool(old.get("dead", false))
				if (ohp > 0.0 and hp <= 0.0 and hp > -900.0) or (not odead and vdead):
					_heat_add(v, 3.5)
					if _t - float(old.get("t", -99.0)) > 8.0:
						_veh_say(v, "hit", true)
					if not _aar_on():
						var vk := _take_veh_killer(v)
						if vk != null:
							var kn := String(vk.name)
							_my_hulls[kn] = int(_my_hulls.get(kn, 0)) + 1
							_push_feed(vk, v, "击毁")
						else:
							_push_feed(null, v, "被击毁")
			_veh_prev.erase(id)
			continue
		# 统一写完整快照：任何分支都不能把 tg/fd/era 状态写丢，否则会重复播报
		var last0 := -99.0
		if not old.is_empty():
			last0 = float(old.get("t", -99.0))
		var rec: Dictionary = {"hp": hp, "dead": vdead, "pos": pos, "t": last0, "tg": tg, "fd": fd, "era": era}
		if old.is_empty():
			_veh_prev[id] = rec
			continue
		# 瘫痪 / 断油 / 爆反打空：状态跳变只报一次
		if tg and not bool(old.get("tg", false)):
			_veh_say(v, "track")
			rec["t"] = _t
			_veh_prev[id] = rec
			continue
		if fd and not bool(old.get("fd", false)):
			_veh_say(v, "dry")
			rec["t"] = _t
			_veh_prev[id] = rec
			continue
		if era and not bool(old.get("era", false)):
			_veh_say(v, "era")
			rec["t"] = _t
			_veh_prev[id] = rec
			continue
		var old_hp: float = float(old.get("hp", hp))
		var old_pos: Vector3 = old.get("pos", pos)
		var last: float = float(old.get("t", -99.0))
		if hp < old_hp - 6.0 and _t - last > 10.0:
			_veh_say(v, "hit")
			rec["t"] = _t
			_veh_prev[id] = rec
			continue
		var cool := float(VEH_COOL.get(kd, 22.0))
		if _t - last > cool:
			if _enemy_infantry_near(v, 70.0):
				if randf() < 0.40:
					_veh_say(v, "spot")
					rec["t"] = _t
					_veh_prev[id] = rec
					continue
			elif pos.distance_to(old_pos) > 1.2 and randf() < 0.10:
				_veh_say(v, "move")
				rec["t"] = _t
				_veh_prev[id] = rec
				continue
		_veh_prev[id] = rec


func _tick_bubbles() -> void:
	# 状态快照必须在任何早退之前维护：击杀配对 _tick_kills 依赖它
	for u in _all_units():
		if not _ok(u):
			continue
		_prev[String(u.name)] = {
			"ko": _flag(u, "downed") or _flag(u, "dead"),
			"dead": not _is_live(u),
			"downed": _flag(u, "downed"),
			"mind": _mind(u),
			"sup": _num(u, "suppression", 0.0)
		}
	if not _shown:
		# HUD 隐藏时不累积，F7 恢复后不会一次性冒出一堆
		if not _bubbles.is_empty():
			_bubbles.clear()
			_bub_ver += 1
		return
	# 老化改由 _age_bubbles(delta) 在渲染帧推进：6.25Hz 的老化会让气泡上升一跳一跳


func _draw_brackets(c: Control, sp: Vector2, col: Color, hw: float, hh: float, ln: float) -> void:
	# 四角 L 形括号：只画角，不封边，视线不挡人
	var a := 0.82
	var w := 1.5
	var bc := Color(col.r, col.g, col.b, a)
	var x0 := sp.x - hw
	var x1 := sp.x + hw
	var y0 := sp.y - hh
	var y1 := sp.y + hh
	c.draw_line(Vector2(x0, y0), Vector2(x0 + ln, y0), bc, w, true)
	c.draw_line(Vector2(x0, y0), Vector2(x0, y0 + ln), bc, w, true)
	c.draw_line(Vector2(x1, y0), Vector2(x1 - ln, y0), bc, w, true)
	c.draw_line(Vector2(x1, y0), Vector2(x1, y0 + ln), bc, w, true)
	c.draw_line(Vector2(x0, y1), Vector2(x0 + ln, y1), bc, w, true)
	c.draw_line(Vector2(x0, y1), Vector2(x0, y1 - ln), bc, w, true)
	c.draw_line(Vector2(x1, y1), Vector2(x1 - ln, y1), bc, w, true)
	c.draw_line(Vector2(x1, y1), Vector2(x1, y1 - ln), bc, w, true)


func _age_bubbles(dt: float) -> void:
	if not _shown:
		return
	for i in range(_bubbles.size() - 1, -1, -1):
		var l := float(_bubbles[i]["life"]) - dt
		_bubbles[i]["life"] = l
		if l <= 0.0:
			_bubbles.remove_at(i)
			_bub_ver += 1


# 对话系统：由 dialogue_manager 出请求，这里只负责转成气泡
func _tick_dialogue() -> void:
	if not _shown or not _dlg_on:
		if not _queue.is_empty():
			_queue.clear()
		return
	_flush_pending()
	if _dlg == null:
		return
	var reqs: Array = _dlg.tick(_all_units(), _veh, TICK, _sur, _game)
	for r in reqs:
		var uv: Variant = r.get("unit", null)
		if uv == null or not is_instance_valid(uv as Object):
			continue
		var pool := String(r.get("pool", ""))
		var col := _pool_col(pool)
		var prio := int(r.get("prio", 1))
		var nc := bool(r.get("no_cool", false))
		var dl := float(r.get("delay", 0.0))
		if dl > 0.0:
			_queue.append({
				"at": _t + dl, "unit": uv,
				"mate": r.get("mate", null),
				"pair_id": String(r.get("pair_id", "")),
				"text": String(r.get("text", "")),
				"col": col, "prio": prio, "no_cool": nc
			})
		else:
			_say(uv as Node, String(r.get("text", "")), col, prio, nc)


func _flush_pending() -> void:
	if _queue.is_empty():
		return
	var dead_pairs := {}
	for i in range(_queue.size() - 1, -1, -1):
		var e: Dictionary = _queue[i]
		if _t < float(e.get("at", 0.0)):
			continue
		_queue.remove_at(i)
		var pid := String(e.get("pair_id", ""))
		if pid != "" and dead_pairs.has(pid):
			continue
		var uv: Variant = e.get("unit", null)
		if uv == null or not is_instance_valid(uv as Object):
			if pid != "":
				dead_pairs[pid] = true
			continue
		var un := uv as Node
		if not _is_live(un) or _flag(un, "downed"):
			if pid != "":
				dead_pairs[pid] = true
			continue
		var mv: Variant = e.get("mate", null)
		if mv != null:
			if not is_instance_valid(mv as Object):
				if pid != "":
					dead_pairs[pid] = true
				continue
			var mn := mv as Node
			if not _is_live(mn) or _flag(mn, "downed"):
				if pid != "":
					dead_pairs[pid] = true
				continue
		_say(un, String(e.get("text", "")), e.get("col", C_DIM),
			int(e.get("prio", 2)), bool(e.get("no_cool", false)))
	if not dead_pairs.is_empty():
		for j in range(_queue.size() - 1, -1, -1):
			var p2 := String((_queue[j] as Dictionary).get("pair_id", ""))
			if p2 != "" and dead_pairs.has(p2):
				_queue.remove_at(j)


func _pool_col(pool: String) -> Color:
	match pool:
		"DEAD", "DOWN", "LASTWORDS", "BREAK", "BLAST", "ROCKET", "TANK", "AIR":
			return C_BAD
		"SUP", "RELOAD", "RETREAT":
			return C_WARN
		"THROW", "JAM", "RPG_FIRE", "DEMO":
			return C_WARN
		"TOW", "TOW_RESCUE":
			return C_OK
		"SURRENDER", "CUFF":
			return C_STEEL
		"COVER_IN":
			return C_DIM
		"KILL", "HOLD", "CHEER", "REVIVE", "VICTORY", "RELIEF":
			return C_OK
		"COMMAND", "CMD_COMPANY", "CMD_PLATOON":
			return C_AMBER
		"CMD_SUCCESSION":
			return C_GOLD
		"PAIR":
			return C_STEEL
		_:
			return C_DIM


func _avg_life() -> float:
	var s2 := 0.0
	for bb in _bubbles:
		s2 += float(bb.get("total", 0.0))
	if _bubbles.is_empty():
		return 0.0
	return s2 / float(_bubbles.size())


func _life_for(text: String) -> float:
	# 按字数给阅读时间：中文约每秒 9 字，另加 1.2 s 进入与收尾
	var n := maxi(text.length(), 6)
	return clampf(1.2 + float(n) / 9.0, 3.0, 7.5)


func _say(u: Node, text: String, col: Color, prio: int = 1, no_cool: bool = false, who: String = "") -> void:
	if not _ok(u):
		return
	var uid := u.get_instance_id()
	var last: float = float(_said_by.get(uid, -999.0))
	if not no_cool and _t - last < UNIT_COOL:
		return
	var dup := -1
	for i in _bubbles.size():
		if int(_bubbles[i].get("uid", 0)) == uid:
			dup = i
			break
	if dup >= 0:
		if not no_cool:
			return
		_bubbles.remove_at(dup)
		_bub_ver += 1
	if _bubbles.size() >= BUBBLE_MAX:
		# 挤出最老的一条；但刚出现 0.5 s 内的气泡受保护，除非来的是更高优先级
		var worst := -1
		var worst_p := 99
		var worst_age := -1.0
		for i in _bubbles.size():
			var bp := int(_bubbles[i].get("prio", 1))
			var bage := float(_bubbles[i].get("total", 0.0)) - float(_bubbles[i].get("life", 0.0))
			if bage < 0.5 and prio <= bp:
				continue
			if worst < 0 or bp < worst_p or (bp == worst_p and bage > worst_age):
				worst_p = bp
				worst_age = bage
				worst = i
		if worst < 0 or prio < worst_p:
			return
		_bubbles.remove_at(worst)
		_bub_ver += 1
	_said_by[uid] = _t
	if _dlg != null and _dlg.has_method("mark_spoken"):
		_dlg.mark_spoken(u)
	var pos := Vector3.ZERO
	if u is Node3D:
		pos = (u as Node3D).global_position
	var lv := _life_for(text)
	var who_lbl := who
	if who_lbl == "":
		who_lbl = _cname(u)
		var dt_say := String(_duty.get(uid, ""))
		if dt_say == "连长" or dt_say == "排长":
			who_lbl = "[%s] %s" % [dt_say, who_lbl]
	var team := 0
	if _veh_set.has(u):
		team = clampi(_veh_team_of(u), 0, 2)
	elif _red_set.has(u):
		team = 1
	elif _green_set.has(u):
		team = 2
	_bubbles.append({
		"pos": pos, "text": text, "col": col, "who": who_lbl,
		"team": team, "prio": prio, "uid": uid, "life": lv, "total": lv
	})
	_bub_ver += 1


func _team_count() -> int:
	if _game != null and is_instance_valid(_game):
		var cfg: Variant = _game.get("cfg")
		if cfg != null and is_instance_valid(cfg as Object):
			var tv: Variant = (cfg as Object).get("teams")
			if (tv is int or tv is float) and int(tv) >= 3:
				return mini(int(tv), 3)
	if not _green.is_empty():
		return 3
	return 2


func _teams() -> Array:
	return [0, 1, 2] if _team_count() >= 3 else [0, 1]


func _team_faction(tm: int) -> int:
	if _game != null and is_instance_valid(_game):
		var cfg: Variant = _game.get("cfg")
		if cfg != null and is_instance_valid(cfg as Object):
			var fv: Variant = (cfg as Object).get("factions")
			if fv is Array and tm >= 0 and tm < (fv as Array).size():
				return int((fv as Array)[tm])
	return tm


func _team_label(tm: int) -> String:
	match _team_faction(tm):
		0:
			return "蓝方"
		1:
			return "红方"
		2:
			return "叛军"
		_:
			return "队%d" % tm


func _team_color(tm: int) -> Color:
	match _team_faction(tm):
		0:
			return C_BLUE
		1:
			return C_RED
		2:
			return C_GREEN
		_:
			return C_STEEL


func _team_hex(tm: int) -> String:
	return _team_color(tm).to_html(false)


func _team_arr(tm: int) -> Array:
	match tm:
		0:
			return _blue
		1:
			return _red
		2:
			return _green
		_:
			return _blue


func _team_of(u: Node) -> int:
	if _veh_set.has(u):
		return clampi(_veh_team_of(u), 0, 2)
	if _red_set.has(u):
		return 1
	if _green_set.has(u):
		return 2
	return 0


func _all_units() -> Array:
	# 共享视图：调用方只读（全文件已核对，无人对返回值排序/删除/清空）
	if _all.is_empty() and (not _blue.is_empty() or not _red.is_empty() or not _green.is_empty()):
		_rebuild_all()
	return _all


func _rebuild_all() -> void:
	_all.clear()
	_all.append_array(_blue)
	_all.append_array(_red)
	_all.append_array(_green)
	_unit_map.clear()
	_red_set.clear()
	_green_set.clear()
	_veh_set.clear()
	for r in _red:
		if _ok(r):
			_red_set[r] = true
	for gr in _green:
		if _ok(gr):
			_green_set[gr] = true
	for u in _all:
		if _ok(u):
			_unit_map[String((u as Node).name)] = u
	for v in _veh:
		if _ok(v):
			_veh_set[v] = true
			_unit_map[String((v as Node).name)] = v


func _refresh_state_cache() -> void:
	# 按 0.30~0.40s 刷新一次，小地图/详情卡/排行复用（_rebuild_sq_no 已迁入 _refresh_squads）
	_mind_c.clear()
	_live_c.clear()
	_down_c.clear()
	_sur_c.clear()
	_nm_c.clear()
	_team_c.clear()
	for u in _all:
		if not _ok(u):
			continue
		var k: int = u.get_instance_id()
		_nm_c[k] = String(u.name)
		_live_c[k] = not _flag(u, "dead") and not _flag(u, "retired")
		_down_c[k] = _flag(u, "downed")
		_sur_c[k] = _flag(u, "surrendered") or _flag(u, "cuffed")
		_mind_c[k] = _mind_raw(u)
		_team_c[k] = 1 if _red_set.has(u) else (2 if _green_set.has(u) else 0)
	for v in _veh:
		if _ok(v):
			_team_c[v.get_instance_id()] = clampi(_veh_team_of(v), 0, 2)


func _avg_mind(arr: Array) -> float:
	var s := 0.0
	var n := 0
	for u in arr:
		if not _ok(u) or not _is_live(u):
			continue
		s += _mind(u)
		n += 1
	if n == 0:
		return 0.0
	return s / float(n)


func _alive(arr: Array) -> int:
	var n := 0
	for u in arr:
		if _ok(u) and _is_live(u):
			n += 1
	return n


func _tile(text: String, col: Color) -> String:
	# 4px 圆角的 tile 在 RichTextLabel 里做不到（它只有方角 bgcolor）。
	# 这里用"同色系暗底 + 队伍色字 + 两侧一空格"逼近，视觉上仍是一个格子锚点。
	# 真正的圆角格子需要把左栏改成自绘控件，那是下一步。
	if text == "":
		return ""
	var bg := Color(col.r * 0.34, col.g * 0.34, col.b * 0.34, 0.62)
	return "[bgcolor=#%s][color=#%s] %s [/color][/bgcolor]" % [
		bg.to_html(), col.to_html(false), text]


func _cap(text: String, col: Color, a: float = 0.16) -> String:
	# 胶囊标签：同色系的暗底 + 亮字。原版的 cap / cap_w，最小可用形态。
	# RichTextLabel 没有圆角，所以靠"底色块 + 两侧留白"逼近胶囊感。
	if text == "":
		return ""
	var bg := Color(col.r * 0.5, col.g * 0.5, col.b * 0.5, a)
	return "[bgcolor=#%s][color=#%s] %s [/color][/bgcolor]" % [
		bg.to_html(), col.to_html(false), text]


func _bar(v: float, cells: int, col: Color, track: Color) -> String:
	var f := clampi(int(round(v / 100.0 * float(cells))), 0, cells)
	var on := ""
	var off := ""
	for i in cells:
		if i < f:
			on += "▰"
		else:
			off += "▱"
	return "[color=#%s]%s[/color][color=#%s]%s[/color]" % [
		col.to_html(false), on, track.to_html(false), off
	]


# ------------------------------------------------------------------ 顶部 / 队伍

func _render_top() -> void:
	if _game == null:
		return
	var teams := _teams()
	var n_t := teams.size()
	var vals: Array = []
	var word := ""          # 数字的量名：胜利点 / 回合 / 兵力（官方 TICKETS = 胜利点）
	var tk := _tickets()
	if tk.size() >= 2:
		for ti in n_t:
			vals.append(int(tk[ti]) if ti < tk.size() else 0)
		word = "胜利点"
	else:
		# 无据点模式读不到 tickets，按"可数真实量"逐级兜底，并且明标量名，绝不伪装成票数
		var score: Variant = _game.get("score")
		if score is Array and (score as Array).size() >= 2:
			var arr := score as Array
			var s_sum := 0
			var ok_s := true
			var tmp_s: Array = []
			for ti in n_t:
				if ti < arr.size() and (typeof(arr[ti]) == TYPE_INT or typeof(arr[ti]) == TYPE_FLOAT):
					var sv_i := int(round(float(arr[ti])))
					tmp_s.append(sv_i)
					s_sum += sv_i
				elif ti < 2:
					ok_s = false
				else:
					tmp_s.append(0)
			if ok_s and s_sum > 0:
				vals = tmp_s
				word = "回合"
		if word == "":
			for ti in n_t:
				vals.append(_alive(_team_arr(ti)))
			word = "兵力"
	var sp_txt := ""
	if not _sp_ext:
		var sv := SPEEDS[_sp_idx]
		var spc: Color = C_DIM if is_equal_approx(sv, 1.0) else C_AMBER
		sp_txt = "  [url=sp][color=#%s]%s[/color][/url]" % [spc.to_html(false), _sp_fmt(sv)]
	var ol_col := C_AMBER.to_html(false) if _outline_on else C_DIM.to_html(false)
	var ol_txt := "  [url=outline][color=#%s]描边:%s[/color][/url]" % [ol_col, "开" if _outline_on else "关"]
	var cm_col := C_AMBER.to_html(false) if _cmd_open else C_DIM.to_html(false)
	var cm_txt := "  [url=cmd][color=#%s]指挥:%s[/color][/url]" % [cm_col, "开" if _cmd_open else "关"]
	var fc_col := C_AMBER.to_html(false) if _free_cam else C_DIM.to_html(false)
	var fc_txt := "  [url=freecam][color=#%s]3D:%s[/color][/url]" % [fc_col, "开" if _free_cam else "关"]
	var uv_mode := _native_unit_view_mode()
	var sc_on := _native_scope_active()
	var mv_txt := ""
	if sc_on:
		mv_txt = "  [url=scope][color=#%s]热成像[/color][/url]" % C_AMBER.to_html(false)
	elif uv_mode == 1:
		mv_txt = "  [url=unitview][color=#%s]第一人称[/color][/url]" % C_GOLD.to_html(false)
	elif uv_mode == 2:
		mv_txt = "  [url=unitview][color=#%s]第三人称[/color][/url]" % C_GOLD.to_html(false)
	elif _sel != null and _ok(_sel):
		mv_txt = "  [url=unitview][color=#%s]跟视[/color][/url]" % C_DIM.to_html(false)
	var bleed_s := ""
	var loss_s := ""
	var cq_top := _conq_node()
	if cq_top != null:
		var bl_v: Variant = cq_top.get("bleed")
		if (bl_v is Array or bl_v is PackedFloat32Array) and bl_v.size() >= 2:
			var any_bl := false
			var b_parts := PackedStringArray()
			for ti in n_t:
				var bv := float(bl_v[ti]) if ti < bl_v.size() else 0.0
				if bv >= 0.05:
					any_bl = true
					b_parts.append("[color=#%s]-%.1f[/color]" % [C_WARN.to_html(false), bv])
				else:
					b_parts.append("[color=#%s]0[/color]" % C_MUTE.to_html(false))
			if any_bl:
				bleed_s = " [color=#7e93a4]失血[/color]" + "/".join(b_parts)
		var lo_v: Variant = cq_top.get("lost")
		if lo_v is Array and (lo_v as Array).size() >= 2:
			var la := lo_v as Array
			var men_parts := PackedStringArray()
			var hull_parts := PackedStringArray()
			var men_sum := 0
			var hull_sum := 0
			for ti in n_t:
				var lm := 0
				var lh := 0
				if ti < la.size() and la[ti] is Dictionary:
					lm = int((la[ti] as Dictionary).get("men", 0))
					lh = int((la[ti] as Dictionary).get("hulls", 0))
				men_parts.append(str(lm))
				hull_parts.append(str(lh))
				men_sum += lm
				hull_sum += lh
			if men_sum > 0 or hull_sum > 0:
				loss_s = " [color=#4a5a68]·[/color] [color=#7e93a4]战损[/color]%s兵" % ":".join(men_parts)
				if hull_sum > 0:
					loss_s += " %s车" % ":".join(hull_parts)
	if _spec_new_ver != "":
		if _upd_lbl != null and is_instance_valid(_upd_lbl):
			_upd_lbl.text = "新版 %s · 请运行 检查Mod更新.cmd" % _spec_new_ver
			_upd_lbl.visible = true
	var pre := ""
	if word != "" and word != "胜利点":
		pre = "[color=#7e93a4]%s[/color] " % word
	var score_s := ""
	if n_t >= 3:
		var sp_parts := PackedStringArray()
		for ti in n_t:
			sp_parts.append("[color=#%s][b]%s[/b][/color][font_size=12][b]%d[/b][/font_size]" % [
				_team_hex(ti), _team_label(ti), int(vals[ti]) if ti < vals.size() else 0
			])
		score_s = " [color=#4a5a68]/[/color] ".join(sp_parts)
	else:
		score_s = "[color=#%s][b]%s[/b][/color] [font_size=12][b]%d[/b][/font_size] [color=#4a5a68]VS[/color] [font_size=12][b]%d[/b][/font_size] [color=#%s][b]%s[/b][/color]" % [
			_team_hex(0), _team_label(0), int(vals[0]), int(vals[1]), _team_hex(1), _team_label(1)
		]
	var kd_parts := PackedStringArray()
	var md_parts := PackedStringArray()
	for ti in n_t:
		var t_arr := _team_arr(ti)
		kd_parts.append(str(_team_downs(t_arr)))
		var mm := _avg_mind(t_arr)
		md_parts.append("[color=#%s]%.0f[/color]" % [_mood_col(mm).to_html(false), mm])
	var top_txt := "%s%s%s%s [color=#4a5a68]·[/color] [color=#7e93a4]击倒[/color]%s [color=#4a5a68]·[/color] [color=#7e93a4]士气[/color]%s%s%s%s%s%s" % [
		pre, score_s, bleed_s, loss_s, ":".join(kd_parts), "/".join(md_parts),
		sp_txt, ol_txt, cm_txt, fc_txt, mv_txt
	]
	if top_txt != _top_bb_prev:
		_top_bb_prev = top_txt
		_top_lbl.text = top_txt
	var ch_top: Variant = _chain()
	if ch_top != null and (ch_top as Object).has_method("map_info"):
		var mi_top: Variant = (ch_top as Object).call("map_info")
		if mi_top is Dictionary and not (mi_top as Dictionary).is_empty():
			var d_top := mi_top as Dictionary
			var tip_top := "%s [%s]\n%s" % [String(d_top.get("display", "")), String(d_top.get("tag", "")), String(d_top.get("brief", ""))]
			if _top_lbl.tooltip_text != tip_top:
				_top_lbl.tooltip_text = tip_top


func _intent_of() -> String:
	# 读征服节点上的"指挥官想打哪"。只调零参方法；有参的直接跳过，
	# 否则 Object.call 参数不匹配会每 2 秒刷一条引擎错误。
	if _t - _intent_at < 1.0:
		return _intent
	_intent_at = _t
	_intent = ""
	var cq := _conq_node()
	if cq == null or _conq_probe.is_empty():
		return _intent
	# 实测方法名：flags_summary / flags_wanted（want_flags、ai_pull 不存在）
	# 不取 held：它可能是"每点归哪队"的队号数组，会被误读成据点字母
	for m in ["flags_summary", "flags_wanted"]:
		if not bool(_conq_probe.get(m, false)):
			continue
		var r: Variant = cq.call(m)
		var txt := _flags_txt(r)
		if txt != "":
			_intent = txt
			return _intent
	return _intent


func _flags_txt(r: Variant) -> String:
	if r is Dictionary:
		return _flags_txt((r as Dictionary).values())
	# 原版自己算好的摘要（flags_summary 可能返回字符串）：直接采用
	if r is String or r is StringName:
		var t := String(r).strip_edges()
		if t.length() >= 2 and t.length() <= 24:
			return t
		return ""
	# 其余顶层只认数组：标量（权重/计数）直接当字母会读出假据点
	if not (r is Array):
		return ""
	var out := ""
	for e in (r as Array):
		var lt := ""
		if e is Node:
			var v: Variant = (e as Node).get("letter")
			if v is String or v is StringName:
				lt = String(v)
			if lt == "":
				var nm := String((e as Node).name)
				if nm.length() > 0:
					lt = nm.substr(0, 1)
		elif typeof(e) == TYPE_INT or typeof(e) == TYPE_FLOAT:
			lt = String.chr(65 + clampi(int(e), 0, 25))
		elif e is String or e is StringName:
			lt = String(e)
		lt = lt.strip_edges()
		if lt == "" or lt.length() > 2:
			continue
		if out != "":
			out += "/"
		out += lt
	if out == "":
		return ""
	return out + "点"


func _v3_of(v: Variant) -> Variant:
	if v is Vector3:
		return v
	if v is Node3D and is_instance_valid(v as Object):
		return (v as Node3D).global_position
	if v is Vector2:
		var v2 := v as Vector2
		return Vector3(v2.x, 0.0, v2.y)
	if v is Dictionary:
		var d := v as Dictionary
		for k in ["p", "pos", "at", "point", "global_position", "world", "centre", "center"]:
			if d.has(k):
				var r := _v3_of(d[k])
				if r != null:
					return r
	return null


func _extract_polylines(src: Variant, out: Array, cap: int) -> void:
	if src == null or out.size() >= cap:
		return
	if src is PackedVector3Array:
		var pv := src as PackedVector3Array
		if pv.size() >= 2:
			out.append(pv)
		return
	if src is Dictionary:
		var d := src as Dictionary
		for k in ["pts", "points", "path", "route", "line", "verts", "poly"]:
			if d.has(k):
				_extract_polylines(d[k], out, cap)
				return
		if d.has("a") and d.has("b"):
			var va: Variant = _v3_of(d["a"])
			var vb: Variant = _v3_of(d["b"])
			if va is Vector3 and vb is Vector3:
				var p2 := PackedVector3Array()
				p2.append(va as Vector3)
				p2.append(vb as Vector3)
				out.append(p2)
			return
		if d.has("from") and d.has("to"):
			var vf: Variant = _v3_of(d["from"])
			var vt: Variant = _v3_of(d["to"])
			if vf is Vector3 and vt is Vector3:
				var p3 := PackedVector3Array()
				p3.append(vf as Vector3)
				p3.append(vt as Vector3)
				out.append(p3)
			return
		for dv in d.values():
			if out.size() >= cap:
				return
			_extract_polylines(dv, out, cap)
		return
	if src is Array:
		var arr := src as Array
		if arr.is_empty():
			return
		# 判断是点序列 [Vector3/Node3D...] 还是嵌套序列
		var pv2 := PackedVector3Array()
		var direct_pts := true
		for e in arr:
			var pt: Variant = _v3_of(e)
			if pt is Vector3:
				pv2.append(pt as Vector3)
			else:
				direct_pts = false
				break
		if direct_pts:
			if pv2.size() >= 2:
				out.append(pv2)
			return
		for e2 in arr:
			if out.size() >= cap:
				return
			_extract_polylines(e2, out, cap)


func _extract_graph_lines(pts_v: Variant, adj_v: Variant, out: Array, cap: int) -> void:
	if not (pts_v is Array or pts_v is PackedVector3Array) or not (adj_v is Array or adj_v is Dictionary):
		return
	var n_pts: int = pts_v.size()
	if n_pts < 2:
		return
	var seen := {}
	if adj_v is Array:
		var adj := adj_v as Array
		for i in mini(n_pts, adj.size()):
			if out.size() >= cap:
				return
			var p0: Variant = _v3_of(pts_v[i])
			if not (p0 is Vector3):
				continue
			var nbrs: Variant = adj[i]
			if not (nbrs is Array or nbrs is PackedInt32Array):
				continue
			for jv in nbrs:
				var j := int(jv)
				if j < 0 or j >= n_pts or j == i:
					continue
				var ek := "%d:%d" % [mini(i, j), maxi(i, j)]
				if seen.has(ek):
					continue
				seen[ek] = true
				var p1: Variant = _v3_of(pts_v[j])
				if p1 is Vector3:
					var seg := PackedVector3Array()
					seg.append(p0 as Vector3)
					seg.append(p1 as Vector3)
					out.append(seg)
	elif adj_v is Dictionary:
		var ad := adj_v as Dictionary
		for kv in ad.keys():
			if out.size() >= cap:
				return
			var i := int(kv)
			if i < 0 or i >= n_pts:
				continue
			var p0d: Variant = _v3_of(pts_v[i])
			if not (p0d is Vector3):
				continue
			var nbrs2: Variant = ad[kv]
			if not (nbrs2 is Array or nbrs2 is PackedInt32Array):
				continue
			for jv2 in nbrs2:
				var j2 := int(jv2)
				if j2 < 0 or j2 >= n_pts or j2 == i:
					continue
				var ek2 := "%d:%d" % [mini(i, j2), maxi(i, j2)]
				if seen.has(ek2):
					continue
				seen[ek2] = true
				var p1d: Variant = _v3_of(pts_v[j2])
				if p1d is Vector3:
					var seg2 := PackedVector3Array()
					seg2.append(p0d as Vector3)
					seg2.append(p1d as Vector3)
					out.append(seg2)


func _find_radar_node() -> Node:
	if _radar_node != null and is_instance_valid(_radar_node):
		return _radar_node
	if _t < _radar_at:
		return null
	_radar_at = _t + 5.0
	if _game != null and is_instance_valid(_game):
		_radar_node = _find_script_node(_game, "rts_radar.gd")
	if _radar_node == null:
		var tr := get_tree()
		if tr != null and tr.root != null:
			_radar_node = _find_script_node(tr.root, "rts_radar.gd")
	return _radar_node


func _fac_kind_label(n: Node) -> String:
	var kv := _num(n, "kind", -1.0)
	var nm := String(n.name).to_lower()
	if nm.contains("medic") or _truthy(n.get("medic_tent")):
		return "医疗站"
	if nm.contains("radar"):
		return "雷达站"
	if nm.contains("factory"):
		return "车辆工厂"
	if nm.contains("barrack"):
		return "兵营"
	if nm.contains("heli"):
		return "停机坪"
	if nm.contains("research"):
		return "科研所"
	if nm.contains("silo"):
		return "导弹井"
	if kv >= 0.0:
		return "设施"
	return "设施"


func _refresh_strategic() -> void:
	if _t - _strat_at < STRAT_REFRESH:
		return
	_strat_at = _t
	_st_fob.clear()
	_st_post.clear()
	_st_trench.clear()
	_st_trench_pts.clear()
	_st_link.clear()
	_st_fac.clear()
	_st_convoy.clear()
	if _game == null or not is_instance_valid(_game):
		return
	var seen_fob := {}
	var seen_post := {}
	var seen_fac := {}

	var sup_v: Variant = _game.get("supply")
	var nets: Array = []
	if sup_v is Node and is_instance_valid(sup_v as Object):
		nets.append(sup_v as Node)
	else:
		_collect_script(_game, "logistics/supply_net.gd", nets, 2)

	# 1. FOB 与前哨（fob.gd 节点里带 post/outpost 标记的归为前哨，其余归为 FOB/基地）
	var fobs: Array = []
	_collect_script(_game, "logistics/fob.gd", fobs, 24)
	for n in nets:
		var fv: Variant = (n as Node).get("fobs")
		if fv is Array:
			for fn in (fv as Array):
				if fn != null and is_instance_valid(fn as Object) and fn is Node:
					fobs.append(fn)
	for n in fobs:
		if n == null or not is_instance_valid(n) or not (n is Node3D):
			continue
		var id := (n as Node).get_instance_id()
		if seen_fob.has(id):
			continue
		seen_fob[id] = true
		var tv: Variant = (n as Node).get("team")
		var tm := -1
		if typeof(tv) == TYPE_INT or typeof(tv) == TYPE_FLOAT:
			tm = int(tv)
		var is_out := _truthy((n as Node).get("outpost")) or _truthy((n as Node).get("post"))
		var nm_low := String((n as Node).name).to_lower()
		if nm_low.contains("outpost") or nm_low.contains("post"):
			is_out = true
		var pos3 := (n as Node3D).global_position
		var cont := _truthy((n as Node).get("contested"))
		var blt := _truthy((n as Node).get("built"))
		var dead_f := _num(n as Node, "hp", 1.0) <= 0.0
		if is_out:
			seen_post[id] = true
			_st_post.append({"p": pos3, "t": tm, "c": cont, "b": blt, "x": dead_f, "label": "前哨"})
		else:
			_st_fob.append({"p": pos3, "t": tm, "c": cont, "b": blt, "x": dead_f, "label": "FOB基地"})

	# 2. 前哨点、哨卡、路障、入口（outpost_block / supply.posts / supply.gates）
	var ops: Array = []
	_collect_script(_game, "logistics/outpost_block.gd", ops, 32)
	for n in ops:
		if not (n is Node3D):
			continue
		var oid := (n as Node).get_instance_id()
		if seen_post.has(oid):
			continue
		seen_post[oid] = true
		var otm := int(_num(n as Node, "side", _num(n as Node, "team", -1.0)))
		_st_post.append({
			"p": (n as Node3D).global_position, "t": otm, "c": false, "b": true,
			"x": _truthy((n as Node).get("blown")), "label": "哨站"
		})
	for n in nets:
		var pv: Variant = (n as Node).get("posts")
		if pv is Array:
			for pe in (pv as Array):
				var p3: Variant = _v3_of(pe)
				if p3 is Vector3:
					var ptm := -1
					var pb := true
					var pc := false
					var px := false
					if pe is Node and is_instance_valid(pe as Object):
						var pn := pe as Node
						if seen_post.has(pn.get_instance_id()):
							continue
						seen_post[pn.get_instance_id()] = true
						ptm = int(_num(pn, "team", -1.0))
						pb = _truthy(pn.get("built")) or ptm >= 0
						pc = _truthy(pn.get("contested"))
						px = _truthy(pn.get("blown")) or _num(pn, "hp", 1.0) <= 0.0
					elif pe is Dictionary:
						var pd := pe as Dictionary
						ptm = int(pd.get("team", -1))
					_st_post.append({"p": p3 as Vector3, "t": ptm, "c": pc, "b": pb, "x": px, "label": "前哨"})
		var gv: Variant = (n as Node).get("gates")
		if gv is Array:
			for ge in (gv as Array):
				var gp3: Variant = _v3_of(ge)
				if gp3 is Vector3:
					var gtm := -1
					if ge is Node and is_instance_valid(ge as Object):
						var gn2 := ge as Node
						if seen_post.has(gn2.get_instance_id()):
							continue
						seen_post[gn2.get_instance_id()] = true
						gtm = int(_num(gn2, "team", -1.0))
					elif ge is Dictionary:
						gtm = int((ge as Dictionary).get("team", -1))
					_st_post.append({"p": gp3 as Vector3, "t": gtm, "c": false, "b": true, "x": false, "label": "兵站入口"})

	# 原版雷达里的己方/敌方 FOB 兜底
	var rad := _find_radar_node()
	if rad != null:
		for rk in ["_own_fobs", "_enemy_fobs"]:
			var rfv: Variant = rad.get(rk)
			if rfv is Array and _st_fob.is_empty():
				for re2 in (rfv as Array):
					var rp3: Variant = _v3_of(re2)
					if rp3 is Vector3:
						var rtm := 0 if rk == "_own_fobs" else 1
						_st_fob.append({"p": rp3 as Vector3, "t": rtm, "c": false, "b": true, "x": false, "label": "FOB基地"})

	# 3. 设施（兵营/工厂/医疗帐篷/雷达）
	var facs: Array = []
	_collect_script(_game, "logistics/facility.gd", facs, 24)
	for n in nets:
		var fav: Variant = (n as Node).get("facilities")
		if fav is Array:
			for fa in (fav as Array):
				if fa is Node and is_instance_valid(fa as Object):
					facs.append(fa)
	for fn2 in facs:
		if fn2 == null or not is_instance_valid(fn2) or not (fn2 is Node3D):
			continue
		var fid := (fn2 as Node).get_instance_id()
		if seen_fac.has(fid):
			continue
		seen_fac[fid] = true
		if _num(fn2 as Node, "hp", 1.0) <= 0.0:
			continue
		var ftm := int(_num(fn2 as Node, "team", -1.0))
		_st_fac.append({
			"p": (fn2 as Node3D).global_position, "t": ftm,
			"b": _truthy((fn2 as Node).get("built")), "label": _fac_kind_label(fn2 as Node)
		})

	# 4. 补给线（优先从 supply_net 与 rts_radar 抽完整折线，不丢中途折点）
	var raw_routes: Array = []
	if rad != null:
		for rk2 in ["_routes", "_static_roads"]:
			_extract_polylines(rad.get(rk2), raw_routes, 96)
	for n in nets:
		for lk_key in ["links", "_base_roads", "_gate_roads", "spurs", "_land_runs", "rock_roads"]:
			_extract_polylines((n as Node).get(lk_key), raw_routes, 96)
	for pl in raw_routes:
		if pl is PackedVector3Array and (pl as PackedVector3Array).size() >= 2:
			_st_link.append({"pts": pl as PackedVector3Array, "cut": false})

	# 若链接只是 FOB/前哨/设施节点之间但尚未成线，按 supply.links 的对象引用补连
	if _st_link.is_empty():
		for n in nets:
			var lv: Variant = (n as Node).get("links")
			if lv is Array:
				for e in (lv as Array):
					if e is Array and (e as Array).size() >= 2:
						var p0a: Variant = _v3_of((e as Array)[0])
						var p1a: Variant = _v3_of((e as Array)[1])
						if p0a is Vector3 and p1a is Vector3:
							var pseg := PackedVector3Array()
							pseg.append(p0a as Vector3)
							pseg.append(p1a as Vector3)
							_st_link.append({"pts": pseg, "cut": false})

	# 活动补给车（supply._runs + 后勤/弹药车）
	for n in nets:
		var runs_v: Variant = (n as Node).get("_runs")
		if runs_v is Array:
			for rn in (runs_v as Array):
				var rp: Variant = _v3_of(rn)
				if rp is Vector3:
					var rtm2 := -1
					if rn is Dictionary:
						rtm2 = int((rn as Dictionary).get("team", -1))
					_st_convoy.append({"p": rp as Vector3, "t": rtm2, "label": "补给车队"})
	for v in _veh:
		if not _ok(v) or not (v is Node3D) or _flag(v, "dressing") or _flag(v, "dead") or _num(v, "hp", 0.0) <= 0.0:
			continue
		var vkd := _veh_kind_of(v)
		if vkd == "truck" or _veh_name(v).contains("弹药") or _veh_name(v).contains("补给"):
			var vtm2 := int(_num(v, "team", -1.0))
			_st_convoy.append({"p": (v as Node3D).global_position, "t": vtm2, "label": _veh_name(v)})

	# 5. 战壕与地堡（trench_runs.gd 的 loops/_raw/_chunk_raw/_gp+_gadj + game.trench 的 lines/runs/strokes/cells + bunkers）
	var trs: Array = []
	_collect_script(_game, "world/trench_runs.gd", trs, 12)
	var t_obj: Variant = _game.get("trench")
	if t_obj is Node and is_instance_valid(t_obj as Object) and not trs.has(t_obj):
		trs.append(t_obj as Node)
	for n in trs:
		for tk in ["loops", "_raw", "_chunk_raw", "lines", "runs", "strokes", "verts"]:
			_extract_polylines((n as Node).get(tk), _st_trench, 160)
		if _st_trench.size() < 120:
			_extract_graph_lines((n as Node).get("_gp"), (n as Node).get("_gadj"), _st_trench, 160)
	if _st_trench.is_empty() and t_obj is Node and is_instance_valid(t_obj as Object):
		var tn := t_obj as Node
		var cv2: Variant = tn.get("cells")
		var orig_v: Variant = tn.get("origin")
		var gn_f := _num(tn, "gn", 2.0)
		var orig := Vector3.ZERO
		if orig_v is Vector3:
			orig = orig_v as Vector3
		if cv2 is Dictionary:
			var cd := cv2 as Dictionary
			var stride := maxi(1, int(ceil(float(cd.size()) / 180.0)))
			var idx_c := 0
			for ck in cd.keys():
				if _st_trench_pts.size() >= 180:
					break
				if idx_c % stride != 0:
					idx_c += 1
					continue
				idx_c += 1
				var cp3: Variant = _v3_of(ck)
				if cp3 is Vector3:
					_st_trench_pts.append({"p": orig + (cp3 as Vector3) * gn_f, "kind": "trench"})
	# 地堡 / 工事点（game.bunkers / forts / towers）
	for gk in ["bunkers", "forts", "towers"]:
		var gv2: Variant = _game.get(gk)
		if gv2 is Array:
			for ge2 in (gv2 as Array):
				var gp4: Variant = _v3_of(ge2)
				if gp4 is Vector3:
					var g_lb := "地堡"
					if gk == "towers":
						g_lb = "哨塔"
					elif gk == "forts":
						g_lb = "野战工事"
					_st_trench_pts.append({"p": gp4 as Vector3, "kind": gk, "label": g_lb})


func _collect_script(n: Node, needle: String, out: Array, cap: int) -> void:
	out.append_array(indexed_nodes(n, needle, cap - out.size()))


func _tickets() -> Array:
	# 原生计分板的票数在 conquest 节点（rts_conquest.gd: tickets），不是 game.score（那是回合胜场）
	var cq := _conq_node()
	if cq == null:
		return []
	var v: Variant = cq.get("tickets")
	var tv := typeof(v)
	if tv != TYPE_ARRAY and tv != TYPE_PACKED_INT32_ARRAY and tv != TYPE_PACKED_FLOAT32_ARRAY and tv != TYPE_PACKED_INT64_ARRAY:
		return []
	if v.size() < 2:
		return []
	var out: Array = []
	for i in mini(v.size(), 3):
		var a: Variant = v[i]
		if typeof(a) != TYPE_INT and typeof(a) != TYPE_FLOAT:
			return []
		out.append(int(round(float(a))))
	return out


func _conq_node() -> Node:
	if _conq != null and is_instance_valid(_conq):
		return _conq
	if _game == null or _t < _conq_at:
		return null
	_conq_at = _t + 5.0
	# game.gd 自带 conquest 字段（spec_api 实测），优先直取；递归搜树只作兜底
	var cv: Variant = _game.get("conquest")
	if cv is Node and is_instance_valid(cv as Object):
		_conq = cv as Node
	if not is_instance_valid(_conq):
		var supply: Variant = _game.get("supply")
		if is_instance_valid(supply):
			var rc: Variant = supply.get("rts_conquest")
			if rc is Node and is_instance_valid(rc):
				_conq = rc
	if _conq == null:
		_conq = _find_script_node(_game, "rts_conquest.gd")
	_conq_probe.clear()
	if _conq != null and is_instance_valid(_conq):
		for md in _conq.get_method_list():
			var nm := String(md.get("name", ""))
			var ar: Variant = md.get("args", [])
			var n := 0
			if ar is Array:
				n = (ar as Array).size()
			_conq_probe[nm] = (n == 0)
	return _conq


func _find_script_node(n: Node, needle: String) -> Node:
	var found := indexed_nodes(n, needle, 1)
	return null if found.is_empty() else found[0]


func _team_downs(arr: Array) -> int:
	var n := 0.0
	for u in arr:
		if _ok(u):
			n += _rec(u, "downs", 0.0)
	return int(n)


func _render_ammo() -> void:
	if _ammo_wrap == null:
		return
	var sel_veh := (_sel != null and _ok(_sel) and _veh.has(_sel)) or (_sel_frozen and bool(_last_vm.get("veh", false)))
	# 士兵弹药已并进左栏（_ammo_bb），这里只在选中载具时出现：
	# 车载武器/装甲/履带读数是画出来的，文字表达不了
	var closed_key := _sel_name if _sel_name != "" else "__closed__"
	var show := sel_veh and _shown and _ammo_closed_name != closed_key
	(_ammo_wrap as Control).visible = show
	if show and _ammo_paint != null:
		var ah := 88.0 if sel_veh else 78.0
		if absf(_ammo_paint.custom_minimum_size.y - ah) > 0.5:
			_ammo_paint.custom_minimum_size = Vector2(COL_W - 18.0, ah)
			(_ammo_wrap as Control).reset_size()
			_layout()
		_ammo_paint.queue_redraw()


func _render_left() -> void:
	_refresh_duty()
	var ch_f: Variant = _chain()
	if ch_f != null:
		ch_f.set_facilities(_st_fob, _st_post, _st_fac)
	var n_t := _team_count()
	var tab := _left_tab_eff()
	if tab == 2 and n_t < 3:
		tab = 3
	_sync_left_tabs(tab)
	var pre := _intent_line()
	var txt := pre
	var first := true
	for ti in _teams():
		if tab == 3 or tab == ti:
			if not first:
				txt += "\n"
			first = false
			txt += _team_block(_team_label(ti), _team_color(ti), _team_arr(ti), ti)
	txt += _veh_block(-1 if tab == 3 else tab) + _ammo_bb(tab)
	if txt != _left_bb_prev:
		_left_bb_prev = txt
		_left_lbl.text = txt
		if _root != null:
			_fit_left_height(_root.size)


## 当前生效的阵营 Tab：0/1/2=单阵营，3=全部。手动点过就固定，否则跟随选中单位所在阵营
func _left_tab_eff() -> int:
	if _left_tab_manual:
		if _left_tab == 2 and _team_count() < 3:
			return 3
		return _left_tab
	if _sel != null and _ok(_sel):
		if _red_set.has(_sel):
			return 1
		if _green_set.has(_sel):
			return 2
		if _blue.has(_sel):
			return 0
		if _veh_set.has(_sel):
			var vt := _veh_team_of(_sel)
			if vt >= 0 and vt < _team_count():
				return vt
	return 3


func _set_left_tab(i: int) -> void:
	# 再点一次当前项 = 回到"跟随观察阵营"
	if _left_tab_manual and _left_tab == i:
		_left_tab_manual = false
	else:
		_left_tab = i
		_left_tab_manual = true
	_render_left()
	call_deferred("_fit_left_now")


func _sync_left_tabs(tab: int) -> void:
	var n_t := _team_count()
	for i in _left_tab_btns.size():
		var b: Button = _left_tab_btns[i]
		if b != null and is_instance_valid(b):
			if i == 0:
				b.text = _team_label(0)
			elif i == 1:
				b.text = _team_label(1)
			elif i == 2:
				b.visible = n_t >= 3
				b.text = _team_label(2)
			elif i == 3:
				b.text = "全部" if n_t >= 3 else "双方"
			_style_chip_btn(b, i == tab)
	if _left_tab_lbl != null and is_instance_valid(_left_tab_lbl):
		var tx := "固定" if _left_tab_manual else "跟随"
		if _left_tab_lbl.text != tx:
			_left_tab_lbl.text = tx


## 弹药并进左栏：原先是左下角一块独立小黑框，碎片化。
## 选中载具时仍用左下那块 —— 车载武器/装甲读数是画出来的，文字表达不了。
func _ammo_bb(tab: int) -> String:
	if _compact:
		return ""
	var us := _ammo_units()
	if us.is_empty():
		return ""
	var u_tm := _team_of(us[0] as Node)
	if tab != 3 and u_tm != tab:
		return ""                      # 这个阵营已经被 Tab 收起来了，不重复显示
	var col := _team_color(u_tm)
	var cs := _callsign_of(us[0])
	var head := "%d班 · 弹药" % (cs + 1) if cs >= 0 else "班组弹药"
	var amax := 1.0
	var sp := 0
	for u in us:
		amax = maxf(amax, _ammo_of(u))
		sp += int(_spare_of(u))
	var s := "[color=#8fa6b8][b]%s[/b][/color] [color=#5b6b7a]备弹 %d[/color]\n" % [head, sp]
	var n := 0
	for u in us:
		if n >= 6:
			break
		n += 1
		var a := _ammo_of(u)
		var k := clampf(a / amax, 0.0, 1.0) * 100.0
		var bc := col
		if k < 20.0:
			bc = C_BAD
		elif k < 45.0:
			bc = C_WARN
		s += "[url=%s][color=#%s]%s[/color] %s [color=#%s]%s[/color][/url]\n" % [
			String((u as Node).name), col.to_html(false), _mag_word(u),
			_bar(k, 5, bc, C_TRACK), bc.to_html(false), _cname(u as Node)]
	return s


func _intent_line() -> String:
	# 据点清单要新鲜：即使小地图那一帧没画（面板被收起/隐藏），这里也保证 5 秒一刷，
	# 否则"有没有据点"会读到上一局的空数组，把征服局误判成无据点。
	if _points_at < 0.0 or _t - _points_at > 5.0:
		_points_at = _t
		_collect_points()
	# 场上没有据点（capture_post）就不去读 flags_wanted：那种模式里这套数据即使有也是残留，
	# 显示成"占领 X点"属于编造。此时走几何兜底。
	if not _points.is_empty():
		var it := _intent_of()
		if it != "":
			return "[color=#8fa6b8]指挥官意图[/color] [color=#%s][b]%s[/b][/color] [color=#4f5f6c]占领[/color]\n" % [
				C_AMBER.to_html(false), it]
	# 无据点模式没有 flags_wanted 可读，退化为真实几何：红蓝重心方位 + 间距 + 近距接触人数。
	# 量名换成"红方在蓝方…"，不冒用"指挥官意图"四个字。
	var fr := _front_line()
	if fr == "":
		return ""
	return fr + "\n"


func _front_line() -> String:
	if _t - _front_at < 1.0:
		return _front
	_front_at = _t
	_front = ""
	if _game == null:
		return ""
	var bp: Array[Vector3] = []
	var rp: Array[Vector3] = []
	for u in _blue:
		if _ok(u) and _is_live(u) and u is Node3D:
			bp.append((u as Node3D).global_position)
	for u in _red:
		if _ok(u) and _is_live(u) and u is Node3D:
			rp.append((u as Node3D).global_position)
	if bp.is_empty() or rp.is_empty():
		return ""
	var ca := Vector3.ZERO
	for p in bp:
		ca += p
	ca /= float(bp.size())
	var cb := Vector3.ZERO
	for p in rp:
		cb += p
	cb /= float(rp.size())
	var dv := cb - ca
	dv.y = 0.0
	var d := dv.length()
	# 方位约定与小地图一致：北朝上（-Z 为北），东在右（+X 为东）
	var dir := "正对"
	if d >= 2.0:
		var ax := absf(dv.x) / d
		var az := absf(dv.z) / d
		var ew := "东" if dv.x >= 0.0 else "西"
		var ns := "南" if dv.z >= 0.0 else "北"
		if ax >= 0.78:
			dir = ew
		elif az >= 0.78:
			dir = ns
		else:
			dir = ew + ns
	# 25m 内能碰到敌人的蓝方人数：纯粹按坐标数出来的，代表"已经贴上了"
	var hot := 0
	for pa in bp:
		for pb in rp:
			if pa.distance_squared_to(pb) < 625.0:
				hot += 1
				break
	var s := ""
	if _points.is_empty() and _t - _match_t0 > 3.0:
		s = _cap("无据点", C_DIM, 0.12) + " "
	s += "[color=#8fa6b8]红方在蓝方[/color] [color=#%s][b]%s[/b][/color] [color=#4f5f6c]%dm[/color]" % [
		C_AMBER.to_html(false), dir, int(round(d))]
	if hot > 0:
		s += " [color=#%s]接触 %d[/color]" % [C_WARN.to_html(false), hot]
	_front = s
	return _front


func _urgent(u: Node) -> int:
	if not _is_live(u):
		return 9
	if _sel == u:
		return 0
	if _mind(u) < 26.0:
		return 1
	if _num(u, "suppression", 0.0) > 0.5:
		return 2
	if _hp(u) < 55.0:
		return 3
	return 5


func _order_team(arr: Array) -> Array:
	var out: Array = []
	for u in arr:
		if _ok(u):
			out.append(u)
	out.sort_custom(func(a, b): return _urgent(a) < _urgent(b))
	return out


func _team_block(title: String, col: Color, arr: Array, tm_override: int = -1) -> String:
	var s := "[color=#%s][b]%s[/b][/color] [color=#5b6b7a]%d/%d[/color]\n" % [
		col.to_html(false), title, _alive(arr), arr.size()
	]
	var tm_idx := tm_override if tm_override >= 0 else (1 if title == "红方" else (2 if title == "叛军" else 0))
	var ch: Dictionary = _cmd_chain.get(tm_idx, {})
	if not ch.is_empty():
		var org: Dictionary = ch.get("formation",{})
		var summary := str(ch.get("summary",""))
		if summary != "":
			s += "[color=#81c7ce]编制  %s[/color]\n" % summary
		var level := int(org.get("level",3))
		var cmd_bits: Array = []
		var co_uid := int(ch.get("co", 0))
		if co_uid != 0:
			var co_obj := instance_from_id(co_uid)
			if co_obj != null and _ok(co_obj):
				var con := co_obj as Node
				var cnm := _cname(con)
				if cnm.length() > 6:
					cnm = cnm.substr(0, 6)
				var st_tag := _co_style_of(tm_idx)
				var st_bb := ""
				if st_tag != "":
					st_bb = " [color=#d9a638][%s][/color]" % st_tag
				cmd_bits.append("[url=%s][color=#f2c759]◆%s[/color][color=#%s]%s[/color]%s[/url]" % [
					String(con.name), str(org.get("label","连")), col.to_html(false), cnm, st_bb
				])
		var pls: Dictionary = ch.get("platoons", {})
		var pkeys := pls.keys()
		pkeys.sort()
		var pl_shown := 0
		for pk in pkeys:
			if level < 3 or pl_shown >= 3:
				break
			var pd: Dictionary = pls[pk]
			var puid := int(pd.get("uid", 0))
			if puid == 0 or puid == co_uid:
				continue
			var po := instance_from_id(puid)
			if po != null and _ok(po):
				pl_shown += 1
				var pon := po as Node
				var pnm := _cname(pon)
				if pnm.length() > 6:
					pnm = pnm.substr(0, 6)
				var ptac_s := ""
				var ch_pl: Variant = _chain()
				if ch_pl != null and is_instance_valid(ch_pl as Object) and (ch_pl as Object).has_method("platoon_tactical_label"):
					var tlbl := String((ch_pl as Object).call("platoon_tactical_label", tm_idx, int(pk)))
					if tlbl != "" and tlbl != "待命":
						ptac_s = "[color=#f2c759][%s][/color]" % tlbl
				cmd_bits.append("[url=%s][color=#d9a638]★%d排[/color][color=#8fa6b8]%s[/color]%s[/url]" % [
					String(pon.name), int(pk) + 1, pnm, ptac_s
				])
		if not cmd_bits.is_empty():
			s += " ".join(cmd_bits) + "\n"
		if org.get("groups",[]).size() > 1:
			var labels := PackedStringArray()
			for group in org.groups:
				var part := "%d连 %d人" % [int(group.id)+1,int(group.men)]
				if int(group.main) >= 0:
					part += " 主%d排" % (int(group.main)+1)
				labels.append(part)
				if labels.size() == 2:
					s += "[color=#a7c9dc]%s[/color]\n" % "   ".join(labels)
					labels.clear()
			if not labels.is_empty():
				s += "[color=#a7c9dc]%s[/color]\n" % "   ".join(labels)
	# 抽屉收起后行数按"班组"算，所以上限可以放宽很多
	# 抽屉收起后，一行 = 一个班；上限按班组算（原先是按成员算）
	var cap := 6 if _compact else 8
	# 人数暴增时自动收缩：170 人局每队只留 8 行（按权重排序，留下的正是最该看的）
	if not _compact and _blue.size() + _red.size() + _green.size() > 100 and cap > 8:
		cap = 8
	var shown := 0
	var rest := 0
	for g in _group_squads(arr):
		var units: Array = g["units"]
		var sq: Variant = g["node"]
		var cs: int = int(g["cs"])
		if shown >= cap:
			rest += units.size()
			continue
		# 班组标题：班号 + 班长 + 凝聚力
		if sq != null and is_instance_valid(sq as Object):
			var node := sq as Node
			var head := _tile("%d" % (cs + 1), col)
			var ld := _leader_of(node)
			if ld != null and _ok(ld):
				var lname := _cname(ld)
				if lname.length() > 7:
					lname = lname.substr(0, 7)
				var dt := String(_duty.get(ld.get_instance_id(), ""))
				var mk := "★"
				if dt in ["连长","营长","团长"]:
					mk = "◆"
				elif dt == "排长":
					mk = "★★"
				head += "[color=#%s] %s%s[/color]" % [col.to_html(false), mk, lname]
			var coh := _cohesion_of(node)
			if coh >= 0.0:
				var cc := C_OK
				if coh < 35.0:
					cc = C_BAD
				elif coh < 65.0:
					cc = C_WARN
				head += " " + _bar(coh, 5, cc, C_TRACK) + "[color=#%s]凝%d[/color]" % [
					cc.to_html(false), int(round(coh))]
			var st := _squad_state(node)
			if st != "":
				head += " " + _cap(st, C_AMBER, 0.14)
			var ch3: Variant = _chain()
			if ch3 != null:
				var tg := String(ch3.tag_of(node))
				if tg != "":
					head += " [color=#d9a638][%s][/color]" % tg
			# 抽屉：标题整行可点；收起时只显示人数，展开才铺开成员
			var is_open := _sq_is_open(title, cs, units)
			var caret := "▾ " if is_open else "▸ "
			var hdr := "[url=sq:%s:%d][color=#7e93a4]%s[/color]%s[/url]" % [title, cs, caret, head]
			if not is_open:
				s += hdr + " [color=#44525e]%d人[/color]\n" % units.size()
				shown += 1
				continue
			s += hdr + "\n"
		var ordered := _order_team(units)
		for u in ordered:
			if _compact and _urgent(u) >= 5:
				rest += 1
				continue
			var nm := _cname(u)
			var uid_s := String(u.name)
			var role := _role_of(u)
			if not _is_live(u):
				s += "[url=%s][color=#46525d]▌ %s[/color] [color=#4a5a68]%s[/color][/url]\n" % [uid_s, _state_of(u), nm]
				continue
			var hp := _hp(u)
			var mind := _mind(u)
			var mc := _mood_col(mind)
			var mark := "▌"
			if _sel == u:
				mark = "▶"
			else:
				match String(_duty.get(u.get_instance_id(), "")):
					"连长":
						mark = "◆"
					"排长":
						mark = "★"
					"班长":
						mark = "☆"
			# 列顺序：定宽项（标记/条/数字/两字士气词）在前，变长的人名和兵种放最后。
			# 比例字体下靠空格补位永远对不齐（DOYLE 和 FROLOV 会差半格），只能这么排。
			s += "[url=%s][color=#%s]%s[/color] " % [uid_s, col.to_html(false), mark]
			s += _bar(hp, 5, Color(0.42, 0.86, 0.55), C_TRACK) + "%3d " % int(round(hp))
			s += _bar(mind, 5, mc, C_TRACK) + "%3d " % int(round(mind))
			s += "[color=#%s]%s[/color] " % [mc.to_html(false), _mood_word(mind)]
			s += "[color=#%s]%s[/color]" % [col.to_html(false), nm]
			if role != "":
				s += " [color=#5b6b7a]%s[/color]" % role
			s += "[/url]\n"
	if rest > 0:
		s += "[color=#4f5f6c]… 另有 %d 人[/color]\n" % rest
	return s


func _veh_key(v: Variant) -> int:
	if not _ok(v):
		return 9
	var vn := v as Node
	if _flag(vn, "dressing"):
		return 3
	var hp := _num(vn, "hp", 0.0)
	if _flag(vn, "dead") or hp <= 0.0:
		return 2
	var live_cr := 0
	for sl in _veh_crew_slots(vn):
		var sd := sl as Dictionary
		var cn: Variant = sd.get("node", null)
		if cn != null and _ok(cn) and _is_live(cn as Node) and bool(sd.get("alive", true)):
			live_cr += 1
	if live_cr == 0:
		return 1
	return 0


func _veh_word(raw: String) -> String:
	var k := raw.to_lower().strip_edges()
	for rule in VEH_WORD_RULES:
		var r: Array = rule
		if k.contains(String(r[0])):
			return String(r[1])
	if k == "":
		return "车辆"
	var out := raw.strip_edges()
	if out.length() > 8:
		out = out.substr(0, 8)
	return out


func _veh_kind_label(v: Node) -> String:
	var lb := _call0_s(v, "label", "")
	if lb != "":
		return lb
	if not _veh_kind_loaded:
		var kn: Variant = _call0(v, "_kind_names", null)
		if kn is Array and not (kn as Array).is_empty():
			_veh_kind_names = kn as Array
			_veh_kind_loaded = true
		else:
			var sc: Variant = v.get_script()
			if sc is GDScript:
				var cm: Dictionary = (sc as GDScript).get_script_constant_map()
				var knb: Variant = cm.get("KIND_NAME_BASE", null)
				if knb is Array and not (knb as Array).is_empty():
					_veh_kind_names = knb as Array
					_veh_kind_loaded = true
	var kv: Variant = v.get("kind")
	if typeof(kv) == TYPE_INT or typeof(kv) == TYPE_FLOAT:
		var ki := int(kv)
		if ki >= 0 and ki < _veh_kind_names.size():
			return String(_veh_kind_names[ki])
	return ""


func _veh_raw(v: Node) -> String:
	var kl0 := _veh_kind_label(v)
	if kl0 != "" and _veh_kw_hit(kl0):
		return kl0
	for k in ["display_name", "vehicle_type", "kind", "variant"]:
		var sv: Variant = v.get(k)
		if sv is String and String(sv).strip_edges() != "":
			return String(sv)
	var sf: Variant = v.get("scene_file_path")
	if sf is String and String(sf).strip_edges() != "":
		return String(sf).get_file().get_basename()
	var nm := String(v.name)
	if not nm.begins_with("@") and _veh_kw_hit(nm):
		return nm
	for ch in v.get_children():
		if ch == null or not is_instance_valid(ch):
			continue
		if _veh_kw_hit(String(ch.name)):
			return String(ch.name)
		if ch is MeshInstance3D:
			var mi: MeshInstance3D = ch
			if mi.mesh != null and mi.mesh.resource_path != "":
				var mp := mi.mesh.resource_path.get_file().get_basename()
				if _veh_kw_hit(mp):
					return mp
		if ch is Node3D:
			for g in ch.get_children():
				if g != null and is_instance_valid(g) and _veh_kw_hit(String(g.name)):
					return String(g.name)
	if kl0 != "":
		return kl0
	if nm.begins_with("@"):
		return ""
	return nm


func _veh_kw_hit(s: String) -> bool:
	var k := s.to_lower()
	for rule in VEH_WORD_RULES:
		var r: Array = rule
		if k.contains(String(r[0])):
			return true
	return false


# 对齐正式版 SoldierClass.Kind (0..17) 与 defilade-wiki-miniapp/src/data/art.js
# [原版 cards 名称列表, wiki 独立回退 render 文件名]
const SOLDIER_KIND_CARDS := {
	0:  [["rifleman"], "soldier-rifleman.webp"],
	1:  [["gunner"], "soldier-gunner.webp"],
	2:  [["marksman"], "soldier-marksman.webp"],
	3:  [["medic"], "soldier-medic.webp"],
	4:  [["support", "gunner"], "soldier-support.webp"],
	5:  [["rpg"], "soldier-rpg.webp"],
	6:  [["drone_op"], "soldier-drone.webp"],
	7:  [["mortar_team"], "soldier-mortar.webp"],
	8:  [["mortar_team"], "soldier-support.webp"],
	9:  [["medevac", "medic"], "soldier-medevac.webp"],
	10: [["engineer"], "soldier-engineer.webp"],
	11: [["engineer"], "soldier-engineer.webp"],
	12: [["rifleman"], "soldier-support.webp"],
	13: [["manpads", "rebels/sq_manpads"], "soldier-manpads.webp"],
	14: [["atgm", "rpg"], "soldier-atgm.webp"],
	15: [["atgm", "rpg"], "soldier-atgm.webp"],
	16: [["recon", "marksman"], "soldier-recon.webp"],
	17: [["recon", "marksman"], "soldier-recon.webp"],
}

# 对齐正式版 Vehicle.Kind (0..31) 与 defilade-wiki-miniapp/src/data/art.js
const VEH_KIND_CARDS := {
	0:  [["tank", "ui:TANK"], "veh-tank.webp"],
	1:  [["apc", "ui:APC"], "veh-apc.webp"],
	2:  [["m35_lorry", "supply_lorry"], "veh-truck.webp"],
	3:  [["grad", "red/grad"], "veh-grad.webp"],
	4:  [["technical", "ui:TECHNICAL"], "veh-technical.webp"],
	5:  [["howitzer", "artillery", "blue/artillery"], "veh-artillery.webp"],
	6:  [["hind"], "veh-hind.webp"],
	7:  [["leopard"], "veh-leopard.webp"],
	8:  [["bmp"], "veh-bmp.webp"],
	9:  [["bradley"], "veh-bradley.webp"],
	10: [["ammo_truck"], "veh-ammo-truck.webp"],
	11: [["radar_truck"], "veh-radar.webp"],
	12: [["t90"], "veh-t90.webp"],
	13: [["air_defence"], "veh-airdef.webp"],
	14: [["bridge_tank"], "veh-bridge.webp"],
	15: [[], "mark-apache.webp"],
	16: [["blackhawk"], "veh-blackhawk.webp"],
	17: [["apc", "ui:APC"], "veh-apc.webp"],
	18: [["tos"], "veh-tos.webp"],
	19: [["stryker"], "veh-stryker.webp"],
	20: [["btr"], "veh-btr.webp"],
	21: [["kozak"], "veh-kozak.webp"],
	22: [["maxxpro"], "veh-maxxpro.webp"],
	23: [["jeep"], "veh-jeep.webp"],
	24: [["excavator"], "veh-excavator.webp"],
	25: [["ugv"], "veh-ugv.webp"],
	26: [["scud"], "veh-scud.webp"],
	27: [["t72", "rebels/t72"], "veh-t72.webp"],
	28: [["katyusha"], "veh-katyusha.webp"],
	29: [["t90m", "red/t90m"], "veh-t90m.webp"],
	30: [["m1a2", "blue/m1a2"], "veh-m1a2.webp"],
	31: [["ka52"], "veh-ka52.webp"],
}


func _faction_dir_of(u: Node) -> String:
	var tm := _veh_team_of(u)
	if tm < 0:
		var tv: Variant = u.get("team")
		if typeof(tv) == TYPE_INT or typeof(tv) == TYPE_FLOAT:
			tm = int(tv)
	match _team_faction(tm):
		0: return "blue"
		1: return "red"
		2: return "rebels"
		_: return "red" if _red.has(u) else "blue"


func _season_dir() -> String:
	if _game != null and is_instance_valid(_game):
		var sc: Variant = _game.get_script()
		if sc is GDScript:
			var wv: Variant = (sc as GDScript).get("winter")
			if wv != null and bool(wv):
				return "snow"
			var gv: Variant = (sc as GDScript).get("grass")
			if gv != null and bool(gv):
				return "grass"
	return ""


func _soldier_cls_kind_of(u: Node) -> int:
	var cv: Variant = u.get("cls")
	if cv is Object and is_instance_valid(cv as Object):
		var kv: Variant = (cv as Object).get("kind")
		if typeof(kv) == TYPE_INT or typeof(kv) == TYPE_FLOAT:
			var ki := int(kv)
			if ki >= 0 and ki <= 17:
				return ki
	var rv: Variant = u.get("record")
	if rv is Object and is_instance_valid(rv as Object):
		var rlv: Variant = (rv as Object).get("role")
		if typeof(rlv) == TYPE_INT or typeof(rlv) == TYPE_FLOAT:
			var ri := int(rlv)
			if ri >= 0 and ri <= 17:
				return ri
	return -1


func _photo_for(u: Node) -> Texture2D:
	# 优先加载原版 Assets/UI/cards/<阵营>/<季节>/<name>.png；缺失项（如阿帕奇、支援兵、特定阵营车型等）
	# 自动回退至源自 defilade-wiki-miniapp 的 Defilade-spectator/cards/*.webp 素材，杜绝错图与「无图像」。
	if u == null or not is_instance_valid(u):
		return _last_photo
	var fdir := _faction_dir_of(u)
	var sdir := _season_dir()
	var cands: Array = []
	var wiki_fb := ""
	if _veh.has(u):
		var kv: Variant = u.get("kind")
		if (typeof(kv) == TYPE_INT or typeof(kv) == TYPE_FLOAT) and VEH_KIND_CARDS.has(int(kv)):
			var spec: Array = VEH_KIND_CARDS[int(kv)]
			cands = (spec[0] as Array).duplicate()
			wiki_fb = String(spec[1])
		else:
			var vnm := _veh_name(u)
			var vraw := _veh_raw(u).to_lower()
			match _veh_kind_of(u):
				"digger":
					cands = ["excavator"]
					wiki_fb = "veh-excavator.webp"
				"tank":
					if vraw.contains("t90m") or vraw.contains("t-90m"):
						cands = ["t90m", "red/t90m", "t90"]
						wiki_fb = "veh-t90m.webp"
					elif vraw.contains("m1a2") or vraw.contains("abrams"):
						cands = ["m1a2", "blue/m1a2", "leopard"]
						wiki_fb = "veh-m1a2.webp"
					elif vraw.contains("t72") or vraw.contains("t-72"):
						cands = ["t72", "rebels/t72", "t90"]
						wiki_fb = "veh-t72.webp"
					elif vraw.contains("bridge"):
						cands = ["bridge_tank"]
						wiki_fb = "veh-bridge.webp"
					elif fdir == "rebels":
						cands = ["t72", "rebels/t72", "tank", "ui:TANK"]
						wiki_fb = "veh-t72.webp"
					elif fdir == "red":
						cands = ["t90", "t90m", "tank", "ui:TANK"]
						wiki_fb = "veh-t90.webp"
					else:
						cands = ["leopard", "m1a2", "tank", "ui:TANK"]
						wiki_fb = "veh-leopard.webp"
				"ifv":
					if vraw.contains("bmp") or vnm.contains("BMP") or fdir == "red":
						cands = ["bmp", "bradley", "ui:APC"]
						wiki_fb = "veh-bmp.webp"
					else:
						cands = ["bradley", "bmp", "ui:APC"]
						wiki_fb = "veh-bradley.webp"
				"apc":
					if vraw.contains("airdef") or vraw.contains("air_def") or vraw.contains("sam") or vnm.contains("防空"):
						cands = ["air_defence"]
						wiki_fb = "veh-airdef.webp"
					elif vraw.contains("stryker") or vnm.contains("斯特赖克"):
						cands = ["stryker", "apc", "ui:APC"]
						wiki_fb = "veh-stryker.webp"
					elif vraw.contains("kozak") or vnm.contains("哥萨克"):
						cands = ["kozak", "apc", "ui:APC"]
						wiki_fb = "veh-kozak.webp"
					elif vraw.contains("maxxpro") or vnm.contains("防雷"):
						cands = ["maxxpro", "apc", "ui:APC"]
						wiki_fb = "veh-maxxpro.webp"
					elif vraw.contains("btr") or vnm.contains("BTR"):
						cands = ["btr", "apc", "ui:APC"]
						wiki_fb = "veh-btr.webp"
					else:
						cands = ["apc", "ui:APC"]
						wiki_fb = "veh-apc.webp"
				"artillery":
					if vraw.contains("tos") or vnm.contains("TOS"):
						cands = ["tos"]
						wiki_fb = "veh-tos.webp"
					elif vraw.contains("scud") or vnm.contains("飞毛腿"):
						cands = ["scud"]
						wiki_fb = "veh-scud.webp"
					elif vraw.contains("katyusha") or vraw.contains("bm13") or vnm.contains("喀秋莎"):
						cands = ["katyusha"]
						wiki_fb = "veh-katyusha.webp"
					elif vnm.contains("冰雹") or vraw.contains("grad"):
						cands = ["grad", "red/grad"]
						wiki_fb = "veh-grad.webp"
					else:
						cands = ["howitzer", "artillery", "blue/artillery"]
						wiki_fb = "veh-artillery.webp"
				"truck":
					if vnm.contains("弹药") or vraw.contains("ammo"):
						cands = ["ammo_truck"]
						wiki_fb = "veh-ammo-truck.webp"
					elif vnm.contains("雷达") or vraw.contains("radar"):
						cands = ["radar_truck"]
						wiki_fb = "veh-radar.webp"
					else:
						cands = ["m35_lorry", "supply_lorry"]
						wiki_fb = "veh-truck.webp"
				"technical":
					cands = ["technical", "ui:TECHNICAL"]
					wiki_fb = "veh-technical.webp"
				"jeep":
					cands = ["jeep"]
					wiki_fb = "veh-jeep.webp"
				"ugv":
					cands = ["ugv"]
					wiki_fb = "veh-ugv.webp"
				"heli":
					if vraw.contains("apache") or vraw.contains("ah-64") or vraw.contains("ah64") or vnm.contains("阿帕奇"):
						cands = []
						wiki_fb = "mark-apache.webp"
					elif vraw.contains("ka52") or vraw.contains("ka-52") or vnm.contains("卡-52"):
						cands = ["ka52"]
						wiki_fb = "veh-ka52.webp"
					elif vraw.contains("blackhawk") or vraw.contains("uh-60") or vnm.contains("黑鹰"):
						cands = ["blackhawk"]
						wiki_fb = "veh-blackhawk.webp"
					else:
						cands = ["hind"]
						wiki_fb = "veh-hind.webp"
	else:
		var sk := _soldier_cls_kind_of(u)
		if sk >= 0 and SOLDIER_KIND_CARDS.has(sk):
			var sspec: Array = SOLDIER_KIND_CARDS[sk]
			cands = (sspec[0] as Array).duplicate()
			wiki_fb = String(sspec[1])
		else:
			var r := _role_of(u)
			if r.contains("机枪"):
				cands = ["gunner"]
				wiki_fb = "soldier-gunner.webp"
			elif r.contains("工兵") or r.contains("工程") or r.contains("乘员"):
				cands = ["engineer"]
				wiki_fb = "soldier-engineer.webp"
			elif r.contains("后送") or r.contains("救护"):
				cands = ["medevac", "medic"]
				wiki_fb = "soldier-medevac.webp"
			elif r.contains("医"):
				cands = ["medic", "medevac"]
				wiki_fb = "soldier-medic.webp"
			elif r.contains("迫击"):
				cands = ["mortar_team"]
				wiki_fb = "soldier-mortar.webp"
			elif r.contains("支援") or r.contains("搬运"):
				cands = ["support", "gunner"]
				wiki_fb = "soldier-support.webp"
			elif r.contains("防空"):
				cands = ["manpads", "rebels/sq_manpads"]
				wiki_fb = "soldier-manpads.webp"
			elif r.contains("火箭"):
				cands = ["rpg", "atgm"]
				wiki_fb = "soldier-rpg.webp"
			elif r.contains("反坦克"):
				cands = ["atgm", "rpg"]
				wiki_fb = "soldier-atgm.webp"
			elif r.contains("狙") or r.contains("观察") or r.contains("侦察"):
				cands = ["recon", "marksman"]
				wiki_fb = "soldier-recon.webp"
			elif r.contains("精确"):
				cands = ["marksman", "recon"]
				wiki_fb = "soldier-marksman.webp"
			elif r.contains("无人机"):
				cands = ["drone_op"]
				wiki_fb = "soldier-drone.webp"
			else:
				cands = ["rifleman"]
				wiki_fb = "soldier-rifleman.webp"

	# 1. 优先尝试原版对应阵营/季节卡面（含根路径兜底）
	for fn in cands:
		var tex := _card_tex(String(fn), fdir, sdir)
		if tex != null:
			_last_photo = tex
			return tex
	# 2. 原版无独立图（如 AH-64 / 支援兵 / 特定机型）或资源缺失时，使用 wiki-miniapp 同源高清素材
	if wiki_fb != "":
		var wtex := _card_tex("wiki:" + wiki_fb, fdir, sdir)
		if wtex != null:
			_last_photo = wtex
			return wtex
	_last_photo = null
	return null


func _card_tex(fn: String, fdir: String = "", sdir: String = "") -> Texture2D:
	var ckey := "%s|%s|%s" % [fn, fdir, sdir]
	if _photo_cache.has(ckey):
		return _photo_cache[ckey] as Texture2D
	var tex: Texture2D = null
	if fn.begins_with("wiki:"):
		var wname := fn.substr(5)
		var base_dir := OS.get_executable_path().get_base_dir()
		var abs_path := base_dir.path_join("Defilade-spectator/cards/" + wname)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
		if tex == null and ResourceLoader.exists("res://Defilade-spectator/cards/" + wname):
			var wr: Variant = load("res://Defilade-spectator/cards/" + wname)
			if wr is Texture2D:
				tex = wr
	elif fn.begins_with("ui:"):
		var ukey := "res://Assets/units UI/%s.png" % fn.substr(3)
		if ResourceLoader.exists(ukey):
			var ur: Variant = load(ukey)
			if ur is Texture2D:
				tex = ur
	else:
		var paths: Array = []
		if fn.contains("/"):
			paths.append("res://Assets/UI/cards/%s.png" % fn)
		else:
			if fdir != "" and sdir != "":
				paths.append("res://Assets/UI/cards/%s/%s/%s.png" % [fdir, sdir, fn])
			if fdir != "":
				paths.append("res://Assets/UI/cards/%s/%s.png" % [fdir, fn])
			paths.append("res://Assets/UI/cards/%s.png" % fn)
		for p_v in paths:
			var p := String(p_v)
			if ResourceLoader.exists(p):
				var r: Variant = load(p)
				if r is Texture2D:
					tex = r
					break
	_photo_cache[ckey] = tex
	return tex


func _fit_photo_rect(tex: Texture2D, box: Rect2) -> Rect2:
	if tex == null:
		return box
	var tw := float(tex.get_width())
	var th := float(tex.get_height())
	if tw <= 0.0 or th <= 0.0 or box.size.x <= 0.0 or box.size.y <= 0.0:
		return box
	var scale := minf(box.size.x / tw, box.size.y / th)
	var rw := tw * scale
	var rh := th * scale
	return Rect2(
		box.position.x + (box.size.x - rw) * 0.5,
		box.position.y + (box.size.y - rh) * 0.5,
		rw, rh
	)
func _veh_name(v: Node) -> String:
	var raw := _veh_raw(v)
	if raw == "":
		return "车辆"
	return _veh_word(raw)


func _vmax_for(v: Node) -> float:
	var mh := _call0_f(v, "max_hp", -1.0)
	if mh > 0.0:
		return mh
	var a: float = float(_vmax.get(String(v.name), 0.0))
	var kd: String = String(_vkind.get(String(v.name), ""))
	var b: float = float(_vmax_kind.get(kd, 0.0))
	var m := maxf(a, b)
	if m <= 0.0:
		m = 200.0
	return m


func _veh_team_of(v: Variant) -> int:
	var tv: Variant = (v as Node).get("team")
	if typeof(tv) == TYPE_FLOAT or typeof(tv) == TYPE_INT:
		return int(tv)
	return -1


## only >= 0 时只列该阵营的载具（跟随左栏 Tab），-1 = 全部
func _veh_block(only: int = -1) -> String:
	if _veh.is_empty():
		return ""
	var okc := 0
	var real := 0
	for v in _veh:
		if not _ok(v):
			continue
		if only >= 0 and _veh_team_of(v) != only:
			continue
		var kk0 := _veh_key(v)
		# 无名空壳（@CharacterBody3D@xxxxx，场景预置/车厢挂件）不算进分母
		if kk0 == 1 and _veh_raw(v) == "":
			continue
		real += 1
		if kk0 == 0:
			okc += 1
	var s := "[color=#8fa6b8][b]车组[/b][/color] [color=#5b6b7a]%d/%d[/color]\n" % [okc, real]
	# 全员没上车时不再列 6 行「0人」，只留一行状态，给左侧面板腾高度
	if okc == 0:
		return "[color=#8fa6b8][b]车组[/b][/color] [color=#5b6b7a]0/%d（无乘员）[/color]\n" % real
	var cap := 3 if _compact else 6
	var i := 0
	var folded := 0
	for v in _veh:
		if not _ok(v):
			continue
		if only >= 0 and _veh_team_of(v) != only:
			continue
		var kk := _veh_key(v)
		if kk >= 2 and not _compact:
			folded += 1
			continue
		# 空车 / 地图装饰残骸不占版面
		if kk >= 3:
			continue
		if kk == 1 and not _compact and _veh_raw(v) == "":
			folded += 1
			continue
		if i >= cap:
			folded += 1
			continue
		i += 1
		var tv: Variant = v.get("team")
		var team := -1
		if typeof(tv) == TYPE_FLOAT or typeof(tv) == TYPE_INT:
			team = int(tv)
		var col := _team_color(team) if team >= 0 else C_DIM
		var hp := _num(v, "hp", -1.0)
		var mx := _vmax_for(v)
		var crew := 0
		for sl_b in _veh_crew_slots(v as Node):
			var sd_b := sl_b as Dictionary
			var cn_b: Variant = sd_b.get("node", null)
			if cn_b != null and _ok(cn_b) and _is_live(cn_b as Node) and bool(sd_b.get("alive", true)):
				crew += 1
		var sel_mk := "▶" if _sel == v else "▌"
		s += "[url=veh:%s][color=#%s]%s[/color]%s " % [
			String((v as Node).name), col.to_html(false), sel_mk, _veh_name(v)
		]
		if hp > 0.0:
			var trk_l := _veh_track_info(v as Node)
			var bcol := col.lightened(0.22)
			if bool(trk_l.get("any", false)) or _veh_tyre_bad(v as Node) > 0 or _truthy(v.get("fuel_dry")):
				bcol = C_WARN
			s += _bar(clampf(hp / mx * 100.0, 0.0, 100.0), 5, bcol, C_TRACK)
			s += "%4d" % int(hp)
			if bool(trk_l.get("any", false)):
				s += " [color=#f27a54]断履[/color]"
			elif _truthy(v.get("fuel_dry")):
				s += " [color=#f27a54]断油[/color]"
		else:
			s += "[color=#6b4a44]残骸[/color]   "
		s += " [color=#5b6b7a]%d人[/color][/url]\n" % crew
	if folded > 0:
		s += "[color=#4f5f6c]… 另有 %d 辆[/color]\n" % folded
	return s


# ------------------------------------------------------------------ 击杀排行榜

func _kills_of(u: Node) -> int:
	var rec := int(_rec(u, "downs", 0.0))
	var mine := int(_my_kills.get(String(u.name), 0))
	return maxi(rec, mine)


func _render_rank() -> void:
	var rows: Array = []
	for u in _all_units():
		if not _ok(u):
			continue
		var d := _kills_of(u)
		# 原生 record.hulls 现场不一定实时更新，取"原生 vs 自己归因"的较大值
		var h := maxi(int(_rec(u, "hulls", 0.0)), int(_my_hulls.get(String(u.name), 0)))
		if d <= 0 and h <= 0:
			continue
		rows.append({
			"u": u, "d": d, "h": h,
			"w": int(_rec(u, "wounded", 0.0)), "is_v": false
		})
	for v in _veh:
		if not _ok(v) or _flag(v, "dressing"):
			continue
		var vs := _veh_combat_stats(v)
		var vd := int(vs.get("downs", 0))
		var vh := int(vs.get("hulls", 0))
		if vd <= 0 and vh <= 0:
			continue
		rows.append({
			"u": v, "d": vd, "h": vh,
			"w": int(vs.get("wounded", 0)), "is_v": true
		})
	# 毁一辆车按三个击倒算权重，否则反坦克手永远排不到前面
	rows.sort_custom(func(a, b):
		return (int(a["d"]) + int(a["h"]) * 3) > (int(b["d"]) + int(b["h"]) * 3)
	)
	if _rank_head_lbl != null:
		_rank_head_lbl.text = "击杀榜 · %d项" % rows.size()
	var s := "[color=#%s]   名次 单位       击杀 · 毁车 · 伤[/color]\n" % C_HEAD.to_html(false)
	if rows.is_empty():
		s += "[color=#44525e]暂无击倒\n只有取得战果的士兵或战车上榜[/color]"
	else:
		var i := 0
		for r in rows:
			if i >= 7:
				break
			i += 1
			var u: Node = r["u"]
			var is_v_row := bool(r.get("is_v", false))
			var col: Color = C_BLUE
			if _red.has(u) or (is_v_row and int(_num(u, "team", -1.0)) == 1):
				col = C_RED
			var rank_col := C_DIM
			if i == 1:
				rank_col = C_GOLD
			elif i == 2:
				rank_col = C_STEEL
			elif i == 3:
				rank_col = Color(0.80, 0.58, 0.38, 1.0)
			var mark := "▶" if _sel == u else " "
			var h_hex := C_HEAD.to_html(false) if int(r["h"]) == 0 else C_STEEL.to_html(false)
			var w_hex := C_HEAD.to_html(false) if int(r["w"]) == 0 else C_WARN.to_html(false)
			var lbl_nm := _veh_name(u).substr(0, 7) if is_v_row else _cname(u)
			var tag := "[车]" if is_v_row else _squad_tag(u)
			s += "[url=%s][color=#%s]%d[/color]%s[color=#%s]%s[/color]" % [
				String(u.name), rank_col.to_html(false), i, mark, col.to_html(false), lbl_nm.rpad(7)
			]
			if tag != "":
				s += "[color=#3f4f5c]%s[/color]" % tag
			s += " [color=#%s][b]%2d[/b][/color][color=#33414d] · [/color][color=#%s]%2d[/color][color=#33414d] · [/color][color=#%s]%2d[/color][/url]\n" % [
				C_INK.to_html(false), int(r["d"]), h_hex, int(r["h"]), w_hex, int(r["w"])
			]
	if s != _rank_bb_prev:
		_rank_bb_prev = s
		_rank_lbl.text = s


func _render_rescue() -> void:
	var rows: Array = []
	for u in _all_units():
		if not _ok(u):
			continue
		var rv := int(_rec(u, "revives", 0.0))
		if rv <= 0:
			continue
		rows.append({"u": u, "r": rv, "c": int(_rec(u, "captures", 0.0))})
	rows.sort_custom(func(a, b): return int(a["r"]) > int(b["r"]))
	if _rescue_head_lbl != null:
		_rescue_head_lbl.text = "救援榜 · %d人" % rows.size()
	var s := "[color=#%s]   单位       救起 · 占领[/color]\n" % C_HEAD.to_html(false)
	if rows.is_empty():
		s += "[color=#44525e]暂无救援\n拉回倒地队友才上榜[/color]"
	else:
		var i := 0
		for r in rows:
			if i >= 5:
				break
			i += 1
			var u: Node = r["u"]
			var col: Color = C_BLUE
			if _red.has(u):
				col = C_RED
			var mark := "▶" if _sel == u else " "
			s += "[url=%s]%s[color=#%s]%s[/color] [color=#%s][b]%2d[/b][/color][color=#33414d] · [/color][color=#%s]%2d[/color][/url]\n" % [
				String(u.name), mark, col.to_html(false), _cname(u).rpad(8),
				C_OK.to_html(false), int(r["r"]), C_STEEL.to_html(false), int(r["c"])
			]
	if s != _rescue_bb_prev:
		_rescue_bb_prev = s
		_rescue_lbl.text = s


# ------------------------------------------------------------------ 击杀播报

func _render_feed() -> void:
	var kf0 := Time.get_ticks_usec()
	if _feed_head_lbl != null:
		_feed_head_lbl.text = "击杀播报 · %d" % _feed_rows.size()
	var s := ""
	if _feed_rows.is_empty():
		s += "[color=#44525e]暂无击杀[/color]"
	else:
		for r in _feed_rows:
			var age: float = _t - float(r["t"])
			var fade := clampf((FEED_LIFE - age) / 8.0, 0.0, 1.0)
			var vc: Color = r["vc"]
			var how := String(r.get("how", ""))
			if String(r.get("kind", "kill")) == "leader":
				var kc2: Color = r["kc"]
				s += "[color=#%s]%s[/color] [color=#8fa6b8]接替指挥[/color]\n" % [
					_dark(kc2, fade), String(r["v"])
				]
				continue
			if String(r.get("kind", "kill")) == "cmd":
				var kc3: Color = r.get("vc", C_BLUE)
				var vid_c := String(r.get("vid", ""))
				var who_c := "[color=#%s]%s[/color]" % [_dark(kc3, fade), String(r["v"])]
				if vid_c != "":
					who_c = "[url=%s]%s[/url]" % [vid_c, who_c]
				s += "%s [color=#f2c759]接任%s[/color]\n" % [who_c, String(r["k"])]
				continue
			if bool(r.get("has", false)):
				var kc: Color = r["kc"]
				var k_txt := String(r["k"])
				var v_txt := String(r["v"])
				var kid := String(r.get("kid", ""))
				var vid := String(r.get("vid", ""))
				var k_str := "[color=#%s]%s[/color]" % [_dark(kc, fade), k_txt]
				if kid != "":
					k_str = "[url=%s]%s[/url]" % [kid, k_str]
				var v_str := "[color=#%s]%s[/color]" % [_dark(vc, fade), v_txt]
				if vid != "":
					v_str = "[url=%s]%s[/url]" % [vid, v_str]
				var w_tag := ""
				if String(r.get("w", "")) == "击毁":
					w_tag = " [color=#f87171]击毁[/color]"
				s += "%s [color=#5b6b7a]▸[/color] %s%s" % [k_str, v_str, w_tag]
				if how != "" and how != "未知":
					s += " [color=#4a5a68]%s[/color]" % how
				var dd := int(r.get("dist", 0))
				if dd > 0:
					s += " [color=#4f5f6c]· %dm[/color]" % dd
				s += "\n"
			else:
				var vid2 := String(r.get("vid", ""))
				var v_str2 := "[color=#%s]%s[/color]" % [_dark(vc, fade), String(r["v"])]
				if vid2 != "":
					v_str2 = "[url=%s]%s[/url]" % [vid2, v_str2]
				s += "%s [color=#6b7d8d]%s[/color]\n" % [v_str2, String(r.get("w", "被击倒"))]
	if s != _feed_bb_prev:
		_feed_bb_prev = s
		_feed_lbl.text = s
	if _perf_mon != null:
		_perf_mon.end("killfeed", kf0)


func _dark(c: Color, f: float) -> String:
	var k := 0.35 + 0.65 * f
	var out := Color(c.r * k, c.g * k, c.b * k, 1.0)
	return out.to_html(false)


# ------------------------------------------------------------------ 选中详情

func _render_detail() -> void:
	if _sel == null and not _sel_frozen:
		if _detail_wrap != null:
			(_detail_wrap as Control).visible = false
		return
	var is_veh_sel := (_sel_frozen and bool(_last_vm.get("veh", false))) or (_sel != null and _ok(_sel) and _veh.has(_sel))
	if _card != null:
		var def_h := 344.0 if is_veh_sel else 296.0
		var target_h := def_h
		if _sel_frozen:
			target_h = float(_last_vm.get("card_h", def_h))
		else:
			var vm_now := _card_vm()
			target_h = float(vm_now.get("card_h", def_h))
		if absf(_card.custom_minimum_size.y - target_h) > 0.5:
			_card.custom_minimum_size = Vector2(HC_W, target_h)
	if _sel_frozen or (_sel != null and not is_instance_valid(_sel)):
		# 选中的单位被游戏回收（载具炸毁后节点销毁）：卡片保持最后一帧，
		# 由 _draw_card 的"冻结"分支画出来，不撤卡。
		_sel_frozen = true
		if _detail_wrap != null:
			(_detail_wrap as Control).visible = true
		_set_state(_detail, ST_HOLD, 0.0, 0.0, 0.0)
		if _ctrl_pill != null:
			_set_state(_ctrl_pill, ST_ON, 10.0, 5.0)
		if _ctrl_lbl != null:
			_ctrl_lbl.text = "已销毁 · 常驻冻结"
		if _ctrl_icon != null:
			_ctrl_icon.color = Color(0.85, 0.45, 0.36, 0.90)
		if _ctrl_sw != null:
			_ctrl_sw.color = Color(0.10, 0.11, 0.13, 0.85)
		if _pin_btn != null:
			_pin_btn.text = "常驻" if _sel_pin else "锁定"
			_style_chip_btn(_pin_btn, _sel_pin)
		if _view_btn != null:
			_view_btn.visible = false
		if _scope_btn != null:
			_scope_btn.visible = false
		if _card != null:
			_card.queue_redraw()
		(_detail_wrap as Control).update_minimum_size()
		(_detail_wrap as Control).reset_size()
		_layout()
		return
	if not _ok(_sel):
		return
	if not (_detail_wrap as Control).visible:
		(_detail_wrap as Control).visible = true
	# 状态语义：倒地 / 投降 → HOT（现在最该看），其余 ON
	var st_hot := _flag(_sel, "downed") or _flag(_sel, "surrendered")
	var pane_state := ST_ON
	if st_hot:
		pane_state = ST_HOT
	_set_state(_detail, pane_state, 0.0, 0.0, 0.0)
	var following := (_cam_follow != null and is_instance_valid(_cam_follow) and _cam_follow == _sel)
	if _ctrl_pill != null:
		_set_state(_ctrl_pill, ST_HOLD if following else ST_ON, 10.0, 5.0)
	if _ctrl_lbl != null:
		if following:
			_ctrl_lbl.text = "跟随观察中"
		elif _veh.has(_sel):
			_ctrl_lbl.text = "装甲常驻中" if _sel_pin else "跟随观察"
		else:
			_ctrl_lbl.text = "跟随观察"
	if _ctrl_icon != null:
		_ctrl_icon.color = Color(0.95, 0.72, 0.30, 0.95) if following else Color(0.62, 0.66, 0.70, 0.62)
	if _ctrl_sw != null:
		if following:
			_ctrl_sw.color = Color(0.85, 0.65, 0.22, 0.92)
		else:
			_ctrl_sw.color = Color(0.10, 0.11, 0.13, 0.85)
	if _pin_btn != null:
		_pin_btn.text = "常驻" if _sel_pin else "锁定"
		_style_chip_btn(_pin_btn, _sel_pin)
	if _view_btn != null:
		_view_btn.visible = true
		var uv_m := _native_unit_view_mode()
		_view_btn.text = "第一视角" if uv_m == 1 else ("第三视角" if uv_m == 2 else "视角")
		_style_chip_btn(_view_btn, uv_m != 0)
	if _scope_btn != null:
		var has_sc := _target_recon_team(_sel) != null
		var sc_on_d := _native_scope_active()
		_scope_btn.visible = has_sc or sc_on_d
		_scope_btn.text = "退出瞄具" if sc_on_d else "热成像"
		_style_chip_btn(_scope_btn, sc_on_d)
	if _card != null:
		_card.queue_redraw()
	(_detail_wrap as Control).update_minimum_size()
	(_detail_wrap as Control).reset_size()
	_layout()


# 身体部位图：仅由真实字段驱动
func _ammo_units() -> Array:
	# 优先取选中单位所在班；没选中就取人最多的班
	if _sel != null and _ok(_sel) and not _veh.has(_sel):
		var sq := _squad_node_of(_sel)
		if sq != null and is_instance_valid(sq):
			var out: Array = []
			var mem: Variant = sq.get("members")
			if mem is Array:
				for m in (mem as Array):
					if _ok(m) and not _flag(m, "dead"):
						out.append(m)
			if not out.is_empty():
				return _ammo_map(out)
	var best: Array = []
	for s in _squads:
		# 键名必须是 members：_refresh_squads() 存的就是 {"members": [...]}，
		# 原实现读的是 "units"，永远拿到空数组 → 没选中士兵时弹药条恒显"无可用班组"。
		var us: Variant = s.get("members", [])
		if us is Array and (us as Array).size() > best.size():
			var alive: Array = []
			for m in (us as Array):
				if _ok(m) and not _flag(m, "dead"):
					alive.append(m)
			if alive.size() > best.size():
				best = alive
	return _ammo_map(best)


## squad.members 里可能是代理节点（没有 ammo/role），映射回 game.soldiers 的权威士兵
var _ammo_map_stat := {}   # 最近一次映射的命中统计（自检固定输出）


func _ammo_map(arr: Array) -> Array:
	if arr.is_empty():
		_ammo_map_stat = {"n": 0, "hit": 0, "miss": 0, "src": "none"}
		return arr
	# 权威名单优先取 game.soldiers（不依赖 _all 的刷新时序），空则回退 _all
	var src: Array = _all
	var src_name := "_all"
	if _game != null:
		var gs: Variant = _game.get("soldiers")
		if gs is Array and not (gs as Array).is_empty():
			src = gs as Array
			src_name = "soldiers"
	if src.is_empty():
		_ammo_map_stat = {"n": arr.size(), "hit": 0, "miss": arr.size(), "src": src_name + ":empty"}
		return arr
	var by_id := {}
	var by_name := {}
	for s in src:
		if not _ok(s):
			continue
		by_id[s.get_instance_id()] = s
		by_name[String(s.name)] = s
		var mn := String(s.get_meta("spec_name", ""))
		if mn != "":
			by_name[mn] = s
		var rn := _rec_s(s, "name")
		if rn != "":
			by_name[rn] = s
	var out: Array = []
	var stat := {"n": arr.size(), "hit": 0, "miss": 0, "src": src_name}
	for m0 in arr:
		if not _ok(m0):
			continue
		var m := _unwrap_ammo_node(m0)
		if m == null:
			stat["miss"] += 1
			out.append(m0)
			continue
		var hit: Variant = by_id.get(m.get_instance_id())
		if hit == null:
			hit = by_name.get(String(m.name))
		if hit == null:
			var mn2 := String(m.get_meta("spec_name", ""))
			if mn2 != "":
				hit = by_name.get(mn2)
		if hit == null:
			var rn2 := _rec_s(m, "name")
			if rn2 != "":
				hit = by_name.get(rn2)
		if hit == null:
			stat["miss"] += 1
			out.append(m)
		else:
			stat["hit"] += 1
			out.append(hit)
	_ammo_map_stat = stat
	return out


## squad.members 里存的可能是 soldier_brain（节点名 Brain），真正士兵在它的 body / 父节点上
func _unwrap_ammo_node(m: Variant) -> Node:
	if not _ok(m):
		return null
	var n := m as Node
	var b: Variant = n.get("body")
	if b != null and is_instance_valid(b as Object) and (b as Node) is Node3D:
		return b as Node
	if String(n.name) == "Brain":
		var par := n.get_parent()
		if par is Node3D and _ok(par):
			return par
	return n


func _mag_word(u: Node) -> String:
	# 兵种缩写：图 2 里竖条下面是"步枪 / 机枪 / 精射"这种两字标签
	var r := _role_of(u)
	if r == "":
		return "?"
	r = r.replace("手", "").replace("兵", "")
	if r.length() > 2:
		r = r.substr(0, 2)
	return r


func _paint_ammo(c: Control) -> void:
	var sz := c.size
	if sz.x < 60.0 or sz.y < 50.0:
		return
	var f := c.get_theme_default_font()
	if f == null:
		return
	var dim := Color(0.55, 0.58, 0.62, 0.95)
	var ink := Color(0.90, 0.92, 0.94, 0.98)

	# 选中装甲车辆时：左下常驻显示车载武器与装甲模块读数
	if (_sel != null and _ok(_sel) and _veh.has(_sel)) or (_sel_frozen and bool(_last_vm.get("veh", false))):
		var vm_v := _card_vm()
		if not vm_v.is_empty():
			var vcol: Color = C_RED if bool(vm_v.get("red", false)) else C_BLUE
			var vtitle := "%s · %s" % [String(vm_v.get("title", "车辆")), String(vm_v.get("cat", ""))]
			c.draw_string(f, Vector2(1.0, 11.0), vtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, vcol.lightened(0.35))
			var st_txt := "已销毁" if bool(vm_v.get("stale", false)) else String(vm_v.get("st", ""))
			var stw := _tx_w(f, st_txt, 9)
			c.draw_string(f, Vector2(sz.x - stw - 1.0, 11.0), st_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
				C_BAD if bool(vm_v.get("stale", false)) else vm_v.get("stc", ink))
			var hp_p := float(vm_v.get("hp_pct", 0))
			var hpc2 := C_OK
			if hp_p < 35.0:
				hpc2 = C_BAD
			elif hp_p < 70.0:
				hpc2 = C_WARN
			c.draw_string(f, Vector2(1.0, 28.0), "车体 %d%%" % int(hp_p), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink)
			_mini_bar(c, 58.0, 23.0, sz.x - 62.0, hp_p / 100.0, hpc2)
			var arm1 := String(vm_v.get("arm1_lbl", ""))
			var arm1_s := String(vm_v.get("arm1_st", ""))
			var vam2 := String(vm_v.get("v_ammo", ""))
			if arm1 != "" and arm1_s != "":
				vam2 = "%s(%s)" % [arm1, arm1_s]
				var arm2 := String(vm_v.get("arm2_lbl", ""))
				if arm2 != "":
					vam2 += " · " + arm2
			if vam2 == "":
				vam2 = "无主战武器" if bool(vm_v.get("unarmed", false)) else "车载武器待命"
			c.draw_string(f, Vector2(1.0, 45.0), vam2, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, dim)
			var mods: Array = []
			var cok2 := int(vm_v.get("crew_ok", -1))
			var call2 := int(vm_v.get("crew_all", 0))
			if cok2 >= 0 and call2 > 0:
				mods.append("乘员 %d/%d" % [cok2, call2])
			var r_cnt := int(vm_v.get("riders_n", 0))
			if r_cnt > 0:
				mods.append("搭载 %d人" % r_cnt)
			if bool(vm_v.get("wheeled", false)):
				var tb := int(vm_v.get("tyres_bad", 0))
				mods.append("轮胎 " + ("%d爆" % tb if tb > 0 else "完好"))
			else:
				var tl := bool(vm_v.get("tl", false))
				var tr := bool(vm_v.get("tr", false))
				if tl and tr:
					mods.append("双履带断")
				elif tl:
					mods.append("左履带断")
				elif tr:
					mods.append("右履带断")
				else:
					mods.append("履带完好")
			if bool(vm_v.get("fd", false)):
				mods.append("断油")
			if bool(vm_v.get("era", false)):
				mods.append("爆反空")
			c.draw_string(f, Vector2(1.0, 62.0), " · ".join(mods), HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
				C_WARN if bool(vm_v.get("bad", false)) else dim)
			var f_bits: Array = []
			var hits2 := int(vm_v.get("hits", 0))
			if hits2 > 0:
				f_bits.append("受击%d" % hits2)
			var vsup2 := float(vm_v.get("sup", 0.0))
			if vsup2 > 0.05:
				f_bits.append("压制%.2f" % vsup2)
			var spd2 := float(vm_v.get("speed", 0.0))
			if spd2 > 0.2:
				f_bits.append("%.1fm/s" % spd2)
			var ut_s := String(vm_v.get("util_txt", ""))
			if ut_s != "":
				f_bits.append(ut_s)
			var foot_s := " · ".join(f_bits) if not f_bits.is_empty() else "Esc 取消选中 · 点击详情卡查看车组"
			c.draw_string(f, Vector2(1.0, 78.0), foot_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.45, 0.50, 0.56, 0.92))
			return

	var us := _ammo_units()
	var col: Color = C_BLUE
	if not us.is_empty() and _red.has(us[0]):
		col = C_RED

	# 班名（图 2 的「阿尔法组 / 布拉沃组」位）
	var cs := -1
	if not us.is_empty():
		cs = _callsign_of(us[0])
	var head := "班组弹药"
	if cs >= 0:
		head = "%d班 · 弹药" % (cs + 1)
	c.draw_string(f, Vector2(1.0, 11.0), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, dim)

	if us.is_empty():
		c.draw_string(f, Vector2(1.0, 34.0), "无可用班组", HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
			Color(0.42, 0.46, 0.50, 0.9))
		return

	# 竖条区：最多 8 格，高度按班内最大值归一（不伪造弹匣容量）
	var n := mini(us.size(), 8)
	var amax := 1.0
	var tot := 0
	var sp := 0
	var auto_on := false
	var save_on := false
	for u in us:
		var a := _ammo_of(u)
		amax = maxf(amax, a)
		tot += int(a)
		sp += int(_spare_of(u))
	if _truthy(us[0].get("ammo_auto")):
		auto_on = true
	if _truthy(us[0].get("ammo_save")):
		save_on = true

	var slot := sz.x / float(n)
	var bar_w := 6.0
	var bar_h := 22.0
	var base_y := 40.0
	for i in n:
		var u: Node = us[i]
		var a2 := _ammo_of(u)
		var k := clampf(a2 / amax, 0.0, 1.0)
		var h := maxf(bar_h * k, 2.0)
		var cx := slot * (float(i) + 0.5)
		var rect := Rect2(cx - bar_w * 0.5, base_y - h, bar_w, h)
		# 低弹量染红（低于 20%）
		var bc: Color = col
		if k < 0.20:
			bc = C_BAD
		elif k < 0.45:
			bc = C_WARN
		c.draw_rect(Rect2(rect.position.x, base_y - bar_h, bar_w, bar_h),
			Color(0.10, 0.11, 0.13, 0.92))
		c.draw_rect(rect, bc)
		c.draw_rect(Rect2(rect.position, Vector2(bar_w, 1.0)), Color(1, 1, 1, 0.16))
		# 空槽描边
		c.draw_rect(Rect2(rect.position.x, base_y - bar_h, bar_w, bar_h),
			Color(0.42, 0.45, 0.48, 0.28), false, 1.0)
		# 兵种标签
		var lab := _mag_word(u)
		var lw := f.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		c.draw_string(f, Vector2(cx - lw * 0.5, base_y + 11.0), lab,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9, dim)
		if _flag(u, "downed") or _flag(u, "dead"):
			c.draw_line(Vector2(cx - 5.0, base_y - 4.0), Vector2(cx + 5.0, base_y - 4.0),
				Color(0.85, 0.35, 0.30, 0.75), 1.5)

	# 底行：现弹合计 + 备弹 + 补给状态
	var l1 := "现弹 %d · 备弹 %d 匣" % [tot, sp]
	c.draw_string(f, Vector2(1.0, base_y + 26.0), l1, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ink)
	var l2 := "补给 %s · 节约 %s" % ["开" if auto_on else "关", "开" if save_on else "关"]
	var l2w := f.get_string_size(l2, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	c.draw_string(f, Vector2(sz.x - l2w - 1.0, base_y + 26.0), l2,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, dim)


# ==================================================================
# 自绘详情卡（照原版 hull_card / squad_card 的绘制模型）
# ==================================================================

func _card_vm() -> Dictionary:
	# 数据在一次调用里现取；失效时返回上一帧快照（冻结）
	if _sel != null and is_instance_valid(_sel) and _ok(_sel):
		var u := _sel
		var is_v := _veh_set.has(u)
		var ttl := ""
		if is_v:
			ttl = _veh_name(u)
		else:
			ttl = _cname(u)
		var vm := {}
		vm["stale"] = false
		vm["veh"] = is_v
		vm["red"] = _red_set.has(u)
		var u_tm_vm := _team_of(u)
		vm["team"] = u_tm_vm
		vm["faction"] = _team_faction(u_tm_vm)
		vm["air"] = int(_rec(u, "trade", 0.0)) == 2
		var nick_s := ""
		var rec_obj: Variant = u.get("record")
		if rec_obj != null:
			var rn_v: Variant = rec_obj.get("nick")
			var raw_nick := String(rn_v).strip_edges() if rn_v != null else ""
			if raw_nick != "" and _veterans != null and is_instance_valid(_veterans):
				var vmgr: Variant = _veterans.get("mgr")
				if vmgr != null and is_instance_valid(vmgr as Object) and (vmgr as Object).has_method("nick_zh"):
					nick_s = String((vmgr as Object).call("nick_zh", raw_nick))
			if nick_s == "":
				nick_s = raw_nick
		vm["nick"] = nick_s
		vm["title"] = ttl
		var gr := int(_rec(u, "grade", 0.0))
		var xp_v := int(_rec(u, "xp", 0.0))
		if is_v:
			var vs_top := _veh_combat_stats(u)
			if int(vs_top.get("grade", 0)) > gr:
				gr = int(vs_top.get("grade", 0))
			if int(vs_top.get("xp", 0)) > xp_v:
				xp_v = int(vs_top.get("xp", 0))
			if gr <= 0:
				var cg := _num(u, "crew_grade", -1.0)
				if cg >= 0.0:
					gr = int(cg)
		vm["grade"] = gr
		vm["xp"] = xp_v
		vm["crew"] = []
		if is_v:
			_veh_fill_vm(u, vm)
			if String(vm.get("vk", "")) == "heli":
				vm["air"] = true
			var vsr_d := _service_record_vm(u)
			vm["temp"] = String(vsr_d.get("temp", ""))
			vm["merit"] = String(vsr_d.get("merit", ""))
			vm["deed"] = String(vsr_d.get("deed", ""))
			vm["prog"] = float(vsr_d.get("prog", -1.0))
		else:
			var vseat := _soldier_veh_seat(u)
			vm["cat"] = ("%s · %s" % [_role_of(u), vseat]) if vseat != "" else _role_of(u)
			vm["n1"] = _kills_of(u)
			vm["n2"] = maxi(int(_rec(u, "hulls", 0.0)), int(_my_hulls.get(String(u.name), 0)))
			vm["n3"] = int(round(clampf(_hp(u), 0.0, 100.0)))
			vm["c1"] = "击杀"
			vm["c2"] = "击毁"
			vm["c3"] = "生命值"
			vm["pct3"] = true
			vm["hp_pct"] = vm["n3"]
			var st2 := _man_status(u)
			vm["st"] = st2[0]
			vm["stc"] = st2[1]
			vm["ammo"] = int(_ammo_of(u))
			vm["spare"] = int(_spare_of(u))
			vm["mood"] = _mood_word(_mind(u))
			vm["moodc"] = _mood_col(_mind(u))
			# 卡里要把 生命值 / 士气 / 压制 三条都摊开（原来只有生命大数字 + 心态一个词）
			vm["hp"] = _hp(u)
			vm["mind"] = _mind(u)
			vm["sup"] = _num(u, "suppression", 0.0)
			var cs := _callsign_of(u)
			var uid_f := u.get_instance_id()
			var d_role := String(_duty.get(uid_f, ""))
			var d_scope := ""
			var tm_d := u_tm_vm
			var ch_d: Dictionary = _cmd_chain.get(tm_d,{})
			var org: Dictionary = ch_d.get("formation",{})
			var seat: Dictionary = org.get("people",{}).get(uid_f,{})
			var pi_d := int(seat.get("pi",-1))
			var ci := int(seat.get("ci",-1))
			var bn := int(seat.get("bn",-1))
			var post := "%d班" % (cs+1) if cs >= 0 else "独立"
			if pi_d >= 0 and int(org.get("level",0)) > 1:
				post = "%d排 " % (pi_d+1) + post
			if ci >= 0 and int(org.get("level",0)) >= 3:
				post = "%d连 " % (ci+1) + post
			if bn >= 0 and int(org.get("level",0)) >= 5:
				post = "%d营 " % (bn+1) + post
			vm["post"] = post
			if int(ch_d.get("co",0)) == uid_f:
				d_scope = "%s级 %d人 · %s" % [str(org.get("label","连")),int(ch_d.get("co_men",0)),_co_style_of(tm_d)]
			elif d_role == "营长" and bn >= 0:
				d_scope = "%d营 %d人" % [bn+1,int(org.battalions[bn].men)]
			elif d_role == "连长" and ci >= 0:
				d_scope = "%d连 %d人" % [ci+1,int(org.groups[ci].men)]
			elif d_role == "排长" and pi_d >= 0:
				var pd_d: Dictionary = ch_d.get("platoons",{}).get(pi_d,{})
				d_scope = "%d排 %d班 %d人" % [pi_d+1,int(pd_d.get("squads",1)),int(pd_d.get("men",0))]
			vm["duty"] = d_role
			vm["duty_scope"] = d_scope
			var rng_s := _unit_attack_range(u)
			vm["wrange"] = float(rng_s.get("range", 0.0))
			vm["wrange_exact"] = bool(rng_s.get("exact", false))
			var sr_d := _service_record_vm(u)
			vm["temp"] = String(sr_d.get("temp", ""))
			vm["merit"] = String(sr_d.get("merit", ""))
			vm["deed"] = String(sr_d.get("deed", ""))
			vm["prog"] = float(sr_d.get("prog", -1.0))
			var extra_h := 0.0
			if String(vm["temp"]) != "" or String(vm["merit"]) != "":
				extra_h += 18.0
			if String(vm["deed"]) != "":
				extra_h += 15.0
			vm["card_h"] = clampf(290.0 + extra_h, 290.0, 326.0)
		_last_vm = vm
		return vm
	if _last_vm.is_empty():
		return {}
	var c2: Dictionary = _last_vm.duplicate(true)
	c2["stale"] = true
	return c2


func _veh_crew_role(vk: String, idx: int) -> String:
	if vk == "heli":
		if idx == 0:
			return "飞行员"
		if idx == 1:
			return "机枪手"
		return "乘员"
	if vk == "digger":
		if idx == 0:
			return "驾驶员"
		return "操作员"
	if vk == "ugv":
		return "操作员"
	if vk == "ifv":
		if idx == 0:
			return "驾驶员"
		if idx == 1:
			return "机枪手"
		if idx == 2:
			return "车长"
		return "乘员"
	if vk == "tank" or vk == "artillery":
		if idx == 0:
			return "驾驶员"
		if idx == 1:
			return "炮手"
		if idx == 2:
			return "车长"
		return "乘员"
	if vk == "technical":
		if idx == 0:
			return "驾驶员"
		if idx == 1:
			return "机枪手"
		return "乘员"
	if idx == 0:
		return "驾驶员"
	if idx == 1:
		return "机枪手"
	if idx == 2:
		return "车长"
	return "乘员"


func _rec_read_num(r: Variant, key: String, def: float = 0.0) -> float:
	if r == null:
		return def
	if r is Dictionary:
		var v: Variant = (r as Dictionary).get(key, null)
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			return float(v)
		return def
	if r is Object and is_instance_valid(r as Object):
		var v2: Variant = (r as Object).get(key)
		if typeof(v2) == TYPE_INT or typeof(v2) == TYPE_FLOAT:
			return float(v2)
	return def


func _rec_read_str(r: Variant, key: String) -> String:
	if r == null:
		return ""
	if r is Dictionary:
		var v: Variant = (r as Dictionary).get(key, "")
		if v is String or v is StringName:
			return String(v).strip_edges()
		return ""
	if r is Object and is_instance_valid(r as Object):
		var v2: Variant = (r as Object).get(key)
		if v2 is String or v2 is StringName:
			return String(v2).strip_edges()
	return ""


func _veh_crew_slots(u: Node) -> Array:
	# 按真实席位索引读取 vehicle_crew.men / alive / records + Crew 子节点，
	# 防止驾驶员阵亡后炮手递补到 0 号位被误标成"驾驶员"。
	var slots: Array = []
	var seen_ids := {}
	var cr_obj: Variant = u.get("crew")
	if cr_obj is Object and is_instance_valid(cr_obj as Object):
		var co := cr_obj as Object
		var men_v: Variant = co.get("men")
		var rec_v: Variant = co.get("records")
		var alv_v: Variant = co.get("alive")
		var men_arr: Array = men_v as Array if men_v is Array else []
		var rec_arr: Array = rec_v as Array if rec_v is Array else []
		var alv_arr: Array = alv_v as Array if alv_v is Array else []
		var nmax := maxi(men_arr.size(), maxi(rec_arr.size(), alv_arr.size()))
		for i in nmax:
			var m_node: Node = null
			if i < men_arr.size():
				var mv: Variant = men_arr[i]
				if mv != null and is_instance_valid(mv as Object) and mv is Node:
					m_node = mv as Node
					seen_ids[m_node.get_instance_id()] = true
			var r_ent: Variant = rec_arr[i] if i < rec_arr.size() else null
			var a_flag := true
			if i < alv_arr.size() and typeof(alv_arr[i]) == TYPE_BOOL:
				a_flag = bool(alv_arr[i])
			if m_node != null or r_ent != null:
				slots.append({"seat": i, "node": m_node, "rec": r_ent, "alive": a_flag})
	var cr_node: Node = u.get_node_or_null("Crew")
	if cr_node != null:
		var extra_i := slots.size()
		for ch in cr_node.get_children():
			if ch != null and is_instance_valid(ch):
				var cid := ch.get_instance_id()
				if not seen_ids.has(cid):
					seen_ids[cid] = true
					slots.append({"seat": extra_i, "node": ch, "rec": null, "alive": _is_live(ch)})
					extra_i += 1
	return slots


func _veh_combat_stats(u: Node) -> Dictionary:
	var downs := int(_rec(u, "downs", 0.0)) + int(_my_kills.get(String(u.name), 0))
	var hulls := maxi(int(_rec(u, "hulls", 0.0)), int(_my_hulls.get(String(u.name), 0)))
	var wounded := int(_rec(u, "wounded", 0.0))
	var best_g := int(_rec(u, "grade", 0.0))
	var best_xp := int(_rec(u, "xp", 0.0))
	for sl in _veh_crew_slots(u):
		var sd := sl as Dictionary
		var cn: Node = sd.get("node", null)
		var rr: Variant = sd.get("rec", null)
		var seat_i := int(sd.get("seat", 0))
		var cd := 0
		var ch := 0
		var cw := 0
		var cg := 0
		var cx := 0
		if cn != null and is_instance_valid(cn):
			cd = _kills_of(cn)
			ch = maxi(int(_rec(cn, "hulls", 0.0)), int(_my_hulls.get(String(cn.name), 0)))
			cw = int(_rec(cn, "wounded", 0.0))
			cg = int(_rec(cn, "grade", 0.0))
			cx = int(_rec(cn, "xp", 0.0))
		if rr != null:
			cd = maxi(cd, int(_rec_read_num(rr, "downs", 0.0)))
			ch = maxi(ch, int(_rec_read_num(rr, "hulls", 0.0)))
			cw = maxi(cw, int(_rec_read_num(rr, "wounded", 0.0)))
			cg = maxi(cg, int(_rec_read_num(rr, "grade", 0.0)))
			cx = maxi(cx, int(_rec_read_num(rr, "xp", 0.0)))
		downs += cd
		hulls += ch
		wounded += cw
		if cg > best_g or (cg == best_g and cx > best_xp) or (seat_i == 1 and cg >= best_g and best_xp == 0):
			best_g = cg
			best_xp = cx
	return {"downs": downs, "hulls": hulls, "wounded": wounded, "grade": best_g, "xp": best_xp}


func _soldier_veh_seat(u: Node) -> String:
	if not _ok(u):
		return ""
	for v in _veh:
		if not _ok(v):
			continue
		var vk := _veh_kind_of(v)
		for sl in _veh_crew_slots(v):
			var sd := sl as Dictionary
			if sd.get("node", null) == u:
				return "%s·%s" % [_veh_name(v), _veh_crew_role(vk, int(sd.get("seat", 0)))]
	var car: Variant = u.get("carrier")
	if car is Node and is_instance_valid(car as Object) and _veh.has(car):
		return "%s·乘员" % _veh_name(car as Node)
	return ""


func _veh_fill_vm(u: Node, vm: Dictionary) -> void:
	var vhp := _num(u, "hp", 0.0)
	var vmx := maxf(_vmax_for(u), 1.0)
	var vk := _veh_kind_of(u)
	var wheeled := _veh_is_wheeled(u, vk)
	var trk := _veh_track_info(u)
	var tl := bool(trk.get("left", false))
	var tr := bool(trk.get("right", false))
	var tg := bool(trk.get("any", false))
	var tshed := bool(trk.get("shed", false))
	var tyres_bad := _veh_tyre_bad(u)
	var fd := _truthy(u.get("fuel_dry"))
	var era := _num(u, "era_spent", 0.0) > 0.0
	var mob := _num(u, "mobility", 1.0)
	var hits := int(_num(u, "hits_taken", 0.0))
	var defl := int(_num(u, "_deflections", 0.0))
	var burning := _num(u, "_cook_left", 0.0) > 0.0 or _truthy(u.get("cooked"))
	var dfx: Variant = u.get("damage_fx")
	if dfx is Object and is_instance_valid(dfx as Object) and _truthy((dfx as Object).get("burning")):
		burning = true

	vm["vk"] = vk
	vm["wheeled"] = wheeled
	vm["cat"] = _veh_cat_word(u)
	var vs_cur := _veh_combat_stats(u)
	vm["n1"] = int(vs_cur.get("downs", 0))
	vm["n2"] = int(vs_cur.get("hulls", 0))
	vm["n3"] = int(round(clampf(vhp / vmx * 100.0, 0.0, 100.0)))
	vm["c1"] = "击杀"
	vm["c2"] = "击毁"
	vm["c3"] = "车体"
	vm["pct3"] = true
	vm["hp"] = vhp
	vm["hp_max"] = vmx
	vm["hp_pct"] = vm["n3"]
	vm["hits"] = hits
	vm["defl"] = defl
	vm["sup"] = _num(u, "suppression", 0.0)
	vm["mob"] = mob
	vm["speed"] = maxf(absf(_num(u, "_move_speed", 0.0)), absf(_num(u, "_speed", 0.0)))
	vm["top_speed"] = _call0_f(u, "top_speed", 0.0)
	var r_info_v := _unit_attack_range(u)
	vm["wrange"] = float(r_info_v.get("range", 0.0))
	vm["wrange_exact"] = bool(r_info_v.get("exact", false))
	vm["tl"] = tl
	vm["tr"] = tr
	vm["tg"] = tg
	vm["shed"] = tshed
	vm["tyres_bad"] = tyres_bad
	vm["fd"] = fd
	vm["era"] = era
	vm["burning"] = burning
	vm["bad"] = tg or tyres_bad > 0 or fd or era or mob < 0.85 or burning or hits > 0 or int(vm["hp_pct"]) < 99

	var st := _veh_status(u, vhp, vmx)
	vm["st"] = st[0]
	vm["stc"] = st[1]

	# ---- 车组（按 vehicle_crew 席位索引，区分 驾驶员 / 机枪手 / 炮手 / 车长，并附单兵战绩）----
	var cr_obj: Variant = u.get("crew")
	var slots := _veh_crew_slots(u)
	var crew_nodes: Array = []
	var okc := 0
	var made := 0
	var drv_live := false
	for sl in slots:
		var sd := sl as Dictionary
		var seat_i := int(sd.get("seat", 0))
		var c: Node = sd.get("node", null)
		var rr: Variant = sd.get("rec", null)
		var alv_f := bool(sd.get("alive", true))
		if c != null and is_instance_valid(c):
			crew_nodes.append(c)
		var gone := (not alv_f) or (c == null) or (not _is_live(c))
		if not gone:
			okc += 1
			if seat_i == 0:
				drv_live = true
		if made >= 4:
			continue
		if c == null and rr == null and seat_i != 0:
			continue
		made += 1
		var cpos := _veh_crew_role(vk, seat_i)
		var rk_str := "—"
		var cn := "空缺"
		var c_uid := 0
		var c_node_nm := ""
		var ck := 0
		var ch := 0
		var c_grade := 0
		var c_air := (vk == "heli")
		var tail := ""
		var tailc: Color = C_STEEL
		if c != null and is_instance_valid(c):
			cn = _cname(c)
			if cn == "":
				cn = String(c.name)
			c_uid = c.get_instance_id()
			c_node_nm = String(c.name)
			c_grade = int(_rec(c, "grade", 0.0))
			if int(_rec(c, "trade", 0.0)) == 2:
				c_air = true
			rk_str = _rank_name(c_grade)
			ck = _kills_of(c)
			ch = maxi(int(_rec(c, "hulls", 0.0)), int(_my_hulls.get(c_node_nm, 0)))
			var chp := _hp(c)
			var has_hp := c.get("hp") != null
			var cst := _man_status(c)
			if gone:
				tail = cst[0]
				tailc = cst[1]
				if tail == "在场":
					tail = "离车"
			elif has_hp:
				tail = "生命 %d" % int(round(chp))
				if chp < 30.0:
					tailc = C_BAD
				elif chp < 55.0:
					tailc = C_WARN
			else:
				tail = cst[0]
				tailc = cst[1]
		elif rr != null:
			var r_last := _rec_read_str(rr, "last")
			var r_first := _rec_read_str(rr, "first")
			cn = r_last if r_last != "" else (r_first if r_first != "" else "缺席")
			c_grade = int(_rec_read_num(rr, "grade", 0.0))
			if int(_rec_read_num(rr, "trade", 0.0)) == 2:
				c_air = true
			rk_str = _rank_name(c_grade)
			ck = int(_rec_read_num(rr, "downs", 0.0))
			ch = int(_rec_read_num(rr, "hulls", 0.0))
			tail = "已阵亡" if not alv_f else "缺席"
			tailc = C_BAD if not alv_f else C_WARN
		else:
			cn = "空缺"
			rk_str = "—"
			tail = "无驾驶员"
			tailc = C_WARN
		(vm["crew"] as Array).append({
			"rank": rk_str,
			"grade": c_grade,
			"air": c_air,
			"name": cn,
			"pos": cpos,
			"node": c_node_nm,
			"uid": c_uid,
			"ck": ck,
			"ch": ch,
			"tail": tail,
			"tailc": tailc,
			"gone": gone,
		})
	vm["crew_ok"] = okc
	vm["crew_all"] = maxi(crew_nodes.size(), slots.size())
	if slots.size() > made:
		vm["crew_more"] = slots.size() - made
	var can_drive := drv_live or (vk == "ugv")
	var can_shoot := okc > 0
	if cr_obj is Object and is_instance_valid(cr_obj as Object):
		can_drive = _call0_b(cr_obj, "can_drive", can_drive)
		can_shoot = _call0_b(cr_obj, "can_shoot", can_shoot)
	elif vk != "ugv" and crew_nodes.size() > 0 and okc == 0:
		can_drive = false
		can_shoot = false
	var no_drv := (vk != "ugv") and ((not can_drive) or (not drv_live and crew_nodes.size() > 0) or (crew_nodes.size() == 0 and not _flag(u, "dead")))
	vm["no_driver"] = no_drv

	# ---- 乘员舱 / 车顶载员（troop_bay.gd）----
	var r_in := 0
	var r_top := 0
	var r_in_cap := 0
	var r_top_cap := 0
	var rider_uid := 0
	var bay_v: Variant = u.get("bay")
	if bay_v is Object and is_instance_valid(bay_v as Object):
		var bo := bay_v as Object
		r_in_cap = int(_call0_f(bo, "inside_capacity", 0.0))
		r_top_cap = int(_call0_f(bo, "top_capacity", 0.0))
		var ins_v: Variant = bo.get("inside")
		if ins_v is Array:
			for rm in (ins_v as Array):
				if rm != null and is_instance_valid(rm as Object) and rm is Node:
					r_in += 1
					if rider_uid == 0:
						rider_uid = (rm as Node).get_instance_id()
		var top_v: Variant = bo.get("on_top")
		if top_v is Array:
			for rm2 in (top_v as Array):
				if rm2 != null and is_instance_valid(rm2 as Object) and rm2 is Node:
					r_top += 1
					if rider_uid == 0:
						rider_uid = (rm2 as Node).get_instance_id()
	var r_tot := r_in + r_top
	vm["riders_n"] = r_tot
	vm["riders_cap"] = r_in_cap + r_top_cap
	vm["riders_in"] = r_in
	vm["riders_in_cap"] = r_in_cap
	vm["riders_top"] = r_top
	vm["riders_top_cap"] = r_top_cap
	vm["rider_uid"] = rider_uid

	# ---- 武器 / 弹药 / 补给箱 / 功能模块（hull_ammo + vehicle.gd）----
	var ha: Variant = u.get("hull_ammo")
	var sh := -1
	var sh_m := -1
	var bl := -1
	var bl_m := -1
	var tw := -1
	var tw_m := -1
	var rkt := -1
	var rkt_m := -1
	var ha_phase := ""
	var ha_frac := -1.0
	var ha_left := -1.0
	if ha is Object and is_instance_valid(ha as Object):
		var ho := ha as Object
		if ho.get("shells") != null:
			sh = int(_num(ho, "shells", -1.0))
		if ho.get("shells_max") != null:
			sh_m = int(_num(ho, "shells_max", -1.0))
		if ho.get("belts") != null:
			bl = int(_num(ho, "belts", -1.0))
		if ho.get("belts_max") != null:
			bl_m = int(_num(ho, "belts_max", -1.0))
		if ho.get("tows") != null:
			tw = int(_num(ho, "tows", -1.0))
		if ho.get("tows_max") != null:
			tw_m = int(_num(ho, "tows_max", -1.0))
		if ho.get("rockets") != null:
			rkt = int(_num(ho, "rockets", -1.0))
		if ho.get("rockets_max") != null:
			rkt_m = int(_num(ho, "rockets_max", -1.0))
		var pv: Variant = ho.get("phase")
		if pv is String:
			ha_phase = String(pv)
		if ho.get("frac") != null:
			ha_frac = _num(ho, "frac", -1.0)
		if ho.get("left") != null:
			ha_left = _num(ho, "left", -1.0)

	var am0 := int(_num(u, "ammo", -1.0))
	if sh < 0 and am0 >= 0:
		sh = am0
	var rel_t := _num(u, "_reload_t", 0.0)
	var mgl := int(_num(u, "_mg_left", -1.0))
	var mgb := int(_num(u, "_mg_belt", _num(u, "_mg_cap", 0.0)))
	var mgr := _num(u, "_mg_reload", 0.0)
	var has_mg := (u.get("_mg") != null) or (u.get("_coax_muzzle") != null) or (u.get("apc_gun") != null) or (u.get("bmp_guns") != null) or (u.get("zu") != null) or mgl > 0
	var has_main := (u.get("_turret") != null) or (u.get("_muzzle") != null) or sh >= 0 or rkt >= 0
	var has_tow := (u.get("launcher") != null) or (u.get("_ifv_hull") != null) or tw >= 0 or _num(u, "tows_fired", 0.0) > 0.0
	var aa_left := int(_num(u, "air_rounds", -1.0))
	var has_aa := (u.get("aad") != null) or (u.get("zu") != null)

	var crates_v: Variant = u.get("crates")
	var cr_st := -1
	var cr_cap := 0
	if crates_v is Object and is_instance_valid(crates_v as Object):
		cr_cap = int(_num(crates_v as Object, "cap", 0.0))
		if cr_cap > 0:
			cr_st = int(_num(crates_v as Object, "stock", 0.0))

	var util_txt := ""
	var util_v: Variant = u.get("utility")
	if util_v is Object and is_instance_valid(util_v as Object):
		var uo := util_v as Object
		var jv: Variant = uo.get("job")
		var wnd := int(_num(uo, "wounded", 0.0))
		var prs := int(_num(uo, "prisoners", 0.0))
		var rv_n := int(_num(uo, "revived", 0.0))
		var u_parts: Array = []
		if jv is String and String(jv) != "":
			u_parts.append(String(jv))
		if wnd > 0:
			u_parts.append("伤员 %d" % wnd)
		if prs > 0:
			u_parts.append("俘虏 %d" % prs)
		if rv_n > 0:
			u_parts.append("已救 %d" % rv_n)
		util_txt = " · ".join(u_parts)
	elif u.get("bridger") != null:
		util_txt = "架桥车组就绪"
	elif u.get("radar") != null:
		util_txt = "防空雷达搜索"
	vm["util_txt"] = util_txt

	var arm1_lbl := ""
	var arm1_frac := 0.0
	var arm1_st := ""
	var arm1_col: Color = C_OK
	if has_main:
		var m_name := "主炮"
		if vk == "artillery":
			m_name = "火箭巢" if rkt >= 0 or _veh_name(u).contains("火箭") else "火炮"
		elif vk == "ifv":
			m_name = "机炮"
		elif vk == "heli":
			m_name = "机炮/火箭"
		if sh >= 0:
			var d_sh := sh
			var d_mx := maxi(sh_m, maxi(sh, 1))
			if rkt >= 0 and vk == "artillery":
				d_sh = rkt
				d_mx = maxi(rkt_m, maxi(rkt, 1))
			arm1_lbl = "%s %d%s" % [m_name, d_sh, "/%d" % sh_m if sh_m > 0 else " 发"]
			arm1_frac = float(d_sh) / float(d_mx)
			if d_sh <= 0:
				arm1_st = "空"
				arm1_col = C_BAD
			elif rel_t > 0.05:
				arm1_st = "装填 %.1fs" % rel_t
				arm1_col = C_AMBER
			else:
				arm1_st = "已装弹"
				arm1_col = C_OK
		elif rkt >= 0:
			arm1_lbl = "火箭弹 %d/%d" % [rkt, maxi(rkt_m, maxi(rkt, 1))]
			arm1_frac = float(rkt) / float(maxi(rkt_m, maxi(rkt, 1)))
			arm1_st = "已装弹" if rkt > 0 else "空"
			arm1_col = C_OK if rkt > 0 else C_BAD
	elif has_mg:
		var ml := maxi(mgl, 0)
		var mb := maxi(mgb, maxi(ml, 1))
		arm1_lbl = "重机枪 %d/%d" % [ml, mb]
		arm1_frac = float(ml) / float(mb)
		if mgr > 0.05:
			arm1_st = "换链 %.1fs" % mgr
			arm1_col = C_AMBER
		elif ml > 0:
			arm1_st = "待发"
			arm1_col = C_OK
		else:
			arm1_st = "待装"
			arm1_col = C_DIM
	elif cr_st >= 0 and cr_cap > 0:
		arm1_lbl = "补给箱 %d/%d" % [cr_st, cr_cap]
		arm1_frac = float(cr_st) / float(cr_cap)
		arm1_st = "可补给" if cr_st > 0 else "空箱"
		arm1_col = C_OK if cr_st > 0 else C_WARN
	elif vk == "digger":
		arm1_lbl = "工程挖斗 · 构筑掩体/反坦克壕"
		arm1_frac = clampf(vhp / vmx, 0.0, 1.0)
		arm1_st = "液压就绪" if not tg and not fd else "故障"
		arm1_col = C_CALM if not tg and not fd else C_BAD
	elif util_txt != "":
		arm1_lbl = util_txt
		arm1_frac = clampf(vhp / vmx, 0.0, 1.0)
		arm1_st = "执勤"
		arm1_col = C_STEEL

	var arm2_lbl := ""
	var arm2_frac := 0.0
	var arm2_st := ""
	var arm2_col: Color = C_DIM
	if has_main and has_mg:
		var ml2 := maxi(mgl, 0)
		var mb2 := maxi(mgb, maxi(ml2, 1))
		arm2_lbl = "同轴机枪 %d/%d" % [ml2, mb2]
		if bl >= 0 and bl_m > 0:
			arm2_lbl += " (%d链)" % bl
		arm2_frac = float(ml2) / float(mb2)
		if mgr > 0.05:
			arm2_st = "换链中"
			arm2_col = C_AMBER
		elif ml2 > 0:
			arm2_st = "就绪"
			arm2_col = C_STEEL
		else:
			arm2_st = "空"
			arm2_col = C_DIM
	elif has_tow:
		if tw >= 0:
			arm2_lbl = "反坦克导弹 %d%s" % [tw, "/%d" % tw_m if tw_m > 0 else ""]
			arm2_frac = float(tw) / float(maxi(tw_m, maxi(tw, 1)))
			arm2_st = "就绪" if tw > 0 else "空"
			arm2_col = C_OK if tw > 0 else C_BAD
		else:
			arm2_lbl = "反坦克导弹 已发 %d" % int(_num(u, "tows_fired", 0.0))
			arm2_frac = 1.0
			arm2_st = "待命"
			arm2_col = C_STEEL
	elif has_aa:
		arm2_lbl = "防空弹药 %d" % maxi(aa_left, 0)
		arm2_frac = 1.0 if aa_left > 0 else 0.0
		arm2_st = "对空警戒"
		arm2_col = C_STEEL
	elif cr_st >= 0 and cr_cap > 0 and has_main:
		arm2_lbl = "补给箱 %d/%d" % [cr_st, cr_cap]
		arm2_frac = float(cr_st) / float(cr_cap)
		arm2_st = "补给"
		arm2_col = C_OK if cr_st > 0 else C_WARN
	elif (r_in_cap + r_top_cap) > 0 or r_tot > 0:
		arm2_lbl = "搭乘步兵 %d/%d" % [r_tot, maxi(r_in_cap + r_top_cap, r_tot)]
		arm2_frac = float(r_tot) / float(maxi(r_in_cap + r_top_cap, maxi(r_tot, 1)))
		arm2_st = "已登车" if r_tot > 0 else "空舱"
		arm2_col = C_BLUE if r_tot > 0 else C_DIM
	elif vk == "tank" or vk == "ifv":
		arm2_lbl = "反应装甲"
		arm2_frac = 0.0 if era else 1.0
		arm2_st = "耗尽" if era else "完整"
		arm2_col = C_WARN if era else C_OK

	# ---- 原版布雷德利样式分段条目（机炮条 / 弹匣格 / 陶式导弹 / 导弹格 / 烟幕格 / 乘员舱）----
	var arms: Array = []
	var smk := -1
	var smk_m := -1
	for sk_k in ["smokes", "smoke_left", "_smoke_left", "smoke_charges", "smoke"]:
		var sv2: Variant = u.get(sk_k)
		if typeof(sv2) == TYPE_INT or typeof(sv2) == TYPE_FLOAT:
			smk = int(sv2)
			break
	if smk < 0 and ha is Object and is_instance_valid(ha as Object):
		for sk_k2 in ["smokes", "smoke", "flares"]:
			var sv3: Variant = (ha as Object).get(sk_k2)
			if typeof(sv3) == TYPE_INT or typeof(sv3) == TYPE_FLOAT:
				smk = int(sv3)
				break
	if smk >= 0:
		smk_m = int(_num(u, "smokes_max", _num(u, "smoke_max", float(maxi(smk, 4)))))
	if has_main:
		var main_w := "主炮"
		if vk == "artillery":
			main_w = "火箭巢" if (rkt >= 0 or _veh_name(u).contains("火箭")) else "火炮"
		elif vk == "ifv":
			main_w = "机炮"
		elif vk == "heli":
			main_w = "机炮"
		var m_frac := 1.0
		if ha_frac >= 0.0 and ha_frac <= 1.0:
			m_frac = ha_frac
		elif rel_t > 0.05:
			m_frac = clampf(1.0 - rel_t / 4.0, 0.08, 0.92)
		elif sh == 0:
			m_frac = 0.0
		var m_st := ""
		var m_col: Color = C_OK
		if rel_t > 0.05:
			m_st = "%.1fs" % rel_t
			m_col = C_AMBER
		elif sh == 0 and rkt <= 0:
			m_st = "空"
			m_col = C_BAD
		arms.append({"mode": "bar", "lbl": main_w, "frac": m_frac, "col": m_col, "st": m_st})
		if bl >= 0 and bl_m > 0:
			var bl_col := Color(0.92, 0.94, 0.96, 0.96) if bl > 0 else C_BAD
			arms.append({"mode": "cells", "lbl": "弹匣", "cur": bl, "max": bl_m, "col": bl_col})
		elif sh >= 0:
			var d_sh2 := rkt if (rkt >= 0 and vk == "artillery") else sh
			var d_mx2 := maxi(rkt_m, maxi(rkt, 1)) if (rkt >= 0 and vk == "artillery") else sh_m
			var sh_lbl := "火箭弹" if (rkt >= 0 and vk == "artillery") else "主炮弹"
			if d_mx2 > 0 and d_mx2 <= 16:
				var sc_c := Color(0.92, 0.94, 0.96, 0.96) if d_sh2 > 0 else C_BAD
				arms.append({"mode": "cells", "lbl": sh_lbl, "cur": d_sh2, "max": d_mx2, "col": sc_c})
			else:
				var s_txt := "%d / %d" % [d_sh2, d_mx2] if d_mx2 > 0 else "%d 发" % d_sh2
				var s_c := Color(0.92, 0.94, 0.96, 0.96) if d_sh2 > 0 else C_BAD
				arms.append({"mode": "status", "lbl": sh_lbl, "st": s_txt, "col": s_c})
	if has_mg and (not has_main or mgl >= 0):
		var ml3 := maxi(mgl, 0)
		var mb3 := maxi(mgb, maxi(ml3, 1))
		var mg_lbl := "同轴机枪" if has_main else "重机枪"
		if mgr > 0.05:
			arms.append({"mode": "bar", "lbl": mg_lbl, "frac": clampf(1.0 - mgr / 3.0, 0.08, 0.92), "col": C_AMBER, "st": "换链 %.1fs" % mgr})
		elif not has_main:
			arms.append({"mode": "bar", "lbl": mg_lbl, "frac": float(ml3) / float(mb3), "col": C_OK if ml3 > 0 else C_BAD, "st": "%d/%d" % [ml3, mb3]})
	if has_tow:
		var tow_t := _num(u, "_tow_t", 0.0)
		var tow_st := "已装弹"
		var tow_col: Color = Color(0.92, 0.94, 0.96, 0.96)
		if tw == 0:
			tow_st = "空"
			tow_col = C_BAD
		elif tow_t > 0.05:
			tow_st = "装填 %.1fs" % tow_t
			tow_col = C_AMBER
		arms.append({"mode": "status", "lbl": "陶式导弹", "st": tow_st, "col": tow_col})
		if tw >= 0:
			var twm2 := maxi(tw_m, maxi(tw, 1))
			var twc2 := C_AMBER if tw > 0 else C_BAD
			arms.append({"mode": "cells", "lbl": "导弹", "cur": tw, "max": twm2, "col": twc2})
	if has_aa:
		var aac := C_STEEL if aa_left > 0 else C_BAD
		arms.append({"mode": "status", "lbl": "防空弹药", "st": "%d 发" % maxi(aa_left, 0), "col": aac})
	if smk >= 0 and smk_m > 0 and arms.size() < 6:
		var smc := Color(0.92, 0.94, 0.96, 0.96) if smk > 0 else C_DIM
		arms.append({"mode": "cells", "lbl": "烟幕", "cur": smk, "max": smk_m, "col": smc})
	if cr_st >= 0 and cr_cap > 0 and arms.size() < 6:
		var crc := C_OK if cr_st > 0 else C_WARN
		arms.append({"mode": "cells", "lbl": "补给箱", "cur": cr_st, "max": cr_cap, "col": crc})
	if ((r_in_cap + r_top_cap) > 0 or r_tot > 0) and arms.size() < 6:
		var rcap_d := maxi(r_in_cap + r_top_cap, r_tot)
		var rcol_d := Color(0.92, 0.94, 0.96, 0.96) if r_tot > 0 else C_DIM
		arms.append({"mode": "riders", "lbl": "乘员舱", "st": "%d / %d" % [r_tot, rcap_d], "col": rcol_d, "uid": rider_uid})
	if arms.is_empty():
		if vk == "digger":
			arms.append({"mode": "status", "lbl": "工程挖斗", "st": "构筑掩体", "col": C_CALM})
		elif util_txt != "":
			arms.append({"mode": "status", "lbl": "勤务作业", "st": util_txt, "col": C_STEEL})
		else:
			arms.append({"mode": "status", "lbl": "常规车体", "st": "待命", "col": C_DIM})
	vm["arms"] = arms
	var crew_rows_n := maxi((vm["crew"] as Array).size(), 1)
	var calc_h := 214.0 + float(arms.size()) * 17.0 + 10.0 + float(crew_rows_n) * 18.0 + 44.0
	vm["card_h"] = clampf(calc_h, 344.0, 448.0)

	if ha_phase != "":
		var ph_zh := ha_phase
		if ha_phase.to_lower().contains("re"):
			ph_zh = "补弹中"
		arm1_st = "%s %d%%" % [ph_zh, int(clampf(ha_frac, 0.0, 1.0) * 100.0)] if ha_frac >= 0.0 else ph_zh
		arm1_col = C_AMBER

	var gun_silent := (has_main or has_mg) and (not can_shoot) and crew_nodes.size() > 0
	vm["gun_silent"] = gun_silent
	vm["unarmed"] = (not has_main) and (not has_mg) and (not has_tow) and (not has_aa)
	vm["arm1_lbl"] = arm1_lbl
	vm["arm1_frac"] = arm1_frac
	vm["arm1_st"] = arm1_st
	vm["arm1_col"] = arm1_col
	vm["arm2_lbl"] = arm2_lbl
	vm["arm2_frac"] = arm2_frac
	vm["arm2_st"] = arm2_st
	vm["arm2_col"] = arm2_col

	var abits: Array = []
	if sh >= 0:
		abits.append("主炮 %d" % sh)
	if has_mg:
		abits.append("机枪 %d" % maxi(mgl, 0))
	if tw >= 0:
		abits.append("导弹 %d" % tw)
	if cr_st >= 0 and cr_cap > 0:
		abits.append("箱 %d/%d" % [cr_st, cr_cap])
	vm["v_ammo"] = " · ".join(abits)

	var faults: Array = []
	if burning:
		faults.append("起火")
	if tl and tr:
		faults.append("双履带断")
	elif tl:
		faults.append("左履带断")
	elif tr:
		faults.append("右履带断")
	elif tshed:
		faults.append("履带将脱")
	if tyres_bad > 0:
		faults.append("%d轮胎损" % tyres_bad)
	if fd:
		faults.append("油料耗尽")
	if era:
		faults.append("爆反空")
	if no_drv:
		faults.append("无驾驶员")
	if gun_silent:
		faults.append("火炮瘫痪")
	vm["fault_line"] = " · ".join(faults)


func _veh_cat_word(u: Node) -> String:
	var raw := _veh_raw(u).to_lower()
	match _veh_kind_of(u):
		"tank":		return "主战坦克"
		"ifv":			return "步兵战车"
		"apc":
			if raw.contains("maxxpro") or raw.contains("kozak") or _call0_b(u, "is_mrap", false):
				return "防雷装甲车"
			return "装甲运兵车"
		"artillery":
			if raw.contains("tos"):
				return "温压火箭炮"
			if raw.contains("grad") or raw.contains("katyusha") or raw.contains("bm13"):
				return "火箭炮"
			if raw.contains("scud"):
				return "弹道导弹"
			return "自行火炮"
		"digger":		return "工程车辆"
		"truck":
			if raw.contains("ammo"):
				return "弹药卡车"
			if raw.contains("radar"):
				return "雷达车"
			return "后勤车辆"
		"technical":	return "武装皮卡"
		"jeep":			return "轻型载具"
		"heli":
			if raw.contains("blackhawk"):
				return "运输直升机"
			return "武装直升机"
		"ugv":			return "无人平台"
		_: 				return "车辆"


func _veh_status(u: Node, vhp: float, vmx: float) -> Array:
	if _flag(u, "dead") or vhp <= 0.0:
		return ["残骸", C_BAD]
	if _num(u, "_cook_left", 0.0) > 0.0 or _truthy(u.get("cooked")):
		return ["起火殉爆", C_BAD]
	var trk := _veh_track_info(u)
	if bool(trk.get("any", false)) or _num(u, "mobility", 1.0) < 0.5:
		return ["失去机动", C_BAD]
	if _truthy(u.get("fuel_dry")):
		return ["燃料耗尽", C_BAD]
	if _num(u, "_reload_t", 0.0) > 0.05:
		return ["装填中", C_AMBER]
	if _call0_b(u, "engaging", false) or _call0_b(u, "attacking", false):
		return ["交战中", C_WARN]
	var ut: Variant = u.get("utility")
	if ut is Object and is_instance_valid(ut as Object):
		var jb: Variant = (ut as Object).get("job")
		if jb is String and String(jb) != "":
			return ["后勤作业", C_CALM]
	if maxf(absf(_num(u, "_move_speed", 0.0)), absf(_num(u, "_speed", 0.0))) > 0.35:
		return ["机动中", C_OK]
	if vhp < vmx * 0.99:
		return ["受损警戒", C_WARN]
	return ["空闲", C_OK]


func _man_status(u: Node) -> Array:
	if _flag(u, "dead"):
		return ["阵亡", C_BAD]
	if _flag(u, "retired"):
		return ["撤退", C_DIM]
	if _flag(u, "surrendered") or _flag(u, "cuffed"):
		return ["投降", C_AMBER]
	if _flag(u, "downed"):
		return ["倒地", C_BAD]
	if _truthy(u.get("jam_state")):
		return ["卡壳", C_WARN]
	if _flag(u, "reloading"):
		return ["换弹中", C_STEEL]
	if _flag(u, "firing_rpg"):
		return ["发射火箭", C_AMBER]
	if _flag(u, "throwing"):
		return ["投掷中", C_AMBER]
	if _flag(u, "digging"):
		return ["构筑掩体", C_CALM]
	if _flag(u, "being_dragged") or _truthy(u.get("active_drag")):
		return ["拖拽救援", C_OK]
	if _num(u, "limp_leg", -1.0) > 0.0 or _num(u, "crawl_bad_leg", -1.0) > 0.0:
		return ["跛行", C_WARN]
	if _num(u, "suppression", 0.0) > 0.45:
		return ["遭压制", C_WARN]
	return ["在场", C_OK]


func _tx(c: Control, f: Font, pos: Vector2, txt: String, size: int, col: Color) -> void:
	c.draw_string(f, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _tx_w(f: Font, txt: String, size: int) -> float:
	return f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _draw_card(c: Control) -> void:
	var vm := _card_vm()
	if vm.is_empty():
		return
	_hit_zones.clear()
	var f := c.get_theme_default_font()
	if f == null:
		return
	var W := maxf(c.size.x, HC_W)
	var PAD := HC_PAD
	var kek := Color(0.95, 0.96, 0.96, 1.0)
	var dim := Color(0.55, 0.58, 0.62, 0.95)
	var faint := Color(0.42, 0.46, 0.50, 0.90)
	var hair := Color(0.42, 0.45, 0.48, 0.17)
	var is_v := bool(vm["veh"])
	var fresh := not bool(vm.get("stale", false))
	var vm_tm := int(vm.get("team", 1 if bool(vm.get("red", false)) else 0))
	var vm_fac := int(vm.get("faction", _team_faction(vm_tm)))
	var vm_air := bool(vm.get("air", false))
	var team_col: Color = _team_color(vm_tm)
	var H := maxf(c.size.y, float(vm.get("card_h", 290.0)))
	# 原版 HudLook.pane 轻烟熏无重框玻璃：微弱白边 + 顶左高光渐隐边（对齐 MARCUS MARTIN / 挖掘机 卡）
	c.draw_rect(Rect2(4.0, 4.0, W - 8.0, H - 8.0), Color(0.024, 0.027, 0.031, 0.22))
	c.draw_rect(Rect2(0.5, 0.5, W - 1.0, H - 1.0), Color(1.0, 1.0, 1.0, 0.12 if fresh else 0.07), false, 1.0)
	c.draw_polyline_colors(
		PackedVector2Array([Vector2(7.0, 1.0), Vector2(W - 7.0, 1.0)]),
		PackedColorArray([Color(1.0, 1.0, 1.0, 0.38), Color(1.0, 1.0, 1.0, 0.06)]), 1.0)
	c.draw_polyline_colors(
		PackedVector2Array([Vector2(1.0, 7.0), Vector2(1.0, H - 7.0)]),
		PackedColorArray([Color(1.0, 1.0, 1.0, 0.30), Color(1.0, 1.0, 1.0, 0.04)]), 1.0)

	# ---------- ① 标题区（左：原版金属军牌/军衔徽章 + 金色呼号）+ 融合剪影照片（右） ----------
	c.draw_rect(Rect2(PAD, 20.0, 2.0, 50.0), Color(team_col.r, team_col.g, team_col.b, 0.68))
	var gr_v := int(vm.get("grade", 0))
	var d_badge := String(vm.get("duty", ""))
	var ins_pos := Vector2(PAD + 17.0, 46.0)
	_ensure_insignia_scripts()
	var ins_drawn := false
	if d_badge == "连长" or d_badge == "排长":
		var off_g := 2 if d_badge == "连长" else 0
		if _off_ins_cls != null:
			_off_ins_cls.call("draw", c, ins_pos, off_g, vm_fac, 22.0, 1.0)
			ins_drawn = true
	elif gr_v > 0 or vm_air:
		if _rank_ins_cls != null:
			_rank_ins_cls.call("draw", c, ins_pos, gr_v, vm_fac, 22.0, 1.0, vm_air)
			ins_drawn = true
	if not ins_drawn:
		var ds := 5.0
		c.draw_polyline(PackedVector2Array([
			ins_pos + Vector2(0.0, -ds), ins_pos + Vector2(ds, 0.0),
			ins_pos + Vector2(0.0, ds), ins_pos + Vector2(-ds, 0.0),
			ins_pos + Vector2(0.0, -ds)
		]), Color(1.0, 1.0, 1.0, 0.28), 1.0, true)
	var tx_x := PAD + 34.0
	var max_tw := W - PAD - HC_PHOTO_W - tx_x - 4.0
	var nick_txt := String(vm.get("nick", ""))
	var cat_txt := String(vm.get("cat", ""))
	if nick_txt != "":
		var nk_s := "“%s”" % nick_txt
		var nkw := _tx_w(f, nk_s, 10)
		_tx(c, f, Vector2(tx_x, 26.0), nk_s, 10, C_GOLD)
		var cat_x := tx_x + nkw + 6.0
		if cat_txt != "" and cat_x + 28.0 < W - PAD - 8.0:
			c.draw_line(Vector2(cat_x - 3.0, 17.0), Vector2(cat_x - 3.0, 27.0), Color(1.0, 1.0, 1.0, 0.18), 1.0)
			_tx(c, f, Vector2(cat_x, 26.0), cat_txt, 9, dim)
	else:
		_tx(c, f, Vector2(tx_x, 26.0), cat_txt, 10, dim)
	var ttl := String(vm.get("title", ""))
	if d_badge == "连长":
		ttl = "◆ " + ttl
	elif d_badge == "排长":
		ttl = "★ " + ttl
	var tfs := 18
	if _tx_w(f, ttl, 18) > max_tw + 28.0:
		tfs = 15
	if _tx_w(f, ttl, tfs) > max_tw + 28.0:
		tfs = 13
	while ttl.length() > 3 and _tx_w(f, ttl, tfs) > max_tw + 28.0:
		ttl = ttl.substr(0, ttl.length() - 2) + "…"
	# 照片先画（柔和透明融入背景，无硬边框，对齐原版士兵/载具卡）
	var pr := Rect2(W - PAD - HC_PHOTO_W + 6.0, 14.0, HC_PHOTO_W, HC_PHOTO_H)
	var tex: Texture2D = null
	if fresh:
		tex = _photo_for(_sel)
	else:
		tex = _last_photo
	if tex != null:
		var fit_pr := _fit_photo_rect(tex, pr)
		c.draw_texture_rect(tex, fit_pr, false, Color(1.0, 1.0, 1.0, 0.72 if fresh else 0.44))
	else:
		_dashed_rect(c, pr, Color(1.0, 1.0, 1.0, 0.12), 3.0)
		_tx(c, f, pr.position + Vector2(pr.size.x * 0.5 - 14.0, pr.size.y * 0.5 + 4.0), "无图像", 10, faint)
	# 姓名排版：含空格时前弱后亮（如 MARCUS MARTIN）
	var sp_idx := ttl.find(" ")
	if not is_v and sp_idx > 0 and sp_idx < ttl.length() - 1:
		var fn_p := ttl.substr(0, sp_idx + 1)
		var ln_p := ttl.substr(sp_idx + 1)
		var fnw := _tx_w(f, fn_p, tfs)
		_tx(c, f, Vector2(tx_x, 51.0), fn_p, tfs, Color(0.92, 0.93, 0.94, 0.78))
		_tx(c, f, Vector2(tx_x + fnw, 51.0), ln_p, tfs, Color(1.0, 1.0, 1.0, 1.0))
	else:
		_tx(c, f, Vector2(tx_x, 51.0), ttl, tfs, kek if is_v else team_col.lightened(0.45))
	var sub_x := tx_x
	var sub_max := max_tw + 14.0
	var rk_nm := _rank_name(gr_v)
	var xp := int(vm.get("xp", 0))
	var need := (gr_v + 1) * 15
	var xp_tail := "  %d/%d 经验" % [xp, need] if xp < need else "  经验 %d" % xp
	if _tx_w(f, rk_nm + xp_tail, 10) > sub_max:
		xp_tail = " " + str(xp) + "XP"
	var rk_col := C_GOLD if (gr_v > 0 or vm_air) else dim
	var rkw := _tx_w(f, rk_nm, 10)
	_tx(c, f, Vector2(sub_x, 70.0), rk_nm, 10, rk_col)
	_tx(c, f, Vector2(sub_x + rkw, 70.0), xp_tail, 10, dim)

	# ---------- ② 军衔轴 ----------
	_draw_card_hair(c, PAD, W - PAD, 120.0)
	_draw_ladder(c, f, PAD, 132.0, W - PAD * 2.0, int(vm.get("grade", 0)), float(vm.get("prog", -1.0)))

	# ---------- ③ 三联大数字 + 平面图 ----------
	_draw_card_hair(c, PAD, W - PAD, 156.0)
	var xs := PAD
	for k in 3:
		var rawv := int(vm["n%d" % (k + 1)])
		var val := str(rawv)
		if bool(vm.get("pct3", false)) and k == 2:
			val = "%d%%" % rawv
		_tx(c, f, Vector2(xs, 184.0), val, 19, kek)
		_tx(c, f, Vector2(xs, 199.0), String(vm["c%d" % (k + 1)]), 11, dim)
		xs += 60.0

	if is_v:
		var pl := Rect2(W - PAD - HC_PLAN_W, 158.0, HC_PLAN_W, HC_PLAN_H)
		_draw_plan_box(c, pl, vm)
		var bad2 := bool(vm.get("bad", false))
		var hits_n := int(vm.get("hits", 0))
		var pl_txt := "未受损"
		var pl_col := dim
		if bool(vm.get("stale", false)) or int(vm.get("hp_pct", 0)) <= 0:
			pl_txt = "残骸"
			pl_col = C_BAD
		elif bad2 or hits_n > 0:
			pl_txt = "受击 %d 次" % hits_n if hits_n > 0 else "已受损"
			pl_col = C_BAD if (bool(vm.get("tg", false)) or int(vm.get("tyres_bad", 0)) > 0 or bool(vm.get("fd", false)) or int(vm.get("hp_pct", 100)) < 50) else C_WARN
		var pl_w := _tx_w(f, pl_txt, 10)
		_tx(c, f, Vector2(pl.position.x + (pl.size.x - pl_w) * 0.5, pl.end.y + 11.0), pl_txt, 10, pl_col)

	# ---------- ④ 状态区：生命值 / 士气 / 压制（士兵）· 武器+车组+属性（载具） ----------
	_draw_card_hair(c, PAD, W - PAD, 208.0)
	var y1 := 224.0
	var y2 := 244.0
	if is_v:
		if _veh_stats_open:
			var hp_cur := int(round(float(vm.get("hp", 0.0))))
			var hp_max := int(round(float(vm.get("hp_max", 200.0))))
			var hits_v := int(vm.get("hits", 0))
			var defl_v := int(vm.get("defl", 0))
			var sup_v := float(vm.get("sup", 0.0))
			_tx(c, f, Vector2(PAD, 224.0), "车体", 10, faint)
			_mini_bar(c, PAD + 30.0, 219.0, 56.0, float(vm.get("hp_pct", 0)) / 100.0, C_OK if int(vm.get("hp_pct", 0)) >= 70 else (C_WARN if int(vm.get("hp_pct", 0)) >= 35 else C_BAD))
			_tx(c, f, Vector2(PAD + 92.0, 224.0), "%d/%d  ·  受击%d / 跳弹%d" % [hp_cur, hp_max, hits_v, defl_v], 10, kek)

			var mob_pct := int(round(float(vm.get("mob", 1.0)) * 100.0))
			var spd_v := float(vm.get("speed", 0.0))
			var t_spd := float(vm.get("top_speed", 0.0))
			var gear_s := ""
			if bool(vm.get("wheeled", false)):
				var tb_n := int(vm.get("tyres_bad", 0))
				gear_s = "轮胎%d爆" % tb_n if tb_n > 0 else "轮胎完好"
			else:
				var t_l := bool(vm.get("tl", false))
				var t_r := bool(vm.get("tr", false))
				if t_l and t_r:
					gear_s = "双履带断"
				elif t_l or t_r:
					gear_s = "单侧断履"
				else:
					gear_s = "履带完好"
			var spd_s := "%.1f/%.0fm/s" % [spd_v, t_spd] if t_spd > 0.1 else "%.1fm/s" % spd_v
			_tx(c, f, Vector2(PAD, 246.0), "机动", 10, faint)
			_tx(c, f, Vector2(PAD + 30.0, 246.0), "%s · 出力%d%% · %s · %s" % [spd_s, mob_pct, gear_s, "断油" if bool(vm.get("fd", false)) else "油足"], 10, dim)

			var wr := int(round(float(vm.get("wrange", 0.0))))
			var fire_s := String(vm.get("v_ammo", ""))
			if fire_s == "":
				fire_s = "无主战武器" if bool(vm.get("unarmed", false)) else "武器待命"
			if wr > 0:
				fire_s += " · 射程 %dm" % wr
			_tx(c, f, Vector2(PAD, 268.0), "火力", 10, faint)
			_tx(c, f, Vector2(PAD + 30.0, 268.0), fire_s, 10, kek)

			var cok_s := int(vm.get("crew_ok", 0))
			var call_s := int(vm.get("crew_all", 0))
			var rin_s := int(vm.get("riders_in", 0))
			var rinc_s := int(vm.get("riders_in_cap", 0))
			var rtop_s := int(vm.get("riders_top", 0))
			var rtopc_s := int(vm.get("riders_top_cap", 0))
			var carry_s := "车组 %d/%d" % [cok_s, call_s]
			if rinc_s > 0 or rin_s > 0:
				carry_s += " · 车舱 %d/%d" % [rin_s, maxi(rinc_s, rin_s)]
			if rtopc_s > 0 or rtop_s > 0:
				carry_s += " · 车顶 %d/%d" % [rtop_s, maxi(rtopc_s, rtop_s)]
			_tx(c, f, Vector2(PAD, 290.0), "载运", 10, faint)
			_tx(c, f, Vector2(PAD + 30.0, 290.0), carry_s, 10, dim)

			var fl_s := String(vm.get("fault_line", ""))
			var tail_info := "压制 %.2f  ·  %s" % [sup_v, "战损异常: " + fl_s if fl_s != "" else "各模块运行正常"]
			_tx(c, f, Vector2(PAD, 314.0), tail_info, 10, C_WARN if fl_s != "" else faint)
		else:
			# 武器 / 弹匣格 / 导弹 / 烟幕 / 乘员舱分段行（对齐原版布雷德利卡）
			var arms := vm.get("arms", []) as Array
			var ry := 223.0
			for ar in arms:
				var ad: Dictionary = ar
				var amode := String(ad.get("mode", "status"))
				var albl := String(ad.get("lbl", ""))
				_tx(c, f, Vector2(PAD, ry), albl, 10, dim)
				if amode == "bar":
					var st_b := String(ad.get("st", ""))
					var bcol: Color = ad.get("col", C_STEEL)
					var bw := 112.0 if st_b == "" else 74.0
					var stw := _tx_w(f, st_b, 10)
					var bx_end := (W - PAD - stw - 6.0) if st_b != "" else (W - PAD)
					var bx_s := bx_end - bw
					c.draw_rect(Rect2(bx_s, ry - 4.5, bw, 2.5), Color(0.28, 0.31, 0.35, 0.75))
					var bfrac := clampf(float(ad.get("frac", 1.0)), 0.0, 1.0)
					if bfrac > 0.005:
						c.draw_rect(Rect2(bx_s, ry - 4.5, maxf(2.0, bw * bfrac), 2.5), bcol)
					if st_b != "":
						_tx(c, f, Vector2(W - PAD - stw, ry), st_b, 10, bcol)
				elif amode == "cells":
					var cur_c := int(ad.get("cur", 0))
					var max_c := maxi(int(ad.get("max", 1)), 1)
					var ccol: Color = ad.get("col", kek)
					var cnt_s := "%d / %d" % [cur_c, max_c]
					var cnt_w := _tx_w(f, cnt_s, 10)
					_tx(c, f, Vector2(W - PAD - cnt_w, ry), cnt_s, 10, kek if cur_c > 0 else C_BAD)
					var show_m := mini(max_c, 16)
					var pitch := 5.5
					var cell_w := 3.8
					var cells_w := float(show_m) * pitch
					var cx0 := W - PAD - cnt_w - 8.0 - cells_w
					for ci in show_m:
						var filled := ci < cur_c
						if max_c > 16:
							filled = (float(ci) / float(show_m)) < (float(cur_c) / float(max_c))
						var cr_rect := Rect2(cx0 + float(ci) * pitch, ry - 8.0, cell_w, 8.5)
						if filled:
							c.draw_rect(cr_rect, ccol)
						else:
							c.draw_rect(cr_rect, Color(0.22, 0.25, 0.28, 0.55), false, 1.0)
				else:
					var st_t := String(ad.get("st", ""))
					var st_c: Color = ad.get("col", dim)
					var stw2 := _tx_w(f, st_t, 10)
					_tx(c, f, Vector2(W - PAD - stw2, ry), st_t, 10, st_c)
					if amode == "riders":
						var r_uid := int(ad.get("uid", 0))
						if r_uid != 0:
							_hit_zones.append([Rect2(PAD, ry - 11.0, W - PAD * 2.0, 16.0), "riders", r_uid])
				ry += 17.0

			var sep_y := ry - 9.0
			c.draw_line(Vector2(PAD, sep_y), Vector2(W - PAD, sep_y), hair, 1.0)
			var y := sep_y + 16.0
			var crew := vm.get("crew", []) as Array
			if crew.is_empty():
				_tx(c, f, Vector2(PAD, y), "无乘员", 11, faint)
			else:
				for e in crew:
					var rank := String(e.get("rank", ""))
					var nm := String(e.get("name", ""))
					var gone := bool(e.get("gone", false))
					var c_gr := int(e.get("grade", 0))
					var c_air_b := bool(e.get("air", vm_air))
					if _rank_ins_cls != null and (c_gr > 0 or c_air_b):
						_rank_ins_cls.call("draw", c, Vector2(PAD + 7.0, y - 4.0), c_gr, vm_fac, 11.0, 0.35 if gone else 1.0, c_air_b)
					else:
						_draw_chevrons(c, Vector2(PAD + 4.0, y - 4.0), mini(maxi(c_gr, 1), 3), faint if gone else C_GOLD)
					_tx(c, f, Vector2(PAD + 17.0, y), rank, 10, faint)
					_tx(c, f, Vector2(PAD + 48.0, y), nm, 11, faint if gone else kek)
					var pos := String(e.get("pos", ""))
					var tail := String(e.get("tail", ""))
					var c_kills := int(e.get("ck", 0))
					var c_hulls := int(e.get("ch", 0))
					var posw := _tx_w(f, pos, 10)
					var extra_right := PAD + posw + 8.0
					var mid_info := ""
					var mid_col: Color = e.get("tailc", dim)
					if c_kills > 0 or c_hulls > 0:
						mid_info = "杀%d" % c_kills if c_hulls == 0 else "杀%d·毁%d" % [c_kills, c_hulls]
						mid_col = C_AMBER
					elif gone or tail.contains("生命") or tail.contains("无"):
						if gone or tail.contains("无"):
							mid_info = tail
						elif int(round(float(tail.replace("生命 ", "")))) < 95:
							mid_info = tail
					if mid_info != "":
						var miw := _tx_w(f, mid_info, 9)
						_tx(c, f, Vector2(W - extra_right - miw, y), mid_info, 9, mid_col)
					_tx(c, f, Vector2(W - PAD - posw, y), pos, 10, C_WARN if (pos == "驾驶员" and gone) else dim)
					if int(e.get("uid", 0)) != 0:
						_hit_zones.append([Rect2(PAD, y - 11.0, W - PAD * 2.0, 17.0), "crew", e.get("uid", 0)])
					y += 18.0
				var cmore := int(vm.get("crew_more", 0))
				if cmore > 0 and y < H - 30.0:
					_tx(c, f, Vector2(PAD + 11.0, y), "… 另有 %d 名乘员" % cmore, 9, faint)

			# 底部异常提醒（仅在有战损异常或压制时显示）
			var flt := String(vm.get("fault_line", ""))
			var vsup := float(vm.get("sup", 0.0))
			if flt != "" or vsup > 0.15:
				var ftxt := flt if flt != "" else ("压制 %.2f" % vsup)
				if flt != "" and vsup > 0.15:
					ftxt = "%s · 压制 %.2f" % [flt, vsup]
				_tx(c, f, Vector2(PAD, H - 24.0), ftxt, 9, C_WARN if flt != "" else faint)
	else:
		# 生命值 / 士气：两条细条 + 原值；士气后面跟两字状态词
		var hp := float(vm.get("hp", 0.0))
		var mn := float(vm.get("mind", 0.0))
		var hpc: Color = C_OK
		if hp < 30.0:
			hpc = C_BAD
		elif hp < 55.0:
			hpc = C_WARN
		var mnc: Color = vm.get("moodc", C_STEEL)
		_tx(c, f, Vector2(PAD, y1), "生命值", 9, faint)
		_mini_bar(c, PAD + 30.0, y1 - 4.0, 30.0, hp / 100.0, hpc)
		_tx(c, f, Vector2(PAD + 64.0, y1), "%d" % int(round(hp)), 10, kek)
		var x2 := PAD + 100.0
		_tx(c, f, Vector2(x2, y1), "士气", 9, faint)
		_mini_bar(c, x2 + 24.0, y1 - 4.0, 30.0, mn / 100.0, mnc)
		_tx(c, f, Vector2(x2 + 58.0, y1), "%d" % int(round(mn)), 10, kek)
		_tx(c, f, Vector2(x2 + 80.0, y1), String(vm.get("mood", "")), 10, mnc)
		# 压制：0..1 的原生 suppression，越高压枪口越抬不起来
		var sup := float(vm.get("sup", 0.0))
		var spc: Color = C_DIM
		if sup > 0.45:
			spc = C_WARN
		_tx(c, f, Vector2(PAD, y2), "压制", 9, faint)
		_mini_bar(c, PAD + 24.0, y2 - 4.0, 30.0, sup, spc)
		_tx(c, f, Vector2(PAD + 58.0, y2), "%.2f" % sup, 10, kek)
		# 原版风弹药竖格条（暖琥珀暗槽 + 白色竖齿）
		var am_cur := int(vm.get("ammo", 0))
		var am_sp := int(vm.get("spare", 0))
		var am_x := PAD + 92.0
		var am_ticks := 8
		var am_filled := clampi(int(round(float(am_cur) / maxf(float(maxi(am_cur, 30)), 1.0) * float(am_ticks))), 0, am_ticks)
		if am_cur > 0 and am_filled == 0:
			am_filled = 1
		c.draw_rect(Rect2(am_x - 3.0, y2 - 10.0, float(am_ticks) * 4.5 + 4.0, 12.0), Color(0.118, 0.090, 0.043, 0.42))
		c.draw_rect(Rect2(am_x - 3.0, y2 - 10.0, float(am_ticks) * 4.5 + 4.0, 12.0), Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.34), false, 1.0)
		for ti_a in am_ticks:
			var t_col := Color(0.95, 0.94, 0.90, 0.95) if ti_a < am_filled else Color(1.0, 1.0, 1.0, 0.14)
			c.draw_rect(Rect2(am_x + float(ti_a) * 4.5, y2 - 7.5, 2.6, 7.0), t_col)
		_tx(c, f, Vector2(am_x + float(am_ticks) * 4.5 + 6.0, y2), "%d/%d" % [am_cur, am_sp], 9, C_GOLD if am_cur > 0 else C_BAD)
		# 班排归属与指挥职务：右对齐，长班号也不会越出卡边
		var post := String(vm.get("post", ""))
		var duty_t := String(vm.get("duty", ""))
		var scope_t := String(vm.get("duty_scope", ""))
		if duty_t == "连长" or duty_t == "排长":
			var d_col: Color = C_GOLD if duty_t == "连长" else C_AMBER
			var d_str := duty_t if scope_t == "" else "%s·%s" % [duty_t, scope_t]
			var dw2 := _tx_w(f, d_str, 9)
			_tx(c, f, Vector2(W - PAD - dw2, y2), d_str, 9, d_col)
		elif post != "":
			var p_str := post if duty_t == "" else "%s·%s" % [duty_t, post]
			var pw := _tx_w(f, p_str, 9)
			_tx(c, f, Vector2(W - PAD - pw, y2), p_str, 9, C_STEEL if duty_t != "" else faint)
		var swr := int(round(float(vm.get("wrange", 0.0))))
		var sy_next := 260.0
		if swr > 2:
			var swr_txt := "攻击射程 %dm" % swr if bool(vm.get("wrange_exact", false)) else "攻击射程 约%dm" % swr
			_tx(c, f, Vector2(PAD, sy_next), swr_txt, 9, C_AMBER)
		var temp_s := String(vm.get("temp", ""))
		var merit_s := String(vm.get("merit", ""))
		var deed_s := String(vm.get("deed", ""))
		if temp_s != "" or merit_s != "":
			var ry_sr := 276.0 if swr > 2 else 260.0
			_draw_card_hair(c, PAD, W - PAD, ry_sr - 11.0)
			if temp_s != "":
				_tx(c, f, Vector2(PAD, ry_sr), temp_s, 9, C_GOLD)
			if merit_s != "":
				var mw := _tx_w(f, merit_s, 9)
				_tx(c, f, Vector2(W - PAD - mw, ry_sr), merit_s, 9, dim)
			if deed_s != "" and ry_sr + 15.0 < H - 20.0:
				var deed_fit := deed_s
				while deed_fit.length() > 6 and _tx_w(f, "★ " + deed_fit, 9) > W - PAD * 2.0:
					deed_fit = deed_fit.substr(0, deed_fit.length() - 2) + "…"
				_tx(c, f, Vector2(PAD, ry_sr + 14.0), "★ " + deed_fit, 9, Color(0.86, 0.88, 0.90, 0.88))
		elif deed_s != "":
			var ry_d2 := 276.0 if swr > 2 else 260.0
			var deed_fit2 := deed_s
			while deed_fit2.length() > 6 and _tx_w(f, "★ " + deed_fit2, 9) > W - PAD * 2.0:
				deed_fit2 = deed_fit2.substr(0, deed_fit2.length() - 2) + "…"
			_tx(c, f, Vector2(PAD, ry_d2), "★ " + deed_fit2, 9, Color(0.86, 0.88, 0.90, 0.88))

	# ---------- ⑤ 底栏 ----------
	var stc: Color = vm.get("stc", C_STEEL)
	var sty := H - 10.0
	c.draw_circle(Vector2(PAD + 3.0, sty - 3.5), 3.0, stc)
	if bool(vm.get("stale", false)):
		_tx(c, f, Vector2(PAD + 11.0, sty), "已销毁 · 最后已知状态", 11, C_BAD)
	else:
		_tx(c, f, Vector2(PAD + 11.0, sty), String(vm.get("st", "")), 11, kek)
	var op := "◉ 跟随观察"
	var opc := dim
	if _cam_follow != null and is_instance_valid(_cam_follow) and _cam_follow == _sel:
		op = "◉ 跟随观察中"
		opc = C_AMBER
	var ow := _tx_w(f, op, 10)
	var ox := W - PAD - ow
	_tx(c, f, Vector2(ox, sty), op, 10, opc)
	_hit_zones.append([Rect2(ox - 4.0, sty - 12.0, ow + 8.0, 18.0), "focus", ""])
	if is_v:
		var st_btn := "▪ 属性" if _veh_stats_open else "▫ 属性"
		var st_col := C_AMBER if _veh_stats_open else dim
		var st_bw := _tx_w(f, st_btn, 10)
		var st_bx := ox - 14.0 - st_bw
		_tx(c, f, Vector2(st_bx, sty), st_btn, 10, st_col)
		_hit_zones.append([Rect2(st_bx - 4.0, sty - 12.0, st_bw + 8.0, 18.0), "stats", ""])


func _mini_bar(c: Control, x: float, y: float, w: float, v: float, col: Color) -> void:
	# 卡片里的细条：原版 HudLook.well 深底槽 + 顶部微光高光
	c.draw_rect(Rect2(x, y, w, 4.0), Color(0.024, 0.027, 0.031, 0.56))
	c.draw_rect(Rect2(x, y, w, 4.0), Color(1.0, 1.0, 1.0, 0.10), false, 0.8)
	var fv := clampf(v, 0.0, 1.0)
	if fv > 0.001:
		var fw := maxf(2.0, w * fv)
		c.draw_rect(Rect2(x, y, fw, 4.0), col)
		c.draw_line(Vector2(x, y + 0.5), Vector2(x + fw, y + 0.5), Color(1.0, 1.0, 1.0, 0.28), 0.7)


func _dashed_rect(c: Control, r: Rect2, col: Color, dash: float) -> void:
	var x := r.position.x
	while x < r.end.x:
		var x2 := minf(x + dash, r.end.x)
		c.draw_line(Vector2(x, r.position.y), Vector2(x2, r.position.y), col, 1.0)
		c.draw_line(Vector2(x, r.end.y), Vector2(x2, r.end.y), col, 1.0)
		x += dash * 2.0
	var y := r.position.y
	while y < r.end.y:
		var y2 := minf(y + dash, r.end.y)
		c.draw_line(Vector2(r.position.x, y), Vector2(r.position.x, y2), col, 1.0)
		c.draw_line(Vector2(r.end.x, y), Vector2(r.end.x, y2), col, 1.0)
		y += dash * 2.0


func _draw_chevrons(c: Control, pos: Vector2, count: int, col: Color) -> void:
	var n := clampi(count, 1, 3)
	var dy0 := -float(n - 1) * 1.4
	for i in n:
		var y := pos.y + dy0 + float(i) * 2.8
		c.draw_polyline(PackedVector2Array([
			Vector2(pos.x - 3.6, y + 1.5),
			Vector2(pos.x, y - 1.5),
			Vector2(pos.x + 3.6, y + 1.5)
		]), col, 1.3, true)


func _draw_card_hair(c: Control, x0: float, x1: float, y: float) -> void:
	var m0 := lerpf(x0, x1, 0.09)
	var m1 := lerpf(x0, x1, 0.91)
	var k := Color(1.0, 1.0, 1.0, 0.16)
	var z := Color(1.0, 1.0, 1.0, 0.0)
	c.draw_polyline_colors(
		PackedVector2Array([Vector2(x0, y), Vector2(m0, y), Vector2(m1, y), Vector2(x1, y)]),
		PackedColorArray([z, k, k, z]), 1.0)


func _service_record_vm(u: Node) -> Dictionary:
	var out := {"temp": "", "merit": "", "deed": "", "prog": -1.0}
	if not _ok(u):
		return out
	var rec: Object = _rec_obj(u)
	if rec == null and _veh.has(u):
		for sl in _veh_crew_slots(u):
			var sd := sl as Dictionary
			var rr: Variant = sd.get("rec", null)
			if rr is Object and is_instance_valid(rr as Object):
				rec = rr as Object
				break
			var cn: Variant = sd.get("node", null)
			if cn is Node and is_instance_valid(cn as Object):
				rec = _rec_obj(cn as Node)
				if rec != null:
					break
	if rec == null or not is_instance_valid(rec):
		return out
	if rec.has_method("temperament"):
		var raw_t := String(rec.call("temperament"))
		const TEMP_ZH := {
			"HOTHEAD": "暴躁", "CAUTIOUS": "谨慎", "STEADY": "沉稳",
			"JUMPY": "敏锐紧张", "PATIENT": "耐心", "RESTLESS": "急躁",
			"DELIBERATE": "深思熟虑", "QUICK": "迅捷", "LEVEL-HEADED": "冷静",
		}
		var zh_t := String(TEMP_ZH.get(raw_t, raw_t))
		if zh_t != "":
			out["temp"] = "性格·%s" % zh_t
	if rec.has_method("progress"):
		var pv: Variant = rec.call("progress")
		if typeof(pv) == TYPE_FLOAT or typeof(pv) == TYPE_INT:
			out["prog"] = clampf(float(pv), 0.0, 1.0)
	var rv := int(_rec_read_num(rec, "revives", 0.0))
	var cp := int(_rec_read_num(rec, "captures", 0.0))
	var es := int(_rec_read_num(rec, "escapes", 0.0))
	var mp := PackedStringArray()
	if rv > 0:
		mp.append("救%d" % rv)
	if cp > 0:
		mp.append("俘/占%d" % cp)
	if es > 0:
		mp.append("脱险%d" % es)
	if not mp.is_empty():
		out["merit"] = "战功 " + " · ".join(mp)
	var dv: Variant = rec.get("deeds")
	if dv is Array and not (dv as Array).is_empty():
		var last_d: Variant = (dv as Array).back()
		if last_d is Array and (last_d as Array).size() >= 2:
			out["deed"] = String((last_d as Array)[1]).strip_edges()
	return out


func _ensure_insignia_scripts() -> void:
	if _ins_tried:
		return
	_ins_tried = true
	if ResourceLoader.exists("res://scripts/ui/rank_insignia.gd"):
		_rank_ins_cls = load("res://scripts/ui/rank_insignia.gd") as Script
	if ResourceLoader.exists("res://scripts/ui/officer_insignia.gd"):
		_off_ins_cls = load("res://scripts/ui/officer_insignia.gd") as Script


func _draw_ladder(c: Control, f: Font, x0: float, cy: float, w: float, g: int, prog: float = -1.0) -> void:
	# 复刻原版 Dossier.draw_ladder：暖金渐亮线 + 光晕菱形节点 + 晋升脉冲点
	var n := RANKS.size()
	var span := 5
	var lo := clampi(g - 2, 0, maxi(n - span, 0))
	var cnt := mini(n - lo, span)
	var step := w / float(maxi(cnt - 1, 1))
	c.draw_line(Vector2(x0, cy), Vector2(x0 + w, cy), Color(1.0, 1.0, 1.0, 0.13), 1.0)
	var active_i := clampi(g - lo, 0, maxi(cnt - 1, 0))
	var lit_w := step * float(active_i)
	if prog > 0.01 and active_i < cnt - 1:
		lit_w += step * clampf(prog, 0.0, 1.0) * 0.92
	var gold_hi := C_GOLD.lightened(0.28)
	if lit_w > 0.5:
		c.draw_polyline_colors(
			PackedVector2Array([Vector2(x0, cy), Vector2(x0 + lit_w, cy)]),
			PackedColorArray([Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.45), C_GOLD]), 1.6, true)
	var dim2 := Color(0.55, 0.58, 0.62, 0.92)
	for i in cnt:
		var gi := lo + i
		var x := x0 + step * float(i)
		var m := Vector2(x, cy)
		var on := gi == g
		if on:
			var here := gold_hi if g > 0 else C_INK
			c.draw_circle(m, 7.0, Color(here.r, here.g, here.b, 0.15), true, -1.0, true)
			var r := 4.4
			c.draw_colored_polygon(PackedVector2Array([
				m + Vector2(0.0, -r), m + Vector2(r, 0.0), m + Vector2(0.0, r), m + Vector2(-r, 0.0)
			]), here)
		elif gi < g:
			var rp := 3.3
			c.draw_colored_polygon(PackedVector2Array([
				m + Vector2(0.0, -rp), m + Vector2(rp, 0.0), m + Vector2(0.0, rp), m + Vector2(-rp, 0.0)
			]), Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.85))
		else:
			var r2 := 3.3
			var pts := PackedVector2Array([
				m + Vector2(0.0, -r2), m + Vector2(r2, 0.0), m + Vector2(0.0, r2), m + Vector2(-r2, 0.0)
			])
			c.draw_colored_polygon(pts, Color(0.03, 0.035, 0.04, 1.0))
			c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(1.0, 1.0, 1.0, 0.30), 1.0, true)
		var lab := String(RANKS[gi])
		var lw := f.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		var lcol := C_GOLD if on else dim2
		c.draw_string(f, Vector2(x - lw * 0.5, cy + 19.0), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, lcol)
	if prog > 0.02 and active_i < cnt - 1:
		var px_dot := x0 + lit_w
		c.draw_circle(Vector2(px_dot, cy), 4.0, Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.24), true, -1.0, true)
		c.draw_circle(Vector2(px_dot, cy), 1.8, gold_hi, true, -1.0, true)


func _draw_plan_box(c: Control, r: Rect2, vm: Dictionary) -> void:
	# 照原版 hull_card 线框：外框 + 分型车体/履带/车轮/旋翼 + 实时模块受损着色
	var bad := bool(vm.get("bad", false))
	var vk := String(vm.get("vk", ""))
	var wheeled := bool(vm.get("wheeled", false))
	var tl := bool(vm.get("tl", false))
	var tr := bool(vm.get("tr", false))
	var tb := int(vm.get("tyres_bad", 0))
	var dead_v := bool(vm.get("stale", false)) or int(vm.get("hp_pct", 100)) <= 0
	var line := Color(0.62, 0.66, 0.70, 0.78)
	var hull_line := C_BAD if dead_v else (C_WARN if int(vm.get("hp_pct", 100)) < 65 else line)
	var hull_fill := Color(0.22, 0.10, 0.10, 0.90) if dead_v else Color(0.13, 0.15, 0.17, 0.95)
	c.draw_rect(r, Color(0.05, 0.06, 0.07, 0.55))
	c.draw_rect(r, C_BAD if dead_v else Color(0.55, 0.58, 0.62, 0.65), false, 1.0)

	var cy := r.position.y + r.size.y * 0.5
	var x0 := r.position.x + 4.0
	var x1 := r.end.x - 4.0
	var y0 := r.position.y + 4.0
	var y1 := r.end.y - 5.0

	if vk == "heli":
		# 旋翼直升机：机身 + 尾梁 + 四叶旋翼
		var fuse := Rect2(x0 + 10.0, cy - 4.5, r.size.x - 26.0, 9.0)
		c.draw_rect(fuse, hull_fill)
		c.draw_rect(fuse, hull_line, false, 1.0)
		c.draw_line(Vector2(x0 + 2.0, cy), Vector2(fuse.position.x, cy), hull_line, 1.4)
		c.draw_line(Vector2(x0 + 2.0, cy - 4.0), Vector2(x0 + 2.0, cy + 4.0), hull_line, 1.0)
		var rcx := fuse.position.x + fuse.size.x * 0.55
		c.draw_line(Vector2(rcx - 10.0, cy - 10.0), Vector2(rcx + 10.0, cy + 10.0), line, 1.0)
		c.draw_line(Vector2(rcx - 10.0, cy + 10.0), Vector2(rcx + 10.0, cy - 10.0), line, 1.0)
		c.draw_circle(Vector2(r.end.x - 5.0, cy), 1.8, C_BAD if bad else Color(0.95, 0.96, 0.96, 0.9))
		return

	if wheeled:
		# 轮式车辆：4 或 6/8 轮
		var wn := 4 if (vk == "apc" or vk == "artillery") else 2
		for i in wn:
			var wx := lerpf(x0 + 5.0, x1 - 9.0, float(i) / float(maxi(wn - 1, 1)))
			var bc0 := C_BAD if tb > i else line
			var bc1 := C_BAD if tb > (i + 1) else line
			c.draw_rect(Rect2(wx, y0 - 1.5, 6.0, 2.5), bc0)
			c.draw_rect(Rect2(wx, y1 - 1.0, 6.0, 2.5), bc1)
	else:
		# 履带车辆：上下履带带齿纹（对齐截图顶部/底部线框）
		var c_top := C_BAD if tl else line
		var c_bot := C_BAD if tr else line
		c.draw_line(Vector2(x0, y0), Vector2(x1, y0), c_top, 1.2)
		c.draw_line(Vector2(x0, y1), Vector2(x1, y1), c_bot, 1.2)
		var tx := x0 + 3.0
		while tx < x1 - 2.0:
			c.draw_line(Vector2(tx, y0 - 1.5), Vector2(tx, y0 + 1.5), c_top, 1.0)
			c.draw_line(Vector2(tx, y1 - 1.5), Vector2(tx, y1 + 1.5), c_bot, 1.0)
			tx += 6.0

	var hull := Rect2(r.position.x + 8.0, y0 + 3.0, r.size.x - 16.0, maxf(y1 - y0 - 6.0, 4.0))
	c.draw_rect(hull, hull_fill)
	c.draw_rect(hull, hull_line, false, 1.0)
	# 左端散热栅格（||）
	for gi in 3:
		var gx := hull.position.x + 3.0 + float(gi) * 2.5
		c.draw_line(Vector2(gx, hull.position.y + 3.0), Vector2(gx, hull.end.y - 3.0), Color(0.55, 0.58, 0.62, 0.55), 1.0)

	var cx := hull.position.x + hull.size.x * 0.5
	if vk == "digger":
		# 工程车：偏置驾驶室 + 右伸挖臂 + 铲斗
		var cab := Rect2(hull.position.x + 12.0, hull.position.y + 2.0, 14.0, hull.size.y * 0.55)
		c.draw_rect(cab, Color(0.20, 0.23, 0.26, 0.95))
		c.draw_rect(cab, hull_line, false, 1.0)
		c.draw_line(Vector2(cab.end.x, cy + 1.0), Vector2(r.end.x - 6.0, cy - 3.0), hull_line, 1.4)
		c.draw_line(Vector2(r.end.x - 6.0, cy - 3.0), Vector2(r.end.x - 4.0, cy + 3.0), hull_line, 1.4)
	elif vk == "truck" or vk == "jeep" or vk == "technical" or vk == "car":
		# 驾驶室在右，货箱/武器在左
		var cab2 := Rect2(hull.end.x - 13.0, hull.position.y + 1.5, 11.0, hull.size.y - 3.0)
		c.draw_rect(cab2, Color(0.20, 0.23, 0.26, 0.95))
		c.draw_rect(cab2, hull_line, false, 1.0)
		if vk == "technical":
			c.draw_circle(Vector2(hull.position.x + 18.0, cy), 2.8, hull_line)
			c.draw_line(Vector2(hull.position.x + 18.0, cy), Vector2(hull.end.x - 2.0, cy), hull_line, 1.2)
	elif vk == "artillery":
		# 火箭发射箱 / 长身管火炮
		var pod := Rect2(cx - 10.0, hull.position.y + 2.0, 20.0, hull.size.y - 4.0)
		c.draw_rect(pod, Color(0.18, 0.21, 0.24, 0.95))
		c.draw_rect(pod, hull_line, false, 1.0)
		c.draw_line(Vector2(pod.end.x, cy), Vector2(r.end.x - 1.0, cy), hull_line, 1.4)
	elif vk == "tank" or vk == "ifv" or vk == "apc" or vk == "ugv":
		var tw := 14.0 if vk == "tank" else 10.0
		var tur := Rect2(cx - tw * 0.5, hull.position.y + 2.0, tw, maxf(hull.size.y - 4.0, 4.0))
		c.draw_rect(tur, Color(0.18, 0.21, 0.24, 0.95))
		c.draw_rect(tur, hull_line, false, 1.0)
		if vk == "tank" or vk == "ifv":
			c.draw_line(Vector2(tur.end.x, cy), Vector2(r.end.x - 1.0, cy), hull_line, 1.4 if vk == "tank" else 1.1)

	# 右端指示点：受损染橙/红，完好为亮白（对齐截图）
	var dot := Vector2(r.end.x - 6.0, cy - 3.0 if vk == "digger" else cy)
	var dot_col := Color(0.95, 0.96, 0.96, 0.92)
	if dead_v or tl or tr or tb > 0 or bool(vm.get("fd", false)):
		dot_col = C_BAD
	elif bad:
		dot_col = C_WARN
	c.draw_circle(dot, 2.0, dot_col)


func _card_input(c: Control, ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton):
		return
	var mb := ev as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	# 卡片内部不参与面板拖动：先吃掉事件，再判断是否命中可点区域
	c.accept_event()
	var p := mb.position
	for z in _hit_zones:
		var r: Rect2 = z[0]
		if not r.has_point(p):
			continue
		match String(z[1]):
			"focus":
				_follow_sel()
			"stats":
				_veh_stats_open = not _veh_stats_open
				if _card != null:
					_card.queue_redraw()
			"crew", "riders":
				_pick_crew(z[2])
		c.accept_event()
		return


func _on_pill_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_follow_sel()
			if _ctrl_pill != null:
				_ctrl_pill.accept_event()


func _follow_sel() -> void:
	# 点一次开始跟随（每帧把相机拉到目标当前位置），再点一次停止
	if _sel == null or not _ok(_sel) or not (_sel is Node3D):
		return
	if _native_scope_active():
		_close_native_scope()
	if _native_unit_view_mode() != 0:
		_stop_native_unit_cam()
	if _cam_follow == _sel:
		_stop_follow()
	else:
		_cam_follow = _sel
		_cam_pull = true
		_cam_hold = _t + 9999.0
		_fc_follow_prev = (_sel as Node3D).global_position
		if not _free_cam:
			_cam_probe()
		_follow_tick()
	_render_detail()


func _stop_follow() -> void:
	_cam_follow = null
	_cam_pull = false
	_cam_hold = -1.0
	_fc_follow_prev = Vector3.INF
	_render_detail()


func _native_unit_view_mode() -> int:
	if _game == null or not is_instance_valid(_game) or not _game.has_method("unit_view_mode"):
		return 0
	return int(_game.call("unit_view_mode"))


func _native_scope_active() -> bool:
	if _game == null or not is_instance_valid(_game) or not _game.has_method("scope_view_active"):
		return false
	return bool(_game.call("scope_view_active"))


func _stop_native_unit_cam() -> void:
	_fp_id = 0
	_end_tp_look_drag()
	_tp_target_id = 0
	_tp_has_pos = false
	_tp_manual = false
	if _game == null or not is_instance_valid(_game):
		return
	var uc: Variant = _game.get("_unit_cam")
	if uc is Object and is_instance_valid(uc as Object) and (uc as Object).has_method("stop"):
		(uc as Object).call("stop")


func _resolve_cls_script(cls_name: String, fallbacks: Array) -> Script:
	for e in ProjectSettings.get_global_class_list():
		if e is Dictionary and String((e as Dictionary).get("class", "")) == cls_name:
			var cp := String((e as Dictionary).get("path", ""))
			if cp != "" and ResourceLoader.exists(cp):
				var sc0 := load(cp) as Script
				if sc0 != null:
					return sc0
	for fp in fallbacks:
		var ps := String(fp)
		if ResourceLoader.exists(ps):
			var sc1 := load(ps) as Script
			if sc1 != null:
				return sc1
	return null


func _close_native_scope() -> void:
	if _game == null or not is_instance_valid(_game):
		return
	if _scope_view_cls == null:
		_scope_view_cls = _resolve_cls_script("ScopeView", [
			"res://scripts/weapons/scope_view.gd",
			"res://scripts/ui/scope_view.gd",
		])
	var sv_node := _game.get_node_or_null("ScopeView")
	if sv_node != null and is_instance_valid(sv_node) and sv_node.has_method("close"):
		sv_node.call("close")


func _target_recon_team(u: Variant) -> Variant:
	if not _ok(u):
		return null
	var rt: Variant = (u as Object).get("recon_team")
	if rt == null or not is_instance_valid(rt as Object):
		return null
	var rto := rt as Object
	if rto.has_method("can_scope") and not bool(rto.call("can_scope")):
		return null
	return rt


func _cycle_unit_view() -> bool:
	if _game == null or not is_instance_valid(_game) or not _game.has_method("cycle_unit_view"):
		return false
	var tgt: Node = _sel
	if (tgt == null or not _ok(tgt)) and _native_unit_view_mode() != 0:
		_stop_native_unit_cam()
		_render_detail()
		_render_top()
		return true
	if tgt == null or not _ok(tgt) or not (tgt is Node3D):
		return false
	if not _is_live(tgt):
		if _native_unit_view_mode() != 0:
			_stop_native_unit_cam()
			return true
		return false
	if _free_cam:
		_set_free_cam(false)
	_close_native_scope()
	_cam_follow = null
	_cam_pull = false
	_cam_hold = -1.0
	_tp_target_id = 0
	_tp_has_pos = false
	_tp_manual = false
	_end_tp_look_drag()
	_game.call("cycle_unit_view", tgt as Node3D)
	_render_detail()
	_render_top()
	if _hint != null:
		_hint.text = _hint_text()
	return true


func _tp_apply_look(rel: Vector2) -> void:
	var sens := 0.0042
	_tp_yaw -= rel.x * sens
	_tp_pitch = clampf(_tp_pitch - rel.y * sens, deg_to_rad(-72.0), deg_to_rad(36.0))
	_tp_manual = true


func _tp_step_dist(delta_d: float) -> void:
	var is_v := _sel != null and _veh_set.has(_sel)
	var lo := 4.0 if is_v else 1.85
	var hi := 22.0 if is_v else 10.5
	_tp_dist = clampf(_tp_dist + delta_d, lo, hi)


func _end_tp_look_drag() -> void:
	_tp_look_drag = false
	_tp_look_btn = 0
	_tp_drag_moved = 0.0


func _unit_tp_forward(tgt: Node3D) -> Vector3:
	if tgt == null or not is_instance_valid(tgt):
		return Vector3.FORWARD
	var is_v := _veh_set.has(tgt)
	if not is_v:
		var br: Variant = tgt.get("brain")
		if br is Object and is_instance_valid(br as Object) and (br as Object).has_method("has_target") and bool((br as Object).call("has_target")):
			if (br as Object).has_method("target_point"):
				var tp_v: Variant = (br as Object).call("target_point")
				if tp_v is Vector3:
					var eye_v := tgt.global_position + Vector3(0.0, 1.4, 0.0)
					if tgt.has_method("eye_position"):
						var ev: Variant = tgt.call("eye_position")
						if ev is Vector3:
							eye_v = ev as Vector3
					var aim_d := (tp_v as Vector3) - eye_v
					aim_d.y = 0.0
					if aim_d.length_squared() > 0.01:
						return aim_d.normalized()
		var df: Variant = tgt.get("desired_facing")
		if df is Vector3:
			var dfv := df as Vector3
			dfv.y = 0.0
			if dfv.length_squared() > 0.01:
				return dfv.normalized()
	else:
		if tgt.has_method("view_eye") and tgt.has_method("view_look"):
			var ve: Variant = tgt.call("view_eye")
			var vl: Variant = tgt.call("view_look")
			if ve is Vector3 and vl is Vector3:
				var vd := (vl as Vector3) - (ve as Vector3)
				vd.y = 0.0
				if vd.length_squared() > 0.01:
					return vd.normalized()
	var bf := -tgt.global_transform.basis.z
	bf.y = 0.0
	if bf.length_squared() < 0.001:
		return Vector3.FORWARD
	return bf.normalized()


func _safe_tp_cam_pos(tgt: Node3D, pivot: Vector3, desired: Vector3, min_gnd: float) -> Vector3:
	var out_pos := desired
	var w3 := tgt.get_world_3d()
	var space: PhysicsDirectSpaceState3D = w3.direct_space_state if w3 != null else null
	if space == null:
		if min_gnd > -100.0:
			out_pos.y = maxf(out_pos.y, tgt.global_position.y + min_gnd)
		return out_pos
	var excl: Array[RID] = []
	if tgt is CollisionObject3D:
		excl.append((tgt as CollisionObject3D).get_rid())
	for ch_n in tgt.get_children():
		if ch_n is CollisionObject3D:
			excl.append((ch_n as CollisionObject3D).get_rid())
	if pivot.distance_squared_to(out_pos) > 0.04:
		var q_wall := PhysicsRayQueryParameters3D.create(pivot, out_pos)
		q_wall.collide_with_areas = false
		if not excl.is_empty():
			q_wall.exclude = excl
		var hit_wall := space.intersect_ray(q_wall)
		if not hit_wall.is_empty():
			var hpos := Vector3(hit_wall["position"])
			var back_dir := pivot - out_pos
			if back_dir.length() > 0.01:
				out_pos = hpos + back_dir.normalized() * 0.35
	if min_gnd > -100.0:
		var ray_top_y := maxf(out_pos.y + 1.8, pivot.y + 2.0)
		var q_gnd := PhysicsRayQueryParameters3D.create(
			Vector3(out_pos.x, ray_top_y, out_pos.z),
			Vector3(out_pos.x, minf(out_pos.y, tgt.global_position.y) - 6.0, out_pos.z)
		)
		q_gnd.collide_with_areas = false
		if not excl.is_empty():
			q_gnd.exclude = excl
		var hit_gnd := space.intersect_ray(q_gnd)
		if not hit_gnd.is_empty():
			out_pos.y = maxf(out_pos.y, Vector3(hit_gnd["position"]).y + min_gnd)
		else:
			out_pos.y = maxf(out_pos.y, tgt.global_position.y + min_gnd)
	return out_pos


func _unit_camera_target(controller: Object) -> Node3D:
	if not is_instance_valid(controller):
		return null
	var unit: Variant = controller.call("target") if controller.has_method("target") else controller.get("_target")
	if is_instance_valid(unit) and unit is Node3D and unit.is_inside_tree():
		return unit as Node3D
	return null

func _first_person_tick(dt: float) -> void:
	var controller: Variant = _game.get("_unit_cam")
	if not is_instance_valid(controller) or not controller.has_method("camera"):
		_fp_id = 0
		return
	var unit := _unit_camera_target(controller)
	var eye := controller.call("camera") as Camera3D
	if unit == null or not is_instance_valid(eye) or not eye.is_inside_tree() or not eye.current:
		_fp_id = 0
		return
	var id := unit.get_instance_id()
	var raw := eye.global_basis.orthonormalized().get_rotation_quaternion()
	var elapsed := dt / maxf(Engine.time_scale, 0.001)
	var angle := _fp_rot.angle_to(raw)
	if not _fp_steady or id != _fp_id or elapsed <= 0.0 or elapsed > 0.12 or angle > 0.55:
		_fp_rot = raw
	else:
		# 小幅摆头滤震，转身快速追随。面向由引擎每帧生成，不改变火力或瞄准逻辑。
		var response := lerpf(19.0, 65.0, smoothstep(0.02, 0.26, angle))
		_fp_rot = _fp_rot.slerp(raw, 1.0 - exp(-response * elapsed)).normalized()
		eye.global_basis = Basis(_fp_rot)
	_fp_id = id
	if not is_equal_approx(eye.fov, _fp_fov):
		eye.fov = _fp_fov

func _fp_input(event: InputEvent) -> bool:
	if not (event is InputEventMouseButton) or _game == null or _free_cam:
		return false
	var mb := event as InputEventMouseButton
	if not mb.alt_pressed or not mb.pressed or _native_unit_view_mode() != 1 or _native_scope_active() or _ui_hotkey_blocked():
		return false
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			_fp_fov = maxf(50.0, _fp_fov - 3.0)
		MOUSE_BUTTON_WHEEL_DOWN:
			_fp_fov = minf(95.0, _fp_fov + 3.0)
		MOUSE_BUTTON_MIDDLE:
			_fp_fov = 74.0
		MOUSE_BUTTON_RIGHT:
			_fp_steady = not _fp_steady
			_fp_id = 0
		_:
			return false
	if _hint != null:
		_hint.text = _hint_text()
	return true
func _post_unit_cam_tick(delta: float) -> void:
	if not is_instance_valid(_game) or _free_cam or _native_scope_active():
		_fp_id = 0
		if _tp_last_mode != 0:
			_tp_last_mode = 0
			_tp_target_id = 0
			_tp_has_pos = false
			_tp_manual = false
			_end_tp_look_drag()
			if _hint != null and is_instance_valid(_game):
				_hint.text = _hint_text()
		return
	var uv_mode := _native_unit_view_mode()
	if uv_mode != 1:
		_fp_id = 0
	if uv_mode != 2:
		if _tp_last_mode != uv_mode:
			_tp_last_mode = uv_mode
			_tp_target_id = 0
			_tp_has_pos = false
			_tp_manual = false
			_end_tp_look_drag()
			_render_detail()
			_render_top()
			if _hint != null:
				_hint.text = _hint_text()
		if uv_mode == 1:
			_first_person_tick(delta)
		return
	var uc: Variant = _game.get("_unit_cam")
	if not (uc is Object) or not is_instance_valid(uc as Object):
		return
	var cam_v: Variant = (uc as Object).call("camera") if (uc as Object).has_method("camera") else null
	if not (cam_v is Camera3D) or not is_instance_valid(cam_v as Object):
		return
	var cam := cam_v as Camera3D
	var tgt := _unit_camera_target(uc)
	if tgt == null or not is_instance_valid(tgt):
		return
	var ts := Engine.time_scale
	var rdt := delta / ts if ts > 0.01 else delta
	rdt = clampf(rdt, 0.0, 0.1)
	var uid := tgt.get_instance_id()
	var is_v := _veh_set.has(tgt)
	var is_heli := is_v and _veh_kind_of(tgt) == "heli"
	if _tp_last_mode != 2 or _tp_target_id != uid:
		_tp_last_mode = 2
		_tp_target_id = uid
		_tp_manual = false
		_tp_has_pos = false
		var f0 := _unit_tp_forward(tgt)
		_tp_yaw = atan2(-f0.x, -f0.z)
		_tp_pitch = -0.22 if is_v else -0.17
		_tp_dist = 11.0 if is_heli else (7.2 if is_v else 3.15)
		if _hint != null:
			_hint.text = _hint_text()
	elif not _tp_manual:
		var f1 := _unit_tp_forward(tgt)
		var tyaw := atan2(-f1.x, -f1.z)
		_tp_yaw = lerp_angle(_tp_yaw, tyaw, 1.0 - exp(-2.4 * rdt))
	var pivot := tgt.global_position
	if not is_v:
		var eye_y := tgt.global_position.y + 1.45
		if tgt.has_method("eye_position"):
			var ev2: Variant = tgt.call("eye_position")
			if ev2 is Vector3:
				eye_y = (ev2 as Vector3).y
		var chest_h := clampf(eye_y - tgt.global_position.y - 0.14, 0.48, 1.38)
		pivot = tgt.global_position + Vector3(0.0, chest_h, 0.0)
	else:
		var v_eye_y := tgt.global_position.y + (0.8 if is_heli else 1.85)
		if not is_heli and tgt.has_method("view_eye"):
			var ve2: Variant = tgt.call("view_eye")
			if ve2 is Vector3:
				v_eye_y = (ve2 as Vector3).y
		var hull_h := 0.8 if is_heli else clampf(v_eye_y - tgt.global_position.y - 0.22, 1.15, 3.4)
		pivot = tgt.global_position + Vector3(0.0, hull_h, 0.0)
	var rot := Basis.from_euler(Vector3(_tp_pitch, _tp_yaw, 0.0), EULER_ORDER_YXZ)
	var cam_fwd := -rot.z
	var cam_right := rot.x
	var shoulder := (0.60 * clampf(_tp_dist / 3.15, 0.65, 1.15)) if not is_v else 0.0
	var focus_pt := pivot + cam_right * shoulder
	var desired := focus_pt - cam_fwd * _tp_dist
	var min_gnd := -999.0 if is_heli else (0.85 if is_v else 0.45)
	var safe_pos := _safe_tp_cam_pos(tgt, pivot, desired, min_gnd)
	if not _tp_has_pos:
		_tp_pos = safe_pos
		_tp_has_pos = true
	else:
		_tp_pos = _tp_pos.lerp(safe_pos, 1.0 - exp(-16.0 * rdt))
	cam.fov = 64.0 if is_v else 62.0
	cam.global_position = _tp_pos
	var look_pt := focus_pt + cam_fwd * 14.0
	if _tp_pos.distance_squared_to(look_pt) > 0.04:
		var up_v := Vector3.UP
		if absf((look_pt - _tp_pos).normalized().dot(up_v)) > 0.995:
			up_v = Vector3.BACK
		cam.look_at(look_pt, up_v)
	if not cam.current:
		cam.make_current()


func _toggle_scope_view() -> bool:
	if _game == null or not is_instance_valid(_game) or not _game.has_method("scope_view"):
		return false
	if _native_scope_active():
		_close_native_scope()
		_render_detail()
		_render_top()
		if _hint != null:
			_hint.text = _hint_text()
		return true
	var rt: Variant = _target_recon_team(_sel)
	if rt == null:
		return false
	if _free_cam:
		_set_free_cam(false)
	_stop_native_unit_cam()
	_cam_follow = null
	_cam_pull = false
	_cam_hold = -1.0
	var ok_s := bool(_game.call("scope_view", rt))
	_render_detail()
	_render_top()
	if _hint != null:
		_hint.text = _hint_text()
	return ok_s


func _follow_tick() -> void:
	# 每帧把 _cam_target 刷新成目标的当前位置。_pull_camera 是直接平移相机实体
	# （和小地图拖拽同一套），所以不需要猜游戏内部的焦点字段。
	if _cam_follow == null:
		return
	if not is_instance_valid(_cam_follow) or not _ok(_cam_follow) or not (_cam_follow is Node3D):
		_stop_follow()
		return
	var tgt := _cam_follow as Node3D
	var p: Vector3 = tgt.global_position
	var is_dead := (not _is_live(_cam_follow)) or _num(_cam_follow, "hp", 1.0) <= 0.0
	if _free_cam:
		if _free_cam_node != null and is_instance_valid(_free_cam_node):
			var desired := _free_cam_node.global_position
			if _fc_follow_prev != Vector3.INF and not is_dead:
				desired += (p - _fc_follow_prev)
			if is_dead:
				desired.y = maxf(desired.y, p.y + 4.5)
			_free_cam_node.global_position = _safe_follow_cam_pos(tgt, desired, true)
			_fc_follow_prev = p
		return
	_cam_target = Vector3(p.x, 0.0, p.z)
	_cam_pull = true


func _pick_crew(ref: Variant) -> void:
	var u: Node = null
	if typeof(ref) == TYPE_INT and int(ref) != 0:
		var obj := instance_from_id(int(ref))
		if obj != null and is_instance_valid(obj) and obj is Node:
			u = obj as Node
	if u == null:
		var nm := String(ref)
		if nm == "":
			return
		u = _find_unit(nm)
		if u == null and _game != null and is_instance_valid(_game):
			u = _game.find_child(nm, true, false)
	if u != null and _ok(u):
		_select_unit(u)


func _hit_zone(u: Node) -> String:
	if not (u is Node3D):
		return ""
	var hf: Variant = u.get("hit_from")
	if typeof(hf) != TYPE_VECTOR3:
		return ""
	var body := u as Node3D
	var src: Vector3 = hf
	var d := src - body.global_position
	if d.length() < 0.6:
		return ""
	var local: Vector3 = body.global_transform.basis.inverse() * d
	var ax := absf(local.x)
	var az := absf(local.z)
	var ay := local.y
	if ay > 0.7 and ay > ax and ay > az:
		return "head"
	if ax > az:
		return "arm_r" if local.x > 0.0 else "arm_l"
	if absf(az) > 0.6:
		return "torso" if local.z > 0.0 else "back"
	return ""


# ------------------------------------------------------------------ 点击选中

func _pick_at(pos: Vector2) -> void:
	var cam := _camera()
	if cam == null:
		return
	var best: Node = null
	var bd := 40.0
	var cand: Array = []
	cand.append_array(_all_units())
	cand.append_array(_veh)
	for u in cand:
		if not _ok(u) or not (u is Node3D):
			continue
		var wp: Vector3 = (u as Node3D).global_position + Vector3(0.0, 1.2, 0.0)
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp)
		var d := sp.distance_to(pos)
		if _veh.has(u):
			d *= 1.35
		if d < bd:
			bd = d
			best = u
	if best == null:
		_clear_sel(false)
		return
	_select_unit(best)


# ------------------------------------------------------------------ 小地图

func _camera() -> Camera3D:
	if _free_cam and _free_cam_node != null and is_instance_valid(_free_cam_node) and _free_cam_node.current:
		return _free_cam_node
	var vp := get_viewport()
	if vp != null:
		var vc := vp.get_camera_3d()
		if vc != null and is_instance_valid(vc) and vc.current:
			return vc
	if _game == null:
		return null
	if _game.has_method("view_camera"):
		var vcam: Variant = _game.call("view_camera")
		if vcam is Camera3D and is_instance_valid(vcam as Object):
			return vcam as Camera3D
	var c: Variant = _game.get("camera")
	if c is Camera3D:
		return c as Camera3D
	return null


func _collect_points() -> void:
	_points.clear()
	if _game == null:
		return
	for post in indexed_nodes(_game, "capture_post.gd", 256):
		_scan_points(post, 0)


func _scan_points(n: Node, depth: int) -> void:
	if n == null or not is_instance_valid(n):
		return
	if _script_of(n).ends_with("capture_post.gd") and n is Node3D:
		var letter := String(n.name).right(1)
		var lv: Variant = n.get("letter")
		if lv is String and String(lv).strip_edges() != "":
			letter = String(lv).strip_edges().right(1)
		# capture_post.flag 不是 int，是 town_flag.gd 节点，归属在它的 team 字段上
		# （探针实测 v0.1.212：town_flag 有 team / want_team / height / want_height）
		# 以前按 int 读永远拿不到，小地图上的据点全是"中立"
		var fl := -1
		var fnode: Variant = n.get("flag")
		if fnode != null and is_instance_valid(fnode as Object):
			var fv: Variant = (fnode as Object).get("team")
			if typeof(fv) == TYPE_INT or typeof(fv) == TYPE_FLOAT:
				fl = int(fv)
		_points.append({"name": letter, "pos": (n as Node3D).global_position, "flag": fl})
		return


func _battle_bounds() -> Rect2:
	if is_instance_valid(_game):
		var arena: Variant = _game.get("arena")
		if arena is Object and is_instance_valid(arena):
			var extent: Variant = arena.get("half")
			if typeof(extent) in [TYPE_INT, TYPE_FLOAT]:
				var edge := float(extent)
				if is_finite(edge) and edge >= 16.0 and edge < 50000.0:
					return Rect2(-edge, -edge, edge * 2.0, edge * 2.0)
	return _world_bounds()
func _world_bounds() -> Rect2:
	# 早期版本只在开局算一次边界并永久缓存：单位还在出生点挤成一坨时算出的窗口，
	# 后面战场一扩散就会被裁掉——这是小地图"显示不全"的真正根因。
	# 现在每 2 秒重算一次，并且只扩不缩（并集），窗口永远覆盖全场，也不会来回抖。
	if _bounds_ok and _t - _bounds_at < 2.0:
		return _world
	var pts: Array = []
	for u in _all_units():
		if _ok(u) and u is Node3D:
			pts.append((u as Node3D).global_position)
	for v in _veh:
		if _ok(v) and v is Node3D:
			pts.append((v as Node3D).global_position)
	for p in _points:
		pts.append(p["pos"])
	# 战略层也算进场：FOB / 哨站可能比步兵跑得更远，漏掉就会被钉在边框上
	for fb in _st_fob:
		pts.append(fb["p"])
	for op in _st_post:
		pts.append(op["p"])
	for fa in _st_fac:
		pts.append(fa["p"])
	# 战壕/补给线是整张地图的骨架，但要先过一遍"离主战场不远"的闸：
	# 一条脏坐标（隧道口/测试线）就能把整张图缩成一个点，比裁掉更糟。
	var nr := Rect2()
	if pts.size() >= 2:
		nr = _bounds_of(pts)
		var lim := nr.grow(maxf(80.0, maxf(nr.size.x, nr.size.y) * 0.6))
		for run in _st_trench:
			var pv := run as PackedVector3Array
			for e in pv:
				if lim.has_point(Vector2(e.x, e.z)):
					pts.append(e)
		for lk in _st_link:
			var pv_l := (lk as Dictionary).get("pts", PackedVector3Array()) as PackedVector3Array
			for e in pv_l:
				if lim.has_point(Vector2(e.x, e.z)):
					pts.append(e)
		nr = _bounds_of(pts)
		nr = nr.grow(maxf(40.0, maxf(nr.size.x, nr.size.y) * 0.15))
	if pts.size() < 2:
		# 还没扫到实体：给一个占位框，但不写进缓存——否则这个占位框会被并集永久保留，
		# 后面真实战场反而被压小
		return Rect2(-160.0, -160.0, 320.0, 320.0)
	if _bounds_ok:
		_world = _world.merge(nr)
	else:
		_world = nr
	_bounds_ok = true
	_bounds_at = _t
	return _world


func _bounds_of(pts: Array) -> Rect2:
	var mn := Vector2(1e9, 1e9)
	var mx := Vector2(-1e9, -1e9)
	for p in pts:
		var v: Vector3 = p
		mn.x = minf(mn.x, v.x)
		mn.y = minf(mn.y, v.z)
		mx.x = maxf(mx.x, v.x)
		mx.y = maxf(mx.y, v.z)
	return Rect2(mn, mx - mn)


func _map_timing(us: int) -> void:
	_map_us += us
	_map_count += 1
	_map_max_us = maxi(_map_max_us, us)
	if _perf_mon != null:
		_perf_mon.add_sample("minimap", float(us))

func _fit_map(bounds: Rect2, frame_size: Vector2) -> Rect2:
	var scale_m := maxf(bounds.size.x / maxf(frame_size.x, 1.0), bounds.size.y / maxf(frame_size.y, 1.0))
	var extent := frame_size * scale_m
	return Rect2(bounds.get_center() - extent * 0.5, extent)

func _map_bounds() -> Rect2:
	if _draw_bounds.has_area():
		return _draw_bounds
	return _fit_map(_battle_bounds(), Vector2.ONE)

func _draw_map_lens(c: Control) -> void:
	var cam := _camera()
	var frame := _draw_frame
	var wb := _draw_bounds
	if cam == null or not frame.has_area() or not wb.has_area():
		return
	var vs := cam.get_viewport().get_visible_rect().size
	if vs.x <= 0.0 or vs.y <= 0.0:
		return
	var local_view := _native_unit_view_mode() != 0 or _native_scope_active()
	var arrow := Color(1.0, 0.89, 0.53, 0.98)
	var origin := cam.global_position
	var forward := -cam.global_basis.z
	var facing := Vector2(forward.x, forward.z)
	if facing.length_squared() < 0.0001:
		facing = Vector2(-cam.global_basis.y.x, -cam.global_basis.y.z)
	facing = facing.normalized()
	var center := _to_map(origin if local_view else _cam_ground(), frame, wb)
	var polygon := PackedVector2Array()
	if not local_view:
		# 俯视相机用四个屏幕角投射到基准地面，保留旋转和屏幕宽高比。
		for corner in [Vector2.ZERO, Vector2(vs.x, 0.0), vs, Vector2(0.0, vs.y)]:
			var ro := cam.project_ray_origin(corner)
			var rd := cam.project_ray_normal(corner)
			if rd.y >= -0.01 or ro.y <= 0.0:
				polygon.clear()
				break
			polygon.append(_to_map(ro - rd * (ro.y / rd.y), frame, wb))
	if polygon.size() == 4:
		polygon.append(polygon[0])
		c.draw_polyline(polygon, Color(1.0, 0.97, 0.85, 0.85), 1.4, true)
	else:
		var edge := cam.project_ray_normal(Vector2(vs.x, vs.y * 0.5))
		var half_angle := clampf(absf(facing.angle_to(Vector2(edge.x, edge.z))), 0.15, 1.48)
		var a := facing.angle()
		var fan := PackedVector2Array([center])
		for i in 13:
			var d := Vector2.from_angle(a + half_angle * (float(i) / 6.0 - 1.0))
			fan.append(center + d * 22.0)
		c.draw_colored_polygon(fan, Color(1.0, 0.78, 0.30, 0.24))
		c.draw_arc(center, 22.0, a - half_angle, a + half_angle, 14, arrow, 1.4, true)
	var tip := center + facing * 9.0
	c.draw_line(center, tip, Color.BLACK, 4.0, true)
	c.draw_line(center, tip, arrow, 2.0, true)
	c.draw_circle(center, 3.5, Color.BLACK)
	c.draw_circle(center, 2.3, Color.WHITE)
func _paint_minimap(c: Control) -> void:
	var sz := c.size
	if sz.x <= 28.0 or sz.y <= 28.0:
		return
	# 原版雷达是矩形（field_radar.gd: W=H=264, MARGIN=14），不是菱形。
	# 菱形窗口会把战场四角整块吃掉——地图面积直接少一半，属于"看不到"而不是"风格"。
	# 这里改回矩形：MARGIN 对齐原版 14px，四边留给罗盘与比例尺。
	var m := 14.0
	var frame := Rect2(m, m, sz.x - m * 2.0, sz.y - m * 2.0)
	# 底色用面板同色，避免正方形画布在圆角面板里露出方角；地图本身再压深一层
	c.draw_rect(Rect2(Vector2.ZERO, sz), MAT_2)
	c.draw_rect(frame, Color(0.055, 0.060, 0.070, 0.95))

	if _points_at < 0.0 or _t - _points_at > 5.0:
		_points_at = _t
		_collect_points()

	c.draw_rect(frame, Color(0.09, 0.12, 0.15, 0.85), false, 1.0)
	if not _map_drag or not _draw_bounds.has_area():
		var next_bounds := _fit_map(_battle_bounds(), frame.size)
		if _draw_bounds.has_area() and not _draw_bounds.is_equal_approx(next_bounds):
			_heat.fill(0.0)
		_draw_bounds = next_bounds
	_draw_frame = frame
	var wb := _draw_bounds
	if _lens != null:
		_lens.queue_redraw()
	for i in range(1, 4):
		var fx := frame.position.x + frame.size.x * float(i) / 4.0
		var fy := frame.position.y + frame.size.y * float(i) / 4.0
		c.draw_line(Vector2(fx, frame.position.y), Vector2(fx, frame.position.y + frame.size.y),
			Color(0.16, 0.21, 0.26, 0.55), 1.0)
		c.draw_line(Vector2(frame.position.x, fy), Vector2(frame.position.x + frame.size.x, fy),
			Color(0.16, 0.21, 0.26, 0.55), 1.0)

	# ---- 战略层：战壕 → 补给线 → 设施 → 前哨 → FOB（由下往上叠） ----
	# 战壕折线与地堡：双层描边清晰可辨，不遮单位
	if _show_trench:
		for run in _st_trench:
			var pts := PackedVector2Array()
			var pv := run as PackedVector3Array
			for e in pv:
				pts.append(_to_map(e, frame, wb))
			if pts.size() >= 2:
				c.draw_polyline(pts, Color(0.18, 0.13, 0.08, 0.72), 2.8, true)
				c.draw_polyline(pts, Color(0.66, 0.50, 0.31, 0.88), 1.4, true)
		for tp in _st_trench_pts:
			var tpos := _to_map(tp["p"], frame, wb)
			if String(tp.get("kind", "trench")) == "trench":
				c.draw_rect(Rect2(tpos - Vector2(1.4, 1.4), Vector2(2.8, 2.8)), Color(0.62, 0.48, 0.30, 0.72))
			else:
				c.draw_rect(Rect2(tpos - Vector2(2.2, 2.2), Vector2(4.4, 4.4)), Color(0.75, 0.62, 0.40, 0.85), false, 1.1)
	# 补给线与补给车队：暖金折线（断续段画法体现补给流向）
	if _show_supply:
		for lk in _st_link:
			var lkd := lk as Dictionary
			var pv_s := lkd.get("pts", PackedVector3Array()) as PackedVector3Array
			if pv_s.size() < 2:
				continue
			var lpts := PackedVector2Array()
			for e in pv_s:
				lpts.append(_to_map(e, frame, wb))
			var lcol := Color(0.95, 0.78, 0.34, 0.55)
			if bool(lkd.get("cut", false)):
				lcol = Color(0.95, 0.42, 0.28, 0.70)
			c.draw_polyline(lpts, lcol, 1.5, true)
		for cv in _st_convoy:
			var cp2 := _to_map(cv["p"], frame, wb)
			var ccol: Color = C_GOLD
			if int(cv.get("t", -1)) == 0:
				ccol = C_BLUE.lightened(0.25)
			elif int(cv.get("t", -1)) == 1:
				ccol = C_RED.lightened(0.25)
			c.draw_colored_polygon(PackedVector2Array([
				cp2 + Vector2(0.0, -3.2), cp2 + Vector2(3.2, 0.0),
				cp2 + Vector2(0.0, 3.2), cp2 + Vector2(-3.2, 0.0)
			]), ccol)
	if _show_post:
		# 设施：兵营 / 工厂 / 医疗 / 雷达
		for fa in _st_fac:
			var fp2 := _to_map(fa["p"], frame, wb)
			var fac_c: Color = C_DIM
			if int(fa.get("t", -1)) == 0:
				fac_c = C_BLUE
			elif int(fa.get("t", -1)) == 1:
				fac_c = C_RED
			if not bool(fa.get("b", true)):
				fac_c = Color(fac_c.r * 0.65, fac_c.g * 0.65, fac_c.b * 0.65, 0.72)
			c.draw_circle(fp2, 3.0, Color(fac_c.r, fac_c.g, fac_c.b, 0.35))
			c.draw_arc(fp2, 3.0, 0.0, TAU, 10, fac_c, 1.1, true)
		# 前哨 / 哨站：阵营色三角 + 外圈 + 旗杆
		for op in _st_post:
			var p2 := _to_map(op["p"], frame, wb)
			var oc: Color = Color(0.85, 0.72, 0.38, 0.92)
			var otm := int(op.get("t", -1))
			if otm == 0:
				oc = C_BLUE
			elif otm == 1:
				oc = C_RED
			if not bool(op.get("b", true)):
				oc = Color(oc.r * 0.65, oc.g * 0.65, oc.b * 0.65, 0.78)
			if bool(op.get("x", false)):
				oc = Color(0.55, 0.32, 0.30, 0.85)
			c.draw_arc(p2, 5.6, 0.0, TAU, 14, Color(oc.r, oc.g, oc.b, 0.50), 1.0, true)
			c.draw_colored_polygon(PackedVector2Array([
				p2 + Vector2(0.0, -4.0), p2 + Vector2(3.6, 2.8), p2 + Vector2(-3.6, 2.8)
			]), oc)
			c.draw_line(p2 + Vector2(0.0, -4.0), p2 + Vector2(0.0, -6.5), oc, 1.0)
			if bool(op.get("c", false)):
				var ph_o := 0.5 + 0.5 * sin(_t * 8.0)
				c.draw_arc(p2, 7.5 + ph_o * 2.0, 0.0, TAU, 14, Color(0.95, 0.45, 0.35, 0.65), 1.2, true)
		# FOB：阵营色双框（比普通载具大，是战略锚点）
		for fb in _st_fob:
			var p3 := _to_map(fb["p"], frame, wb)
			var fc: Color = C_DIM
			if int(fb["t"]) == 0:
				fc = C_BLUE
			elif int(fb["t"]) == 1:
				fc = C_RED
			if not bool(fb["b"]):
				fc = Color(fc.r * 0.6, fc.g * 0.6, fc.b * 0.6, 0.75)
			var r1 := Rect2(p3 - Vector2(4.8, 4.8), Vector2(9.6, 9.6))
			c.draw_rect(r1, Color(fc.r, fc.g, fc.b, 0.30))
			c.draw_rect(r1, fc, false, 1.3)
			c.draw_rect(Rect2(p3 - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), fc, false, 1.0)
			if bool(fb["c"]):
				var ph := 0.5 + 0.5 * sin(_t * 8.0)
				c.draw_arc(p3, 8.2 + ph * 2.0, 0.0, TAU, 16, Color(0.95, 0.45, 0.35, 0.55), 1.2, true)

	# 四向罗盘刻度：_to_map 不做旋转，所以画面上= -Z（北）
	# 8×8 交火热力图：按场上最大值归一化，保证永远有对比度（绝对阈值会一片糊）
	if _heat.size() == HEAT_N * HEAT_N:
		var hmax := 0.0
		for i in _heat.size():
			if _heat[i] > hmax:
				hmax = _heat[i]
		# 只放过真交火：单发冷枪不该在小地图上烧出一个红块
		if hmax >= 2.0:
			var cw := frame.size.x / float(HEAT_N)
			var chh := frame.size.y / float(HEAT_N)
			for gz in HEAT_N:
				for gx in HEAT_N:
					var hv := _heat[gz * HEAT_N + gx]
					if hv < hmax * 0.12:
						continue
					var k := clampf(hv / hmax, 0.0, 1.0)
					var hcol := Color(1.0, 0.42 - 0.26 * k, 0.12, 0.06 + 0.30 * k)
					c.draw_rect(Rect2(
						frame.position.x + float(gx) * cw,
						frame.position.y + float(gz) * chh, cw, chh), hcol)

	# 罗盘统一画在图框外的 14px 留白里（见函数末尾）

	# 实时枪线：_fired_at 由 _tick_kills 按 fired_ms 跳变采集，0.35s 内开过火就画一条曳光
	for u in _all:
		if not _ok(u) or not (u is Node3D):
			continue
		var uk: int = u.get_instance_id()
		if not bool(_live_c.get(uk, true)):
			continue
		var fat := float(_fired_at.get(String(_nm_c.get(uk, u.name)), -99.0))
		var age := _t - fat
		if age < 0.0 or age > 0.35:
			continue
		var tfwd: Vector3 = -(u as Node3D).global_transform.basis.z
		var fd2 := Vector2(tfwd.x, tfwd.z)
		if fd2.length() < 0.01:
			continue
		fd2 = fd2.normalized()
		var fp := _to_map((u as Node3D).global_position, frame, wb)
		var ta := (1.0 - age / 0.35) * 0.7
		var tc: Color = C_BLUE
		if int(_team_c.get(u.get_instance_id(), 0)) == 1:
			tc = C_RED
		c.draw_line(fp, fp + fd2 * 13.0, Color(tc.r, tc.g, tc.b, ta), 1.0, true)

	for p in _points:
		var sp := _to_map(p["pos"], frame, wb)
		var fl := int(p.get("flag", -1))
		var pc := Color(0.95, 0.72, 0.30, 1.0)
		if fl == 0:
			pc = C_BLUE
		elif fl == 1:
			pc = C_RED
		c.draw_circle(sp, 11.0, Color(pc.r, pc.g, pc.b, 0.14))
		c.draw_arc(sp, 11.0, 0.0, TAU, 24, Color(pc.r, pc.g, pc.b, 0.65), 1.1, true)
		_draw_text(c, sp + Vector2(-3.5, 4.0), String(p["name"]).right(1), 9, Color(pc.r, pc.g, pc.b, 0.95))

	for v in _veh:
		if not _ok(v) or not (v is Node3D):
			continue
		if _flag(v, "dressing"):
			continue
		var vp := _to_map((v as Node3D).global_position, frame, wb)
		var vdead := _flag(v, "dead") or _num(v, "hp", 1.0) <= 0.0
		if vdead:
			c.draw_rect(Rect2(vp - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color(0.38, 0.42, 0.46, 0.48))
			continue
		var tv: Variant = v.get("team")
		var team := -1
		if typeof(tv) == TYPE_FLOAT or typeof(tv) == TYPE_INT:
			team = int(tv)
		var vc := _team_color(team) if team >= 0 else C_DIM
		c.draw_rect(Rect2(vp - Vector2(3.2, 3.2), Vector2(6.4, 6.4)), Color(0.04, 0.05, 0.07, 0.90))
		c.draw_rect(Rect2(vp - Vector2(2.6, 2.6), Vector2(5.2, 5.2)), Color(vc.r, vc.g, vc.b, 0.92))
		c.draw_rect(Rect2(vp - Vector2(3.1, 3.1), Vector2(6.2, 6.2)), vc.lightened(0.42), false, 1.0)

	for u in _all:
		if not _ok(u) or not (u is Node3D):
			continue
		var sp2 := _to_map((u as Node3D).global_position, frame, wb)
		var uk2: int = u.get_instance_id()
		if not bool(_live_c.get(uk2, true)):
			c.draw_circle(sp2, 1.6, Color(0.35, 0.40, 0.45, 0.55))
			continue
		var col: Color = _team_color(int(_team_c.get(uk2, 0)))
		var mind := _mind(u)
		if mind < 26.0:
			col = C_BAD
			var pulse := 0.5 + 0.5 * sin(_t * 9.0)
			c.draw_circle(sp2, 5.0 + pulse * 2.5, Color(0.95, 0.36, 0.36, 0.18))
		if bool(_sur_c.get(uk2, false)):
			# 投降/被俘：空心白圈 + 细十字，一眼从交火点里分出来
			c.draw_arc(sp2, 3.2, 0.0, TAU, 14, Color(1.0, 1.0, 1.0, 0.92), 1.1, true)
			c.draw_line(sp2 - Vector2(1.2, 0.0), sp2 + Vector2(1.2, 0.0), Color(1, 1, 1, 0.7), 1.0)
			c.draw_line(sp2 - Vector2(0.0, 1.2), sp2 + Vector2(0.0, 1.2), Color(1, 1, 1, 0.7), 1.0)
			continue
		c.draw_circle(sp2, 3.1, Color(0.04, 0.05, 0.07, 0.88))
		c.draw_circle(sp2, 2.3, col)
		c.draw_arc(sp2, 2.8, 0.0, TAU, 10, Color(col.r, col.g, col.b, 0.65), 0.9, true)
		var dt_m := String(_duty.get(uk2, ""))
		if dt_m in ["连长","营长","团长"]:
			var rd := 5.2
			c.draw_polyline(PackedVector2Array([
				sp2 + Vector2(0.0, -rd), sp2 + Vector2(rd, 0.0),
				sp2 + Vector2(0.0, rd), sp2 + Vector2(-rd, 0.0), sp2 + Vector2(0.0, -rd)
			]), Color(0.95, 0.78, 0.35, 0.95), 1.2, true)
		elif dt_m == "排长":
			c.draw_arc(sp2, 4.2, 0.0, TAU, 12, Color(0.85, 0.65, 0.22, 0.88), 1.1, true)
		if bool(_down_c.get(uk2, false)):
			c.draw_arc(sp2, 4.6, 0.0, TAU, 12, Color(0.95, 0.76, 0.30, 0.9), 1.0, true)
		if _sel == u:
			var ph := 0.5 + 0.5 * sin(_t * 7.0)
			c.draw_arc(sp2, 8.0 + ph * 3.0, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.85), 1.5, true)
			c.draw_arc(sp2, 12.0, 0.0, TAU, 24, Color(0.95, 0.72, 0.30, 0.35), 1.0, true)

	if not _cmd_active.is_empty():
		var cpos: Vector3 = _cmd_active.get("pos", Vector3.ZERO)
		var ctm := int(_cmd_active.get("team", 0))
		var cm2 := _to_map(cpos, frame, wb)
		var ccol_m: Color = _team_color(ctm).lightened(0.20)
		var pulse_c := 0.5 + 0.5 * sin(_t * 8.0)
		for sqd in _squads:
			if int(sqd.get("team", -1)) != ctm:
				continue
			var mem_c: Array = sqd.get("members", [])
			var sum_p := Vector3.ZERO
			var cnt_p := 0
			for m_u in mem_c:
				if _ok(m_u) and _is_live(m_u) and m_u is Node3D:
					sum_p += (m_u as Node3D).global_position
					cnt_p += 1
			if cnt_p > 0:
				var sp_sq := _to_map(sum_p / float(cnt_p), frame, wb)
				if sp_sq.distance_to(cm2) > 8.0:
					c.draw_line(sp_sq, cm2, Color(ccol_m.r, ccol_m.g, ccol_m.b, 0.34), 1.0, true)
		c.draw_arc(cm2, 7.5 + pulse_c * 3.5, 0.0, TAU, 20, Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.90), 1.4, true)
		c.draw_line(cm2 - Vector2(5.0, 0.0), cm2 + Vector2(5.0, 0.0), C_AMBER, 1.3)
		c.draw_line(cm2 - Vector2(0.0, 5.0), cm2 + Vector2(0.0, 5.0), C_AMBER, 1.3)

	if _radio_mod != null:
		_radio_mod.call("paint_minimap_tactical", c, frame, wb, _chain(), _show_tac, _points, self)
	if _orders_mod != null:
		_orders_mod.call("paint_minimap_orders", c, frame, wb, _chain(), self)

	if _mini_hover_txt != "":
		var hf := c.get_theme_default_font()
		if hf != null:
			var tw2 := hf.get_string_size(_mini_hover_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			var tr := Rect2(frame.position + Vector2(5.0, 4.0), Vector2(tw2 + 8.0, 14.0))
			c.draw_rect(tr, Color(0.05, 0.06, 0.075, 0.86))
			c.draw_rect(tr, EDGE, false, 1.0)
			c.draw_string(hf, tr.position + Vector2(4.0, 10.5), _mini_hover_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, C_INK)


	var px_m := frame.size.x / maxf(wb.size.x, 1.0)
	var seg_m := 50.0
	var seg_px := seg_m * px_m
	if seg_px > frame.size.x * 0.6:
		seg_m = 25.0
		seg_px = seg_m * px_m
	# 比例尺放在图内左下角，矩形地图不再需要避让角遮罩
	var y0 := frame.end.y - 7.0
	var x0 := frame.position.x + 8.0
	c.draw_line(Vector2(x0, y0), Vector2(x0 + seg_px, y0), Color(0.62, 0.72, 0.80, 0.8), 1.4)
	_draw_text(c, Vector2(x0 + seg_px + 3.0, y0 + 3.5), "%dm" % int(seg_m), 8, Color(0.62, 0.72, 0.80, 0.8))

	# ---- 边框（矩形，与原版雷达一致） ----
	# 内 1px 亮框 + 外 1px 暗框，和面板其它控件同一套色阶；不再有任何裁剪遮罩
	c.draw_rect(frame, EDGE, false, 1.0)
	c.draw_rect(frame.grow(1.0), Color(0.09, 0.12, 0.15, 0.85), false, 1.0)
	c.draw_line(Vector2(frame.position.x + 1.0, frame.position.y), Vector2(frame.end.x - 1.0, frame.position.y),
		Color(1.0, 1.0, 1.0, 0.10), 1.0)
	# 罗盘：N 上 / E 右 / S 下 / W 左，压在 14px 留白里
	var cc2 := Color(0.62, 0.72, 0.80, 0.85)
	_draw_text(c, Vector2(sz.x * 0.5 - 4.0, m - 3.5), "N", 9, cc2)
	_draw_text(c, Vector2(frame.end.x + 3.0, sz.y * 0.5 + 3.0), "E", 9, cc2)
	_draw_text(c, Vector2(sz.x * 0.5 - 4.0, sz.y - m + 10.0), "S", 9, cc2)
	_draw_text(c, Vector2(frame.position.x - 11.0, sz.y * 0.5 + 3.0), "W", 9, cc2)



	# 指挥所：连部(=FOB基地) ◆ / 排部(=前哨) ●  绿边=安全，红边=被争夺或暴露
	var ch_cp: Variant = _chain()
	if ch_cp != null:
		for tm_v in _teams():
			var tm := int(tm_v)
			var cp_col: Color = _team_color(tm)
			var cp_co: Vector3 = ch_cp.co_cp(tm)
			if cp_co != Vector3.ZERO:
				_draw_cp_mark(c, _to_map(cp_co, frame, wb), cp_col, bool(ch_cp.co_safe(tm)), true)
			for pi_v2 in ch_cp.platoon_ids(tm):
				var pi2 := int(pi_v2)
				var cp_pl: Vector3 = ch_cp.cp_of(tm, pi2)
				if cp_pl != Vector3.ZERO:
					_draw_cp_mark(c, _to_map(cp_pl, frame, wb), cp_col, bool(ch_cp.cp_safe(tm, pi2)), false)

func _to_map(pos: Vector3, frame: Rect2, wb: Rect2) -> Vector2:
	var u := (pos.x - wb.position.x) / maxf(wb.size.x, 0.001)
	var v := (pos.z - wb.position.y) / maxf(wb.size.y, 0.001)
	return Vector2(
		frame.position.x + clampf(u, 0.0, 1.0) * frame.size.x,
		frame.position.y + clampf(v, 0.0, 1.0) * frame.size.y
	)


func _draw_text(c: Control, pos: Vector2, text: String, size: int, col: Color) -> void:
	var f := c.get_theme_default_font()
	if f == null:
		return
	c.draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


# ------------------------------------------------------------------ 世界气泡

func _wrap_font(font: Font, text: String, fs: int, maxw: float) -> Array:
	var out: Array = []
	var line := ""
	for ch in text:
		var trial := line + ch
		if line != "" and font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > maxw:
			out.append(line)
			line = ch
		else:
			line = trial
	if line != "":
		out.append(line)
	if out.is_empty():
		out.append(text)
	return out


func _paint_bubbles(c: Control) -> void:
	var cam := _camera()
	if cam == null:
		return
	var font := c.get_theme_default_font()
	if font == null:
		return
	var vs := c.size

	var close_view := _native_scope_active() or _native_unit_view_mode() == 1
	if _radio_mod != null and not close_view:
		_radio_mod.call("paint_world_tactical", c, cam, _chain(), _show_tac, _points)
	if _orders_mod != null and not close_view:
		_orders_mod.call("paint_world_orders", c, cam, _chain())

	# 选中单位的射程数字标签（地面 3D 射程圈由 _tick_range_ring 渲染，不受相机近裁面斜切）
	if not close_view and _show_range and _sel != null and _ok(_sel) and _sel is Node3D:
		var ri := _unit_attack_range(_sel)
		var rng := float(ri.get("range", 0.0))
		if rng > 2.0:
			var cc := (_sel as Node3D).global_position
			var r_lbl := "射程 %dm" % int(round(rng)) if bool(ri.get("exact", false)) else "射程 约%dm" % int(round(rng))
			var cam_dir := Vector3(cam.global_position.x - cc.x, 0.0, cam.global_position.z - cc.z)
			if cam_dir.length_squared() < 0.01:
				cam_dir = Vector3(0.0, 0.0, 1.0)
			else:
				cam_dir = cam_dir.normalized()
			var edge_wp := Vector3(cc.x + cam_dir.x * rng, cc.y + 0.35, cc.z + cam_dir.z * rng)
			var lpos := Vector2(-999.0, -999.0)
			if not cam.is_position_behind(edge_wp):
				var esp := cam.unproject_position(edge_wp)
				if esp.x >= 40.0 and esp.y >= 40.0 and esp.x <= vs.x - 40.0 and esp.y <= vs.y - 40.0:
					lpos = esp
			if lpos.x < -100.0 and not cam.is_position_behind(cc):
				var csp := cam.unproject_position(cc)
				if csp.x >= -20.0 and csp.y >= -20.0 and csp.x <= vs.x + 20.0 and csp.y <= vs.y + 20.0:
					lpos = csp + Vector2(0.0, 26.0)
			if lpos.x >= 0.0 and lpos.y >= 0.0 and lpos.x <= vs.x and lpos.y <= vs.y:
				var rtw := font.get_string_size(r_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
				var rr := Rect2(lpos + Vector2(-rtw * 0.5 - 5.0, -8.0), Vector2(rtw + 10.0, 15.0))
				c.draw_rect(rr, Color(0.05, 0.06, 0.08, 0.84))
				c.draw_rect(rr, Color(0.95, 0.72, 0.24, 0.75), false, 1.0)
				c.draw_string(font, rr.position + Vector2(5.0, 11.5), r_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_AMBER)

	if not _cmd_active.is_empty():
		var wtarget: Vector3 = _cmd_active.get("pos", Vector3.ZERO)
		if not cam.is_position_behind(wtarget):
			var sp_t := cam.unproject_position(wtarget)
			if sp_t.x >= -60.0 and sp_t.y >= -60.0 and sp_t.x <= vs.x + 60.0 and sp_t.y <= vs.y + 60.0:
				var tcol_c: Color = _team_color(int(_cmd_active.get("team", 0)))
				var ph_t := 0.5 + 0.5 * sin(_t * 7.0)
				c.draw_arc(sp_t, 16.0 + ph_t * 6.0, 0.0, TAU, 28, Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.85), 1.8, true)
				c.draw_arc(sp_t, 9.0, 0.0, TAU, 20, Color(tcol_c.r, tcol_c.g, tcol_c.b, 0.90), 1.5, true)
				c.draw_line(sp_t - Vector2(12.0, 0.0), sp_t + Vector2(12.0, 0.0), C_AMBER, 1.4)
				c.draw_line(sp_t - Vector2(0.0, 12.0), sp_t + Vector2(0.0, 12.0), C_AMBER, 1.4)
				var rem_s := maxi(int(ceil(float(_cmd_active.get("until", 0.0)) - _t)), 0)
				var btxt := "%s · %ds" % [String(_cmd_active.get("label", "合兵强攻")), rem_s]
				var btw := font.get_string_size(btxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
				var br := Rect2(sp_t + Vector2(-btw * 0.5 - 5.0, -34.0), Vector2(btw + 10.0, 16.0))
				c.draw_rect(br, Color(0.05, 0.06, 0.08, 0.88))
				c.draw_rect(br, C_AMBER, false, 1.0)
				c.draw_string(font, br.position + Vector2(5.0, 12.0), btxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_AMBER)

	var hide_self_ring := close_view
	if not hide_self_ring and _sel != null and _ok(_sel) and _sel is Node3D:
		var selpos := (_sel as Node3D).global_position
		var behind := cam.is_position_behind(selpos)
		var p0 := cam.unproject_position(selpos)
		var vsz := c.size
		var on_screen := (not behind) and p0.x > -48.0 and p0.x < vsz.x + 48.0 and p0.y > -48.0 and p0.y < vsz.y + 48.0
		if on_screen:
			c.draw_set_transform(p0, 0.0, Vector2(1.0, 0.42))
			c.draw_arc(Vector2.ZERO, 21.0, 0.0, TAU, 28, Color(1, 1, 1, 0.55), 1.6, true)
			c.draw_arc(Vector2.ZERO, 26.0, 0.0, TAU, 28, Color(0.95, 0.72, 0.30, 0.26), 1.2, true)
			# 外圈 4 段缓慢旋转的战术刻度，观战锁定目标时形成"追踪感"
			var rot := _t * 1.1
			for k in 4:
				var a0 := rot + float(k) * PI * 0.5 + 0.26
				var a1 := rot + float(k + 1) * PI * 0.5 - 0.26
				c.draw_arc(Vector2.ZERO, 24.0, a0, a1, 8, Color(0.95, 0.72, 0.30, 0.55), 1.3, true)
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			var bob := sin(_t * 4.2) * 2.2
			var top := Vector2(p0.x, p0.y - 44.0 + bob)
			c.draw_colored_polygon(PackedVector2Array([
				top + Vector2(-5.0, -7.0), top + Vector2(5.0, -7.0), top + Vector2(0.0, 0.0)
			]), Color(0.95, 0.72, 0.30, 0.92))
			var sel_nm_b := _veh_name(_sel) if _veh.has(_sel) else _cname(_sel)
			c.draw_string(font, top + Vector2(-14.0, -11.0), sel_nm_b,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.90))
		elif not behind and p0.is_finite() and vsz.x > 108.0 and vsz.y > 108.0:
			var ctr := vsz * 0.5
			var dir := p0 - ctr
			if dir.length() < 1.0:
				dir = Vector2(0.0, -1.0)
			dir = dir.normalized()
			var ex := maxf(absf(dir.x), 0.001)
			var ey := maxf(absf(dir.y), 0.001)
			var edge_d := minf((ctr.x - 52.0) / ex, (ctr.y - 52.0) / ey)
			var ep := ctr + dir * edge_d
			var tip := ep + dir * 13.0
			c.draw_colored_polygon(PackedVector2Array([
				tip, ep + dir.rotated(2.5) * 10.0, ep + dir.rotated(-2.5) * 10.0
			]), Color(0.95, 0.72, 0.30, 0.92))
			var sel_nm_b2 := _veh_name(_sel) if _veh.has(_sel) else _cname(_sel)
			c.draw_string(font, ep + Vector2(-12.0, 26.0), sel_nm_b2,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.86))

	if _bubbles.is_empty():
		return
	# 只在气泡集合变化时重排，避免每帧 duplicate + lambda 分配
	if _bub_sorted_ver != _bub_ver:
		_bub_sorted_ver = _bub_ver
		_bub_sorted = _bubbles.duplicate()
		_bub_sorted.sort_custom(func(a, b):
			var pa := int(a.get("prio", 1))
			var pb := int(b.get("prio", 1))
			if pa != pb:
				return pa > pb
			return int(b.get("uid", 0)) > int(a.get("uid", 0))
		)
	# 班排标记：选中排长高亮全排、选中连长高亮全连指挥官与本班、其余高亮本班（Canvas 层）
	if not close_view and _marks and _sel != null and _ok(_sel) and not _veh_set.has(_sel):
		var sel_duty := String(_duty.get(_sel.get_instance_id(), ""))
		var marked: Array = []
		if sel_duty in ["排长","连长","营长","团长"]:
			var sel_tm := _team_of(_sel)
			var team_arr := _team_arr(sel_tm)
			var org: Dictionary = _cmd_chain.get(sel_tm,{}).get("formation",{})
			var people: Dictionary = org.get("people",{})
			var seat: Dictionary = people.get(_sel.get_instance_id(),{})
			var field := "pi" if sel_duty == "排长" else ("ci" if sel_duty == "连长" else "bn")
			for tm_u in team_arr:
				if not _ok(tm_u) or not _is_live(tm_u):
					continue
				var mid: int = tm_u.get_instance_id()
				if not people.has(mid):
					continue
				if sel_duty != "团长" and int(people[mid].get(field,-1)) != int(seat.get(field,-2)):
					continue
				if sel_duty == "排长" or _duty.has(mid) or _squad_node_of(tm_u) == _squad_node_of(_sel):
					marked.append(tm_u)
		else:
			var sqm := _squad_node_of(_sel)
			if sqm != null and is_instance_valid(sqm):
				var memv: Variant = sqm.get("members")
				if memv is Array:
					marked = memv as Array
		if marked.is_empty():
			marked = [_sel]
		for m in marked:
			if m == null or not is_instance_valid(m) or not (m is Node3D):
				continue
			var mp: Vector3 = (m as Node3D).global_position + Vector3(0.0, 1.25, 0.0)
			if cam.is_position_behind(mp):
				continue
			var msp := cam.unproject_position(mp)
			if msp.x < -40.0 or msp.y < -40.0 or msp.x > vs.x + 40.0 or msp.y > vs.y + 40.0:
				continue
			var mcol: Color = _team_color(_team_of(m))
			_draw_brackets(c, msp, mcol, 11.0, 15.0, 5.0)

	var list := _bub_sorted
	var placed: Array = []
	for b in list:
		var base: Vector3 = b["pos"]
		# 说话人在跑动时，气泡要跟着人走，否则会留在开口的位置掉队
		var uobj := instance_from_id(int(b.get("uid", 0)))
		if uobj != null and is_instance_valid(uobj) and uobj is Node3D:
			base = (uobj as Node3D).global_position
			b["pos"] = base
		if close_view and (uobj == _sel or base.distance_squared_to(cam.global_position) < 4.0):
			continue
		var wp := base + Vector3(0.0, 2.05, 0.0)
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp)
		if sp.x < -140.0 or sp.y < -90.0 or sp.x > vs.x + 140.0 or sp.y > vs.y + 90.0:
			continue
		var life := float(b["life"])
		var total := float(b["total"])
		var a := clampf(life / maxf(total * 0.22, 0.35), 0.0, 1.0)
		var fade_in := clampf((total - life) / 0.12, 0.0, 1.0)
		a = minf(a, fade_in)
		if a <= 0.0:
			continue
		var text := String(b["text"])
		var who := String(b.get("who", ""))
		var fs := 12
		var rows: Array = b.get("rows", [])
		var bw := float(b.get("bw", -1.0))
		var hgt := float(b.get("hgt", -1.0))
		if rows.is_empty() or bw < 0.0 or hgt < 0.0:
			rows = _wrap_font(font, text, fs, 232.0)
			var w := 0.0
			for ln in rows:
				w = maxf(w, font.get_string_size(String(ln), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
			var wn := font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			bw = maxf(w, wn)
			hgt = 14.0 + float(rows.size()) * 15.0 + 8.0
			b["rows"] = rows
			b["bw"] = bw
			b["hgt"] = hgt
		var box_sz := Vector2(bw + 16.0, hgt)
		var base_pos := sp + Vector2(-bw * 0.5 - 8.0, -hgt - 12.0)
		var step_y := hgt + 6.0
		var step_x := bw * 0.65 + 14.0
		var offsets: Array[Vector2] = [
			Vector2.ZERO,
			Vector2(0.0, -step_y),
			Vector2(step_x, -step_y * 0.5),
			Vector2(-step_x, -step_y * 0.5),
			Vector2(0.0, -step_y * 2.0),
		]
		var rect := Rect2(base_pos, box_sz)
		var ok_pos := false
		for off in offsets:
			var cand_r := Rect2(base_pos + off, box_sz)
			cand_r.position.x = clampf(cand_r.position.x, 6.0, maxf(6.0, vs.x - box_sz.x - 6.0))
			cand_r.position.y = clampf(cand_r.position.y, 4.0, maxf(4.0, vs.y - box_sz.y - 24.0))
			var clash := false
			for pr in placed:
				if (pr as Rect2).intersects(cand_r):
					clash = true
					break
			if not clash:
				rect = cand_r
				ok_pos = true
				break
		if not ok_pos:
			continue
		# 防重叠用未上浮的矩形，布局稳定
		placed.append(rect)

		# ---------------- 仿原生表现（数据仍用我们自己的） ----------------
		var prio := int(b.get("prio", 1))
		var age := total - life
		var rise := minf(age * 4.6, 13.0)
		# back-out 缓动：0.18s 内冲到 1.1 再落定，读起来是"弹出来"而不是"渐显"
		var pt := clampf(age / 0.14, 0.0, 1.0)   # 原版 bubble_glass.ARRIVE=0.14
		var u := pt - 1.0
		var pop := 1.0 + 2.70158 * u * u * u + 1.70158 * u * u
		var sc := 0.86 + 0.14 * pop
		var rr := Rect2(rect.position - Vector2(0.0, rise), rect.size)
		var rc := rr.get_center()

		# 指向说话人的尾巴（压在框下面）
		var tb := Vector2(rr.get_center().x, rr.end.y - 1.0)
		var tip := Vector2(sp.x, sp.y - 4.0)
		var nr := clampf(1.0 - age / 0.55, 0.0, 1.0)
		if tip.is_finite() and tb.is_finite() and absf(tb.y - tip.y) > 0.5:
			c.draw_colored_polygon(PackedVector2Array([
				tb + Vector2(-5.6, 0.0), tb + Vector2(5.6, 0.0), tip
			]), Color(0.063, 0.071, 0.086, (0.78 + 0.06 * nr) * a))

		c.draw_set_transform(rc, 0.0, Vector2(sc, sc))
		var bx := Rect2(rr.position - rc, rr.size)

		# 深炭灰玻璃底 #101216 @82%：雪地/高亮地图上白底黑字会吞字，
		# 暗底 + 左侧阵营色竖条既防吞字，又能一眼分清是谁在喊话
		if _bub_sb == null:
			_bub_sb = StyleBoxFlat.new()
			_bub_sb.set_border_width_all(1)
			_bub_sb.set_corner_radius_all(8)   # 原版 bubble_glass.RADIUS=8.5（取整 8）
		_bub_sb.bg_color = Color(0.063, 0.071, 0.086, 0.82 * a)
		_bub_sb.border_color = Color(1.0, 1.0, 1.0, (0.20 if prio >= 3 else 0.10) * a)
		c.draw_style_box(_bub_sb, bx)
		# 左侧 3px 阵营色竖条：蓝 #4DA6FF / 红 #E05A47（优先读气泡自带 team，解决红方载具误判蓝条）
		var b_tm := int(b.get("team", _team_c.get(int(b.get("uid", 0)), 0)))
		var b_fac := _team_faction(b_tm)
		var tc := C_BUB_RED if b_fac == 1 else (C_BUB_GREEN if b_fac == 2 else C_BUB_BLUE)
		c.draw_rect(Rect2(bx.position, Vector2(3.0, bx.size.y)),
			Color(tc.r, tc.g, tc.b, (1.0 if prio >= 3 else 0.82) * a))
		# 冒出瞬间高光
		if pop < 1.0:
			c.draw_rect(bx, Color(1.0, 1.0, 1.0, 0.10 * (1.0 - pop) * a))

		# 说话人：阵营色（暗底上要提亮，原来 darkened 是给白底用的）
		var lp := bx.position + Vector2(9.0, 13.0)
		var wc := tc.lightened(0.22)
		c.draw_string(font, lp, who, HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
			Color(wc.r, wc.g, wc.b, 0.98 * a))
		# 正文：白字
		var ty := bx.position.y + 29.0
		for ln in rows:
			var tp := Vector2(bx.position.x + 9.0, ty)
			c.draw_string(font, tp, String(ln), HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
				Color(0.93, 0.95, 0.96, a))
			ty += 15.0
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _van_scan() -> void:
	if _van_probed or _game == null or not is_instance_valid(_game):
		return
	_van_probed = true
	_van_sig.clear()
	for m in _game.get_method_list():
		if String(m.get("name", "")) == "say":
			_van_sig = m.get("args", [])
			break
	if _van_sig.is_empty():
		_van_state = "game.say 不存在"
		return
	_van_state = "%d 参" % _van_sig.size()


func _van_tick() -> void:
	if _van_try_at > 0.0 and _t >= _van_try_at:
		_van_try_at = -1.0
		if _game != null and _game.has_method("say"):
			var rv: Variant = _game.call("say", _van_try_serial, 0)
			_van_try_ret = str(rv)
		else:
			_van_try_ret = "no say"
	if _van_chk_at > 0.0 and _t >= _van_chk_at:
		_van_chk_at = -1.0
		_van_check()


func _digits_of(nm: String) -> String:
	var out := ""
	for i in nm.length():
		var ch := nm[i]
		if ch >= "0" and ch <= "9":
			out += ch
	return out


func _find_labels(n: Node, d: int) -> Array:
	var out: Array = []
	if n == null or not is_instance_valid(n) or d > 12:
		return out
	if n is Label3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_find_labels(c, d + 1))
	return out


func _find_class(n: Node, cls: String, d: int) -> Array:
	var out: Array = []
	if n == null or not is_instance_valid(n) or d > 12:
		return out
	if n.is_class(cls):
		out.append(n)
	for c in n.get_children():
		out.append_array(_find_class(c, cls, d + 1))
	return out


func _van_check() -> void:
	if not FileAccess.file_exists(_van_path):
		return
	var f := FileAccess.open(_van_path, FileAccess.READ_WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line("")
	f.store_line("--- TRY say(%d, 0) ---" % _van_try_serial)
	f.store_line("ret = %s" % _van_try_ret)
	var labels := _find_labels(get_tree().root, 0)
	f.store_line("Label3D 现在 = %d (前 %d)" % [labels.size(), _van_base])
	var shown := 0
	for n in labels:
		var tx := String(n.get("text"))
		if tx.strip_edges() == "":
			continue
		shown += 1
		if shown > 10:
			break
		f.store_line("  text=%s | vis=%s | parent=%s" % [
			tx, str(n.get("visible")),
			String(n.get_parent().name) if n.get_parent() != null else "?"
		])
	if shown == 0:
		f.store_line("  （没有任何 Label3D 带文本）")
	f.close()
	print("%s speech check done (labels=%d, text=%d)" % [TAG, labels.size(), shown])


func _van_dump() -> void:
	_van_probed = false
	_van_scan()
	var base := OS.get_executable_path().get_base_dir()
	_van_path = base.path_join("spec_say.txt")
	var f := FileAccess.open(_van_path, FileAccess.WRITE)
	if f == null:
		print("%s cannot write spec_say.txt" % TAG)
		return
	f.store_line("=== NATIVE SPEECH PROBE v2 ===")
	f.store_line("t=%.1f" % _t)
	f.store_line("say 签名: %s" % _van_state)
	for a2 in _van_sig:
		f.store_line("  arg name=%s type=%s" % [
			String(a2.get("name", "")), type_string(int(a2.get("type", 0)))
		])
	var sbv: Variant = _game.get("speech_bubbles")
	f.store_line("speech_bubbles = %s (%s)" % [str(sbv), type_string(typeof(sbv))])
	if typeof(sbv) == TYPE_CALLABLE:
		var sbc := sbv as Callable
		if sbc.is_valid():
			var r0: Variant = sbc.call()
			f.store_line("  call() -> %s" % str(r0))
	var labels := _find_labels(get_tree().root, 0)
	_van_base = labels.size()
	f.store_line("Label3D 节点数 = %d" % labels.size())
	var li := 0
	for n in labels:
		if li >= 12:
			break
		li += 1
		f.store_line("  [%d] %s text=%s vis=%s billboard=%s parent=%s" % [
			li, String(n.name), String(n.get("text")), str(n.get("visible")),
			str(n.get("billboard")), String(n.get_parent().name) if n.get_parent() != null else "?"
		])
	f.store_line("Sprite3D 节点数 = %d" % _find_class(get_tree().root, "Sprite3D", 0).size())
	var u: Node = null
	for c in _all_units():
		if _ok(c) and _is_live(c):
			u = c
			break
	if u != null:
		var rec: Variant = u.get("record")
		f.store_line("test soldier: %s  name后缀=%s" % [String(u.name), _digits_of(String(u.name))])
		if rec != null and is_instance_valid(rec as Object):
			var sv: Variant = (rec as Object).get("serial")
			f.store_line("  record.serial = %s (%s)" % [str(sv), type_string(typeof(sv))])
			if typeof(sv) == TYPE_INT or typeof(sv) == TYPE_FLOAT:
				_van_try_serial = int(sv)
			elif typeof(sv) == TYPE_STRING:
				_van_try_serial = int(String(sv))
		# ---- 原生 Tag（Label3D）属性 + 试显 ----
		var tg: Node = u.get_node_or_null("Tag")
		if tg == null:
			for ch in u.get_children():
				if ch is Label3D:
					tg = ch
					break
		if tg != null:
			f.store_line("")
			f.store_line("--- NATIVE TAG (Label3D) ---")
			f.store_line("node=%s class=%s" % [String(tg.name), tg.get_class()])
			for k in ["font_size", "outline_size", "pixel_size", "billboard", "no_depth_test",
					"render_priority", "autowrap_mode", "width", "fixed_size", "shaded",
					"double_sided", "alpha_cut", "modulate", "outline_modulate", "vertical_alignment",
					"horizontal_alignment", "text", "visible", "line_spacing"]:
				var vv: Variant = tg.get(k)
				f.store_line("  %s = %s (%s)" % [k, str(vv), type_string(typeof(vv))])
			for pr in tg.get_property_list():
				var nm := String(pr.get("name", ""))
				if nm == "" or nm.begins_with("_") or nm == "script" or nm == "name":
					continue
				if nm in ["text", "visible", "font_size", "outline_size", "pixel_size", "billboard", "no_depth_test", "autowrap_mode", "width", "fixed_size", "shaded", "modulate", "outline_modulate", "line_spacing", "render_priority", "double_sided", "alpha_cut", "vertical_alignment", "horizontal_alignment"]:
					continue
				var v2: Variant = tg.get(nm)
				if v2 != null:
					f.store_line("  .%s = %s" % [nm, str(v2)])
			f.store_line("--- 只读取属性，不修改游戏节点 ---")
		_van_try_at = _t + 0.55
		_van_chk_at = _t + 1.9
		f.store_line("--- 0.55 s 后调用 say(%d, 0)，1.9 s 后复检 ---" % _van_try_serial)
	f.close()
	print("%s speech probe v2 -> spec_say.txt (serial=%d, labels=%d)" % [TAG, _van_try_serial, labels.size()])


func _walk_bubble(n: Node, d: int) -> Array:
	var out: Array = []
	if n == null or not is_instance_valid(n) or d > 12:
		return out
	if String(n.name).to_lower().contains("bubble"):
		out.append(n)
	for c in n.get_children():
		out.append_array(_walk_bubble(c, d + 1))
	return out


# ------------------------------------------------------------------ 原生倍速

func _sp_step(d: int) -> bool:
	if _sp_ext:
		return false
	return _sp_set(_sp_idx + d)


func _sp_set(i: int) -> bool:
	if _sp_ext:
		return false
	i = clampi(i, 0, SPEEDS.size() - 1)
	if i == _sp_idx:
		return false
	_sp_idx = i
	if _sp_active:
		_sp_apply()
	_render_top()
	return true


func _sp_tick() -> void:
	if _sp_ext:
		return
	if _t >= _sp_check_at:
		_sp_check_at = _t + 0.5
		var can := _sp_can_control()
		if can != _sp_active:
			_sp_active = can
			if can:
				_sp_apply()
			else:
				_sp_reset()
			_render_top()
			return
	# 保底：外部偶发重置 time_scale 时补回
	if _sp_active and not is_equal_approx(Engine.time_scale, SPEEDS[_sp_idx]):
		_sp_apply()


func _sp_apply() -> void:
	var v := SPEEDS[_sp_idx]
	Engine.time_scale = v
	if v > 1.0:
		Engine.max_physics_steps_per_frame = maxi(_sp_base_phys, ceili(v * 2.0) + 2)
	else:
		Engine.max_physics_steps_per_frame = _sp_base_phys


func _sp_reset() -> void:
	Engine.time_scale = 1.0
	Engine.max_physics_steps_per_frame = _sp_base_phys


func _sp_can_control() -> bool:
	if _game == null or not is_instance_valid(_game):
		return false
	var tree := get_tree()
	if tree == null:
		return false
	# 联机：改本地 time_scale 会和对方不同步
	var net := tree.root.get_node_or_null("Net")
	if net != null:
		var rv: Variant = net.get("role")
		if typeof(rv) == TYPE_INT and int(rv) != 0:
			return false
	# 回放：沿用游戏自带倍速
	var rp := tree.root.get_node_or_null("ReplayPlay")
	if rp != null and bool(rp.get("active")):
		return false
	# 菜单/战前配置界面
	for prop in ["tester_menu", "menu", "army_menu", "force_menu", "loadout_menu"]:
		var m: Variant = _game.get(prop)
		if m == null or not is_instance_valid(m as Object):
			continue
		if m is CanvasItem and (m as CanvasItem).visible:
			return false
		if m is CanvasLayer and (m as CanvasLayer).visible:
			return false
	var pm: Variant = _game.get("pause_menu")
	if pm == null or not is_instance_valid(pm as Object):
		return false
	return true


func _sp_fmt(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return "%d×" % int(roundf(v))
	if is_equal_approx(v * 10.0, roundf(v * 10.0)):
		return "%.1f×" % v
	return "%.2f×" % v


func _ensure_rim_mats() -> void:
	if _ol_shader == null:
		var sh := Shader.new()
		sh.code = "shader_type spatial;\nrender_mode unshaded, cull_back, depth_draw_never, blend_mix, shadows_disabled;\nuniform vec4 rim_color : source_color = vec4(0.28, 0.74, 1.0, 0.92);\nuniform float rim_power = 2.7;\nuniform float rim_strength = 0.95;\nvoid fragment() {\n\tfloat ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);\n\tfloat rim = pow(1.0 - ndv, rim_power);\n\tfloat edge = smoothstep(0.22, 0.56, rim);\n\tALBEDO = rim_color.rgb;\n\tALPHA = edge * rim_color.a * rim_strength;\n}\n"
		_ol_shader = sh
	if _ol_mats.is_empty():
		var specs := {
			"b": [Color(0.24, 0.72, 1.0, 0.94), 2.7, 0.95],
			"r": [Color(1.0, 0.28, 0.22, 0.94), 2.7, 0.95],
			"g": [Color(0.24, 0.82, 0.38, 0.94), 2.7, 0.95],
			"bs": [Color(0.45, 0.86, 1.0, 1.0), 2.1, 1.0],
			"rs": [Color(1.0, 0.48, 0.36, 1.0), 2.1, 1.0],
			"gs": [Color(0.42, 0.92, 0.54, 1.0), 2.1, 1.0],
		}
		for k in specs.keys():
			var arr: Array = specs[k]
			var mat := ShaderMaterial.new()
			mat.shader = _ol_shader
			mat.set_shader_parameter("rim_color", arr[0])
			mat.set_shader_parameter("rim_power", float(arr[1]))
			mat.set_shader_parameter("rim_strength", float(arr[2]))
			_ol_mats[String(k)] = mat


func _unit_outline_meshes(u: Node, is_veh: bool) -> Array:
	var out: Array = []
	if u == null or not is_instance_valid(u):
		return out
	var uid := u.get_instance_id()
	var cached: Variant = _ol_mesh_cache.get(uid)
	if cached is Array:
		var live_m: Array = []
		for cm in (cached as Array):
			if cm != null and is_instance_valid(cm as Object):
				live_m.append(cm)
		if live_m.size() == (cached as Array).size():
			return live_m
		_ol_mesh_cache[uid] = live_m
		return live_m
	var ring_v: Variant = u.get("_ring")
	var contact_v: Variant = u.get("_contact")
	for m in u.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi == null or not is_instance_valid(mi):
			continue
		if ring_v != null and mi == ring_v:
			continue
		if contact_v != null and mi == contact_v:
			continue
		if mi.mesh == null or mi.mesh is QuadMesh or mi.mesh is PlaneMesh:
			continue
		var mnm := String(mi.name).to_lower()
		if mnm.contains("ring") or mnm.contains("contact") or mnm.contains("shadow") or mnm.contains("blood") or mnm.contains("pool"):
			continue
		if mnm.contains("muzzle") or mnm.contains("flash") or mnm.contains("smoke") or mnm.contains("laser") or mnm.contains("sight") or mnm.contains("decal"):
			continue
		if is_veh and (mnm.contains("flame") or mnm.contains("fire") or mnm.contains("track_mark")):
			continue
		out.append(mi)
	_ol_mesh_cache[uid] = out
	return out


func _restore_uid_outline(uid: int) -> void:
	var dead_keys: Array = []
	for k in _ol_applied.keys():
		var rec: Dictionary = _ol_applied[k]
		if int(rec.get("uid", 0)) != uid:
			continue
		var mi_v: Variant = rec.get("mi", null)
		if mi_v != null and is_instance_valid(mi_v as Object):
			var mi := mi_v as MeshInstance3D
			var our_m: Variant = rec.get("mat", null)
			if our_m != null and mi.material_overlay == our_m:
				mi.material_overlay = rec.get("prev", null)
		dead_keys.append(k)
	for k in dead_keys:
		_ol_applied.erase(k)
	_ol_mesh_cache.erase(uid)


func _clear_outlines() -> void:
	for k in _ol_applied.keys():
		var rec: Dictionary = _ol_applied[k]
		var mi_v: Variant = rec.get("mi", null)
		if mi_v != null and is_instance_valid(mi_v as Object):
			var mi := mi_v as MeshInstance3D
			var our_m: Variant = rec.get("mat", null)
			if our_m != null and mi.material_overlay == our_m:
				mi.material_overlay = rec.get("prev", null)
	_ol_applied.clear()
	_ol_unit_state.clear()
	_ol_mesh_cache.clear()


func _tick_outlines() -> void:
	if not _outline_on or not _shown:
		if not _ol_applied.is_empty() or not _ol_unit_state.is_empty():
			_clear_outlines()
		return
	_ensure_rim_mats()
	var own: Node3D = null
	if _native_unit_view_mode() == 1 and is_instance_valid(_game):
		own = _unit_camera_target(_game.get("_unit_cam"))
	var seen := {}
	for u in _all:
		if not _ok(u):
			continue
		var uid: int = u.get_instance_id()
		seen[uid] = true
		var key := "0"
		if u != own and _is_live(u) and not _flag(u, "bay_hidden"):
			var prefix := "r" if _red_set.has(u) else ("g" if _green_set.has(u) else "b")
			key = (prefix + "s") if _sel == u else prefix
		if String(_ol_unit_state.get(uid, "")) == key:
			continue
		_ol_unit_state[uid] = key
		if key == "0":
			_restore_uid_outline(uid)
			continue
		var mat: Material = _ol_mats.get(key, null)
		if mat == null:
			continue
		for m in _unit_outline_meshes(u, false):
			var mi := m as MeshInstance3D
			var mid: int = mi.get_instance_id()
			var rec_v: Variant = _ol_applied.get(mid, null)
			if rec_v == null:
				_ol_applied[mid] = {"mi": mi, "uid": uid, "mat": mat, "prev": mi.material_overlay}
				mi.material_overlay = mat
			else:
				var rec: Dictionary = rec_v
				var prev_our: Variant = rec.get("mat", null)
				if mi.material_overlay == prev_our or mi.material_overlay == null:
					rec["mat"] = mat
					rec["uid"] = uid
					mi.material_overlay = mat
	for v in _veh:
		if not _ok(v):
			continue
		var vid: int = v.get_instance_id()
		seen[vid] = true
		var vkey := "0"
		if v != own and not _flag(v, "dressing") and not _flag(v, "dead") and _num(v, "hp", 0.0) > 0.0:
			var tv: Variant = v.get("team")
			var tm := int(tv) if (typeof(tv) == TYPE_FLOAT or typeof(tv) == TYPE_INT) else -1
			if tm >= 0 and tm <= 2:
				var vpfx := "r" if tm == 1 else ("g" if tm == 2 else "b")
				vkey = (vpfx + "s") if _sel == v else vpfx
		if String(_ol_unit_state.get(vid, "")) == vkey:
			continue
		_ol_unit_state[vid] = vkey
		if vkey == "0":
			_restore_uid_outline(vid)
			continue
		var vmat: Material = _ol_mats.get(vkey, null)
		if vmat == null:
			continue
		for m2 in _unit_outline_meshes(v, true):
			var mi2 := m2 as MeshInstance3D
			var mid2: int = mi2.get_instance_id()
			var rec_v2: Variant = _ol_applied.get(mid2, null)
			if rec_v2 == null:
				_ol_applied[mid2] = {"mi": mi2, "uid": vid, "mat": vmat, "prev": mi2.material_overlay}
				mi2.material_overlay = vmat
			else:
				var rec2: Dictionary = rec_v2
				var prev_our2: Variant = rec2.get("mat", null)
				if mi2.material_overlay == prev_our2 or mi2.material_overlay == null:
					rec2["mat"] = vmat
					rec2["uid"] = vid
					mi2.material_overlay = vmat
	var gone_uids: Array = []
	for uid_k in _ol_unit_state.keys():
		if not seen.has(uid_k):
			gone_uids.append(uid_k)
	for g_uid in gone_uids:
		_restore_uid_outline(int(g_uid))
		_ol_unit_state.erase(g_uid)


func _on_top_meta(meta: Variant) -> void:
	var m := String(meta)
	if m == "cmd":
		_cmd_open = not _cmd_open
		if _cmd_bar != null:
			_cmd_bar.visible = _cmd_open
		if not _cmd_open:
			_cmd_set_pick("")
		_render_top()
		_refresh_pane_menu()
		_layout()
		return
	if m == "outline":
		_outline_on = not _outline_on
		_tick_outlines()
		_render_top()
		if _hint != null:
			_hint.text = _hint_text()
		return
	if m == "freecam":
		_toggle_free_cam()
		return
	if m == "unitview":
		_cycle_unit_view()
		return
	if m == "scope":
		_toggle_scope_view()
		return
	if m != "sp" or _sp_ext:
		return
	if _sp_idx >= SPEEDS.size() - 1:
		_sp_set(SP_DEFAULT)
	else:
		_sp_step(1)


func _screen_to_world(pos: Vector2) -> Variant:
	var cam := _camera()
	if cam == null:
		return null
	var orig := cam.project_ray_origin(pos)
	var dir := cam.project_ray_normal(pos)
	var w3 := cam.get_world_3d()
	if w3 != null and w3.direct_space_state != null:
		var q := PhysicsRayQueryParameters3D.create(orig, orig + dir * 900.0)
		q.collide_with_areas = false
		var hit := w3.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var hp_v: Variant = hit.get("position", null)
			if hp_v is Vector3:
				return hp_v
	if absf(dir.y) > 0.02:
		var t_ray := -orig.y / dir.y
		if t_ray > 0.0:
			return orig + dir * t_ray
	return null


func _map_to_world(pos: Vector2, frame: Rect2, wb: Rect2) -> Vector3:
	var u := clampf((pos.x - frame.position.x) / maxf(frame.size.x, 1.0), 0.0, 1.0)
	var v := clampf((pos.y - frame.position.y) / maxf(frame.size.y, 1.0), 0.0, 1.0)
	return Vector3(wb.position.x + u * wb.size.x, 0.0, wb.position.y + v * wb.size.y)


func _script_sid(o: Object) -> String:
	var sc: Variant = o.get_script()
	if sc is Object and is_instance_valid(sc as Object):
		return str((sc as Object).get_instance_id())
	return o.get_class()


func _inspect_method(o: Object, mname: String) -> Dictionary:
	if o == null or not is_instance_valid(o) or not o.has_method(mname):
		return {"found": false}
	var ck := "%s:%s" % [_script_sid(o), mname]
	if _method_meta_cache.has(ck):
		return _method_meta_cache[ck] as Dictionary
	var info := {"found": false}
	for md in o.get_method_list():
		if typeof(md) != TYPE_DICTIONARY:
			continue
		var d := md as Dictionary
		if String(d.get("name", "")) != mname:
			continue
		var args_v: Variant = d.get("args", [])
		var defs_v: Variant = d.get("default_args", [])
		var args_a: Array = args_v as Array if args_v is Array else []
		var defs_a: Array = defs_v as Array if defs_v is Array else []
		var types: Array = []
		var names: Array = []
		for a in args_a:
			if typeof(a) == TYPE_DICTIONARY:
				types.append(int((a as Dictionary).get("type", 0)))
				names.append(String((a as Dictionary).get("name", "")))
			else:
				types.append(0)
				names.append("")
		info = {
			"found": true,
			"total": args_a.size(),
			"req": maxi(args_a.size() - defs_a.size(), 0),
			"types": types,
			"names": names,
		}
		break
	_method_meta_cache[ck] = info
	return info


func _has_prop(o: Object, pname: String) -> bool:
	if o == null or not is_instance_valid(o):
		return false
	var sid := _script_sid(o)
	if not _prop_meta_cache.has(sid):
		var pmap := {}
		for p in o.get_property_list():
			if typeof(p) == TYPE_DICTIONARY:
				pmap[String((p as Dictionary).get("name", ""))] = true
		_prop_meta_cache[sid] = pmap
	var m := _prop_meta_cache[sid] as Dictionary
	return m.has(pname)


func _set_prop_safe(o: Object, pname: String, val: Variant) -> bool:
	if not _has_prop(o, pname):
		return false
	o.set(pname, val)
	return true


func _squad_cmd_enum(sq: Object, is_attack: bool) -> int:
	var sid := _script_sid(sq)
	if not _const_cache.has(sid):
		var cdict := {}
		var sc: Variant = sq.get_script()
		if sc is Script and is_instance_valid(sc as Object):
			cdict = (sc as Script).get_script_constant_map()
		_const_cache[sid] = cdict
	var cm := _const_cache[sid] as Dictionary
	var cmd_dict_v: Variant = cm.get("Cmd", cm.get("Order", null))
	if cmd_dict_v is Dictionary:
		var cd := cmd_dict_v as Dictionary
		var keys := ["ATTACK", "ASSAULT", "ADVANCE", "ATTACK_MOVE"] if is_attack else ["MOVE", "RALLY", "HOLD", "DEFEND"]
		for k in keys:
			for ck in cd.keys():
				if String(ck).to_upper().contains(k):
					return int(cd[ck])
	return 1 if is_attack else 0


func _call_vec3_order(o: Object, mname: String, pos: Vector3, is_attack: bool) -> bool:
	var meta := _inspect_method(o, mname)
	if not bool(meta.get("found", false)):
		return false
	var req := int(meta.get("req", 0))
	var total := int(meta.get("total", 0))
	var types := meta.get("types", []) as Array
	if total <= 0 or (types[0] != TYPE_VECTOR3 and types[0] != TYPE_NIL):
		return false
	if req <= 1 and (total == 1 or req == 0 or (total >= 2 and types[1] != TYPE_BOOL and types[1] != TYPE_INT)):
		o.call(mname, pos)
		return true
	if total >= 2 and req <= 2:
		var t1 := int(types[1])
		if t1 == TYPE_BOOL:
			o.call(mname, pos, is_attack)
			return true
		if t1 == TYPE_INT:
			o.call(mname, pos, _squad_cmd_enum(o, is_attack))
			return true
		if req <= 1:
			o.call(mname, pos)
			return true
	return false


func _cmd_toggle_team() -> void:
	_cmd_team = (_cmd_team + 1) % _team_count()
	_refresh_cmd_bar()


func _cmd_set_pick(mode: String) -> void:
	_cmd_pick = mode
	if _root != null:
		_root.mouse_default_cursor_shape = Control.CURSOR_CROSS if mode != "" else Control.CURSOR_ARROW
	_refresh_cmd_bar()
	if _hint != null:
		_hint.text = _hint_text()


func _cmd_toggle_pick(mode: String) -> void:
	if _cmd_pick == mode:
		_cmd_set_pick("")
	else:
		_cmd_set_pick(mode)


func _cmd_attack_flag(idx: int) -> void:
	if idx < 0 or idx >= _points.size():
		return
	var p_d := _points[idx] as Dictionary
	var pos: Vector3 = p_d.get("pos", Vector3.ZERO)
	_cmd_set_pick("")
	_issue_mass_order(_cmd_team, "mass_attack", pos, "%s点总攻" % String(p_d.get("name", "")))


func _cmd_reinforce_sel() -> void:
	if _sel == null or not _ok(_sel) or not (_sel is Node3D):
		if _cmd_st_lbl != null:
			_cmd_note = "请先点选场上任一目标/单位"
			_cmd_note_until = _t + 1.6
			_cmd_st_lbl.text = _cmd_note
			_cmd_st_lbl.add_theme_color_override("font_color", C_WARN)
		return
	var pos := (_sel as Node3D).global_position
	var nm := _veh_name(_sel) if _veh.has(_sel) else _cname(_sel)
	_cmd_set_pick("")
	_issue_mass_order(_cmd_team, "mass_attack", pos, "合兵→%s" % nm.substr(0, 6))


func _release_command() -> void:
	_cmd_set_pick("")
	_cmd_active.clear()
	_refresh_cmd_bar()
	if _mini != null:
		_mini.queue_redraw()
	if _bub != null:
		_bub.queue_redraw()


func _issue_mass_order(team: int, mode: String, pos: Vector3, tag_lbl: String = "") -> void:
	var lbl := tag_lbl
	if lbl == "":
		lbl = "合兵强攻" if mode == "mass_attack" else "全军集结"
	_cmd_active = {
		"team": team,
		"mode": mode,
		"pos": pos,
		"until": _t + 22.0,
		"next_at": _t + 2.0,
		"sq_n": 0,
		"vh_n": 0,
		"label": lbl,
	}
	_apply_command_wave(true)
	_refresh_cmd_bar()
	if _mini != null:
		_mini.queue_redraw()
	if _bub != null:
		_bub.queue_redraw()


func _apply_command_wave(announce: bool) -> void:
	if _cmd_active.is_empty():
		return
	var team := int(_cmd_active.get("team", 0))
	var mode := String(_cmd_active.get("mode", "mass_attack"))
	var pos: Vector3 = _cmd_active.get("pos", Vector3.ZERO)
	var is_atk := (mode == "mass_attack")
	var sq_cnt := 0
	var vh_cnt := 0
	var speaker: Node = null
	var idx := 0
	# 排级协同：强攻先交给 CommandChain 分四班角色；已被接管的班不再逐班覆盖
	var chained := {}
	var ch: Variant = _chain()
	# 同一目标 15 秒内不再重复下排级命令：合兵攻点每 2.2s 重发会把各排反复打回 PREP
	var c_at := float(_cmd_active.get("chain_at", -99.0))
	var c_pos: Vector3 = _cmd_active.get("chain_pos", Vector3.ZERO)
	var c_same := c_pos != Vector3.ZERO and pos.distance_to(c_pos) < 10.0
	if is_atk and ch != null:
		var resend := not c_same or _t - c_at > 15.0
		if resend:
			_cmd_active["chain_at"] = _t
			_cmd_active["chain_pos"] = pos
		for pi_v in ch.platoon_ids(team):
			var pi := int(pi_v)
			if resend:
				ch.player_order(team, pi, pos)
			# 无论是否重发，chain 接管的班都必须标进 chained：
			# 否则节流窗口内 chained 为空，下面的逐班 order_move 会把整排拽到合兵点
			for sq2 in ch.platoon_squads(team, pi):
				if is_instance_valid(sq2):
					chained[(sq2 as Node).get_instance_id()] = true
	for sqd in _squads:
		if int(sqd.get("team", -1)) != team:
			continue
		var sq_v: Variant = sqd.get("node", null)
		if sq_v == null or not is_instance_valid(sq_v as Object):
			continue
		var sq := sq_v as Object
		if chained.has(sq.get_instance_id()):
			sq_cnt += 1
			continue
		var mem_arr: Array = sqd.get("members", [])
		var live_m := 0
		var sum_m := Vector3.ZERO
		for m in mem_arr:
			if _ok(m) and _is_live(m) and not _flag(m, "downed"):
				live_m += 1
				if m is Node3D:
					sum_m += (m as Node3D).global_position
				if speaker == null:
					speaker = m as Node
		if live_m <= 0:
			continue
		var cen := sum_m / float(live_m)
		if cen.distance_to(pos) < 14.0:
			sq_cnt += 1
			continue
		# 按环状散布目标点，避免多班扎堆吃一发炮弹
		var ang := float(idx) * 2.39996
		var rad := 4.5 + float(idx % 4) * 3.2
		var dst := pos + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		idx += 1
		var ok_call := _call_vec3_order(sq, "order_move", dst, is_atk)
		if not ok_call:
			ok_call = _call_vec3_order(sq, "order_move_by", dst, is_atk)
		_set_prop_safe(sq, "objective", dst)
		_set_prop_safe(sq, "cmd_at", dst)
		if is_atk:
			_set_prop_safe(sq, "cmd", _squad_cmd_enum(sq, true))
		if ok_call or _has_prop(sq, "objective"):
			sq_cnt += 1
		if announce:
			var ldr := _leader_of(sq as Node)
			if ldr != null and _ok(ldr) and _is_live(ldr) and String(_duty.get(ldr.get_instance_id(), "")) != "":
				speaker = ldr
	# 协同调度作战车辆（坦克 / 步战车 / 装甲车 / 技术皮卡）
	var vidx := 0
	for v in _veh:
		if not _ok(v) or not (v is Node3D):
			continue
		if _flag(v, "dressing") or _flag(v, "dead") or _num(v, "hp", 0.0) <= 0.0:
			continue
		if int(_num(v, "team", -1.0)) != team:
			continue
		var vk := _veh_kind_of(v)
		if vk == "truck" or vk == "digger" or vk == "car":
			continue
		var vp := (v as Node3D).global_position
		if vp.distance_to(pos) < 20.0:
			vh_cnt += 1
			continue
		var vang := float(vidx) * 2.1 + 0.6
		var vrad := 10.0 + float(vidx % 3) * 5.0
		var vdst := pos + Vector3(cos(vang) * vrad, 0.0, sin(vang) * vrad)
		vidx += 1
		if _call_vec3_order(v, "order_to", vdst, is_atk):
			vh_cnt += 1
	_cmd_active["sq_n"] = sq_cnt
	_cmd_active["vh_n"] = vh_cnt
	if announce and speaker != null:
		var msg := "全军压上，拿下那个点！" if is_atk else "各排靠拢，收队。"
		_say(speaker, msg, C_AMBER, 4, true)


func _tick_command() -> void:
	if not _cmd_active.is_empty():
		var until_t := float(_cmd_active.get("until", 0.0))
		if _t >= until_t:
			_cmd_active.clear()
		elif _t >= float(_cmd_active.get("next_at", 0.0)):
			_cmd_active["next_at"] = _t + 2.2
			_apply_command_wave(false)
	_refresh_cmd_bar()


func _refresh_cmd_bar() -> void:
	if _cmd_bar == null:
		return
	if _cmd_team_btn != null:
		var t_lbl := _team_label(_cmd_team)
		if _cmd_team_btn.text != t_lbl:
			_cmd_team_btn.text = t_lbl
		_style_chip_btn(_cmd_team_btn, true, _team_color(_cmd_team))
	if _cmd_atk_btn != null:
		_style_chip_btn(_cmd_atk_btn, _cmd_pick == "mass_attack")
	if _cmd_rally_btn != null:
		_style_chip_btn(_cmd_rally_btn, _cmd_pick == "rally")
	if _cmd_rel_btn != null:
		_style_chip_btn(_cmd_rel_btn, not _cmd_active.is_empty())
	for fi in _cmd_flag_btns.size():
		var fb := _cmd_flag_btns[fi] as Button
		if fb == null:
			continue
		if fi < _points.size():
			var pd := _points[fi] as Dictionary
			if not fb.visible:
				fb.visible = true
			var fl_lbl := "攻" + String(pd.get("name", String.chr(65 + fi))).right(1)
			if fb.text != fl_lbl:
				fb.text = fl_lbl
		elif fb.visible:
			fb.visible = false
	if _cmd_st_lbl != null:
		if _cmd_note_until > _t:
			_cmd_st_lbl.text = _cmd_note
			_cmd_st_lbl.add_theme_color_override("font_color", C_WARN)
		elif _cmd_pick != "":
			_cmd_st_lbl.text = "点击地面或小地图选点..."
			_cmd_st_lbl.add_theme_color_override("font_color", C_AMBER)
		elif not _cmd_active.is_empty():
			var rem := maxi(int(ceil(float(_cmd_active.get("until", 0.0)) - _t)), 0)
			_cmd_st_lbl.text = "%s %d班/%d车 (%ds)" % [
				String(_cmd_active.get("label", "合兵")),
				int(_cmd_active.get("sq_n", 0)),
				int(_cmd_active.get("vh_n", 0)),
				rem
			]
			_cmd_st_lbl.add_theme_color_override("font_color", C_AMBER)
		else:
			_cmd_st_lbl.text = "待命"
			_cmd_st_lbl.add_theme_color_override("font_color", C_DIM)


func _hint_text() -> String:
	if _cmd_pick != "":
		return "【合兵选点】左键点击 3D 地面或小地图下达总攻/集结坐标 · 右键 / Esc 取消"
	if _free_cam:
		var lock_s := "已锁定鼠标(V/Esc解锁)" if _fc_mouse_lock else "按住右键/中键旋转 · V锁定视角"
		return "【3D自由视角 · %.0fm/s】WASD 沿镜头飞行 · Q降/E升 · %s · 滚轮调速 · Shift加速 · Alt+C退出" % [_fc_speed, lock_s]
	if _native_unit_view_mode() == 1:
		return "【第一人称 %d°】Alt+滚轮 调视野 · Alt+中键 复位 · Alt+右键 防抖%s · V 切换 · Esc 退出" % [int(_fp_fov), "开" if _fp_steady else "关"]
	if _native_unit_view_mode() == 2:
		return "【第三人称过肩】按住右键/中键环绕 · 滚轮调距 · 单击右击回正 · 点击其他单位切换 · V切换/退出 · Esc退出"
	var t := "F7 隐藏 · F6 精简 · F8 对话" + ("" if _dlg_on else "（关）")
	if _perf_mode:
		t += " · [%s]" % (_perf_mon.status_chip() if _perf_mon != null else "性能模式")
	if not _sp_ext:
		t += " · =/- 倍速"
	t += " · F11 无人机" + ("开" if _drone_show else "关") + " · F5 性能 · F2 复位面板"
	t += " · F1 自由拖动" + ("开" if _free_drag else "关（Ctrl+拖）")
	if _marks:
		t += " · [班组标记]"
	if _outline_on:
		t += " · [阵营描边]"
	return t + " · Shift+右键 快捷指令环 · V 兵/车视角 · T 狙击瞄具 · Alt+C 3D自由视角 · Alt+J 老兵档案 · Alt+K 战报筛选 · Alt+L 世系图 · U 面板 · by " + MOD_AUTHOR


func _fit_left_now() -> void:
	if _root != null:
		_fit_left_height(_root.size)


func _fit_left_height(sz: Vector2) -> void:
	# 左栏限定最大高度并启用滚轮滚动，防止展开班组后向下溢出或压到 _ammo_wrap 底下被遮挡点不开
	if _left == null or not _left.visible or _left_scroll == null or _left_lbl == null:
		return
	var lx0 := _left.position.x
	var lx1 := lx0 + maxf(_left.size.x, COL_W)
	var max_bottom := sz.y - 82.0
	if _ammo_wrap != null and (_ammo_wrap as Control).visible:
		var aw := _ammo_wrap as Control
		var ax0 := aw.position.x
		var ax1 := ax0 + maxf(aw.size.x, COL_W)
		if ax0 < lx1 + 8.0 and ax1 + 8.0 > lx0 and aw.position.y > _left.position.y + 120.0:
			max_bottom = minf(max_bottom, aw.position.y - 6.0)
	if _detail_wrap != null and (_detail_wrap as Control).visible:
		var dwc := _detail_wrap as Control
		var dx0 := dwc.position.x
		var dx1 := dx0 + maxf(dwc.size.x, HC_W)
		if dx0 < lx1 + 6.0 and dx1 + 6.0 > lx0 and dwc.position.y > _left.position.y + 120.0:
			max_bottom = minf(max_bottom, dwc.position.y - 6.0)
	var avail_h := maxf(max_bottom - _left.position.y - 14.0, 120.0)
	var content_h := float(_left_lbl.get_content_height())
	if content_h <= 1.0:
		content_h = _left_lbl.get_combined_minimum_size().y
	var want_h := clampf(maxf(content_h + 2.0, 60.0), 60.0, avail_h)
	if absf(_left_scroll.custom_minimum_size.y - want_h) > 1.0:
		_left_scroll.custom_minimum_size = Vector2(COL_W - 18.0, want_h)
		_left.reset_size()


func _exit_tree() -> void:
	_clear_outlines()
	_clear_range_ring()
	_stop_native_unit_cam()
	_close_native_scope()
	_set_free_cam(false)
	if _free_cam_node != null and is_instance_valid(_free_cam_node):
		_free_cam_node.queue_free()
	_free_cam_node = null
	if not _sp_ext:
		_sp_reset()


# ------------------------------------------------------------------ 相机范围与镜头拖动

## Alt+C 玩家 3D 自由视角（避开 Steam F12 截屏）：沿镜头朝向 WASD 飞行、Q/E 升降、Shift 加速、右键/中键或 V 旋转视角
func _free_cam_tick(dt: float) -> void:
	if (_fc_mouse_lock or _fc_look_drag) and not DisplayServer.window_is_focused():
		_fc_look_drag = false
		_fc_look_btn = 0
		if _fc_mouse_lock:
			_set_fc_mouse_lock(false)
	if _fc_look_drag and _fc_look_btn != 0 and not Input.is_mouse_button_pressed(_fc_look_btn):
		_end_fc_look_drag()
	if _free_cam_node == null or not is_instance_valid(_free_cam_node) or not _free_cam_node.current:
		_set_free_cam(false)
		return
	var b := _free_cam_node.global_transform.basis
	var fwd := -b.z
	var right := b.x
	var mv := Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		mv += fwd
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		mv -= fwd
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		mv += right
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		mv -= right
	if Input.is_key_pressed(KEY_E):
		mv.y += 1.0
	if Input.is_key_pressed(KEY_Q):
		mv.y -= 1.0
	if mv.length_squared() < 0.0001:
		return
	var spd := _fc_speed
	if Input.is_key_pressed(KEY_SHIFT):
		spd *= 2.6
	var npos := _free_cam_node.global_position + mv.normalized() * spd * dt
	var wb := _world_bounds()
	npos.x = clampf(npos.x, wb.position.x - 160.0, wb.end.x + 160.0)
	npos.z = clampf(npos.z, wb.position.y - 160.0, wb.end.y + 160.0)
	npos.y = clampf(npos.y, -8.0, 360.0)
	if npos.y < 32.0:
		var w3_fc := _free_cam_node.get_world_3d()
		var sp_fc: PhysicsDirectSpaceState3D = w3_fc.direct_space_state if w3_fc != null else null
		if sp_fc != null:
			var q_fc := PhysicsRayQueryParameters3D.create(
				Vector3(npos.x, maxf(npos.y + 6.0, 24.0), npos.z),
				Vector3(npos.x, npos.y - 12.0, npos.z)
			)
			q_fc.collide_with_areas = false
			var hit_fc := sp_fc.intersect_ray(q_fc)
			if not hit_fc.is_empty():
				var hp_fc: Variant = hit_fc.get("position", null)
				if hp_fc is Vector3:
					npos.y = maxf(npos.y, (hp_fc as Vector3).y + 0.55)
	_free_cam_node.global_position = npos
	_cam_target = Vector3(npos.x, 0.0, npos.z)


func _toggle_free_cam() -> void:
	_set_free_cam(not _free_cam)


func _set_free_cam(on: bool) -> void:
	if on == _free_cam:
		return
	if on:
		if _game == null or not is_instance_valid(_game):
			return
		_stop_native_unit_cam()
		_close_native_scope()
		var vc: Variant = _game.get("camera")
		if not (vc is Camera3D) or not is_instance_valid(vc as Object):
			return
		_van_cam = vc as Camera3D
		_map_drag = false
		_cam_pull = false
		_cam_hold = -1.0
		if _free_cam_node == null or not is_instance_valid(_free_cam_node):
			_free_cam_node = Camera3D.new()
			_free_cam_node.name = "SpecFreeCam3D"
			_game.add_child(_free_cam_node)
		_free_cam_node.fov = _van_cam.fov
		_free_cam_node.near = _van_cam.near
		_free_cam_node.far = clampf(_van_cam.far, 600.0, 1200.0)
		_free_cam_node.cull_mask = _van_cam.cull_mask
		_free_cam_node.environment = _van_cam.environment
		_free_cam_node.attributes = _van_cam.attributes
		_free_cam_node.global_transform = _van_cam.global_transform
		var eu := _free_cam_node.global_transform.basis.get_euler(EULER_ORDER_YXZ)
		_fc_yaw = eu.y
		_fc_pitch = clampf(eu.x, deg_to_rad(-86.0), deg_to_rad(86.0))
		_free_cam_node.global_transform.basis = Basis.from_euler(Vector3(_fc_pitch, _fc_yaw, 0.0), EULER_ORDER_YXZ)
		_free_cam_node.make_current()
		if _cam_follow != null and is_instance_valid(_cam_follow) and _cam_follow is Node3D:
			_fc_follow_prev = (_cam_follow as Node3D).global_position
		_free_cam = true
	else:
		_fc_look_drag = false
		_fc_look_btn = 0
		_fc_mouse_lock = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var sync_gp := Vector3.INF
		if _free_cam_node != null and is_instance_valid(_free_cam_node) and _free_cam_node.current:
			sync_gp = _cam_ground()
			_free_cam_node.current = false
		_free_cam = false
		if _van_cam != null and is_instance_valid(_van_cam):
			_van_cam.make_current()
			if sync_gp != Vector3.INF:
				var wb := _world_bounds()
				_cam_target = Vector3(clampf(sync_gp.x, wb.position.x, wb.end.x), 0.0, clampf(sync_gp.z, wb.position.y, wb.end.y))
				_cam_probe()
				_pull_camera()
				_cam_push_focus(_cam_target.x, _cam_target.z)
	_render_top()
	_refresh_pane_menu()
	if _hint != null:
		_hint.text = _hint_text()


func _fc_apply_look(rel: Vector2) -> void:
	if _free_cam_node == null or not is_instance_valid(_free_cam_node):
		return
	var sens := 0.0028
	_fc_yaw -= rel.x * sens
	_fc_pitch = clampf(_fc_pitch - rel.y * sens, deg_to_rad(-86.0), deg_to_rad(86.0))
	_free_cam_node.global_transform.basis = Basis.from_euler(Vector3(_fc_pitch, _fc_yaw, 0.0), EULER_ORDER_YXZ)


func _fc_step_speed(mul: float) -> void:
	_fc_speed = clampf(_fc_speed * mul, 4.0, 240.0)
	if _hint != null:
		_hint.text = _hint_text()


func _end_fc_look_drag() -> void:
	_fc_look_drag = false
	_fc_look_btn = 0
	if not _fc_mouse_lock and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _set_fc_mouse_lock(on: bool) -> void:
	_fc_mouse_lock = on and _free_cam
	if _fc_mouse_lock:
		_fc_look_drag = false
		_fc_look_btn = 0
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _hint != null:
		_hint.text = _hint_text()


func _fc_focus_point(wp: Vector3, back: float = 16.0, lift: float = 9.0) -> void:
	if _free_cam_node == null or not is_instance_valid(_free_cam_node):
		return
	var flat_fwd := -_free_cam_node.global_transform.basis.z
	flat_fwd.y = 0.0
	if flat_fwd.length_squared() < 0.01:
		flat_fwd = Vector3(0.0, 0.0, -1.0)
	else:
		flat_fwd = flat_fwd.normalized()
	var desired_fc := wp - flat_fwd * back + Vector3(0.0, lift, 0.0)
	var excl_fc: Array[RID] = []
	if _sel != null and is_instance_valid(_sel) and _sel is CollisionObject3D:
		excl_fc.append((_sel as CollisionObject3D).get_rid())
	desired_fc = _safe_cam_around_point(_free_cam_node.get_world_3d(), wp, desired_fc, true, excl_fc)
	_free_cam_node.global_position = desired_fc
	_free_cam_node.look_at(wp + Vector3(0.0, 1.0, 0.0), Vector3.UP)
	var eu := _free_cam_node.global_transform.basis.get_euler(EULER_ORDER_YXZ)
	_fc_yaw = eu.y
	_fc_pitch = clampf(eu.x, deg_to_rad(-86.0), deg_to_rad(86.0))
	_free_cam_node.global_transform.basis = Basis.from_euler(Vector3(_fc_pitch, _fc_yaw, 0.0), EULER_ORDER_YXZ)


## 计算防穿墙、防钻地的安全跟随相机坐标
func _safe_follow_cam_pos(target: Node3D, desired_pos: Vector3, check_wall: bool = true) -> Vector3:
	var excl: Array[RID] = []
	if target is CollisionObject3D:
		excl.append((target as CollisionObject3D).get_rid())
	return _safe_cam_around_point(target.get_world_3d(), target.global_position, desired_pos, check_wall, excl)


func _safe_cam_around_point(w3: World3D, anchor_pos: Vector3, desired_pos: Vector3, check_wall: bool, excl: Array[RID]) -> Vector3:
	var out_pos := desired_pos
	var space: PhysicsDirectSpaceState3D = w3.direct_space_state if w3 != null else null
	if space == null:
		out_pos.y = maxf(out_pos.y, anchor_pos.y + CAM_MIN_GROUND_H)
		return out_pos

	# 1. 锚点取胸口/头顶（抬高 1.4m，即使倒地/阵亡也在地面之上）
	var pivot := anchor_pos + Vector3(0.0, 1.4, 0.0)

	# 2. 防穿墙/穿地板：从锚点向期望相机位打射线，撞到建筑/地形就拉回
	if check_wall and pivot.distance_squared_to(out_pos) > 0.04:
		var q_wall := PhysicsRayQueryParameters3D.create(pivot, out_pos)
		q_wall.collide_with_areas = false
		if not excl.is_empty():
			q_wall.exclude = excl
		var hit_wall := space.intersect_ray(q_wall)
		if not hit_wall.is_empty():
			var hpos := Vector3(hit_wall["position"])
			var dir := pivot - out_pos
			if dir.length() > 0.01:
				out_pos = hpos + dir.normalized() * CAM_WALL_MARGIN

	# 3. 防钻地：在最终相机位置上方往下采地面高度，强制钳制最低高度
	var ray_top_y := maxf(out_pos.y + 1.5, anchor_pos.y + 2.0)
	var q_gnd := PhysicsRayQueryParameters3D.create(
		Vector3(out_pos.x, ray_top_y, out_pos.z),
		Vector3(out_pos.x, minf(out_pos.y, anchor_pos.y) - 10.0, out_pos.z)
	)
	q_gnd.collide_with_areas = false
	if not excl.is_empty():
		q_gnd.exclude = excl
	var hit_gnd := space.intersect_ray(q_gnd)
	if not hit_gnd.is_empty():
		var min_y := Vector3(hit_gnd["position"]).y + CAM_MIN_GROUND_H
		if out_pos.y < min_y:
			out_pos.y = min_y
	else:
		out_pos.y = maxf(out_pos.y, anchor_pos.y + CAM_MIN_GROUND_H)
	return out_pos


func _cam_ground() -> Vector3:
	var cam := _camera()
	if cam == null:
		return Vector3.ZERO
	var fwd := -cam.global_transform.basis.z
	if absf(fwd.y) < 0.06:
		return cam.global_position
	var t := -cam.global_position.y / fwd.y
	if t <= 0.0:
		return cam.global_position
	return cam.global_position + fwd * t


func _in_map_rect(p: Vector2, sz: Vector2) -> bool:
	# 矩形地图：可点区域就是地图矩形本身（与原版雷达一致），四边 14px 留白不响应
	var m := 14.0
	return p.x >= m and p.y >= m and p.x <= sz.x - m and p.y <= sz.y - m


func _on_mini_exit() -> void:
	if _mini_hover_txt != "":
		_mini_hover_txt = ""
		if _mini != null:
			_mini.queue_redraw()



func _team_tag_zh(tm: int) -> String:
	if tm >= 0 and tm <= 2:
		return _team_label(tm)
	return ""


func _mini_hover_update(pos: Vector2, c: Control) -> void:
	var sz := c.size
	if sz.x <= 28.0 or sz.y <= 28.0 or not _in_map_rect(pos, sz):
		_on_mini_exit()
		return
	var frame := Rect2(14.0, 14.0, sz.x - 28.0, sz.y - 28.0)
	var wb := _map_bounds()
	var txt := ""
	var bd := 11.0
	for p in _points:
		var sp := _to_map(p["pos"], frame, wb)
		var d := sp.distance_to(pos)
		if d < bd:
			bd = d
			txt = "%s点" % String(p["name"]).right(1)
	if _show_post:
		for fb in _st_fob:
			var fp := _to_map(fb["p"], frame, wb)
			var df := fp.distance_to(pos)
			if df < bd:
				bd = df
				var ftm_s := _team_tag_zh(int(fb.get("t", -1)))
				var f_tag := String(fb.get("label", "FOB基地"))
				txt = ("%s %s" % [ftm_s, f_tag]).strip_edges()
				if bool(fb.get("c", false)):
					txt += " (争夺中)"
		for op in _st_post:
			var op_p := _to_map(op["p"], frame, wb)
			var dop := op_p.distance_to(pos)
			if dop < bd:
				bd = dop
				var otm_s := _team_tag_zh(int(op.get("t", -1)))
				txt = ("%s %s" % [otm_s, String(op.get("label", "前哨"))]).strip_edges()
				if bool(op.get("x", false)):
					txt += " (被毁)"
				elif bool(op.get("c", false)):
					txt += " (争夺中)"
		for fa in _st_fac:
			var fap := _to_map(fa["p"], frame, wb)
			var dfa := fap.distance_to(pos)
			if dfa < bd:
				bd = dfa
				var fatm := _team_tag_zh(int(fa.get("t", -1)))
				txt = ("%s %s" % [fatm, String(fa.get("label", "设施"))]).strip_edges()
	if _show_supply:
		for cv in _st_convoy:
			var cvp := _to_map(cv["p"], frame, wb)
			var dcv := cvp.distance_to(pos)
			if dcv < bd:
				bd = dcv
				var cvtm := _team_tag_zh(int(cv.get("t", -1)))
				txt = ("%s %s" % [cvtm, String(cv.get("label", "补给车"))]).strip_edges()
	for v in _veh:
		if not _ok(v) or not (v is Node3D) or _flag(v, "dressing"):
			continue
		var vp := _to_map((v as Node3D).global_position, frame, wb)
		var d2 := vp.distance_to(pos)
		if d2 < bd:
			bd = d2
			txt = _veh_name(v)
	for u in _all_units():
		if not _ok(u) or not (u is Node3D):
			continue
		var uk: int = u.get_instance_id()
		if not bool(_live_c.get(uk, true)):
			continue
		var up := _to_map((u as Node3D).global_position, frame, wb)
		var d3 := up.distance_to(pos)
		if d3 < bd:
			bd = d3
			var dt_h := String(_duty.get(uk, ""))
			if dt_h == "连长" or dt_h == "排长":
				txt = "%s (%s·%s)" % [_cname(u), dt_h, _role_of(u)]
			else:
				txt = "%s (%s)" % [_cname(u), _role_of(u)]
	if txt != _mini_hover_txt:
		_mini_hover_txt = txt
		c.queue_redraw()



func _draw_cp_mark(c: Control, sp: Vector2, col: Color, safe: bool, is_co: bool) -> void:
	var edge: Color = C_OK if safe else C_BAD
	var r := 6.5 if is_co else 4.6
	c.draw_circle(sp, r + 2.0, Color(0.0, 0.0, 0.0, 0.5))
	if is_co:
		var pts := PackedVector2Array([
			sp + Vector2(0.0, -r), sp + Vector2(r, 0.0),
			sp + Vector2(0.0, r), sp + Vector2(-r, 0.0)])
		c.draw_colored_polygon(pts, col)
		c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), edge, 1.5)
	else:
		c.draw_circle(sp, r, col)
		c.draw_arc(sp, r, 0.0, TAU, 18, edge, 1.5)


func _minimap_input(c: Control, ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if _orders_mod != null and bool(_orders_mod.call("is_picking")) and mb.pressed:
			if mb.button_index == MOUSE_BUTTON_RIGHT:
				_orders_mod.call("cancel_pick")
				c.accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if _in_map_rect(mb.position, c.size):
					var frame_o := Rect2(14.0, 14.0, c.size.x - 28.0, c.size.y - 28.0)
					var wb_o := _map_bounds()
					var wpt_o := _map_to_world(mb.position, frame_o, wb_o)
					_orders_mod.call("handle_pick_world", wpt_o)
					c.accept_event()
					return
		if _cmd_pick != "" and mb.pressed:
			if mb.button_index == MOUSE_BUTTON_RIGHT:
				_cmd_set_pick("")
				c.accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if _in_map_rect(mb.position, c.size):
					var frame := Rect2(14.0, 14.0, c.size.x - 28.0, c.size.y - 28.0)
					var wb := _map_bounds()
					var wpt := _map_to_world(mb.position, frame, wb)
					var pm2 := _cmd_pick
					_cmd_set_pick("")
					_issue_mass_order(_cmd_team, pm2, wpt)
					c.accept_event()
					return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and _orders_mod != null and bool(_orders_mod.call("radial_visible")):
				_orders_mod.call("close_radial")
			if mb.pressed and not _in_map_rect(mb.position, c.size):
				return
			_map_drag = mb.pressed
			if mb.pressed:
				_cam_drag_to(mb.position, c)
			else:
				_cam_pull = false
			c.accept_event()
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			# 右键优先识别据点（16px 内直接弹快捷指令环），其余再点选单位/载具或空白处弹指令环
			if not _in_map_rect(mb.position, c.size):
				return
			var frame_s := Rect2(14.0, 14.0, c.size.x - 28.0, c.size.y - 28.0)
			var wb_s := _map_bounds()
			if _orders_mod != null and bool(_orders_mod.call("can_issue_orders")):
				if mb.shift_pressed:
					var wpt_s := _map_to_world(mb.position, frame_s, wb_s)
					_orders_mod.call("show_radial", c.global_position + mb.position, wpt_s)
					c.accept_event()
					return
				for pt_v in _points:
					if pt_v is Dictionary:
						var pp_v: Variant = (pt_v as Dictionary).get("pos")
						if pp_v is Vector3:
							var sp_pt := _to_map(pp_v as Vector3, frame_s, wb_s)
							if sp_pt.distance_to(mb.position) <= 16.0:
								_orders_mod.call("show_radial", c.global_position + mb.position, pp_v as Vector3, "%s点" % String((pt_v as Dictionary).get("name", "")))
								c.accept_event()
								return
			_minimap_pick(mb.position, c)
			c.accept_event()
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if _map_drag:
			_cam_drag_to(mm.position, c)
			c.accept_event()
		elif _t >= _hover_at:
			_hover_at = _t + 0.04
			_mini_hover_update(mm.position, c)


func _minimap_pick(pos: Vector2, c: Control) -> void:
	var sz := c.size
	if sz.x <= 28.0 or sz.y <= 28.0:
		return
	if not _in_map_rect(pos, sz):
		return
	var frame := Rect2(14.0, 14.0, sz.x - 28.0, sz.y - 28.0)
	var wb := _map_bounds()
	var best: Node = null
	var bd := 18.0
	var cand: Array = []
	cand.append_array(_all_units())
	cand.append_array(_veh)
	for u in cand:
		if not _ok(u) or not (u is Node3D):
			continue
		var is_v_pick := _veh_set.has(u)
		if is_v_pick and _flag(u, "dressing"):
			continue
		var sp := _to_map((u as Node3D).global_position, frame, wb)
		var d := sp.distance_to(pos)
		if is_v_pick:
			d *= 0.85
			if _flag(u, "dead") or _num(u, "hp", 1.0) <= 0.0:
				d += 10.0
		elif not _is_live(u):
			d += 10.0
		if d < bd:
			bd = d
			best = u
	if best == null:
		if _orders_mod != null and bool(_orders_mod.call("can_issue_orders")):
			var wpt_r := _map_to_world(pos, frame, wb)
			_orders_mod.call("show_radial", c.global_position + pos, wpt_r)
		else:
			_clear_sel(false)
		return
	_select_unit(best)


func _cam_drag_to(pos: Vector2, c: Control) -> void:
	if _game == null or _camera() == null:
		return
	if _native_scope_active():
		_close_native_scope()
	if _native_unit_view_mode() != 0:
		_stop_native_unit_cam()
		_render_detail()
		_render_top()
	if _cam_follow != null:
		_cam_follow = null
		_render_detail()
	var sz := c.size
	var frame := Rect2(14.0, 14.0, sz.x - 28.0, sz.y - 28.0)
	_cam_target = _map_to_world(pos, frame, _map_bounds())
	if _free_cam:
		_fc_focus_point(_cam_target, 20.0, 16.0)
		return
	_cam_pull = true
	_cam_hold = _t + 0.12
	_cam_probe()
	_pull_camera()
	_cam_push_focus(_cam_target.x, _cam_target.z)


func _cam_probe() -> void:
	if _cam_probed:
		return
	_cam_probed = true
	_cam_look_arg = 0
	_cam_pivot = null
	if _game != null and is_instance_valid(_game):
		for md in _game.get_method_list():
			if String(md.get("name", "")) == "look_at_ground":
				var ar: Variant = md.get("args", [])
				if ar is Array and (ar as Array).size() == 1:
					var tp := int((ar as Array)[0].get("type", 0))
					if tp == TYPE_VECTOR3:
						_cam_look_arg = 3
					elif tp == TYPE_VECTOR2:
						_cam_look_arg = 2
				break
		var pv: Variant = _game.get("_cam_pivot")
		if pv is Node3D and is_instance_valid(pv as Object):
			_cam_pivot = pv as Node3D
	var gp := _cam_ground()
	var objs: Array = []
	if _game != null and is_instance_valid(_game):
		objs.append(_game)
	var cam := _camera()
	if cam != null:
		objs.append(cam)
	var hits: Array = []
	# 名字必须是"像焦点"的，且不能是旋转/缩放/位置这类也会返回 Vector3 的字段
	var want_kw := ["focus", "target", "pivot", "center", "centre", "pan_", "anchor", "track", "look_at", "aim_at", "viewpoint"]
	var skip_kw := ["rotation", "degrees", "scale", "position", "transform", "blast", "zoom", "size", "offset", "normal"]
	for o in objs:
		for pr in o.get_property_list():
			var nm := String(pr.get("name", ""))
			if nm == "" or nm.begins_with("_"):
				continue
			var low := nm.to_lower()
			var ok := false
			for w in want_kw:
				if low.contains(w):
					ok = true
					break
			if not ok:
				continue
			for sk in skip_kw:
				if low.contains(sk):
					ok = false
					break
			if not ok:
				continue
			var v: Variant = o.get(nm)
			if typeof(v) != TYPE_VECTOR3:
				continue
			var vv: Vector3 = v
			var dx := vv.x - gp.x
			var dz := vv.z - gp.z
			if sqrt(dx * dx + dz * dz) < 40.0:
				hits.append([o, nm])
	_cam_keys = hits


func _cam_push_focus(x: float, z: float) -> void:
	if _game != null and is_instance_valid(_game) and _cam_look_arg != 0:
		if _cam_look_arg == 3:
			_game.call("look_at_ground", Vector3(x, 0.0, z))
			return
		if _cam_look_arg == 2:
			_game.call("look_at_ground", Vector2(x, z))
			return
	if _cam_pivot != null and is_instance_valid(_cam_pivot):
		_cam_pivot.global_position = Vector3(x, _cam_pivot.global_position.y, z)
	for h in _cam_keys:
		var o: Object = h[0]
		var k := String(h[1])
		if o == null or not is_instance_valid(o):
			continue
		var cur: Variant = o.get(k)
		var cy := 0.0
		if typeof(cur) == TYPE_VECTOR3:
			cy = (cur as Vector3).y
		o.set(k, Vector3(x, cy, z))


func _pull_camera() -> void:
	var cam := _camera()
	if cam == null:
		return
	var gp := _cam_ground()
	# 防止拖出地图后画面全空：先把地面点夹回边界
	var wb0 := _world_bounds()
	var cx0 := clampf(gp.x, wb0.position.x, wb0.end.x)
	var cz0 := clampf(gp.z, wb0.position.y, wb0.end.y)
	if absf(cx0 - gp.x) > 0.5 or absf(cz0 - gp.z) > 0.5:
		cam.global_position += Vector3(cx0 - gp.x, 0.0, cz0 - gp.z)
		gp = _cam_ground()
	var dx := _cam_target.x - gp.x
	var dz := _cam_target.z - gp.z
	if absf(dx) >= 0.01 or absf(dz) >= 0.01:
		cam.global_position += Vector3(dx, 0.0, dz)
	if _cam_follow != null and is_instance_valid(_cam_follow) and _cam_follow is Node3D:
		var fn := _cam_follow as Node3D
		var fpos := cam.global_position
		var f_dead := (not _is_live(_cam_follow)) or _num(_cam_follow, "hp", 1.0) <= 0.0
		if f_dead:
			fpos.y = maxf(fpos.y, fn.global_position.y + 4.5)
		var low_angle := (fpos.y - fn.global_position.y) < 12.0
		cam.global_position = _safe_follow_cam_pos(fn, fpos, low_angle)



func _toggle_native() -> void:
	# F9：导出运行时脚本源码 + 脚本自定义 API（原 pck 整体加密，静态读不到）
	var base := OS.get_executable_path().get_base_dir()
	var dir := base.path_join("spec_scripts")
	DirAccess.make_dir_recursive_absolute(dir)
	_dump_n = 0
	_dump_empty = 0
	_dump_seen.clear()
	var api := FileAccess.open(base.path_join("spec_api.txt"), FileAccess.WRITE)
	if api != null:
		api.store_line("=== DEFILADE SCRIPT API DUMP ===")
	_walk_script(get_tree().root, dir, api)
	if api != null:
		api.close()
	print("%s script dump: %d written, %d empty -> spec_scripts/" % [TAG, _dump_n, _dump_empty])


func _walk_script(n: Node, dir: String, api: FileAccess) -> void:
	if n == null or not is_instance_valid(n):
		return
	var sc: Variant = n.get_script()
	if sc is GDScript:
		var gs := sc as GDScript
		var rp := String(gs.resource_path)
		if rp != "" and not _dump_seen.has(rp):
			_dump_seen[rp] = true
			var src := String(gs.source_code)
			if src.strip_edges() == "":
				_dump_empty += 1
			else:
				var nm := rp.replace("res://", "").replace("/", "__")
				if not nm.ends_with(".gd"):
					nm += ".gd"
				var f := FileAccess.open(dir.path_join(nm), FileAccess.WRITE)
				if f != null:
					f.store_string(src)
					f.close()
					_dump_n += 1
			if api != null:
				api.store_line("")
				api.store_line("=== %s  [%s]" % [rp, n.get_class()])
				var ms := PackedStringArray()
				for m in gs.get_script_method_list():
					ms.append(String(m.get("name", "")))
				api.store_line("methods: " + ", ".join(ms))
				var ps := PackedStringArray()
				for pr in gs.get_script_property_list():
					ps.append(String(pr.get("name", "")))
				api.store_line("props: " + ", ".join(ps))
				var ss := PackedStringArray()
				for sg in gs.get_script_signal_list():
					ss.append(String(sg.get("name", "")))
				api.store_line("signals: " + ", ".join(ss))
	for c in n.get_children():
		_walk_script(c, dir, api)


# ------------------------------------------------------------------ 自检

func _selfcheck() -> void:
	var dir := OS.get_executable_path().get_base_dir()
	var f := FileAccess.open(dir.path_join("spec_hud.txt"), FileAccess.WRITE)
	if f == null:
		return
	var all := _all_units()
	f.store_line("=== DEFILADE SPECTATOR HUD v4.1 SELFCHECK ===")
	f.store_line("soldiers blue=%d red=%d vehicles=%d feed=%d vp=(%.0f,%.0f)" % [
		_blue.size(), _red.size(), _veh.size(), _feed_rows.size(),
		_root.size.x if _root != null else 0.0, _root.size.y if _root != null else 0.0
	])
	var pinfo := PackedStringArray()
	for pk in ["top", "left", "mini", "rank", "rescue", "feed", "radio", "orders"]:
		var pv: Variant = _pane_nodes.get(pk, null)
		if pv is Control and is_instance_valid(pv as Object):
			var pc := pv as Control
			pinfo.append("%s:%s@(%.0f,%.0f)[%.0fx%.0f]" % [
				pk, "1" if pc.visible else "0", pc.position.x, pc.position.y, pc.size.x, pc.size.y
			])
	f.store_line("panes " + " ".join(pinfo))
	# 引擎级瓶颈定位：draws 高 = GPU/填充率，proc/phys 高 = CPU/物理
	f.store_line("fps=%d  proc=%.1fms  phys=%.1fms  draws=%d  nodes=%d  perf_mode=%s" % [
		int(Performance.get_monitor(Performance.TIME_FPS)),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		str(_perf_mode)
	])
	f.store_line("")
	f.store_line("--- SAMPLE ---")
	var i := 0
	for u in all:
		if i >= 10:
			break
		i += 1
		f.store_line("%s | trade=%s role=%s downs=%s hulls=%s wounded=%s revives=%s grade=%s xp=%s mind=%.1f hp=%s limp=%s crawlb=%s downc=%s ammo=%s shotkind=%s myk=%s" % [
			String(u.name), _rec_s(u, "trade"), _rec_s(u, "role"),
			str(_rec(u, "downs", -1.0)), str(_rec(u, "hulls", -1.0)),
			str(_rec(u, "wounded", -1.0)), str(_rec(u, "revives", -1.0)),
			str(_rec(u, "grade", -1.0)), str(_rec(u, "xp", -1.0)),
			_mind(u), str(u.get("hp")), str(u.get("limp_leg")), str(u.get("crawl_bad_leg")),
			str(u.get("down_count")), str(u.get("ammo")), str(u.get("last_shot_kind")),
			str(_my_kills.get(String(u.name), 0))
		])
	f.store_line("")
	f.store_line("--- BEHAVIOR (原生动作字段真值) ---")
	var bi := 0
	for u in all:
		if bi >= 8:
			break
		bi += 1
		f.store_line("%s posture=%s fire_rule=%s reload=%s jam=%s nade=%s rpg=%s plant=%s drag=%s fired_ms=%s" % [
			String(u.name), str(u.get("posture")), str(u.get("fire_rule")),
			str(u.get("reloading")), str(u.get("jam_state")), str(u.get("grenades")),
			str(u.get("firing_rpg")), str(u.get("plant_on")), str(u.get("being_dragged")),
			str(u.get("fired_ms"))
		])
	f.store_line("")
	f.store_line("--- BLOOD OBJ ---")
	if all.size() > 0:
		var bl: Variant = all[0].get("blood")
		f.store_line("type=%s" % type_string(typeof(bl)))
		if bl != null and is_instance_valid(bl as Object):
			var bn := PackedStringArray()
			for p in (bl as Object).get_property_list():
				bn.append(str(p.get("name", "")))
			f.store_line("  " + ", ".join(bn))
	f.store_line("")
	f.store_line("--- FEED ---")
	for r in _feed_rows:
		f.store_line("%s -> %s (%s)" % [String(r.get("k", "?")), String(r.get("v", "?")), String(r.get("w", ""))])
	f.store_line("")
	f.store_line("score=%s round=%s points=%d bounds=%s" % [
		str(_game.get("score")), str(_game.get("round_no")), _points.size(), str(_world_bounds())
	])
	# 兜底自检：无据点模式下 tickets 应为空，front 应有方位/间距；两项都空就是真没数据
	f.store_line("fallback tickets=%s intent=%s front=%s" % [
		str(_tickets()), _intent_of(), _front_line()
	])
	f.store_line("squads=%d vmax=%s" % [_squads.size(), str(_vmax)])
	f.store_line("panels rank=%s rescue=%s feed=%s" % [
		str(_rank.size), str(_rescue.size), str(_feed.size)
	])
	# 弹药条自检：空的话先看这里——units=0 说明班组没取到（键名/选择问题），
	# units>0 但 ammo 全 0 才是原生字段没值
	# 固定自检项（长期约定）：ammo_units / ammo_map（_ammo_map 命中率）/ ammo_detail / spare（_spare_of）
	var au := _ammo_units()
	var av: Array = []
	var sv: Array = []
	for a in au:
		av.append(int(_ammo_of(a)))
		sv.append(int(_spare_of(a)))
	f.store_line("ammo_units=%d ammo=%s spare=%s" % [au.size(), str(av), str(sv)])
	# 弹药条自检固定项：_ammo_map 的命中率 + _spare_of 的逐人取值
	var st_am: Dictionary = _ammo_map_stat
	f.store_line("ammo_map members=%d hit=%d miss=%d src=%s" % [
		int(st_am.get("n", 0)), int(st_am.get("hit", 0)),
		int(st_am.get("miss", 0)), String(st_am.get("src", "?"))])
	var adet: Array = []
	for ai in mini(au.size(), 6):
		var au0: Node = au[ai]
		adet.append("%s node=%s rec=%s map=%d" % [
			String(au0.name), str(au0.get("ammo")),
			str(_rec(au0, "ammo", -1.0)), int(_ammo_of(au0))])
	f.store_line("ammo_detail=" + str(adet))
	# UI 文本自检：铭牌风格标签 / 胜利点前缀都在这两行里
	if _top_lbl != null:
		f.store_line("top=" + String(_top_lbl.text).substr(0, 180))
	# 用缓存的全量 BBCode 比对，label 文本被裁剪时也能看出队伍块在不在
	f.store_line("left=" + _left_bb_prev.substr(0, 420))
	# 左栏队伍块是否真的拼出来了（单独调一次，排除渲染时序影响）
	f.store_line("left_block=" + _team_block("蓝方", C_BLUE, _blue).substr(0, 260))
	f.store_line("")
	f.store_line("--- PERF ---")
	var avg_us := _perf_tick_us / float(maxi(_perf_n, 1))
	f.store_line("map world=%s  view=%d  fp_fov=%.1f  steady=%s" % [str(_draw_bounds), _native_unit_view_mode(), _fp_fov, str(_fp_steady)])
	f.store_line("tick avg=%.2f ms  max=%.2f ms  samples=%d  units=%d" % [
		avg_us / 1000.0, _perf_tick_max / 1000.0, _perf_n, _blue.size() + _red.size() + _green.size()
	])
	if _perf_mon != null:
		_perf_mon.write_report(f, Vector4i(_blue.size(), _red.size(), _green.size(), _veh.size()))
	f.store_line("map avg=%.3f ms max=%.3f ms paints=%d strategic peak=%.3f ms" % [
		float(_map_us) / (1000.0 * maxi(1, _map_count)), _map_max_us / 1000.0, _map_count, _strat_max_us / 1000.0])
	_map_us = 0
	_map_count = 0
	_map_max_us = 0
	_strat_max_us = 0
	_perf_tick_us = 0.0
	_perf_tick_max = 0.0
	_perf_n = 0
	f.store_line("--- BUBBLES ---")
	f.store_line("count=%d / %d  avg_life=%.1f" % [_bubbles.size(), BUBBLE_MAX, _avg_life()])
	for bb in _bubbles:
		f.store_line("  prio=%d life=%.1f/%.1f %s: %s" % [
			int(bb.get("prio", 1)), float(bb.get("life", 0.0)), float(bb.get("total", 0.0)),
			String(bb.get("who", "")), String(bb.get("text", "")).substr(0, 22)
		])
	f.store_line("")
	f.store_line("--- SQUADS ---")
	for sqi in _squads:
		var sn: Variant = sqi.get("node", null)
		var scoh := -1.0
		var sldr := "-"
		if sn != null and is_instance_valid(sn as Object):
			scoh = _cohesion_of(sn as Node)
			var sl := _leader_of(sn as Node)
			if sl != null and _ok(sl):
				sldr = _cname(sl)
		f.store_line("team=%d cs=%d men=%d coh=%.1f leader=%s" % [
			int(sqi["team"]), int(sqi["cs"]), (sqi["members"] as Array).size(), scoh, sldr])
	f.store_line("")
	f.store_line("--- NATIVE SPEECH ---")
	_van_scan()
	f.store_line("say=%s speech_bubbles=%s" % [_van_state, str(_game.get("speech_bubbles"))])
	for a in _van_sig:
		f.store_line("  arg %s : %s" % [String(a.get("name", "")), type_string(int(a.get("type", 0)))])
	f.store_line("bubble_nodes=%d" % _walk_bubble(get_tree().root, 0).size())
	f.store_line("")
	f.store_line("--- DIALOGUE ---")
	if _dlg != null:
		f.store_line("enabled=%s" % str(_dlg_on))
		f.store_line("pools=%s" % str(_dlg.stats()))
		if all.size() > 0:
			f.store_line("profile0=%s" % str(_dlg.profile_of(all[0])))
	else:
		f.store_line("manager=null")
	f.close()
	print("%s selfcheck v4 written" % TAG)


func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var txt := FileAccess.get_file_as_string(path)
	if txt.strip_edges() == "":
		return {}
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func _spec_upd_init() -> void:
	var game_dir := OS.get_executable_path().get_base_dir()
	var cfg := _read_json_dict(game_dir.path_join("Defilade-spectator/spec_update_config.json"))
	var inst := _read_json_dict(game_dir.path_join("Defilade-spectator/spec_installed.json"))
	_spec_local_ver = String(inst.get("version", ""))
	_spec_local_stamp = String(inst.get("build_stamp", ""))
	_spec_local_rel = String(inst.get("released_at", ""))
	var mf_name := String(cfg.get("manifest_name", "spec_manifest.json")).strip_edges()
	if mf_name == "":
		mf_name = "spec_manifest.json"
	var ov := OS.get_environment("DEFILADE_SPEC_UPDATE_URL").strip_edges()
	if ov != "":
		if ov.begins_with("http://") or ov.begins_with("https://"):
			_spec_upd_urls.append(ov.trim_suffix("/") + "/" + mf_name)
	else:
		var repo := String(cfg.get("repo", "")).strip_edges().trim_prefix("/").trim_suffix("/")
		if repo == "":
			return
		var tag := String(cfg.get("release_tag", "latest")).strip_edges()
		var branch := String(cfg.get("cdn_branch", "main")).strip_edges()
		var cpath := String(cfg.get("cdn_path", "dist")).strip_edges().trim_prefix("/").trim_suffix("/")
		var raw_u := ("https://github.com/%s/releases/latest/download/%s" % [repo, mf_name]) if tag == "latest" else ("https://github.com/%s/releases/download/%s/%s" % [repo, tag, mf_name])
		_spec_upd_urls.append(raw_u)
		var cdns: Variant = cfg.get("cdn_bases", [])
		if cdns is Array:
			for tpl_v in (cdns as Array):
				var b := String(tpl_v).replace("{repo}", repo).replace("{branch}", branch).replace("{path}", cpath).strip_edges().trim_suffix("/")
				if b != "":
					_spec_upd_urls.append(b + "/" + mf_name)
		var mirrors: Variant = cfg.get("mirrors", ["https://ghfast.top/", "https://gh-proxy.com/"])
		if mirrors is Array:
			for m_v in (mirrors as Array):
				var mp := String(m_v).strip_edges().trim_suffix("/")
				if mp != "":
					_spec_upd_urls.append(mp + "/" + raw_u)
	if _spec_upd_urls.is_empty():
		return
	call_deferred("_spec_upd_start")


func _spec_upd_start() -> void:
	var t := get_tree()
	if t == null:
		return
	var tm := t.create_timer(3.5)
	if tm != null:
		tm.timeout.connect(_spec_upd_fire, CONNECT_ONE_SHOT)


func _spec_upd_fire() -> void:
	if not is_inside_tree() or _spec_upd_urls.is_empty():
		return
	_spec_upd_http = HTTPRequest.new()
	_spec_upd_http.timeout = 5.0
	add_child(_spec_upd_http)
	_spec_upd_http.request_completed.connect(_spec_upd_done)
	_spec_upd_next()


func _spec_upd_next() -> void:
	if _spec_upd_http == null or _spec_upd_idx >= _spec_upd_urls.size():
		return
	var u := _spec_upd_urls[_spec_upd_idx]
	_spec_upd_idx += 1
	var err := _spec_upd_http.request(u, ["User-Agent: DefiladeSpectatorHUD/1.0"])
	if err != OK:
		_spec_upd_next()


func _spec_upd_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_spec_upd_next()
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		_spec_upd_next()
		return
	var d := parsed as Dictionary
	var r_ver := String(d.get("version", ""))
	var r_stamp := String(d.get("build_stamp", ""))
	var r_rel := String(d.get("released_at", ""))
	if r_ver == "":
		return
	if (_spec_local_ver == "") or (r_ver != _spec_local_ver) or (r_stamp != _spec_local_stamp) or (r_rel > _spec_local_rel):
		_spec_new_ver = r_ver
		_top_bb_prev = ""
		print("%s new mod version available: %s (%s)" % [TAG, r_ver, r_stamp])


# ------------------------------------------------------------ 指挥官更换世系图（L 键）

func _build_lineage_panel() -> void:
	if _root == null:
		return
	_lin_panel = PanelContainer.new()
	_lin_panel.visible = true
	_lin_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_lin_panel.set_anchors_preset(Control.PRESET_CENTER)
	_lin_panel.custom_minimum_size = Vector2(780, 460)
	_lin_panel.offset_left = -390
	_lin_panel.offset_right = 390
	_lin_panel.offset_top = -230
	_lin_panel.offset_bottom = 230

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.09, 0.94)
	sb.border_color = Color(0.85, 0.65, 0.22, 0.78)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	_lin_panel.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lin_panel.add_child(vbox)

	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 8)
	hrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(hrow)

	var title := Label.new()
	title.text = "指挥官更换世系图  [拖动移动 · Alt+L/Esc 开关 · 滚轮翻看] · by " + MOD_AUTHOR
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(title)

	_lin_close_btn = _make_chip_btn("×", "关闭世系图 (Alt+L / Esc)", false, _close_lineage_panel)
	hrow.add_child(_lin_close_btn)

	var hbox := HBoxContainer.new()
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 16)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(hbox)

	_lin_rtl_0 = _make_lin_rtl()
	_lin_rtl_1 = _make_lin_rtl()
	hbox.add_child(_lin_rtl_0)
	hbox.add_child(_lin_rtl_1)

	_root.add_child(_lin_panel)
	_make_draggable(_lin_panel, "lineage")


func _close_lineage_panel() -> void:
	if _lin_panel != null:
		_lin_panel.visible = false
		_refresh_pane_menu()


func _make_lin_rtl() -> RichTextLabel:
	var r := _make_rtl(11)
	r.fit_content = false
	r.scroll_active = true
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.mouse_filter = Control.MOUSE_FILTER_PASS
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return r


func _toggle_lineage_panel() -> void:
	if _lin_panel == null:
		return
	_lin_panel.visible = not _lin_panel.visible
	if _lin_panel.visible:
		_lin_refresh_at = _t
		_refresh_lineage_panel()
	_refresh_pane_menu()


func _toggle_lineage_key(ke: InputEventKey) -> bool:
	if _game == null:
		return false
	if ke.keycode == KEY_L and ke.alt_pressed:
		_toggle_lineage_panel()
		return true
	return false


func _tick_lineage_panel(now: float) -> void:
	if _lin_panel != null and _lin_panel.visible and now - _lin_refresh_at >= 1.0:
		_lin_refresh_at = now
		_refresh_lineage_panel()


func _refresh_lineage_panel() -> void:
	if _lin_rtl_0 == null or _lin_rtl_1 == null:
		return
	var ch: Variant = _chain()
	if ch == null or not is_instance_valid(ch as Object) or not (ch as Object).has_method("get_lineage"):
		_lin_rtl_0.text = "[b][color=#5da9ff]■ 蓝方指挥链[/color][/b]\n  [color=#888888]CommandChain 未挂载或版本过旧[/color]"
		_lin_rtl_1.text = "[b][color=#ff6b6b]■ 红方指挥链[/color][/b]\n  [color=#888888]CommandChain 未挂载或版本过旧[/color]"
		return
	var d0: Variant = (ch as Object).call("get_lineage", 0)
	var d1: Variant = (ch as Object).call("get_lineage", 1)
	_lin_rtl_0.text = _format_team_lineage("蓝方指挥链", "#5da9ff", d0 as Dictionary if d0 is Dictionary else {})
	_lin_rtl_1.text = _format_team_lineage("红方指挥链", "#ff6b6b", d1 as Dictionary if d1 is Dictionary else {})


func _format_team_lineage(title: String, hex: String, data: Dictionary) -> String:
	var out := PackedStringArray()
	out.append("[b][color=%s]■ %s[/color][/b]\n" % [hex, title])

	# 1. 连长世系
	out.append("[color=#f2c759]◆ 最高指挥官世系[/color]")
	var co_arr: Variant = data.get("co", [])
	if not (co_arr is Array) or (co_arr as Array).is_empty():
		out.append("  [color=#888888]暂无记录[/color]")
	else:
		out.append(_format_chain_nodes(co_arr as Array))

	# 2. 各排排长世系
	var pls: Variant = data.get("pl", {})
	if pls is Dictionary and not (pls as Dictionary).is_empty():
		var pd := pls as Dictionary
		var keys := pd.keys()
		keys.sort()
		for pi in keys:
			out.append("\n[color=#cfd8e3]★ %d排 排长世系[/color]" % (int(pi) + 1))
			out.append(_format_chain_nodes(pd[pi] as Array))

	return "\n".join(out)


func _format_chain_nodes(arr: Array) -> String:
	if arr.is_empty():
		return "  [color=#888888]暂无记录[/color]"
	var lines := PackedStringArray()
	for i in arr.size():
		var e: Dictionary = arr[i]
		var branch := "└─ " if i == arr.size() - 1 else "├─ "
		var t_from := _fmt_mmss(float(e.get("from", 0.0)))
		var t_raw := float(e.get("to", -1.0))
		var t_to := "至今" if t_raw < 0.0 else _fmt_mmss(t_raw)
		var st_raw := String(e.get("style", ""))
		var st_str := " [color=#d9a638][%s][/color]" % st_raw if st_raw != "" else ""
		var deg_str := " [color=#ff8844](退化)[/color]" if bool(e.get("deg", false)) else ""
		var status := String(e.get("status", ""))
		var badge := "[color=#52d17c]● 在任[/color]" if status == "在任" else "[color=#d9534f]✕ %s[/color]" % status

		var caps := int(e.get("caps", 0))
		var pushes := int(e.get("pushes", 0))
		var fires := int(e.get("fires", 0))
		var losses := int(e.get("losses", 0))
		var stat_parts := PackedStringArray()
		stat_parts.append("占%d" % caps)
		stat_parts.append("攻%d" % pushes)
		if fires > 0:
			stat_parts.append("火%d" % fires)
		stat_parts.append("损%d" % losses)
		var stat_bb := "[color=#8fb3d9][%s][/color]" % " ".join(stat_parts)

		lines.append("  %s第%d任 [b]%s[/b]%s%s  [color=#9aa4b2](%s–%s)[/color] %s  %s" % [
			branch, int(e.get("gen", 0)), String(e.get("name", "未知")), st_str, deg_str,
			t_from, t_to, badge, stat_bb
		])
	return "\n".join(lines)


func _fmt_mmss(sec: float) -> String:
	var s := maxi(0, int(sec))
	return "%02d:%02d" % [s / 60, s % 60]


# ------------------------------------------------------------ UI 面板独立关闭与选择器

func _wrap_mod_header(p: PanelContainer, title: String, key: String, rtl: RichTextLabel) -> Label:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(vbox)
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 4)
	hrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(hrow)
	var hl := Label.new()
	hl.text = title
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hl.add_theme_font_size_override("font_size", 10)
	hl.add_theme_color_override("font_color", C_GOLD)
	hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(hl)
	hrow.add_child(_make_chip_btn("×", "关闭%s" % title, false, _set_pane_visible.bind(key, false)))
	vbox.add_child(HairPaint.new())
	vbox.add_child(rtl)
	return hl


func _build_pane_menu() -> void:
	if _root == null:
		return
	_veterans = preload("res://Defilade-spectator/hud_veteran_ui.gd").new()
	_veterans.init(self)
	_ui_restore_btn = _make_chip_btn("UI面板 ▾", "打开 UI 面板选择器 / 恢复关闭的面板 (U)", true, _toggle_pane_menu)
	_ui_restore_btn.visible = false
	_root.add_child(_ui_restore_btn)

	_pane_menu = _panel(10.0, 8.0, 224.0, ST_ON)
	_pane_menu.visible = false
	_pane_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_pane_menu)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pane_menu.add_child(vbox)

	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 6)
	hrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(hrow)

	var title := Label.new()
	title.text = "UI 面板开关 [U]"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 11)
	title.add_theme_color_override("font_color", C_AMBER)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(title)
	hrow.add_child(_make_chip_btn("×", "关闭面板选择 (U / Esc)", false, _close_pane_menu))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(grid)

	_pane_menu_btns.clear()
	grid.add_child(_make_chip_btn("老兵档案 Alt+J","独立老兵档案、名册、纪念墙、经验和督战",true,_veterans.toggle))
	grid.add_child(_make_chip_btn("战局战报","查看上局赛后战报或当前实时战况快照",true,_open_aar_summary))
	var items := [
		["top", "顶栏信息"],
		["left", "左栏部队"],
		["mini", "战术地图"],
		["rank", "击杀榜"],
		["rescue", "救援榜"],
		["feed", "击杀播报"],
		["radio", "指挥电台"],
		["orders", "战地任务"],
		["tac", "态势连线"],
		["cmd", "指挥控制条"],
		["lineage", "世系图 (Alt+L)"],
		["range", "攻击射程圈"],
		["freecam", "3D视角 (Alt+C)"],
	]
	for item in items:
		var k := String(item[0])
		var lbl := String(item[1])
		var b := _make_chip_btn(lbl, "切换显示/关闭%s" % lbl, true, _toggle_pane_menu_item.bind(k))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(b)
		_pane_menu_btns[k] = b

	var arow := HBoxContainer.new()
	arow.add_theme_constant_override("separation", 4)
	arow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(arow)
	var b_all_on := _make_chip_btn("全开", "显示所有基础 UI 面板", false, _set_all_panes.bind(true))
	b_all_on.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arow.add_child(b_all_on)
	var b_all_off := _make_chip_btn("全关", "关闭所有基础 UI 面板（右下角保留恢复按钮）", false, _set_all_panes.bind(false))
	b_all_off.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arow.add_child(b_all_off)
	var b_reset := _make_chip_btn("复位", "恢复全部面板默认位置与显示 (F2)", false, _reset_panes)
	b_reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arow.add_child(b_reset)

	var pm_auth := Label.new()
	pm_auth.text = "Defilade 观战指挥 Mod · by " + MOD_AUTHOR
	pm_auth.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pm_auth.add_theme_font_size_override("font_size", 8)
	pm_auth.add_theme_color_override("font_color", C_MUTE)
	pm_auth.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(pm_auth)

	_make_draggable(_pane_menu, "pane_menu")
	_refresh_pane_menu()


func _is_pane_open(key: String) -> bool:
	if key == "cmd":
		return _cmd_open
	if key == "lineage":
		return _lin_panel != null and _lin_panel.visible
	if key == "range":
		return _show_range
	if key == "tac":
		return _show_tac
	if key == "freecam":
		return _free_cam
	return bool(_pane_vis.get(key, true))


func _apply_pane_vis() -> void:
	if _top != null:
		_top.visible = bool(_pane_vis.get("top", true))
	if _left != null:
		_left.visible = bool(_pane_vis.get("left", true))
	if _mini_wrap != null:
		_mini_wrap.visible = bool(_pane_vis.get("mini", true))
	if _rank != null:
		_rank.visible = bool(_pane_vis.get("rank", true))
	if _rescue != null:
		_rescue.visible = bool(_pane_vis.get("rescue", true))
	if _feed != null:
		_feed.visible = not _aar_on() and bool(_pane_vis.get("feed", true))
	if _radio_wrap != null:
		_radio_wrap.visible = bool(_pane_vis.get("radio", true))
	if _orders_wrap != null:
		_orders_wrap.visible = bool(_pane_vis.get("orders", true))


func _set_pane_visible(key: String, vis: bool) -> void:
	if key == "cmd":
		_cmd_open = vis
		if _cmd_bar != null:
			_cmd_bar.visible = vis
		if not vis:
			_cmd_set_pick("")
		_render_top()
		_refresh_pane_menu()
		_layout()
		return
	if key == "lineage":
		if _lin_panel != null:
			_lin_panel.visible = vis
			if vis:
				_lin_refresh_at = _t
				_refresh_lineage_panel()
		_refresh_pane_menu()
		return
	if key == "range":
		_show_range = vis
		if not _show_range:
			_clear_range_ring()
		if _bub != null:
			_bub.queue_redraw()
		_refresh_pane_menu()
		return
	if key == "tac":
		_show_tac = vis
		if _mini != null:
			_mini.queue_redraw()
		if _bub != null:
			_bub.queue_redraw()
		_refresh_pane_menu()
		return
	if key == "freecam":
		_set_free_cam(vis)
		_refresh_pane_menu()
		return
	_pane_vis[key] = vis
	_apply_pane_vis()
	if vis and _shown:
		match key:
			"top":
				_render_top()
			"left":
				_render_left()
			"mini":
				if _mini != null:
					_mini.queue_redraw()
			"rank":
				_render_rank()
			"rescue":
				_render_rescue()
			"feed":
				_render_feed()
			"radio":
				if _radio_mod != null:
					_radio_mod.call("tick", _chain(), _left_tab_eff())
			"orders":
				if _orders_mod != null:
					_orders_mod.call("tick", _chain(), _left_tab_eff())
	_refresh_pane_menu()
	_layout()
	_save_panes()


func _toggle_pane_menu_item(key: String) -> void:
	_set_pane_visible(key, not _is_pane_open(key))


func _refresh_pane_menu() -> void:
	for k in _pane_menu_btns.keys():
		var bv: Variant = _pane_menu_btns.get(k, null)
		if bv is Button and is_instance_valid(bv as Object):
			_style_chip_btn(bv as Button, _is_pane_open(String(k)))
	if _pane_menu_btn != null and is_instance_valid(_pane_menu_btn):
		var on := _pane_menu != null and _pane_menu.visible
		_style_chip_btn(_pane_menu_btn, on)


func _toggle_pane_menu() -> void:
	if _pane_menu == null:
		return
	_pane_menu.visible = not _pane_menu.visible
	_refresh_pane_menu()
	_layout()


func _close_pane_menu() -> void:
	if _pane_menu != null:
		_pane_menu.visible = false
		_refresh_pane_menu()


func _set_all_panes(vis: bool) -> void:
	for k in _pane_vis.keys():
		_pane_vis[k] = vis
	_apply_pane_vis()
	if not vis:
		_cmd_open = false
		if _cmd_bar != null:
			_cmd_bar.visible = false
		_cmd_set_pick("")
		if _orders_mod != null:
			_orders_mod.call("cancel_pick")
			_orders_mod.call("close_radial")
		if _lin_panel != null:
			_lin_panel.visible = false
	elif _shown:
		_render_top()
		_render_left()
		_render_rank()
		_render_rescue()
		_render_feed()
		if _mini != null:
			_mini.queue_redraw()
	_refresh_pane_menu()
	_layout()
	_save_panes()


func _close_cmd_bar() -> void:
	_set_pane_visible("cmd", false)


func _close_ammo_panel() -> void:
	_ammo_closed_name = _sel_name if _sel_name != "" else "__closed__"
	_render_ammo()
	_layout()


func _close_summary_panel() -> void:
	if _summary != null:
		_summary.visible = false
	if _veterans != null and is_instance_valid(_veterans):
		var aar_c: Variant = _veterans.get("aar")
		if aar_c != null and is_instance_valid(aar_c as Object) and (aar_c as Object).has_method("close_report"):
			(aar_c as Object).call("close_report")
	_layout()


# ------------------------------------------------------------ 选中单位 3D 攻击射程范围圈

func _unit_attack_range(u: Node) -> Dictionary:
	if u == null or not _ok(u) or _flag(u, "dead"):
		return {"range": 0.0, "exact": false}
	var is_v := _veh_set.has(u)
	var wr := _call0_f(u, "weapon_range", 0.0)
	if wr > 2.0:
		return {"range": wr, "exact": true}
	if is_v:
		var hr := _call0_f(u, "hull_reach", 0.0)
		if hr > 2.0:
			return {"range": hr, "exact": true}
		for pv in ["fire_reach", "gun_range", "attack_range"]:
			var rv := _num(u, pv, 0.0)
			if rv > 2.0:
				return {"range": rv, "exact": true}
		for sub_k in ["launcher", "turret", "_turret", "apc_gun", "bmp_guns", "zu", "aad"]:
			var sub: Variant = u.get(sub_k)
			if sub is Object and is_instance_valid(sub as Object):
				var sw := _call0_f(sub, "weapon_range", 0.0)
				if sw > 2.0:
					return {"range": sw, "exact": true}
				for sv_k in ["fire_reach", "range", "max_range", "engage_range"]:
					var sv := _num(sub as Object, sv_k, 0.0)
					if sv > 2.0:
						return {"range": sv, "exact": true}
		var vk := _veh_kind_of(u)
		var armed := (u.get("_turret") != null) or (u.get("_muzzle") != null) or (u.get("_mg") != null) \
			or (u.get("_coax_muzzle") != null) or (u.get("apc_gun") != null) or (u.get("bmp_guns") != null) \
			or (u.get("launcher") != null) or (u.get("zu") != null) or (u.get("aad") != null) \
			or _num(u, "shells", -1.0) >= 0.0 or _num(u, "_mg_left", -1.0) > 0.0
		if not armed:
			return {"range": 0.0, "exact": false}
		if vk == "artillery":
			return {"range": 280.0, "exact": false}
		if vk == "tank" or vk == "ifv" or vk == "heli":
			return {"range": 180.0, "exact": false}
		if vk == "apc" or vk == "technical" or vk == "ugv":
			return {"range": 120.0, "exact": false}
		return {"range": 90.0, "exact": false}

	# 步兵：依次读 Brain.fire_reach / cls / mortar_team，最后按兵种给兜底估算
	if not _is_live(u):
		return {"range": 0.0, "exact": false}
	var br: Node = u.get_node_or_null("Brain")
	if br != null:
		var fr := _num(br, "fire_reach", 0.0)
		if fr > 2.0:
			return {"range": fr, "exact": true}
	var cv: Variant = u.get("cls")
	if cv is Object and is_instance_valid(cv as Object):
		for ck in ["fire_reach", "weapon_range", "range", "engage_range", "max_range"]:
			var cr := _num(cv as Object, ck, 0.0)
			if cr > 2.0:
				return {"range": cr, "exact": true}
	var mt: Variant = u.get("mortar_team")
	if mt is Object and is_instance_valid(mt as Object):
		var mr := _call0_f(mt, "weapon_range", 0.0)
		if mr > 2.0:
			return {"range": mr, "exact": true}
		var mr2 := _num(mt as Object, "fire_reach", 0.0)
		if mr2 > 2.0:
			return {"range": mr2, "exact": true}
	var role := _role_of(u)
	if role == "医疗兵":
		return {"range": 50.0, "exact": false}
	if role == "迫击炮手":
		return {"range": 180.0, "exact": false}
	if role == "精确射手":
		return {"range": 140.0, "exact": false}
	if role == "机枪手":
		return {"range": 110.0, "exact": false}
	if role == "防空兵":
		return {"range": 160.0, "exact": false}
	if role == "反坦克手" or role == "火箭兵":
		return {"range": 90.0, "exact": false}
	return {"range": 80.0, "exact": false}


func _ground_y_at(space: PhysicsDirectSpaceState3D, wx: float, wz: float, base_y: float, fallback_y: float) -> float:
	if space == null:
		return fallback_y
	var q := PhysicsRayQueryParameters3D.create(Vector3(wx, base_y + 24.0, wz), Vector3(wx, base_y - 24.0, wz))
	q.collide_with_areas = false
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		var hp: Variant = hit.get("position", null)
		if hp is Vector3:
			var hy := (hp as Vector3).y
			return clampf(hy, base_y - 7.0, base_y + 7.0)
	return fallback_y


func _clear_range_ring() -> void:
	if _range_mi != null and is_instance_valid(_range_mi):
		_range_mi.visible = false
	_range_last_uid = 0
	_range_last_pos = Vector3.INF
	_range_last_r = -1.0


func _tick_range_ring() -> void:
	if not _shown or not _show_range or _game == null or not is_instance_valid(_game) or _sel == null or not _ok(_sel) or not (_sel is Node3D):
		_clear_range_ring()
		return
	if _native_unit_view_mode() == 1 or _native_scope_active():
		_clear_range_ring()
		return
	if _range_last_uid == _sel.get_instance_id() and is_instance_valid(_range_mi) and _t - _range_last_at < 0.10:
		_range_mi.global_position = (_sel as Node3D).global_position
		return
	var ri := _unit_attack_range(_sel)
	var rng := float(ri.get("range", 0.0))
	if rng <= 2.0:
		_clear_range_ring()
		return
	if _range_mi == null or not is_instance_valid(_range_mi):
		_range_mesh = ImmediateMesh.new()
		_range_mat = StandardMaterial3D.new()
		_range_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_range_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_range_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_range_mat.no_depth_test = false
		_range_mat.vertex_color_use_as_albedo = true
		_range_mi = MeshInstance3D.new()
		_range_mi.name = "SpecRangeRing3D"
		_range_mi.mesh = _range_mesh
		_range_mi.material_override = _range_mat
		_range_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_game.add_child(_range_mi)
	_range_mi.visible = true
	var cc := (_sel as Node3D).global_position
	var uid := _sel.get_instance_id()
	var moved := cc.distance_to(_range_last_pos) if _range_last_pos != Vector3.INF else 999.0
	if uid == _range_last_uid and absf(rng - _range_last_r) < 0.2 and moved < 0.75 and (_t - _range_last_at) < 0.4:
		_range_mi.global_position = cc
		return
	_range_last_uid = uid
	_range_last_pos = cc
	_range_last_r = rng
	_range_last_at = _t
	_range_mi.global_position = cc

	var w3 := _range_mi.get_world_3d()
	var space: PhysicsDirectSpaceState3D = w3.direct_space_state if w3 != null else null
	var base_y := _ground_y_at(space, cc.x, cc.z, cc.y, cc.y)
	var half_w := clampf(rng * 0.008, 0.24, 1.35)
	var r_in := maxf(rng - half_w, 0.5)
	var r_out := rng + half_w
	var c_ring := Color(0.96, 0.74, 0.24, 0.58)
	if _veh_set.has(_sel):
		var vt := _veh_team_of(_sel)
		if vt == 0:
			c_ring = Color(0.45, 0.78, 1.0, 0.58)
		elif vt == 1:
			c_ring = Color(1.0, 0.45, 0.38, 0.58)
	elif _red_set.has(_sel):
		c_ring = Color(1.0, 0.45, 0.38, 0.58)
	else:
		c_ring = Color(0.45, 0.78, 1.0, 0.58)

	_range_mesh.clear_surfaces()
	_range_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var segs := 72
	var ring_ly := PackedFloat32Array()
	ring_ly.resize(segs + 1)
	for i in segs + 1:
		var ang := TAU * float(i) / float(segs)
		var ca := cos(ang)
		var sa := sin(ang)
		var gy := _ground_y_at(space, cc.x + ca * rng, cc.z + sa * rng, base_y, base_y)
		var ly := gy - cc.y + 0.22
		ring_ly[i] = ly + 0.04
		_range_mesh.surface_set_color(Color(c_ring.r, c_ring.g, c_ring.b, 0.16))
		_range_mesh.surface_add_vertex(Vector3(ca * r_in, ly, sa * r_in))
		_range_mesh.surface_set_color(c_ring)
		_range_mesh.surface_add_vertex(Vector3(ca * r_out, ly, sa * r_out))
	_range_mesh.surface_end()

	# 内侧紧贴亮线 + 4 个方位刻度，远近视角都清晰
	var c_edge := Color(c_ring.r, c_ring.g, c_ring.b, 0.88)
	var tick_len := clampf(rng * 0.055, 1.4, 7.0)
	_range_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var prev_v := Vector3.ZERO
	for j in segs + 1:
		var ang2 := TAU * float(j) / float(segs)
		var ca2 := cos(ang2)
		var sa2 := sin(ang2)
		var cur_v := Vector3(ca2 * rng, ring_ly[j], sa2 * rng)
		if j > 0:
			_range_mesh.surface_set_color(c_edge)
			_range_mesh.surface_add_vertex(prev_v)
			_range_mesh.surface_set_color(c_edge)
			_range_mesh.surface_add_vertex(cur_v)
		if j % 18 == 0 and j < segs:
			var in_gy := _ground_y_at(space, cc.x + ca2 * (rng - tick_len), cc.z + sa2 * (rng - tick_len), base_y, base_y)
			_range_mesh.surface_set_color(c_edge)
			_range_mesh.surface_add_vertex(cur_v)
			_range_mesh.surface_set_color(Color(c_edge.r, c_edge.g, c_edge.b, 0.25))
			_range_mesh.surface_add_vertex(Vector3(ca2 * (rng - tick_len), in_gy - cc.y + 0.26, sa2 * (rng - tick_len)))
		prev_v = cur_v
	_range_mesh.surface_end()
