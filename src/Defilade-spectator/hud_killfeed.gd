extends Label
const FILTERS := ["全部","装甲","王牌与晋升","仅友方高亮"]
var rows := []
var mode := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size",13)
	add_theme_color_override("font_color",Color("#f3dfb0"))
	add_theme_color_override("font_outline_color",Color("#101419"))
	add_theme_constant_override("outline_size",5)
	add_theme_constant_override("line_spacing",4)
	clip_text = true
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.058,0.054,0.048,0.70)
	bg.border_color = Color(1.0,1.0,1.0,0.12)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(7)
	bg.content_margin_left = 11
	bg.content_margin_right = 11
	bg.content_margin_top = 6
	bg.content_margin_bottom = 6
	add_theme_stylebox_override("normal",bg)

func push(msg: String, kind: String, friendly: bool, special: bool) -> void:
	rows.push_front([Time.get_ticks_msec(),msg,kind,friendly,special])
	if rows.size()>40:
		rows.pop_back()

func render(frame: Vector2, anchor: Control, enabled: bool) -> void:
	var now := Time.get_ticks_msec()
	while not rows.is_empty() and now-int(rows.back()[0])>10500:
		rows.pop_back()
	var lines := PackedStringArray()
	for row in rows:
		if mode==1 and row[2]!="2":
			continue
		if mode==2 and not row[4]:
			continue
		if mode==3 and not row[3]:
			continue
		lines.append(("◆ " if row[4] else "· ")+str(row[1]))
		if lines.size()==5:
			break
	text = "\n".join(lines)
	visible = enabled and not lines.is_empty()
	if not visible:
		return
	size = Vector2(minf(355.0,frame.x-20.0),get_minimum_size().y)
	position = Vector2(14,frame.y-164-size.y)
	if is_instance_valid(anchor) and anchor.is_visible_in_tree():
		var box := anchor.get_global_rect()
		var px := box.position.x-size.x-12.0
		if px>=8:
			position = Vector2(px,clampf(box.end.y-size.y,6,frame.y-size.y))
		else:
			position.y = maxf(6,box.position.y-size.y-6)
