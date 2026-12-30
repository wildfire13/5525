extends PanelContainer
## Transient presentation only: no input capture and no changes to save handling.
const Tokens=preload("res://ui_tokens.gd")
const Grid=preload("res://screen_grid.gd")
const UiMotion=preload("res://ui_motion.gd")
var caption: Label
var fade: Tween
var dismiss_after_action: String=""
var _use_header := false
var _use_footer := false
var _placed_size := Vector2.ZERO
func _ready():
	mouse_filter=Control.MOUSE_FILTER_IGNORE;z_index=100
	var style=Tokens.elevate(Tokens.box(Tokens.NOTICE_BG,Tokens.NOTICE_BORDER,Tokens.RADIUS_SM,Tokens.SPACE_MD,Tokens.BORDER_WIDTH),10,4.0,Tokens.SHADOW_ELEVATED)
	add_theme_stylebox_override("panel",style)
	caption=Label.new();caption.add_theme_color_override("font_color",Tokens.INK_INVERSE);caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;caption.vertical_alignment=VERTICAL_ALIGNMENT_CENTER;caption.clip_text=true;caption.mouse_filter=Control.MOUSE_FILTER_IGNORE;add_child(caption);hide();set_process(false)
func display(message: String,path: String="",until_action: String="",use_footer:=false,use_header:=false):
	_use_header=use_header
	_use_footer=use_footer
	dismiss_after_action=until_action
	if is_instance_valid(fade):fade.kill()
	caption.text=message;tooltip_text=path;show();_placed_size=Vector2.ZERO;place();set_process(true)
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
func dismiss():
	if is_instance_valid(fade):fade.kill()
	fade=null;caption.text="";tooltip_text="";modulate.a=1;hide();set_process(false)
func place():
	if not visible:return
	var parent_size: Vector2=get_parent().size
	# The header is rebuilt on page changes. Follow its spare width through
	# the entire fade, including a switch to the ability tabs.
	if _use_header:
		Grid.place(self,get_parent().mock_shell.header_overlay(Grid.cell_rect(parent_size,4,0,4,1)))
		return
	if parent_size==_placed_size:return
	_placed_size=parent_size
	# Dispatch reserves row 9 for its empty footer. Keep all tab rows exposed.
	Grid.place(self,Grid.cell_rect(parent_size,2,9,6,1) if _use_footer else Grid.cell_rect(parent_size,3,1,4,1))
func _process(_delta):
	if not visible:set_process(false);return
	place()
