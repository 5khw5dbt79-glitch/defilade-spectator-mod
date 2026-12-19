extends RefCounted
## Defilade 正式版 v0.1.250 战区地图识别、专属称号、地区王牌池与地图化动态台词库
## 作者：RyanGevin
## 职责：
##   1. 从 game.cfg / MapGen 编码精确识别正式版全部 19 张地图（含随机生成图与商场图）
##   2. 为每张地图分配中文正式名、专属战区称号、地区键 region、地标数组 landmarks 与开局简报
##   3. 提供 9 大战区专属王牌称号池 + 战区溢出前缀，让不同地区诞生不同风格的王牌呼号
##   4. 提供按气候/地形隔离的环境、日常、战斗、构筑台词与战区专属双人对话（MAP_PAIRS）
##   5. 提供 AI 指挥链按战区切换的连/排级命令与战场反应台词

const MOD_AUTHOR := "RyanGevin"

const WILD_FLANK_CODE := "W2-1C1I0T-R0H0W1-FW-4242"

# biome: "winter" | "autumn" | "desert" | "grass"
# terrain: "trench" | "open" | "village" | "farm" | "river" | "urban" | "soviet_city" | "industrial" | "capital" | "infantry" | "mall"
# region: "winter_front" | "desert" | "river" | "soviet_urban" | "industrial" | "capital" | "autumn" | "grass_open" | "cqb_arena"
const MAPS := {
	"towns": {
		"name": "冰壕小镇",
		"title": "冻土铁线",
		"biome": "winter",
		"terrain": "trench",
		"region": "winter_front",
		"tag": "冬 · 村落壕战",
		"landmarks": ["外围冻壕", "村中教堂", "十字雪路", "北侧交通壕"],
		"brief": "战区「冻土铁线」：严寒雪村与环形战壕交错，先控中轴村屋，依托旧壕稳步推进。",
	},
	"desert_towns": {
		"name": "沙海城镇",
		"title": "赤沙焦土",
		"biome": "desert",
		"terrain": "open",
		"region": "desert",
		"tag": "沙 · 荒原城镇",
		"landmarks": ["沙原公路", "晒裂土墙", "干涸河床", "镇口集市"],
		"brief": "战区「赤沙焦土」：开阔戈壁遮蔽稀少，注意装甲长射界，借烟幕快速跃进三镇。",
	},
	"villages": {
		"name": "荒漠村落",
		"title": "风蚀孤村",
		"biome": "desert",
		"terrain": "village",
		"region": "desert",
		"tag": "沙 · 散落村旗",
		"landmarks": ["土坯院墙", "村口水井", "风蚀沙坡", "低矮泥屋"],
		"brief": "战区「风蚀孤村」：多点土屋分散在沙原各处，防备侧翼穿插，逐村拔旗勿贪追。",
	},
	"snow_farms": {
		"name": "雪原农场",
		"title": "霜林麦野",
		"biome": "winter",
		"terrain": "farm",
		"region": "winter_front",
		"tag": "冬 · 林线壕带",
		"landmarks": ["防风林带", "双侧雪壕", "谷仓残垣", "开阔雪田"],
		"brief": "战区「霜林麦野」：开阔雪地仅靠林带与双侧战壕分割，务必控制树线射界防远程压制。",
	},
	"countryside": {
		"name": "暮色乡野",
		"title": "落日田埂",
		"biome": "grass",
		"terrain": "open",
		"region": "grass_open",
		"tag": "草 · 夕照乡路",
		"landmarks": ["夕照田埂", "灌木树篱", "乡间谷仓", "缓坡草脊"],
		"brief": "战区「落日田埂」：夕阳逆光影响观察，三座村庄沿田埂展开，留意矮墙与灌木伏击。",
	},
	"rivers": {
		"name": "碧川河网",
		"title": "断桥浊浪",
		"biome": "grass",
		"terrain": "river",
		"region": "river",
		"tag": "草 · 夺桥渡河",
		"landmarks": ["主桥桥头", "河岸芦苇", "石砌堤坝", "下游渡口"],
		"brief": "战区「断桥浊浪」：河网割裂战线，桥梁是唯一装甲通道，先封桥头再推对岸。",
	},
	"city_assault": {
		"name": "寒城突击",
		"title": "残垣雪巷",
		"biome": "winter",
		"terrain": "urban",
		"region": "soviet_urban",
		"tag": "冬 · 市区巷战",
		"landmarks": ["主街十字口", "残垣楼道", "郊区院墙", "街角掩体"],
		"brief": "战区「残垣雪巷」：城区与郊外三点连线，逐楼清剿、防备二楼冷枪与街口交叉火力。",
	},
	"frontline": {
		"name": "前线强攻",
		"title": "白夜拉锯",
		"biome": "winter",
		"terrain": "trench",
		"region": "winter_front",
		"tag": "冬 · 2.2km大纵深",
		"landmarks": ["中轴主城", "前沿雪壕", "补给干道", "外围小镇"],
		"brief": "战区「白夜拉锯」：一城四镇大纵深绞杀，拉长补给线风险高，务必稳步推进守住枢纽。",
	},
	"autumn": {
		"name": "金秋战线",
		"title": "枯林沟壑",
		"biome": "autumn",
		"terrain": "open",
		"region": "autumn",
		"tag": "秋 · 密林深沟",
		"landmarks": ["枯黄密林", "泥泞深沟", "林缘小镇", "碎石土路"],
		"brief": "战区「枯林沟壑」：秋林与深沟掩护渗透，落叶泥地阻碍机动，严防敌军沿沟壑绕后。",
	},
	"desert_map": {
		"name": "戈壁要塞",
		"title": "裂谷隘口",
		"biome": "desert",
		"terrain": "open",
		"region": "desert",
		"tag": "沙 · 悬崖山口",
		"landmarks": ["高崖隘口", "碎石峡谷", "沙岩高地", "戈壁古城"],
		"brief": "战区「裂谷隘口」：岩壁与隘口锁死交通线，抢占高地与山口要点，切忌在谷底扎堆。",
	},
	"desert_river": {
		"name": "沙河古城",
		"title": "赤河铁桥",
		"biome": "desert",
		"terrain": "river",
		"region": "river",
		"tag": "沙 · 四河控桥",
		"landmarks": ["赤河铁桥", "古城石桥", "河畔土堤", "四河交汇口"],
		"brief": "战区「赤河铁桥」：四条沙河切割古城，桥面即生命线，烟幕掩护夺桥后立即筑垒。",
	},
	"soviet_city": {
		"name": "东欧灰城",
		"title": "灰楼迷宫",
		"biome": "winter",
		"terrain": "soviet_city",
		"region": "soviet_urban",
		"tag": "冬 · 预制板楼群",
		"landmarks": ["五层预制板楼", "中庭广场", "灰楼楼道", "街心花坛"],
		"brief": "战区「灰楼迷宫」：密集灰楼与庭院构成死角，切忌独车冒进，步坦协同逐栋咬死。",
	},
	"industrial_town": {
		"name": "工业重镇",
		"title": "寒铁烟囱",
		"biome": "winter",
		"terrain": "industrial",
		"region": "industrial",
		"tag": "冬 · 厂区重工",
		"landmarks": ["主车间厂房", "高耸大烟囱", "货场集装箱", "钢架天桥"],
		"brief": "战区「寒铁烟囱」：厂房钢架与堆场交错，跳弹与近战极多，控制主车间与货场通道。",
	},
	"city_works": {
		"name": "厂城夹翼",
		"title": "双翼绞肉机",
		"biome": "winter",
		"terrain": "industrial",
		"region": "industrial",
		"tag": "冬 · 厂区/荒河两翼",
		"landmarks": ["中路主城", "东翼厂区", "西翼荒山急河", "厂城衔接路"],
		"brief": "战区「双翼绞肉机」：中路城区咬死主战线，一翼重工厂一翼荒山急河，灵活调兵防被绕背。",
	},
	"real_east": {
		"name": "东线雪村",
		"title": "东线寒村",
		"biome": "winter",
		"terrain": "trench",
		"region": "winter_front",
		"tag": "冬 · 真实村壕",
		"landmarks": ["木屋院落", "外围深壕", "雪覆村道", "树线阵地"],
		"brief": "战区「东线寒村」：按真实村落布局展开壕战，屋舍稀疏炮击杀伤大，抢占深壕稳住阵脚。",
	},
	"capital": {
		"name": "首都议会",
		"title": "铁幕中枢",
		"biome": "winter",
		"terrain": "capital",
		"region": "capital",
		"tag": "冬 · 议会核心区",
		"landmarks": ["议会大圆顶", "大理石台阶", "纪念广场", "核心主干道"],
		"brief": "战区「铁幕中枢」：首都议会广场与外围四村一厂连动，夺取议会中枢即可掌控全局。",
	},
	"real_autumn": {
		"name": "真实秋战",
		"title": "秋泥残城",
		"biome": "autumn",
		"terrain": "urban",
		"region": "autumn",
		"tag": "秋 · 真实战线",
		"landmarks": ["泥泞街口", "秋雨残楼", "郊野树林", "湿滑主路"],
		"brief": "战区「秋泥残城」：秋雨泥泞与真实城镇格局叠加，机动放缓，重火力掩护步兵逐街推进。",
	},
	"infantry_city": {
		"name": "步兵围城",
		"title": "纯步绞肉巷",
		"biome": "winter",
		"terrain": "infantry",
		"region": "cqb_arena",
		"tag": "步战 · 铁血巷战",
		"landmarks": ["窄巷拐角", "沿街门洞", "核心旗区", "楼道窗口"],
		"brief": "战区「纯步绞肉巷」：仅步兵可夺旗，装甲翻倍无空袭重炮，拼的是班组协作与耐力。",
	},
	"mall": {
		"name": "商业中心",
		"title": "琉璃穹顶",
		"biome": "winter",
		"terrain": "mall",
		"region": "cqb_arena",
		"tag": "室内 · 巨型商场",
		"landmarks": ["中庭大厅", "二楼扶梯口", "玻璃幕墙", "商铺长廊"],
		"brief": "战区「琉璃穹顶」：室内大厅与商铺走廊短兵相接，谨防中庭交叉射界与破片反弹。",
	},
	"gen_winter": {
		"name": "凛冬战区",
		"title": "冰原新线",
		"biome": "winter",
		"terrain": "open",
		"region": "winter_front",
		"tag": "冬 · 随机战区",
		"landmarks": ["雪岭高地", "冻原主路", "未知村镇", "林缘防线"],
		"brief": "战区「冰原新线」：陌生雪域地形，各排先行侦察道路与高地，稳扎稳打推进。",
	},
	"gen_autumn": {
		"name": "金秋战区",
		"title": "秋岚新线",
		"biome": "autumn",
		"terrain": "open",
		"region": "autumn",
		"tag": "秋 · 随机战区",
		"landmarks": ["雾林坡地", "秋泥干道", "林间村落", "溪谷洼地"],
		"brief": "战区「秋岚新线」：未知秋林战区，留意沟壑与树林死角，各排保持协同间距。",
	},
	"gen_desert": {
		"name": "赤沙战区",
		"title": "烈日新线",
		"biome": "desert",
		"terrain": "open",
		"region": "desert",
		"tag": "沙 · 随机战区",
		"landmarks": ["沙脊高坡", "戈壁公路", "荒漠据点", "干谷地形"],
		"brief": "战区「烈日新线」：开阔陌生的荒漠战区，善用地形反斜面与烟幕防远距冷炮。",
	},
	"custom": {
		"name": "未知战区",
		"title": "前沿阵地",
		"biome": "winter",
		"terrain": "open",
		"region": "winter_front",
		"tag": "自定义战区",
		"landmarks": ["前沿阵地", "中轴干道", "制高点", "侧翼掩体"],
		"brief": "全连注意：进入未知战区，先侦察敌情与据点分布，各排保持建制协同。",
	},
}

# ==============================================================================
# 9 大地区专属王牌称号池（不同地图/战区诞生的王牌自带强烈地域烙印）
# 结构：region -> role -> [称号...]
# ==============================================================================
const REGION_ACE_TITLES := {
	"capital": {
		"medic":     ["铁幕白衣", "广场天使", "中枢提灯", "国徽救星", "台阶圣手"],
		"armor_air": ["铁幕战车", "中枢铁骑", "广场巨兽", "御前装甲", "穹顶铁翼"],
		"sniper":    ["圆顶幽灵", "广场冷瞳", "钟楼死神", "中枢鹰眼", "石柱枪手"],
		"heavy_at":  ["破幕重炮", "广场铁锤", "拆墙雷霆", "中枢火神", "攻坚巨炮"],
		"assault":   ["议会尖兵", "铁幕孤狼", "中枢突击", "石阶狂徒", "首都锐锋"],
		"recon":     ["暗巷眼线", "中枢夜枭", "广场斥候", "残柱潜行", "铁幕耳目"],
		"engineer":  ["中枢工匠", "广场筑垒", "石阶铁匠", "街垒大师", "铁幕基石"],
	},
	"industrial": {
		"medic":     ["车间圣手", "寒铁救星", "灰烟白衣", "厂区天使", "铁火医官"],
		"armor_air": ["熔炉铁骑", "货场巨兽", "寒铁战车", "钢厂碾压", "烟囱铁翼"],
		"sniper":    ["烟囱鹰眼", "塔吊冷枪", "厂区幽灵", "天桥死神", "钢架冷瞳"],
		"heavy_at":  ["高炉重锤", "拆厂爆破", "铁水火神", "货场雷霆", "破钢重炮"],
		"assault":   ["车间狂徒", "钢架恶魔", "厂区尖刀", "寒铁孤狼", "双翼死士"],
		"recon":     ["管道斥候", "烟雾潜行", "厂房夜枭", "货场耳目", "钢林幽影"],
		"engineer":  ["焊铁工匠", "车间铁匠", "厂区筑垒", "钢梁爆破", "炉火巧手"],
	},
	"soviet_urban": {
		"medic":     ["巷战天使", "断墙白衣", "灰城救星", "楼道圣手", "残垣提灯"],
		"armor_air": ["街区巨兽", "庭院铁壁", "灰城重甲", "碾街战车", "灰穹飞骑"],
		"sniper":    ["板楼冷瞳", "窗口死神", "灰城鬼手", "天台鹰眼", "阳台冷枪"],
		"heavy_at":  ["破楼重锤", "街口开罐", "拆楼火神", "灰巷雷霆", "攻坚筒手"],
		"assault":   ["楼梯清道", "灰巷疯狗", "巷战之王", "破门孤狼", "残垣尖刀"],
		"recon":     ["庭院幽灵", "顶楼斥候", "灰雾耳目", "楼道夜枭", "废墟暗影"],
		"engineer":  ["破墙鬼才", "楼道工兵", "街垒基石", "灰城铁匠", "巷战巧手"],
	},
	"desert": {
		"medic":     ["绿洲天使", "沙海圣手", "炽日救星", "赤沙白衣", "戈壁提灯"],
		"armor_air": ["沙暴巨兽", "烈日铁骑", "戈壁战车", "赤沙重甲", "热浪飞鹰"],
		"sniper":    ["热浪鹰眼", "沙丘死神", "岩缝冷枪", "烈日冷瞳", "孤烟神射"],
		"heavy_at":  ["烈日重锤", "裂谷雷霆", "沙海破甲", "炽沙火神", "隘口重炮"],
		"assault":   ["大漠孤狼", "赤沙尖刀", "沙尘恶魔", "烈日狂徒", "风蚀死士"],
		"recon":     ["风沙斥候", "沙漠毒蝎", "戈壁游侠", "热浪夜枭", "荒原耳目"],
		"engineer":  ["沙袋大师", "戈壁铁匠", "岩垒工兵", "沙海工匠", "隘口基石"],
	},
	"river": {
		"medic":     ["桥头白衣", "河岸救星", "渡口天使", "急流圣手", "浊浪提灯"],
		"armor_air": ["渡河铁骑", "桥面壁垒", "急流重甲", "破浪巨兽", "江上铁翼"],
		"sniper":    ["桥头冷瞳", "河岸鹰眼", "渡口死神", "水雾冷枪", "堤坝幽灵"],
		"heavy_at":  ["炸桥狂徒", "河岸重炮", "渡口铁锤", "断桥雷霆", "封江火神"],
		"assault":   ["夺桥尖兵", "破浪突击", "桥头孤狼", "强渡死士", "急流尖刀"],
		"recon":     ["涉水斥候", "河雾夜枭", "渡口耳目", "芦苇幽灵", "沿江潜行"],
		"engineer":  ["架桥先锋", "堤岸筑垒", "断桥工匠", "渡口铁匠", "防洪基石"],
	},
	"autumn": {
		"medic":     ["秋雾提灯", "泥地白衣", "林间圣手", "枯林救星", "秋雨天使"],
		"armor_air": ["泥泞巨兽", "秋原铁骑", "碾泥重甲", "枯林战车", "秋岚飞鹰"],
		"sniper":    ["秋雾冷瞳", "枯林猎手", "沟壑死神", "黄叶鹰眼", "密林冷枪"],
		"heavy_at":  ["枯林重锤", "沟谷雷霆", "秋雨火神", "泥原重炮", "破林铁锤"],
		"assault":   ["深沟尖兵", "秋林苍狼", "泥战狂徒", "雾林孤狼", "落叶尖刀"],
		"recon":     ["落叶潜行", "雾林斥候", "沟壑夜枭", "秋风耳目", "枯林幽影"],
		"engineer":  ["泥壕大师", "伐木工匠", "林线铁匠", "秋沟筑垒", "泥原基石"],
	},
	"winter_front": {
		"medic":     ["雪原灯塔", "极寒圣手", "战壕白衣", "冻土救星", "风雪天使"],
		"armor_air": ["极寒巨兽", "雪原铁骑", "破冰战车", "冻土重甲", "暴雪飞翼"],
		"sniper":    ["白雪幽灵", "霜林死神", "冻土冷瞳", "冰线鹰眼", "雪暴冷枪"],
		"heavy_at":  ["雪原重炮", "冻土铁锤", "冰线破甲", "极寒雷霆", "破壕火神"],
		"assault":   ["战壕恶魔", "东线尖刀", "雪暴孤狼", "冰原狂徒", "霜林死士"],
		"recon":     ["雪地夜枭", "林线斥候", "白夜游侠", "霜原耳目", "冰原潜行"],
		"engineer":  ["冻土工兵", "雪壕大师", "冰线基石", "寒村铁匠", "战壕鬼才"],
	},
	"grass_open": {
		"medic":     ["暮色天使", "乡野白衣", "夕阳救星", "田埂圣手", "晚风提灯"],
		"armor_air": ["落日铁骑", "草原重甲", "旷野壁垒", "暮光巨兽", "晚霞飞翼"],
		"sniper":    ["夕照鹰眼", "暮色冷枪", "田埂幽灵", "草坡冷瞳", "逆光死神"],
		"heavy_at":  ["暮光雷霆", "乡路铁锤", "旷野火神", "草坡重炮", "田野破甲"],
		"assault":   ["暮色尖刀", "田野孤狼", "晚风突击", "草脊狂徒", "夕阳锐锋"],
		"recon":     ["灌木斥候", "暮影夜枭", "麦田耳目", "树篱潜行", "旷野游侠"],
		"engineer":  ["田埂工匠", "土垒铁匠", "旷野基石", "草壕大师", "乡野巧手"],
	},
	"cqb_arena": {
		"medic":     ["走廊天使", "中庭救星", "近战圣手", "血巷白衣", "穹顶提灯"],
		"armor_air": ["巷口铁壁", "破门巨兽", "近战重甲", "铁巷碾压", "低空猎手"],
		"sniper":    ["穹顶冷瞳", "中庭鹰眼", "扶梯死神", "窄巷冷枪", "盲角幽灵"],
		"heavy_at":  ["爆破疯子", "中庭雷霆", "铁锤清障", "破墙火神", "血巷重锤"],
		"assault":   ["近战魔神", "走廊尖刀", "破门狂徒", "血巷孤狼", "贴脸恶魔"],
		"recon":     ["盲区幽灵", "商铺耳目", "暗廊斥候", "血巷夜枭", "转角哨兵"],
		"engineer":  ["破门鬼才", "街垒匠人", "巷战铁匠", "中庭筑垒", "爆破大师"],
	},
}

const REGION_OVERFLOW_PREFIXES := {
	"capital":      ["铁幕·", "议会·", "首都·", "中枢·"],
	"industrial":   ["寒铁·", "厂区·", "烟囱·", "熔炉·"],
	"soviet_urban": ["灰城·", "残垣·", "板楼·", "巷战·"],
	"desert":       ["赤沙·", "烈日·", "戈壁·", "沙暴·"],
	"river":        ["桥头·", "渡口·", "破浪·", "赤河·"],
	"autumn":       ["秋林·", "枯叶·", "沟壑·", "秋泥·"],
	"winter_front": ["霜原·", "冻土·", "白夜·", "极寒·"],
	"grass_open":   ["暮色·", "夕照·", "旷野·", "田埂·"],
	"cqb_arena":    ["穹顶·", "血巷·", "破门·", "中庭·"],
}

# ==============================================================================
# 按气候隔离的士兵环境 / 闲聊 / 构筑 / 模板碎片池
# ==============================================================================
const BIOME_ENV := {
	"winter": [
		["benv_w1", "雪下得太厚，脚步声全给吞了。", "", ""],
		["benv_w2", "刮大风了，雪沫子糊得睁不开眼。", "", ""],
		["benv_w3", "雪地里走一趟，脚印跟路标似的。", "", ""],
		["benv_w4", "地上全结冰了，跑起来脚底直打滑。", "", ""],
		["benv_w5", "弹坑里积的泥水都冻成冰坨了。", "", ""],
		["benv_w6", "白茫茫一片，对面穿雪地伪装根本看不出来。", "", ""],
		["benv_w7", "呵出来的热气全凝在护目镜上了。", "", ""],
		["benv_w8", "寒风一吹，{landmark}那边连雪雾都卷起来了。", "", ""],
		["benv_w9", "天这么冷，连枪机复进都比平时发涩。", "", ""],
	],
	"desert": [
		["benv_d1", "这鬼日头晒得钢盔烫手，鸡蛋都能摊熟。", "", ""],
		["benv_d2", "风一起全是黄沙，枪栓里咯吱咯吱响。", "", ""],
		["benv_d3", "热浪把远处地皮烤得直晃，瞅人影全是虚的。", "", ""],
		["benv_d4", "土墙晒得直掉干渣，炮弹一落满天都是灰。", "", ""],
		["benv_d5", "嘴唇全裂了，水壶摇两下连底都听不见响。", "", ""],
		["benv_d6", "这戈壁滩连棵挡荫的树都没有，露头就是活靶子。", "", ""],
		["benv_d7", "沙尘压低了视野，对面摸到一百米内才看得清。", "", ""],
		["benv_d8", "{landmark}那边黄沙翻天，小心对面借风沙贴脸。", "", ""],
		["benv_d9", "炮弹一炸全扬起土黄烟柱，半分钟都散不掉。", "", ""],
	],
	"autumn": [
		["benv_a1", "满地枯叶，踩一脚咔嚓响，潜行根本没戏。", "", ""],
		["benv_a2", "秋风阴冷阴冷的，薄雾压在树梢里散不开。", "", ""],
		["benv_a3", "雨后泥地滑得要命，跑快两步就栽跟头。", "", ""],
		["benv_a4", "树林子黄澄澄一片，卡点的人跟叶子融一块儿了。", "", ""],
		["benv_a5", "这深沟底下一股腐叶味，潮得骨头缝里发酸。", "", ""],
		["benv_a6", "天阴沉沉的，傍晚来得早，得赶紧摸清对面火力点。", "", ""],
		["benv_a7", "泥浆全糊在靴底上了，走起路跟拖铁块似的。", "", ""],
		["benv_a8", "{weather}压在{landmark}上头，五十米外人影都发虚。", "", ""],
		["benv_a9", "树叶落了一半，藏不住整个人，别把背露在林边。", "", ""],
	],
	"grass": [
		["benv_g1", "齐腰深的荒草里随时能冒出个人影，都睁大眼！", "", ""],
		["benv_g2", "晚霞刺眼得很，迎着光看对面根本瞄不准。", "", ""],
		["benv_g3", "这田埂矮墙看着矮，趴下倒挺能藏人。", "", ""],
		["benv_g4", "微风里全是青草和火药混一块儿的怪味。", "", ""],
		["benv_g5", "暮色快沉下来了，趁天色还亮把{point}拿下来。", "", ""],
		["benv_g6", "草坡反斜面视野死角太大，别光顾着往远看。", "", ""],
		["benv_g7", "夕阳正好照在{landmark}上，对面逆光打咱们占便宜。", "", ""],
	],
}

const BIOME_IDLE := {
	"winter": [
		["bidl_w1", "喂，{mate}，你脚趾头还冻得有知觉没？", "", ""],
		["bidl_w2", "这鬼天气，骨头缝里都是冷的。", "", ""],
		["bidl_w3", "手套磨破了，摸着枪冰凉。", "", ""],
		["bidl_w4", "靴子早湿透了，脚底板冰凉。", "", ""],
		["bidl_w5", "雪全灌进领口里了，化得后背直打激灵。", "", ""],
		["bidl_w6", "这{weather}刮个没完，搓两下手免得待会儿扣不动扳机。", "", ""],
	],
	"desert": [
		["bidl_d1", "喂，{mate}，你水壶里还剩几口？嗓子快冒烟了。", "", ""],
		["bidl_d2", "这鬼太阳毒得狠，汗还没流出来就干成盐壳了。", "", ""],
		["bidl_d3", "防弹衣里捂得跟蒸笼一样，闷得喘不上气。", "", ""],
		["bidl_d4", "护目镜里全是细沙，眨一下眼都扎得疼。", "", ""],
		["bidl_d5", "枪管烫得不敢碰，得拿布条包两圈。", "", ""],
		["bidl_d6", "别把弹匣扔沙地上！进沙子卡壳可要命！", "", ""],
	],
	"autumn": [
		["bidl_a1", "这阴冷秋风往领口里钻，比大雪天还让人哆嗦。", "", ""],
		["bidl_a2", "刚刷的靴子又全陷秋泥里了，拔都拔不出来。", "", ""],
		["bidl_a3", "这片林子静得发毛，黄叶底下说不定就趴着斥候。", "", ""],
		["bidl_a4", "湿衣服贴在后背上凉飕飕的，等打完非得烤个火。", "", ""],
		["bidl_a5", "{mate}，枪栓擦干净没？这泥点子甩得哪儿都是。", "", ""],
	],
	"grass": [
		["bidl_g1", "要不是枪声不停，这夕阳照着草坡还挺像老家的。", "", ""],
		["bidl_g2", "鞋里全是草籽和土渣，磨得脚板直痒。", "", ""],
		["bidl_g3", "注意太阳那边，{foe_side}肯定想借着背光摸过来。", "", ""],
		["bidl_g4", "灌木丛后面风吹草动，别把草晃看成人影了。", "", ""],
	],
}

const BIOME_DIG := {
	"winter": [
		["bdig_w1", "这冻土硬得跟石头似的，工兵铲都快卷刃了！", "", ""],
		["bdig_w2", "把雪铲开见着黑土再垒，光堆雪挡不住子弹！", "", ""],
		["bdig_w3", "趁身子挖热乎了再挖深一截，冻壕能救一条命！", "", ""],
	],
	"desert": [
		["bdig_d1", "这沙土一铲下去就塌一半，快多塞几个沙袋压住！", "", ""],
		["bdig_d2", "石头地硬得崩手，先借碎石块垒个矮墙顶一下！", "", ""],
		["bdig_d3", "热死老子了，但坑挖浅了待会儿连弹片都挡不住！", "", ""],
	],
	"autumn": [
		["bdig_a1", "刨出来的全是稀泥，得拿树枝和木板垫底才站得稳！", "", ""],
		["bdig_a2", "这湿泥坑挖深了积水，留条排水沟别泡着脚！", "", ""],
		["bdig_a3", "顺手扯几把枯枝盖在壕沿上，对面观察哨看不出来！", "", ""],
	],
	"grass": [
		["bdig_g1", "草皮底下全是树根，抡狠点把根刨断！", "", ""],
		["bdig_g2", "掀翻的草皮翻回来铺在胸墙上，还能当伪装！", "", ""],
		["bdig_g3", "把田埂削直了当依托，比光秃秃平地强十倍！", "", ""],
	],
}

# ==============================================================================
# 按具体地图/地形追加的专属环境台词（覆盖全部正式版地图特色）
# ==============================================================================
const TERRAIN_ENV := {
	"capital": [
		["tenv_cap1", "那座大圆顶就是议会大楼，打下来这仗就算定局了！", "", ""],
		["tenv_cap2", "大理石台阶被打得碎屑乱飞，这儿可是首都的心脏。", "", ""],
		["tenv_cap3", "外围四村和工厂要是丢了，议会这边就成孤岛了！", "", ""],
		["tenv_cap4", "这么体面的广场，转眼炸得跟采石场一样……", "", ""],
		["tenv_cap5", "「铁幕中枢」名不虚传，连花坛边都埋着弹片。", "", ""],
	],
	"soviet_city": [
		["tenv_sov1", "一模一样的灰楼排成排，拐个弯我都分不清东南西北了。", "", ""],
		["tenv_sov2", "注意预制板楼的阳台和楼道口，到处都能藏冷枪！", "", ""],
		["tenv_sov3", "庭院中间是死亡开阔地，贴着楼根墙影跑！", "", ""],
		["tenv_sov4", "灰楼迷宫里最怕楼上楼下混一块，上楼梯前先喊友军！", "", ""],
	],
	"industrial": [
		["tenv_ind1", "大烟囱和铁皮厂房全是回声，听不准枪声从哪儿来的！", "", ""],
		["tenv_ind2", "钢架子打跳弹太吓人了，缩在混凝土柱子后面！", "", ""],
		["tenv_ind3", "堆场货箱后面遮蔽多，但挡不住重机枪穿射！", "", ""],
		["tenv_ind4", "天桥和吊车架子上头视野毒得很，进厂房先抬头看！", "", ""],
	],
	"city_works": [
		["tenv_cw1", "东边是大工厂，西边是荒山急河，咱们夹在城里两头挨打！", "", ""],
		["tenv_cw2", "盯着点厂区那翼的动静，别让{foe_side}顺着厂房绕到背后！", "", ""],
		["tenv_cw3", "荒山河谷那边起风了，视野差得很，防着对面渗透！", "", ""],
	],
	"city_assault": [
		["tenv_ca1", "郊区院墙和城里主街连着打，每过一个路口都得先探头。", "", ""],
		["tenv_ca2", "这条残垣雪巷早被打烂了，墙洞比正门还多。", "", ""],
	],
	"river": [
		["tenv_riv1", "桥面就是活靶子，烟雾没起来前谁也别往桥上冲！", "", ""],
		["tenv_riv2", "河岸两边都是死角，先控住桥头堡再把主力过河！", "", ""],
		["tenv_riv3", "听这水声太大，敌兵摸到河边都听不见脚步！", "", ""],
		["tenv_riv4", "岸堤后头能卡死整条桥面，机枪手快把脚架支上！", "", ""],
	],
	"desert_river": [
		["tenv_dr1", "四条沙河把古城切得七零八落，丢了桥就彻底成孤军了！", "", ""],
		["tenv_dr2", "赤河铁桥上连块像样掩体都没有，冲过去就别停步！", "", ""],
		["tenv_dr3", "桥底下阴影凉快是凉快，就怕对面顺着桥墩扔手雷。", "", ""],
	],
	"desert_map": [
		["tenv_dm1", "高崖隘口就那么窄，谁先占住山口谁就能卡死对面装甲！", "", ""],
		["tenv_dm2", "别在谷底扎堆！上头岩壁一架机枪下来全得交代！", "", ""],
		["tenv_dm3", "这戈壁岩山反光晃眼，狙击手最爱蹲那种缝里。", "", ""],
	],
	"mall": [
		["tenv_mal1", "玻璃幕墙全震碎了，踩一脚满走廊都听得见！", "", ""],
		["tenv_mal2", "别在中庭空地上站着，二楼扶梯口全能居高临下扫咱们！", "", ""],
		["tenv_mal3", "这商场里面回音跟炸雷似的，震得脑仁直疼！", "", ""],
		["tenv_mal4", "商铺柜台全挡不住穿甲弹，找承重水泥柱躲！", "", ""],
	],
	"infantry": [
		["tenv_inf1", "没重炮没空袭，这场纯靠咱们两条腿一条命往前啃了！", "", ""],
		["tenv_inf2", "对面坦克太贵舍不得丢，盯紧步兵旗区就行！", "", ""],
		["tenv_inf3", "巷子窄、转角多，手雷比步枪还好使！", "", ""],
		["tenv_inf4", "拼的就是谁弹匣多、谁顶得住近战！", "", ""],
	],
	"farm": [
		["tenv_frm1", "一道林带隔一道雪地，跨出去之前先看对面树线反光！", "", ""],
		["tenv_frm2", "这农场旷野根本没楼躲，命全系在那几条战壕上。", "", ""],
		["tenv_frm3", "谷仓那边孤零零一栋，十有八九藏着观察哨。", "", ""],
	],
	"village": [
		["tenv_vil1", "村子和村子隔得老远，穿插过去别在半道上被包了饺子。", "", ""],
		["tenv_vil2", "土坯院墙看着厚，挨两发高爆直接塌半边。", "", ""],
		["tenv_vil3", "风蚀孤村家家户户矮墙连着矮墙，翻墙前先听里面动静。", "", ""],
	],
	"trench": [
		["tenv_trn1", "环形战壕把村子裹得铁桶似的，一步一血坑往里磨吧。", "", ""],
		["tenv_trn2", "顺着交通壕摸，别傻乎乎翻上壕沿当靶子！", "", ""],
		["tenv_trn3", "老战壕里泥雪混着弹壳，走起来嘎吱嘎吱响。", "", ""],
	],
	"real_autumn": [
		["tenv_ra1", "秋雨泡烂的路基连履带都直打滑，步兵跟车千万别贴太紧。", "", ""],
		["tenv_ra2", "这城郊真跟老家县城似的，打成这样看着真不是滋味。", "", ""],
	],
	"countryside": [
		["tenv_cs1", "树篱后面全是盲区，进村前先沿田埂拉开散兵线！", "", ""],
		["tenv_cs2", "落日正好挂在树梢上，西边来的枪口焰都看不太真切。", "", ""],
	],
}

# ==============================================================================
# 按战区/地形的动态战斗台词（SPOTTED / SUP / HOLD / MARCH / GUARD / RETREAT）
# 支持 {landmark} {point} {dir} {dist} {mate} {foe_side} {title} {weather}
# ==============================================================================
const TERRAIN_COMBAT := {
	"capital": {
		"SPOTTED": [
			["tcb_cap_s1", "{landmark}台阶那边有{foe_side}！距离{dist}米，压住他们！", "", ""],
			["tcb_cap_s2", "广场对面石柱后头闪出人影了！{dir}方向！", "", ""],
		],
		"SUP": [
			["tcb_cap_u1", "议会广场根本没遮拦，对面机枪全往咱们这儿泼！", "", ""],
			["tcb_cap_u2", "大理石碎片崩得满脸血！{mate}，拉我进柱子后面！", "", ""],
		],
		"HOLD": [
			["tcb_cap_h1", "守住{landmark}！退一步议会广场就全完了！", "", ""],
			["tcb_cap_h2", "死死钉在「{title}」！寸土不让！", "", ""],
		],
		"MARCH": [
			["tcb_cap_m1", "贴着主干道建筑墙根走，别横穿纪念广场！", "", ""],
		],
	},
	"industrial": {
		"SPOTTED": [
			["tcb_ind_s1", "{landmark}钢架上头有枪口闪光！{dir}方向！", "", ""],
			["tcb_ind_s2", "货场集装箱缝里钻出来一队{foe_side}，大概{dist}米！", "", ""],
		],
		"SUP": [
			["tcb_ind_u1", "铁皮墙全被打成马蜂窝了！快滚到水泥柱后面！", "", ""],
			["tcb_ind_u2", "厂房里子弹乱跳！头压低，别贴钢板站！", "", ""],
		],
		"HOLD": [
			["tcb_ind_h1", "卡死主车间大门和天桥！放他们进来就是近战！", "", ""],
		],
		"MARCH": [
			["tcb_ind_m1", "穿过{landmark}时排成纵队，留心上方走廊和货箱夹缝！", "", ""],
		],
	},
	"soviet_city": {
		"SPOTTED": [
			["tcb_sov_s1", "对面五层板楼三楼阳台有人！{dir}方向，{dist}米！", "", ""],
			["tcb_sov_s2", "{foe_side}正穿过中庭往咱们这栋灰楼摸！", "", ""],
		],
		"SUP": [
			["tcb_sov_u1", "对面两栋板楼交叉封死中庭了！没有烟根本冲不过去！", "", ""],
		],
		"HOLD": [
			["tcb_sov_h1", "把楼道口和一楼窗户全堵死，{foe_side}进一栋拆一栋！", "", ""],
		],
		"MARCH": [
			["tcb_sov_m1", "别走庭院中间！贴着灰楼墙根逐单元往前推进！", "", ""],
		],
	},
	"river": {
		"SPOTTED": [
			["tcb_riv_s1", "桥对面堤坝上冒头了！{dir}方向{dist}米，是{foe_side}！", "", ""],
			["tcb_riv_s2", "{landmark}有人在架机枪！快把桥头封住！", "", ""],
		],
		"SUP": [
			["tcb_riv_u1", "被钉死在桥头了！对岸火力全瞄着桥面扫！", "", ""],
			["tcb_riv_u2", "快往桥墩和河堤底下缩，桥面上一个也站不住！", "", ""],
		],
		"HOLD": [
			["tcb_riv_h1", "桥头堡绝不能丢！丢了桥咱们全得困死在河这边！", "", ""],
			["tcb_riv_h2", "盯着{landmark}！谁敢上桥就给我打成筛子！", "", ""],
		],
		"MARCH": [
			["tcb_riv_m1", "加速过桥！谁也不准在桥中央停步！", "", ""],
		],
	},
	"desert": {
		"SPOTTED": [
			["tcb_des_s1", "{dir}方向沙脊后头扬起尘土了！{dist}米，{foe_side}过来了！", "", ""],
			["tcb_des_s2", "热浪里晃出人影了！就在{landmark}那边！", "", ""],
		],
		"SUP": [
			["tcb_des_u1", "开阔沙地无处可躲！快往低洼沙沟里滚！", "", ""],
			["tcb_des_u2", "土坯墙被打穿了，全是沙灰呛死人！", "", ""],
		],
		"HOLD": [
			["tcb_des_h1", "卡住山口和土墙缺口！别让{foe_side}冲进村里！", "", ""],
		],
		"MARCH": [
			["tcb_des_m1", "顺着沙坡反斜面快跑，拉开间距别给一发炮弹端了！", "", ""],
		],
	},
	"autumn": {
		"SPOTTED": [
			["tcb_aut_s1", "枯林边缘黄叶动了！{dir}方向{dist}米有{foe_side}！", "", ""],
			["tcb_aut_s2", "深沟里藏着人！正顺着沟往{point}摸！", "", ""],
		],
		"SUP": [
			["tcb_aut_u1", "树干被打得木屑乱飞！快滚进旁边深沟里！", "", ""],
		],
		"HOLD": [
			["tcb_aut_h1", "守住林线和沟口！别让他们借秋雾摸到侧翼！", "", ""],
		],
		"MARCH": [
			["tcb_aut_m1", "踩稳脚下泥路，沿树林边缘借影推进，别露在空地上！", "", ""],
		],
	},
	"mall": {
		"SPOTTED": [
			["tcb_mal_s1", "二楼扶梯口有人探头！{dir}方向！", "", ""],
			["tcb_mal_s2", "对面商铺门里闪进去了两个{foe_side}！手雷准备！", "", ""],
		],
		"SUP": [
			["tcb_mal_u1", "中庭火力交错，玻璃渣砸得满头都是！退进商铺！", "", ""],
		],
		"HOLD": [
			["tcb_mal_h1", "封死扶梯口和主通道！谁进中庭就集火点掉！", "", ""],
		],
		"MARCH": [
			["tcb_mal_m1", "逐间清商铺，别把后背留给中庭二楼！", "", ""],
		],
	},
	"infantry": {
		"SPOTTED": [
			["tcb_inf_s1", "巷口贴脸了！{dist}米，{foe_side}步兵压上来了！", "", ""],
		],
		"HOLD": [
			["tcb_inf_h1", "人踩在旗圈里才算数！{mate}，跟我顶进{point}！", "", ""],
		],
		"MARCH": [
			["tcb_inf_m1", "步兵对耗拼的就是节奏，赶紧把{point}抢下来！", "", ""],
		],
	},
	"trench": {
		"SPOTTED": [
			["tcb_trn_s1", "对面雪壕里冒出钢盔了！{dir}方向，{dist}米！", "", ""],
		],
		"HOLD": [
			["tcb_trn_h1", "人在壕在！手雷码在壕沿上，放近了再扔！", "", ""],
		],
		"MARCH": [
			["tcb_trn_m1", "弯腰顺着交通壕往前压，别从平地硬闯！", "", ""],
		],
	},
	"farm": {
		"SPOTTED": [
			["tcb_frm_s1", "对面防风林线里闪出火光了！{dir}方向{dist}米！", "", ""],
		],
		"SUP": [
			["tcb_frm_u1", "开阔雪田全在射界里！趴进雪沟别抬头！", "", ""],
		],
		"MARCH": [
			["tcb_frm_m1", "一口气冲过这片雪田到对面林带，千万别在半路停！", "", ""],
		],
	},
}

# ==============================================================================
# 战区/气候专属双人对话（MAP_PAIRS），由 dialogue_manager._run_pairs() 动态接入
# scope: "winter" | "desert" | "autumn" | "grass" | "capital" | "industrial" | "soviet_city" | "river" | "mall" | "infantry" | "three_way"
# ==============================================================================
const MAP_PAIRS := [
	{"id": "mp_desert_1", "scope": "desert", "need": "SAME", "r": 26.0, "lines": [
		["A", "喂，你水壶里还有水没？我嘴唇裂得直渗血。"],
		["B", "就剩两口温吞水，拿去润润嗓子，别一口闷了。"],
		["A", "这赤沙焦土晒得人发晕，连块树荫都找不着。"],
		["B", "忍着点，等拿下{point}躲进土屋里就能喘口气。"],
	]},
	{"id": "mp_desert_2", "scope": "desert", "need": "SAME", "r": 26.0, "lines": [
		["A", "操，风又起黄沙了，刚才拉枪栓咔咔响。"],
		["B", "拿布把抛壳窗挡一下，待会儿交火卡壳可要命！"],
		["A", "对面肯定也一样看不清，正好借沙尘摸过去。"],
	]},
	{"id": "mp_autumn_1", "scope": "autumn", "need": "SAME", "r": 26.0, "lines": [
		["A", "这秋林子底下全是烂泥，刚才差点把靴子拔掉。"],
		["B", "别踩低洼处，顺着树根和干枯草堆落脚。"],
		["A", "雾这么重，总觉得前头沟里趴着人。"],
		["B", "枪口端平了，先听落叶响再开枪。"],
	]},
	{"id": "mp_grass_1", "scope": "grass", "need": "SAME", "r": 26.0, "lines": [
		["A", "夕阳正好照在脸上，迎着光啥也看不清。"],
		["B", "把帽檐压低半寸，别死盯着太阳那边看。"],
		["A", "要不是枪声不断，这片田埂草坡还挺好看的。"],
		["B", "等打完仗再看风景，现在先盯着对面树篱！"],
	]},
	{"id": "mp_river_1", "scope": "river", "need": "SAME", "r": 26.0, "lines": [
		["A", "前面那座桥光秃秃的，对面机枪肯定早校好点了。"],
		["B", "别硬闯，等烟幕把桥面盖严实了再一口气冲过去。"],
		["A", "要是半路烟散了怎么办？"],
		["B", "那就往桥栏杆死角滚，拼腿速别回头！"],
	]},
	{"id": "mp_capital_1", "scope": "capital", "need": "SAME", "r": 26.0, "lines": [
		["A", "抬头看，那座大圆顶就是首都议会吧？"],
		["B", "嗯，打下来这场仗差不多就翻篇了。"],
		["A", "广场这么宽，冲过去少不了得掉层皮。"],
		["B", "所以别瞎冲，沿着大理石柱子和外围建筑一步步咬进去。"],
	]},
	{"id": "mp_ind_1", "scope": "industrial", "need": "SAME", "r": 26.0, "lines": [
		["A", "这厂区回声太邪门了，根本听不出枪声从哪边打来的！"],
		["B", "别光靠耳朵，看地上火星子和钢架上的弹孔方向！"],
		["A", "刚才一颗跳弹差点削着我耳垂过去。"],
		["B", "离铁皮和钢梁远点，老实贴着混凝土柱子打。"],
	]},
	{"id": "mp_soviet_1", "scope": "soviet_city", "need": "SAME", "r": 26.0, "lines": [
		["A", "一排排一模一样的灰板楼，我早绕晕方向了。"],
		["B", "记着烟柱方向和{point}方位，别在庭院里打转。"],
		["A", "每扇黑洞洞的窗户都像架着狙击枪似的。"],
		["B", "别停在路中央发呆，进楼道清完一层再换下一栋！"],
	]},
	{"id": "mp_mall_1", "scope": "mall", "need": "SAME", "r": 24.0, "lines": [
		["A", "满地碎玻璃，走一步脆响一声，根本没法悄悄摸过去。"],
		["B", "干脆别藏脚步了，扔颗手雷先清前头商铺！"],
		["A", "留神二楼扶梯口，刚才好像有人影一闪。"],
		["B", "我仰头架着扶梯，你贴着墙根冲进店里！"],
	]},
	{"id": "mp_infantry_1", "scope": "infantry", "need": "SAME", "r": 24.0, "lines": [
		["A", "这局既没空袭也没重炮，全靠咱们步兵肉搏了。"],
		["B", "挺好，至少不用老提防天上突然砸下来一发重磅航弹。"],
		["A", "话是这么说，手雷和弹匣可得省着点花。"],
		["B", "放心，互相架好枪，一步步把旗圈踩稳！"],
	]},
	{"id": "mp_three_way_1", "scope": "three_way", "need": "SAME", "r": 28.0, "lines": [
		["A", "操，三家混战！刚才左翼和右翼打的根本不是同一伙人！"],
		["B", "看清袖标再扣扳机，也别把后背亮给任何一方！"],
		["A", "他们俩要是先掐起来，咱们是不是能捡个漏？"],
		["B", "少做美梦，盯紧{point}，等他们拼残了再压上去！"],
	]},
]

# ==============================================================================
# AI 指挥链按战区切换的连/排级台词（按 id -> terrain -> region -> biome 优先级匹配）
# 支持自动注入 {map} {title} {landmark} {weather} 以及事件自带 {pt} {main} {pi} {dir} {r}
# ==============================================================================
const CHAIN_MAP_LINES := {
	"capital": {
		"co_main_effort": [
			"全连听令：「{title}」决战开启！{main}排直插{pt}，其余排封锁议会外围！",
			"{main}排沿主干道强攻{pt}，其余各排抢占广场侧翼掩护！",
		],
		"co_push": [
			"全连向议会中枢压进，外围村镇与{landmark}互相策应！",
			"这里是首都核心区，寸土必争，绝不让对面站稳广场！",
		],
		"co_urgent_cap": [
			"战局告急！全连甩开缠斗，死磕首都核心据点{pt}！",
			"「{title}」不容有失！立刻强攻{pt}夺回主动！",
		],
		"field_entrench": [
			"广场火力太猛，各班就地依托弹坑与{landmark}筑垒稳住！",
		],
		"take_clean": [
			"{pt}已控稳！立即在{landmark}建立环形防线，防敌反扑广场！",
		],
		"last_stand_hold": [
			"身后就是首都中枢！全连钉死在「{title}」，一步不退！",
		],
	},
	"industrial": {
		"co_main_effort": [
			"{main}排切入厂区主攻{pt}，其余各排封死车间侧翼通道！",
			"工业区近战密集，{main}排沿{landmark}推进{pt}，注意跳弹与楼上冷枪！",
		],
		"co_push": [
			"各排沿厂房钢架推进，死死卡住货场和主车间通道！",
			"工业区跳弹多、转角密，压制班封住厂窗后再突击！",
		],
		"co_urgent_cap": [
			"分数落后！全连放弃外围对射，强插厂区枢纽{pt}！",
			"别在货场磨蹭了！全连穿厂直扑{pt}！",
		],
		"field_entrench": [
			"车间通道被封死，就地依托混凝土柱与货垛构筑临时防线！",
		],
		"take_clean": [
			"拿下{pt}！立刻封住车间大门与天桥制高点！",
		],
		"go_flank": [
			"正面厂房太硬，突击班从{dir}翼绕过{landmark}切他们后路！",
		],
	},
	"river": {
		"co_main_effort": [
			"夺桥者得战局！{main}排烟幕掩护强夺{pt}，其余排封锁对岸火力！",
			"{main}排直扑{landmark}方向抢占{pt}，各排确保桥头通道畅通！",
		],
		"co_push": [
			"控制桥头就是控制战局！烟幕掩护，抢下桥面立即扩防！",
			"河网分割兵力，各排不要分散，集中突破最近桥梁！",
		],
		"co_urgent_cap": [
			"没时间磨蹭了！强渡夺桥，死也要把{pt}抢回来！",
			"全连压向{landmark}强渡抢占{pt}，绝不能被锁死在河岸！",
		],
		"field_entrench": [
			"桥头火力太密，各班在岸堤就地挖壕卡死渡口！",
		],
		"take_clean": [
			"桥头与{pt}到手！立刻前出建立桥头堡防线！",
		],
		"last_stand_hold": [
			"背水一战！死守桥头与河堤，绝不放对面过河一步！",
		],
	},
	"soviet_city": {
		"co_main_effort": [
			"「{title}」逐栋清理！{main}排主攻{pt}，其余排封死中庭与侧翼楼道！",
		],
		"co_push": [
			"灰楼迷宫易守难攻，各排步坦协同，逐栋推进莫脱节！",
			"盯死对面预制板楼二三层窗口，别让主力暴露在庭院中央！",
		],
		"co_urgent_cap": [
			"比分咬得紧！穿院强攻{pt}，拿不下别停！",
		],
		"field_entrench": [
			"中庭被交叉火力锁死，就地依托断墙与楼道口构筑临时阵地！",
		],
		"take_clean": [
			"{pt}楼群肃清！立刻占领高层窗口控制周边街区！",
		],
	},
	"mall": {
		"co_main_effort": [
			"室内血战！{main}排沿商铺长廊强攻{pt}，其余排封锁二楼扶梯口！",
		],
		"co_push": [
			"室内交火极快，各排卡住扶梯口与商铺转角，手雷开路！",
			"严禁在中庭开阔地扎堆，分两翼沿着店面墙根推进！",
		],
		"co_urgent_cap": [
			"分数掉太快！手雷开道，全连强冲中庭抢下{pt}！",
		],
		"take_clean": [
			"{pt}已肃清！卡死走廊与扶梯，严防从商铺盲区反扑！",
		],
	},
	"infantry": {
		"co_main_effort": [
			"纯步硬仗！{main}排打头阵踩实{pt}旗圈，其余排近距火力掩护！",
		],
		"co_push": [
			"本场步兵制胜！各排加快节奏踩旗，保存体力打近战！",
			"无重炮无空袭，全靠各班交叉掩护与手雷撕开防线！",
		],
		"co_urgent_cap": [
			"步兵进圈才算占领！全连拼命压进{pt}，绝不恋战！",
		],
	},
	"desert": {
		"co_main_effort": [
			"沙原开阔，{main}排先打烟幕再突击{pt}，其余排抢占{landmark}压制！",
		],
		"co_push": [
			"戈壁遮蔽稀少，全连多打烟幕、借地形反斜面跃进！",
			"注意长射界冷炮与装甲偷袭，各排拉开战斗间距！",
		],
		"co_urgent_cap": [
			"别在沙原上对射耗时间了！打烟强冲，一口气拿下{pt}！",
		],
		"field_entrench": [
			"沙原无遮无挡，推进受阻就地垒沙袋挖坑顶住！",
		],
		"last_stand_charge": [
			"沙海无处可退！全连迎着热浪反冲，拉他们一起陪葬！",
		],
	},
	"autumn": {
		"co_main_effort": [
			"借秋林与深沟隐蔽接近！{main}排突击{pt}，其余排严防林线绕后！",
		],
		"co_push": [
			"秋林雾薄沟深，各排严防敌军借林线与沟壑侧翼渗透！",
			"泥地减缓推进速度，稳步推进切忌车步脱节！",
		],
		"co_urgent_cap": [
			"顾不上泥路了！全连穿林抢点，把{pt}夺回来！",
		],
		"field_entrench": [
			"林线火力封锁，就地依托沟壑与枯木筑垒防反扑！",
		],
	},
	"farm": {
		"co_main_effort": [
			"{main}排先抢占防风林带压制，再越雪田夺取{pt}！",
		],
		"co_push": [
			"雪原旷野遮蔽少，各排务必控制树线，依托旧壕稳步前压！",
		],
		"field_entrench": [
			"旷野遭压制，立即就地挖雪壕建立临时防御线！",
		],
	},
	"winter_front": {
		"co_main_effort": [
			"{main}排沿战壕与村屋强攻{pt}，其余排侧翼封锁雪地开阔线！",
		],
		"co_push": [
			"顶着{weather}稳步前压，先占村屋与深壕再图推进！",
		],
		"field_entrench": [
			"正面火力封锁，各班就地破开冻土挖壕稳住防线！",
		],
		"last_stand_hold": [
			"冻土铁线寸步不让！守住脚下战壕到最后一发子弹！",
		],
	},
	"grass_open": {
		"co_main_effort": [
			"利用田埂与树篱掩护！{main}排直取{pt}，其余排注意夕阳逆光侧翼！",
		],
		"co_push": [
			"趁天色未暗把阵线推过{landmark}，留意灌木丛里的伏兵！",
		],
		"field_entrench": [
			"草坡火力太密，就地依托田埂矮墙挖坑稳住！",
		],
	},
}

# 按气候隔离的空闲模板碎片（替代旧 IDLE_B 中的雪地/寒冷混搭）
const BIOME_IDLE_B := {
	"winter": [
		"这鬼天气真让人没脾气", "靴子全湿透了", "电台全是杂音", "手都快冻僵了",
		"腿快没知觉了", "枪凉得握不住", "肚子早就空了", "风吹得眼睛睁不开",
		"头盔带勒得头疼", "这防弹衣沉得要命", "雪全灌进领口里了", "浑身上下哪儿都冷",
	],
	"desert": [
		"这鬼日头真毒", "鞋里全灌进沙子了", "电台全是杂音", "喉咙干得直冒火",
		"汗全糊在眼睛里了", "枪管烫得不敢碰", "肚子早就空了", "黄沙吹得睁不开眼",
		"头盔带勒得头疼", "这防弹衣闷得像蒸笼", "水壶快见底了", "浑身又燥又渴",
	],
	"autumn": [
		"这阴冷天真让人没脾气", "靴子全陷泥里了", "电台全是杂音", "风往领口里直钻",
		"腿沾满泥重得要命", "衣服湿漉漉贴背上", "肚子早就空了", "雾大得看不太清",
		"头盔带勒得头疼", "这防弹衣沉得要命", "满地枯叶踩得咔嚓响", "潮气钻进骨头缝了",
	],
	"grass": [
		"这闷热风吹得人烦躁", "鞋里全是草籽土渣", "电台全是杂音", "夕阳晃得眼睛酸",
		"荒草划得小腿生疼", "肚子早就空了", "风里全是火药味", "头盔带勒得头疼",
		"这防弹衣沉得要命", "天快擦黑了视线变差",
	],
}

static var _weather_script: Variant = null
static var _weather_loaded := false


static func _flag(obj: Object, key: String) -> bool:
	var v: Variant = obj.get(key)
	return bool(v) if v != null else false


static func _int_prop(obj: Object, key: String, def: int) -> int:
	var v: Variant = obj.get(key)
	if v is int or v is float:
		return int(v)
	return def


static func _str_prop(obj: Object, key: String) -> String:
	var v: Variant = obj.get(key)
	if v is String or v is StringName:
		return String(v)
	return ""


## 根据运行中的 game.cfg 返回完整战区情报字典（带 id/name/title/biome/terrain/region/tag/landmarks/brief/dusk/code）
static func detect(game: Node) -> Dictionary:
	if game == null or not is_instance_valid(game):
		return _make("custom", "", false)
	var cfg_v: Variant = game.get("cfg")
	if cfg_v == null or not is_instance_valid(cfg_v as Object):
		return _make("custom", "", false)
	var cfg := cfg_v as Object
	var code := _str_prop(cfg, "mapgen").strip_edges().to_upper()
	var is_dusk := false

	# 1. 优先识别显式布尔标志（注意 SandboxGround.configure 的重叠标志顺序！）
	if _flag(cfg, "capital"):
		return _make("capital", code, is_dusk)
	if _flag(cfg, "real_autumn"):
		return _make("real_autumn", code, is_dusk)
	if _flag(cfg, "autumn"):
		return _make("autumn", code, is_dusk)
	if _flag(cfg, "desert_river"):
		return _make("desert_river", code, is_dusk)
	if _flag(cfg, "desert_map"):
		return _make("desert_map", code, is_dusk)
	if _flag(cfg, "soviet_city"):
		return _make("soviet_city", code, is_dusk)
	if _flag(cfg, "industrial_town"):
		return _make("industrial_town", code, is_dusk)
	if _flag(cfg, "city_assault"):
		return _make("city_assault", code, is_dusk)
	if _flag(cfg, "real_east"):
		return _make("real_east", code, is_dusk)
	if code == WILD_FLANK_CODE:
		return _make("city_works", code, is_dusk)

	# 2. 步兵围城 / 商场 / 随机生成图（解析 MapGen 编码首字母 W/A/D 与特征）
	if _flag(cfg, "infantry") or (code.length() >= 3 and code.find("U") in [2, 3]):
		var b := _biome_from_code(code, cfg)
		if code.find("-M") >= 0:
			var md := _make("mall", code, is_dusk)
			md["biome"] = b
			md["tag"] = _biome_zh(b) + " · 巨型商场"
			return md
		var id_d := _make("infantry_city", code, is_dusk)
		id_d["biome"] = b
		var has_river := code.find("-R1") >= 0 or code.find("-R2") >= 0
		id_d["tag"] = _biome_zh(b) + (" · 步战河城" if has_river else " · 纯步巷战")
		if b == "desert":
			id_d["title"] = "炽沙步围"
		elif b == "autumn":
			id_d["title"] = "秋巷肉搏"
		id_d["display"] = "%s ·「%s」" % [String(id_d["name"]), String(id_d["title"])]
		return id_d

	var sg := _int_prop(cfg, "sandbox_ground", -1)
	if sg == 3:
		return _make("frontline", code, is_dusk)

	if code != "":
		var gb := _biome_from_code(code, cfg)
		var c_parts := code.split("-")
		if c_parts.size() >= 4:
			var flags_tok := String(c_parts[c_parts.size() - 2])
			is_dusk = flags_tok.find("D") >= 0
		var key := "gen_winter"
		if gb == "autumn":
			key = "gen_autumn"
		elif gb == "desert":
			key = "gen_desert"
		var gd := _make(key, code, is_dusk)
		# 叠加地图特征动态修正称号、地区键与地形标签
		if code.find("-R1") >= 0 or code.find("-R2") >= 0:
			gd["terrain"] = "river"
			gd["region"] = "river"
			gd["landmarks"] = ["主桥桥头", "河岸堤坝", "急流渡口", "河畔掩体"]
			gd["tag"] = _biome_zh(gb) + " · 河网渡桥"
			if gb == "winter":
				gd["title"] = "冰河断桥"
			elif gb == "autumn":
				gd["title"] = "秋江渡口"
			else:
				gd["title"] = "沙洲铁桥"
		elif code.find("I") >= 0 and code.find("I0") < 0:
			gd["terrain"] = "industrial"
			gd["region"] = "industrial"
			gd["landmarks"] = ["主车间", "大烟囱", "货场堆垛", "钢架通道"]
			gd["tag"] = _biome_zh(gb) + " · 重工城郭"
			if gb == "winter":
				gd["title"] = "霜铁厂城"
			elif gb == "autumn":
				gd["title"] = "锈烟秋城"
			else:
				gd["title"] = "黄沙炼厂"
		elif code.find("C2") >= 0 or code.find("C3") >= 0:
			gd["terrain"] = "urban"
			gd["region"] = "soviet_urban"
			gd["tag"] = _biome_zh(gb) + " · 双城战区"
		if is_dusk:
			gd["tag"] = String(gd["tag"]) + " · 暮色"
		gd["display"] = "%s ·「%s」" % [String(gd["name"]), String(gd["title"])]
		return gd

	# 3. 经典布局 × 风格映射（MatchConfig.Layout: 0=COUNTRY 1=CITY 2=RIVERS 3=FARMLAND 4=TOWNS 5=VILLAGES）
	#    （MatchConfig.Style: 0=PROTOTYPE 1=DESERT 2=GRASS 3=SNOW）
	var layout := _int_prop(cfg, "layout", 0)
	var style := _int_prop(cfg, "style", 3)
	match layout:
		4:
			return _make("towns" if style == 3 else "desert_towns", code, is_dusk)
		5:
			return _make("villages", code, is_dusk)
		3:
			return _make("snow_farms", code, is_dusk)
		2:
			return _make("rivers", code, is_dusk)
		1:
			return _make("city_assault", code, is_dusk)
		0:
			if style == 1:
				return _make("desert_towns", code, is_dusk)
			if style == 2:
				return _make("countryside", code, is_dusk)
			if style == 3:
				return _make("towns", code, is_dusk)
	return _make("custom", code, is_dusk)


static func _biome_from_code(code: String, cfg: Object) -> String:
	if code.length() >= 1:
		var ch := code.substr(0, 1)
		if ch == "W":
			return "winter"
		if ch == "A":
			return "autumn"
		if ch == "D":
			return "desert"
	var st := _int_prop(cfg, "style", 3)
	match st:
		1:
			return "desert"
		2:
			return "grass"
		_:
			return "winter"


static func _biome_zh(b: String) -> String:
	match b:
		"winter":
			return "冬"
		"autumn":
			return "秋"
		"desert":
			return "沙"
		"grass":
			return "草"
		_:
			return "战"


static func _make(id: String, code: String, dusk: bool) -> Dictionary:
	var src: Dictionary = MAPS.get(id, MAPS["custom"])
	var out: Dictionary = src.duplicate(true)
	out["id"] = id
	out["code"] = code
	out["dusk"] = dusk
	out["display"] = "%s ·「%s」" % [String(out["name"]), String(out["title"])]
	return out


## 读取原版 Weather.strength 结合气候返回动态天气词
static func weather_word(info: Dictionary) -> String:
	if not _weather_loaded:
		_weather_loaded = true
		if ResourceLoader.exists("res://scripts/fx/weather.gd"):
			_weather_script = load("res://scripts/fx/weather.gd")
	var w_str := 0.45
	if _weather_script != null:
		var v: Variant = (_weather_script as Object).get("strength")
		if v is float or v is int:
			w_str = float(v)
	var bio := String(info.get("biome", "winter"))
	var dusk := bool(info.get("dusk", false))
	match bio:
		"winter":
			if w_str >= 0.65:
				return "暴风雪"
			if w_str >= 0.40:
				return "刺骨寒风"
			return "凛冽雪风"
		"desert":
			if w_str >= 0.65:
				return "强沙尘暴"
			if w_str >= 0.42:
				return "灼热风沙"
			return "干热烈日"
		"autumn":
			if w_str >= 0.60:
				return "冷雨秋风"
			if dusk:
				return "暮秋阴雾"
			return "阴冷秋雾"
		"grass":
			if w_str >= 0.55:
				return "疾风暮色"
			return "微风夕照"
		_:
			return "阵风"


## 随机取当前战区一个具象地标词
static func landmark_of(info: Dictionary) -> String:
	var arr: Variant = info.get("landmarks", [])
	if arr is Array and not (arr as Array).is_empty():
		var a := arr as Array
		return String(a[randi() % a.size()])
	return "前沿阵地"


## 返回当前战区对应的地区王牌称号数组
static func region_ace_pool(info: Dictionary, role: String) -> Array:
	var reg := String(info.get("region", ""))
	if reg != "" and REGION_ACE_TITLES.has(reg):
		var rd: Dictionary = REGION_ACE_TITLES[reg]
		if rd.has(role):
			return rd[role]
	return []


## 返回当前战区对应的地区溢出前缀数组
static func region_overflow_prefixes(info: Dictionary) -> Array:
	var reg := String(info.get("region", ""))
	if reg != "" and REGION_OVERFLOW_PREFIXES.has(reg):
		return REGION_OVERFLOW_PREFIXES[reg]
	return []


## 给 command_chain 选取地图专属台词池（按 id -> terrain -> region -> biome 优先级匹配）
static func chain_lines_for(info: Dictionary, ev: String) -> Array:
	if info.is_empty():
		return []
	for k_name in ["id", "terrain", "region", "biome"]:
		var kv := String(info.get(k_name, ""))
		if kv != "" and CHAIN_MAP_LINES.has(kv):
			var tbl: Dictionary = CHAIN_MAP_LINES[kv]
			if tbl.has(ev):
				return tbl[ev]
	return []


## 返回当前战区的专属环境台词（按 id -> terrain）
static func terrain_env_for(info: Dictionary) -> Array:
	if info.is_empty():
		return []
	var mid := String(info.get("id", ""))
	if mid != "" and TERRAIN_ENV.has(mid):
		return TERRAIN_ENV[mid]
	var ter := String(info.get("terrain", ""))
	if ter != "" and TERRAIN_ENV.has(ter):
		return TERRAIN_ENV[ter]
	return []


## 返回当前战区的专属战斗台词（按 id -> terrain -> biome）
static func terrain_combat_for(info: Dictionary, pool: String) -> Array:
	if info.is_empty():
		return []
	for k_name in ["id", "terrain", "biome"]:
		var kv := String(info.get(k_name, ""))
		if kv != "" and TERRAIN_COMBAT.has(kv):
			var tbl: Dictionary = TERRAIN_COMBAT[kv]
			if tbl.has(pool):
				return tbl[pool]
	return []


## 返回适合当前战区（以及是否三方混战）的专属双人对话列表
static func pairs_for(info: Dictionary, three_way: bool = false) -> Array:
	var out: Array = []
	var mid := String(info.get("id", ""))
	var ter := String(info.get("terrain", ""))
	var bio := String(info.get("biome", ""))
	for p in MAP_PAIRS:
		var sc := String((p as Dictionary).get("scope", ""))
		if sc == "three_way":
			if three_way:
				out.append(p)
		elif sc == mid or sc == ter or sc == bio:
			out.append(p)
	return out
