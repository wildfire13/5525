extends Label

var target_hour := -1
var shown_hour := 0.0
var motion: Tween

func _init():
	name="WorldClock"
	custom_minimum_size=Vector2(148,44)
	size_flags_vertical=Control.SIZE_SHRINK_CENTER
	horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	mouse_filter=Control.MOUSE_FILTER_IGNORE

static func is_day(hour: int) -> bool:
	return posmod(hour,24)>=6 and posmod(hour,24)<18

static func hour_text(hour: int) -> String:
	return "%02d:00" % posmod(hour,24)

func set_world_time(hour: int, instant: bool):
	if hour==target_hour and not instant:return
	if motion:motion.kill()
	var previous:=target_hour
	target_hour=hour
	text="%s %s" % ["昼" if is_day(hour) else "夜",hour_text(hour)]
	if instant or previous<0 or hour<=previous:
		_show_hour(hour)
	else:
		motion=create_tween()
		motion.tween_method(_show_hour,shown_hour,float(hour),clampf((hour-shown_hour)*0.48,0.48,2.4))

func _show_hour(value: float):
	shown_hour=value
	queue_redraw()

func _draw():
	var center:=Vector2(21,size.y/2)
	var ink:=get_theme_color("font_color")
	draw_arc(center,19,0,TAU,64,ink,1.6,true)
	for i in 12:
		var direction:=Vector2.UP.rotated(i*TAU/12)
		draw_line(center+direction*(14 if i%3==0 else 16),center+direction*18,ink,1.2,true)
	draw_line(center,center+Vector2.UP.rotated(shown_hour*TAU/12)*10,ink,3.0,true)
	draw_line(center,center+Vector2.UP.rotated(shown_hour*TAU)*15,ink,1.6,true)
	draw_circle(center,2,ink)
