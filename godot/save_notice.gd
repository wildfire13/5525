extends PanelContainer
## Transient presentation only: no input capture and no changes to save handling.
const Tokens=preload("res://ui_tokens.gd")
const Grid=preload("res://screen_grid.gd")
const UiMotion=preload("res://ui_motion.gd")
var caption: Label
var fade: Tween
var dismiss_after_action: String=""
var footer_space: Control
var line_width := 0.0
var message_text := ""
var fitted_size := Vector2.ZERO
func _ready():
	mouse_filter=Control.MOUSE_FILTER_IGNORE;z_index=100
	var style=Tokens.elevate(Tokens.box(Tokens.NOTICE_BG,Tokens.NOTICE_BORDER,Tokens.RADIUS_SM,Tokens.SPACE_MD,Tokens.BORDER_WIDTH),10,4.0,Tokens.SHADOW_ELEVATED)
	style.content_margin_top=Tokens.SPACE_XS
	style.content_margin_bottom=Tokens.SPACE_XS
	add_theme_stylebox_override("panel",style)
	caption=Label.new();caption.add_theme_color_override("font_color",Tokens.INK_INVERSE);caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;caption.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;caption.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(caption);hide();set_process(false)
	caption.add_theme_constant_override("line_spacing",0)
func display(message: String,path: String="",until_action: String=""):
	dismiss_after_action=until_action
	if is_instance_valid(fade):fade.kill()
	message_text = message
	fitted_size = Vector2.ZERO
	caption.remove_theme_font_size_override("font_size")
	caption.text=message;tooltip_text=path
	line_width=_line_width()
	show();place();set_process(true)
	if UiMotion.is_reduced(self):
		modulate.a=1.0;scale=Vector2.ONE
		fade=create_tween();fade.tween_interval(5.0);fade.tween_callback(_hide_notice)
		return
	pivot_offset=size*0.5;modulate.a=0.0;scale=Vector2(0.975,0.975)
	fade=create_tween()
	fade.tween_property(self,"modulate:a",1.0,UiMotion.BASE).set_trans(UiMotion.TRANS).set_ease(UiMotion.EASE)
	fade.parallel().tween_property(self,"scale",Vector2.ONE,UiMotion.BASE).set_trans(UiMotion.TRANS).set_ease(UiMotion.EASE)
	fade.tween_interval(5.0)
	fade.tween_property(self,"modulate:a",0.0,UiMotion.EMPHASIS).set_trans(UiMotion.TRANS).set_ease(UiMotion.EASE)
	fade.tween_callback(_hide_notice)
func _hide_notice():
	hide();set_process(false)
	if is_instance_valid(footer_space):footer_space.hide()
	var ui=get_parent()
	if ui.top.visible:ui.tutorial_guide._layout()
func dismiss():
	if is_instance_valid(fade):fade.kill()
	fade=null;caption.text="";tooltip_text="";modulate.a=1;_hide_notice()
# Follow the current screen, not the page that triggered the notification.
func place():
	if not visible:return
	var ui=get_parent()
	var banner=ui.tutorial_guide.banner
	var guided=is_instance_valid(banner) and banner.is_visible_in_tree()
	var area=Grid.cell_rect(ui.size,4,0,4,1)
	if ui.top.visible:
		if guided:
			ui.tutorial_guide._layout()
			area=Grid.cell_rect(ui.size,3,0,3,1)
		else:
			area=Grid.cell_rect(ui.size,3,0,6,1)
	else:
		area=ui.mock_shell.header_overlay(area)
	# A tutorial already owns the header, or a long summary needs more room.
	# Reserve the right of the footer in the HBox, keeping party/status active.
	var needs_footer=not ui.top.visible and (guided or ui.page=="dispatch" or line_width>area.size.x)
	if needs_footer:
		if not is_instance_valid(footer_space):
			footer_space=Control.new()
			footer_space.mouse_filter=Control.MOUSE_FILTER_IGNORE
			ui.footer.get_parent().add_child(footer_space)
		var cells=clampi(ceili(line_width*10.0/maxf(1,ui.size.x)),3,7)
		area=Grid.cell_rect(ui.size,10-cells,9,cells,1)
		footer_space.custom_minimum_size.x=area.size.x
	if is_instance_valid(footer_space):footer_space.visible=needs_footer
	# Direct child of the full-screen root. Do not invert a moving scale pivot.
	if fitted_size != area.size:
		_fit_message(area.size)
	size=area.size
	pivot_offset=size*0.5
	position=area.position

# Wrap at field boundaries first, including on transitions while the notice is live.
func _fit_message(area: Vector2) -> void:
	fitted_size = area
	var room := area - get_theme_stylebox("panel").get_minimum_size()
	var font := caption.get_theme_font("font")
	caption.remove_theme_font_size_override("font_size")
	var normal := caption.get_theme_font_size("font_size")
	for pixels in range(normal, Tokens.FONT_SM - 1, -1):
		var rows := PackedStringArray()
		for line in message_text.split("\n"):
			var row := ""
			for field in line.split(" ／ "):
				var joined := field if row.is_empty() else row + " ／ " + field
				if not row.is_empty() and font.get_string_size(joined, 0, -1, pixels).x > room.x:
					rows.append(row)
					row = field
				else:
					row = joined
			rows.append(row)
		var body := "\n".join(rows)
		var measured := font.get_multiline_string_size(body, 0, room.x, pixels)
		if measured.y <= room.y and measured.x <= room.x or pixels == Tokens.FONT_SM:
			caption.add_theme_font_size_override("font_size", pixels)
			caption.text = body
			return

func _line_width() -> float:
	var font=caption.get_theme_font("font")
	var longest=0.0
	for line in caption.text.split("\n"):
		longest=maxf(longest,font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,caption.get_theme_font_size("font_size")).x)
	return longest+get_theme_stylebox("panel").get_minimum_size().x

func _process(_delta):
	if not visible:set_process(false);return
	place()
