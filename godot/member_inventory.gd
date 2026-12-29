extends RefCounted
## Shared inventory controls. Each screen supplies its own selection and actions.
const Tokens=preload("res://ui_tokens.gd")
static func add_filter(ui, parent, member, selected_filter: String, changed: Callable) -> OptionButton:
	var filter=OptionButton.new()
	Tokens.apply_button_size(filter,Tokens.BUTTON_MD,false)
	parent.add_child(filter)
	var choices=[["all","すべて"],["items","消耗品・荷物"]]
	for slot in member.get("equipmentSlots",[]):
		choices.append([slot.slot,slot.label])
	for choice in choices:
		filter.add_item(choice[1])
		filter.set_item_metadata(filter.item_count-1,choice[0])
		if choice[0]==selected_filter:filter.select(filter.item_count-1)
	filter.item_selected.connect(func(index):changed.call(str(filter.get_item_metadata(index))))
	return filter

static func matches(entry: Dictionary, selected_filter: String) -> bool:
	if selected_filter=="all":return true
	if selected_filter=="items":return entry.kind!="equipment"
	return entry.get("equipSlots",[]).any(func(option):return option.slot==selected_filter)

static func add_row(ui, parent, entry: Dictionary, on_pressed: Callable, selected: bool, disabled: bool, click_details:=true, show_totals:=true, stacked:=false) -> Button:
	var button=ui.button(parent,"" if show_totals else str(entry.name),on_pressed,disabled)
	button.alignment=HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y=Tokens.BUTTON_LG
	button.clip_text=true
	button.tooltip_text=str(entry.name)
	var icon=ui.icons.equipment(entry) if entry.kind=="equipment" else "items" if entry.kind=="quest" else str(entry.id)
	button.icon=ui.icons.texture(icon)
	button.expand_icon=true
	button.add_theme_constant_override("icon_max_width",40)
	if show_totals:
		var count=int(entry.count)
		var weight=entry.get("definition",{}).get("weight",entry.get("weight"))
		var total=str(snappedf(float(weight)*count,0.01)).trim_suffix(".0") if weight!=null else "不明"
		var line=HBoxContainer.new();line.name="Row"
		line.add_theme_constant_override("separation",Tokens.SPACE_SM)
		line.mouse_filter=Control.MOUSE_FILTER_IGNORE
		button.add_child(line)
		line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		line.offset_left=button.get_theme_constant("icon_max_width")+Tokens.SPACE_LG
		line.offset_right=-Tokens.SPACE_SM
		var title=Label.new()
		title.name="ItemName";title.text=str(entry.name)
		title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		title.clip_text=true
		line.add_child(title)
		if stacked:
			title.text=title.text.replace("＋","＋\u2060")+"\n×%d　Wt %s" % [count,total]
			# Keep the enhancement suffix readable beside the guild transfer button.
			title.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
			title.text_overrun_behavior=TextServer.OVERRUN_NO_TRIMMING
			title.clip_text=false
			var fit_row=func():
				button.custom_minimum_size.y=maxf(Tokens.BUTTON_LG,title.get_minimum_size().y+Tokens.SPACE_SM)
			title.minimum_size_changed.connect(fit_row)
			fit_row.call()
		else:
			add_value(parent,line,"Count","×%d" % count)
			add_value(parent,line,"Weight","Wt "+total)
		button.accessibility_name="%s　×%d　Wt %s" % [entry.name,count,total]
	ui.mark_selected(button,selected)
	if click_details:preload("res://equipment_tooltip.gd").bind_details(button,ui,entry)
	else:preload("res://equipment_tooltip.gd").bind_hover(button,entry,ui.campaign())
	return button

static func add_value(list: Control,line: HBoxContainer,node_name: String,value: String):
	var label=Label.new()
	label.name=node_name;label.text=value
	label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(label)
	# Rows are separate drag targets; share the widest numeric cell across the list.
	var column_key="inventory_width_"+node_name
	var width=float(list.get_meta(column_key,0.0))
	var required=label.get_minimum_size().x
	if required>width:
		width=required
		list.set_meta(column_key,width)
		for row in list.get_children():
			var cell=row.get_node_or_null("Row/"+node_name)
			if cell!=null:cell.custom_minimum_size.x=width
	else:
		label.custom_minimum_size.x=width
