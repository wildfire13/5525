extends RefCounted
const PartyLoad = preload("res://party_load.gd")
## Full-page character inspection; no inventory copy is kept in UI state.
var ui
var tab="equipment"
var picked: Dictionary={}
var owner=""
var busy=false
var allocating=false
var equip_slot=""
var inventory_column: Control
var page_body: Control
const Advice=preload("res://journey_advice.gd")
var hiring: Dictionary={}
var preview_generation=0
var moving_token=null

func packing() -> bool:
	return ui.page=="character" and ui.campaign().get("phase")=="town" and ui.mock_shell.character_origin in ["board","map","shop"]

func return_to_shop() -> bool:
	var ctx: Dictionary = ui.pages.shop_view.shop_return_ctx
	ui.pages.shop_view.shop_return_ctx = {}
	if ctx.is_empty() or int(ctx.get("epoch",-1))!=int(ui.pages.epoch):return false
	if str(ui.campaign().get("location",""))!=str(ctx.get("location","")):return false
	ui.pages.shop_view.filter_slot = str(ctx.get("filter","all"))
	ui.pages.gear_id = str(ctx.get("item",""))
	ui.pages.quest_board.selected_id = str(ctx.get("offer",""))
	ui.navigate("shop")
	return true

func offer_id() -> String:
	if ui.page=="party":
		return str(hiring.offer) if hiring.get("epoch")==ui.pages.epoch and hiring.get("origin") in ["board","map"] else ""
	if ui.mock_shell.character_origin=="map":
		var campaign=ui.campaign()
		var active=campaign.get("activeQuest")
		if active is Dictionary and campaign.dispatch.parties.size()==1:
			return str(active.id)
	return str(ui.pages.quest_board.selected_id) if ui.mock_shell.character_origin=="board" else ""

func hire():
	if busy or ui.locked or ui.modal_open():return
	hiring={"origin":ui.mock_shell.character_origin,"offer":offer_id(),"destination":ui.destination,"epoch":ui.pages.epoch}
	ui.navigate("party")
	ui.pages.facility_entry.choose("guild")

func return_from_guild() -> bool:
	var context=hiring
	hiring={}
	if context.is_empty() or context.epoch!=ui.pages.epoch:return false
	ui.destination=context.destination
	if context.origin=="board":ui.pages.quest_board.selected_id=context.offer
	ui.navigate(context.origin)
	return true

func packing_header(card,member):
	var heading=ui.row(card)
	var title=ui.label_(heading,Advice.packing_title(ui.campaign(),member,offer_id()),true)
	title.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	title.name="PackingTarget"
	title.add_theme_color_override("font_color",Tokens.DANGER if title.text.begins_with("あと") else Tokens.POSITIVE)
	if ui.campaign().selected.size()==1 and ui.campaign().get("guildAvailable",false):
		var recruit=ui.button(heading,"仲間を雇う",hire,busy)
		recruit.name="PackingHire"
		recruit.size_flags_horizontal=Control.SIZE_SHRINK_END
	if ui.mock_shell.character_origin=="shop":
		ui.button(card,"店に戻る",return_to_shop,busy).name="ShopReturnFromPacking"
	if picked.has("equipped_slot") and picked.get("removable",true):
		var item=member.equipmentDetails.get(picked.equipped_slot,{})
		if item.get("weight",0)>0:
			ui.label_(card,"外して預けると −%s Wt" % cargo_wt(item.weight)).name="PackingReduction"

func packing_key():
	return [ui.pages.epoch,ui.engine.connection_generation,owner,offer_id(),ui.destination,ui.campaign().get("inventoryToken"),ui.campaign().get("activeQuest",{}).get("token") if ui.campaign().get("activeQuest") is Dictionary else null]

func show_packing_rows(label,key):
	var label_ref=weakref(label)
	var valid=func():
		var current=label_ref.get_ref()
		return is_instance_valid(current) and current.is_inside_tree() and packing() and packing_key()==key
	while ui.engine.busy:
		if not valid.call():return
		await ui.get_tree().process_frame
	if not valid.call():return
	var response=await ui.engine.request({"op":"campaign","action":"packingQuotes","args":[owner,offer_id(),ui.campaign().inventoryToken]})
	if not valid.call():return
	var batch=response.get("packingQuotes")
	label.text="預けた後の見込みは未取得"
	if not batch is Dictionary or batch.owner!=owner or batch.offerId!=offer_id() or batch.token!=ui.campaign().inventoryToken:return
	label.text="1個預けた後　依頼込み" if batch.withCargo else "1個預けた後"
	if ui.mock_shell.character_origin=="map":label.text="1個預けた後　／　配達先までの見込み"
	var list=label.get_parent()
	var member=ui.roster().filter(func(m):return m.id==owner)[0]
	var entries=ui.campaign().inventoryByCharacter[owner].entries
	for row in batch.rows:
		var item={}
		if row.slot!=null:
			for slot in member.equipmentSlots:
				if slot.slot==row.slot and slot.id==row.id:
					item=preload("res://member_loadout_column.gd").slot_item(ui,member,slot)
					break
		else:
			for entry in entries:
				if entry.id==row.id:
					item=entry
					break
		if item.is_empty():continue
		var gear=row.slot!=null or item.get("kind")=="equipment"
		var icon=ui.icons.equipment(item) if gear else str(row.id)
		var button=ui.button(list,packing_caption(row),select_packing_item.bind(item,key),row.fixed or busy)
		button.name="PackingRow_"+str(row.slot if row.slot!=null else row.id)
		button.alignment=HORIZONTAL_ALIGNMENT_LEFT
		button.icon=ui.icons.texture(icon)
		button.expand_icon=true
		button.add_theme_constant_override("icon_max_width",40)
		button.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size.y=Tokens.BUTTON_LG
		if row.fixed:button.tooltip_text="固定装備のため預けられません"
		else:button.tooltip_text="クリックで操作を選択（まだ預けません）"
	# The quote arrives after the first layout pass. Restore only this list.
	var scroll=list.get_parent()
	await ui.get_tree().process_frame
	await ui.get_tree().process_frame
	if valid.call():
		scroll.scroll_vertical=packing_offset
		scroll.get_v_scroll_bar().value_changed.connect(func(v):
			if valid.call():packing_offset=int(v))

var packing_offset=0
var packing_context=[]

func packing_caption(row: Dictionary) -> String:
	if row.fixed:return "%s　固定　%s Wt"%[row.name,cargo_wt(row.weight)]
	if not row.loadPreview is Dictionary:
		return "%s　%s"%[row.name,str(row.reason) if row.reason else "見込み未取得"]
	var after=row.loadPreview.after
	var value=after.sender
	var before=row.loadPreview.before.sender
	if value.total==null or before.total==null:return "%s　見込み未取得"%row.name
	var excess=float(value.total)-float(value.limit)
	var remaining="あと%s Wt"%cargo_wt(excess) if excess>0 else "空き %s Wt"%cargo_wt(absf(excess))
	var hours=""
	if after.get("hours")!=null:
		var prior=row.loadPreview.before.get("hours")
		hours="　最短%d時間後"%int(after.hours)
		if prior!=null and prior!=after.hours:hours="　最短%d → %d時間後"%[prior,after.hours]
	var reduction=cargo_wt(before.total-value.total)
	if reduction!="0":reduction="−"+reduction
	return "%s　%s Wt　%s / %s Wt　%s\n%s　SPD %s%s"%[row.name,reduction,cargo_wt(value.total),cargo_wt(value.limit),remaining,"着用" if row.slot!=null else "所持",cargo_wt(value.spd),hours]

func select_packing_item(item: Dictionary,key: Array):
	if busy or ui.locked or ui.modal_open() or not packing() or key!=packing_key():return
	tab="equipment" if item.has("equipped_slot") else "inventory"
	if tab=="inventory" and not preload("res://member_inventory.gd").matches(item,inventory_filter):inventory_filter="all"
	picked=item
	refresh()

func deposit_preview(label,entry,count,slot,revision,ticket):
	var source=owner
	var epoch=ui.pages.epoch
	var key=packing_key()
	var stamp=ui.campaign().get("inventoryToken")
	var label_ref=weakref(label)
	var valid=func():
		var current=label_ref.get_ref()
		return packing_key()==key and is_instance_valid(current) and current.is_inside_tree() and revision[0]==ticket and owner==source and packing() and ui.pages.epoch==epoch and ui.campaign().get("inventoryToken")==stamp
	while ui.engine.busy:
		if not valid.call():return
		await ui.get_tree().process_frame
	if not valid.call():return
	var args=[source,entry.id,"depositEquipped" if slot!=null else "deposit",null,count,slot,true,offer_id()]
	var response=await ui.engine.request({"op":"campaign","action":"inventoryQuote","args":args})
	if not valid.call():return
	var preview=response.get("inventoryQuote",{}).get("loadPreview")
	if preview is Dictionary:
		label.text=ui.member_name(source)+"　"+load_heading("Wt")+"　%s → %s" % [transfer_load_text(preview.before.sender),transfer_load_text(preview.after.sender)]+Advice.comparison(preview,ui.member_name(source))+arrival_change(preview)
		if not offer_id().is_empty() and not ui.campaign().get("activeQuest") is Dictionary:
			var projected=await ui.engine.request({"op":"campaign","action":"packingQuotes","args":[source,offer_id(),stamp,{"id":entry.id,"slot":slot,"count":count}]})
			if not valid.call():return
			var batch=projected.get("packingQuotes")
			if batch is Dictionary and batch.withCargo and batch.rows[0].loadPreview is Dictionary:
				var after=batch.rows[0].loadPreview.after
				label.text+="\n依頼込み　"+transfer_load_text(after.sender)+"　最短%d時間後"%int(after.hours)
	else:label.text=str(response.get("inventoryQuote",{}).get("reason","預けた後の能力・到着見込みは未取得"))

func confirm_gear_deposit():
	if ui.modal_open() or busy or ui.locked:return
	var entry=picked.duplicate(true)
	var source=owner
	var token=ui.campaign().inventoryToken
	var epoch=ui.pages.epoch
	ui.dialog.open("外してギルド倉庫へ預ける",func(body,actions):
		ui.label_(body,entry.name,true)
		var preview=ui.label_(body,"確認中…")
		preview.name="PackingDepositPreview"
		deposit_preview.call_deferred(preview,entry,1,entry.equipped_slot,[1],1)
		ui.local_button(actions,"預ける",func():
			if ui.engine.busy or busy:return
			ui.dialog.close(false)
			if packing() and owner==source and ui.pages.epoch==epoch and token==ui.campaign().inventoryToken:
				perform(source,str(entry.id),"depositEquipped",null,1,entry.equipped_slot))
		ui.local_button(actions,"キャンセル",ui.dialog.close))

var drag_preview_revision=0
var drag_preview_key=""
var inventory_filter="all"
const Drag=preload("res://item_drag.gd")
const Tokens=preload("res://ui_tokens.gd")
func _init(frontend):ui=frontend
func cargo_wt(value) -> String:
	return "不明" if value==null else String.num(float(value),2).trim_suffix(".0")

func render_cargo_weights(parent,member):
	var campaign=ui.campaign()
	var inventory=campaign.inventoryByCharacter[member.id]
	var wt=inventory.weight
	var title=ui.label_(parent,"%sの荷重" % member.name,true)
	title.name="CargoWeightHeading"
	for field in [["装備","equipment"],["所持品","items"],["依頼荷物","cargo"]]:
		var value=wt.get(field[1])
		var line="%s　%s Wt" % [field[0],cargo_wt(value)]
		if field[1]=="equipment" and tab!="equipment":
			ui.button(parent,line,set_tab.bind("equipment"),busy).name="CargoEquipment"
		else:ui.label_(parent,line)
	var carried=PartyLoad.for_member(campaign,member.id)
	var total=carried.total
	if carried.share>0:ui.label_(parent,"うち搬送 %s Wt" % cargo_wt(carried.share))
	ui.label_(parent,"現在 %s ／ 上限 %s Wt" % [cargo_wt(total),cargo_wt(inventory.weightLimit)]).name="CargoCurrentLoad"
	if member.job!="job_porter" or campaign.get("activeQuest") is Dictionary:return
	for q in campaign.board:
		if q.id!=offer_id():continue
		for carrier in q.get("transport",[]):
			if carrier.id==member.id:
				ui.label_(parent,"雪道の搬送時　"+ui.pages.quest_board.transport_text(carrier))
		var added:=0.0
		for item in q.get("cargoItems",[{"weight":q.get("weight",0),"quantity":1}]):
			added+=float(item.weight)*int(item.get("quantity",1))
		if added>0:
			ui.label_(parent,"受注して持つ場合　＋%s Wt\n合計見込み　%s Wt" % [cargo_wt(added),"不明" if total==null else cargo_wt(float(total)+added)]).name="CargoProjectedLoad"
		break

func refresh():
	clear_single_drag_preview()
	if not is_instance_valid(page_body) or not page_body.is_inside_tree() or ui.page!="character":
		ui.render()
		return
	ui.refresh_panel(func():
		ui.clear(page_body)
		render(page_body)
		ui.mock_shell.refresh_roster_selection())

func render(parent):
	page_body=parent
	preview_generation+=1
	var members=ui.roster().filter(func(u):return ui.campaign().get("selected",[]).has(u.id))
	if members.is_empty():return
	if not members.any(func(u):return str(u.id)==ui.pages.party_uid):ui.pages.party_uid=str(ui.campaign().get("selected",[])[0])
	var member=members.filter(func(u):return str(u.id)==ui.pages.party_uid)[0]
	if owner!=str(member.id):owner=str(member.id);picked={};allocating=false
	# update() draws the new inventory before the command's autosave finishes.
	if moving_token!=null and moving_token!=ui.campaign().inventoryToken:picked={}
	var context=[ui.pages.epoch,owner,offer_id()]
	if context!=packing_context:
		packing_offset=0
		packing_context=context
	var split=ui.mock_shell.columns(parent)
	split.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	var column=preload("res://member_loadout_column.gd").new()
	split.add_child(column)
	column.build(ui,member,tab,set_tab,"CharacterTab_",false,true,true)
	column.panel.name="CharacterLoadoutPanel"
	inventory_column=column if tab=="inventory" else null
	var art=column.portrait
	art.name="CharacterPortrait"
	if tab=="ability":
		column.render_ability(ui,member,true,"CharacterAbilityValues","",func(heading):
			var help=ui.button(heading,"画像変更",open_portrait.bind(member))
			help.name="CharacterPortraitHelp";help.tooltip_text="クリックで画像変更";help.accessibility_name="画像変更"
			help.custom_minimum_size=Vector2(Tokens.BUTTON_W_SM,Tokens.BUTTON_MD);help.size_flags_horizontal=Control.SIZE_SHRINK_END;help.size_flags_vertical=Control.SIZE_SHRINK_CENTER)
		return
	if tab=="skills":
		column.render_skills(ui,member,"CharacterSkill_","CharacterSkillList")
		return
	if tab=="equipment":
		column.equipment(ui,member,picked.get("equipped_slot",""),"CharacterSlot_",select_equipped,payload)
	else:inventory(column.inventory_overlay(),member)
	var from_board=packing()
	if picked.is_empty() and not from_board:return
	var is_comparison=not picked.has("equipped_slot") and picked.get("kind")=="equipment"
	var detail_width=ui.mock_shell.grid_cell().x*(4 if is_comparison else 3 if from_board else 2)
	var right=VBoxContainer.new()
	right.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
	split.add_child(right)
	var card=ui.card(right);card.get_parent().name="CharacterEquipmentDetail"
	var surface=Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_NONE);card.get_parent().add_theme_stylebox_override("panel",surface)
	card.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	card.get_parent().size_flags_vertical=Control.SIZE_EXPAND_FILL
	card.get_parent().custom_minimum_size=Vector2(detail_width,ui.mock_shell.content_height())
	card.get_parent().size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
	if from_board:packing_header(card,member)
	var detail=ui.scroller(card)
	detail.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	if from_board:
		render_cargo_weights(detail,member)
		if not offer_id().is_empty() and picked.is_empty():
			detail.add_theme_constant_override("separation",Tokens.SPACE_XS)
			var summary=ui.label_(detail,"預けた後の見込みを確認中…",true)
			summary.name="PackingRows"
			show_packing_rows.call_deferred(summary,packing_key())
	if picked.is_empty():return
	if picked.has("equipped_slot"):
		equipped_detail(detail,owner,picked,busy)
	else:
		var footer_divider=ColorRect.new();footer_divider.color=Tokens.BORDER;footer_divider.custom_minimum_size.y=Tokens.BORDER_WIDTH;footer_divider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;footer_divider.mouse_filter=Control.MOUSE_FILTER_IGNORE;card.add_child(footer_divider)
		var footer_margin=MarginContainer.new()
		for side in ["left","top","right","bottom"]:footer_margin.add_theme_constant_override("margin_"+side,Tokens.SPACE_SM)
		card.add_child(footer_margin)
		var footer=VBoxContainer.new()
		footer_margin.add_child(footer)
		if from_board and picked.kind=="equipment":board_item_actions(footer,picked)
		var actions=ui.row(footer)
		var explanation=ui.button(actions,"詳しい説明",ui.show_equipment_details.bind(picked.duplicate(true)));explanation.name="CharacterItemDetails";explanation.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;Tokens.apply_button_size(explanation,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_MD)
		var discard=picked.get("discard",{})
		var remove=ui.button(actions,"捨てる",confirm_discard.bind(owner,picked.duplicate(true)),busy or not discard.get("ok",false));remove.name="CharacterDiscard";remove.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;remove.tooltip_text=str(discard.get("reason",""));Tokens.apply_button_size(remove,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_MD)
		if picked.get("kind")=="equipment":
			owned_comparison(detail,card,member,picked,Callable(),actions)
		else:
			var pad=MarginContainer.new();pad.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			for side in ["left","top","right","bottom"]:pad.add_theme_constant_override("margin_"+side,Tokens.SPACE_SM)
			detail.add_child(pad)
			var body=VBoxContainer.new();body.size_flags_horizontal=Control.SIZE_EXPAND_FILL;body.add_theme_constant_override("separation",Tokens.SPACE_SM);pad.add_child(body)
			ui.icons.line(ui,body,str(picked.id) if picked.get("kind")!="quest" else "items",str(picked.get("name","")),true)
			ui.label_(body,"所持 %d個" % int(picked.get("count",1)))
			if from_board:
				var choices=board_item_actions(body,picked)
				if not offer_id().is_empty():
					ui.button(body,"見込み一覧に戻る",func():picked={};refresh(),busy).name="PackingBack"
				if not picked.get("useTargets",[]).is_empty():
					var targets=VBoxContainer.new()
					body.add_child(targets)
					targets.hide()
					var can_use=picked.useTargets.any(func(q):return q.ok)
					var use=ui.button(choices,"使う",func():targets.visible=not targets.visible,busy or not can_use)
					use.name="PackingUse"
					choices.move_child(use,0)
					if not can_use:use.tooltip_text=str(picked.useTargets[0].get("reason",""))
					body.move_child(targets,choices.get_index()+1)
					body=targets
			for option in picked.get("useTargets",[]):
				var control=ui.button(body,str(option.targetName)+"に使う",perform.bind(owner,str(picked.id),"use",option.targetId,1,null),busy or not option.ok);control.tooltip_text=str(option.get("reason",""))
				if option.get("ok",false) and option.has("resource") and option.has("before") and option.has("after"):
					control.tooltip_text="%s %d → %d%s" % ["HP" if option.resource=="hp" else "MP",int(option.before),int(option.after)," ／ 解毒" if option.get("curesPoison",false) else ""]
				control.theme_type_variation=&"ActionButton"
				control.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
				Tokens.apply_button_size(control,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_LG)

func board_item_actions(parent,item):
	var actions=ui.row(parent)
	var targets=item.get("transferTargets",[])
	var give=ui.button(actions,"仲間に渡す",choose_recipient.bind(item),busy or targets.is_empty())
	give.name="BoardItemGive"
	if item.kind=="quest":return actions
	var store=ui.pages.warehouse_view
	var quote=store.quote("character",str(item.id),owner)
	var deposit=ui.button(actions,"倉庫に預ける",board_deposit.bind(item),busy or not quote.get("ok",false))
	deposit.name="BoardItemDeposit"
	deposit.tooltip_text=str(quote.get("reason",""))
	return actions

func choose_recipient(item,source=owner,guild_current:=Callable()):
	if busy or ui.locked or ui.modal_open():return
	if guild_current.is_valid() and not guild_current.call():return
	var slot=item.get("equipped_slot")
	var data=payload(item,"transferEquipped" if slot!=null else "transfer",slot,source)
	if guild_current.is_valid():data.guild_current=guild_current
	var targets=item.get("transferTargets",[])
	if slot!=null:
		for id in ui.campaign().selected:
			if id!=owner:targets.append({"targetId":id,"targetName":ui.member_name(id),"ok":data.allowed.has(id),"reason":""})
	ui.dialog.open("渡す相手　／　"+str(item.name),func(body,actions):
		for target in targets:
			var inv=ui.campaign().inventoryByCharacter[target.targetId]
			var weight=PartyLoad.for_member(ui.campaign(),target.targetId).total
			var free="空きWt 不明" if weight==null else "空きWt "+cargo_wt(maxf(0,float(inv.weightLimit)-float(weight)))
			var button=ui.button(body,"%s　%s" % [target.targetName,free],give_to.bind(data,target.targetId,weakref(body)),not target.ok)
			button.name="BoardRecipient_"+str(target.targetId)
			button.tooltip_text=str(target.reason)
		ui.local_button(actions,"キャンセル",ui.dialog.close))

func current_dialog(content) -> bool:
	return is_instance_valid(content) and is_instance_valid(ui.dialog.window) and ui.dialog.window.is_ancestor_of(content)

func give_to(data,target,body: WeakRef):
	if not current_dialog(body.get_ref()) or not transfer_current(data):return
	ui.dialog.close(false)
	data.explicit=true
	drop(data,target)

func board_deposit(item):
	var data=payload(item,"transfer",null)
	ui.pages.warehouse_view.confirm_deposit(item,owner,func(count):
		if busy or ui.page!="character" or owner!=data.owner or ui.pages.epoch!=data.epoch or ui.engine.connection_generation!=data.connection or ui.campaign().inventoryToken!=data.token:return
		busy=true
		moving_token=data.token
		var reply=await ui.act("warehouseAction",[owner,item.id,"deposit",count,data.token])
		moving_token=null
		busy=false
		if ui.page=="character" and ui.pages.epoch==data.epoch and owner==data.owner:
			if reply is Dictionary and reply.get("ok",false):
				picked={}
				toast("%s ×%d を倉庫に預けました"%[item.name,count])
			refresh())

func owned_comparison(detail,card,member,item,cancel:=Callable(),actions_row: HBoxContainer=null):
	var heading=ui.label_(detail,"装備変更",true)
	heading.add_theme_font_size_override("font_size",Tokens.FONT_HEADING)
	var heading_style=StyleBoxFlat.new()
	heading_style.bg_color=Color.TRANSPARENT
	heading_style.border_color=Tokens.BORDER
	heading_style.border_width_bottom=Tokens.BORDER_WIDTH
	heading_style.content_margin_left=Tokens.SPACE_SM
	heading_style.content_margin_right=Tokens.SPACE_SM
	heading_style.content_margin_top=Tokens.SPACE_SM
	heading_style.content_margin_bottom=Tokens.SPACE_SM
	heading.add_theme_stylebox_override("normal",heading_style)
	var comparison=ui.pages.shop_view.comparison_view
	var columns=comparison.equipment_columns(detail,"変更候補")
	var options=item.get("equipSlots",[])
	if options.is_empty():
		ui.label_(detail,"装備できる部位がありません");return
	if not options.any(func(q):return q.slot==equip_slot):equip_slot=str(options[0].slot)
	var selector=OptionButton.new();selector.name="CharacterEquipSlot";Tokens.apply_button_size(selector,Tokens.BUTTON_SM);columns[0].get_child(0).add_child(selector)
	for option in options:
		selector.add_item(str(ui.campaign().slots.get(option.slot,option.slot)));selector.set_item_metadata(selector.item_count-1,str(option.slot))
		if option.slot==equip_slot:selector.select(selector.item_count-1)
	var selected_slot: Dictionary=options[selector.selected]
	if not selected_slot.ok:
		heading.text="装備不可：%sの%s（%s）" % [member.name,selector.get_item_text(selector.selected),selected_slot.reason]
		heading.add_theme_color_override("font_color",Tokens.DANGER)
	selector.disabled=busy
	selector.item_selected.connect(func(i):equip_slot=str(selector.get_item_metadata(i));refresh())
	var summary=RichTextLabel.new();summary.name="CharacterEquipmentComparison";summary.bbcode_enabled=true;summary.fit_content=true;summary.scroll_active=false;summary.add_theme_color_override("default_color",Tokens.INK);detail.add_child(summary)

	var actions=actions_row
	if actions==null:
		actions=ui.row(card);actions.alignment=BoxContainer.ALIGNMENT_END
	else:
		var spacer=Control.new();spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL;spacer.mouse_filter=Control.MOUSE_FILTER_IGNORE;actions.add_child(spacer)
	var cancel_btn=ui.button(actions,"キャンセル",cancel if cancel.is_valid() else func():picked={};refresh(),busy);cancel_btn.name="CharacterEquipCancel";Tokens.apply_button_size(cancel_btn,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_MD)
	var equip=ui.action_button(ui.button(actions,"%sに装備する" % selector.get_item_text(selector.selected),perform.bind(str(member.id),str(item.id),"equip",null,1,equip_slot),true))
	Tokens.apply_button_size(equip,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_MD);equip.size_flags_horizontal=Control.SIZE_SHRINK_END;equip.name="CharacterEquip";equip.tooltip_text=str(selected_slot.reason) if not selected_slot.ok else ""
	preview(columns,summary,member,item,equip)

func equipped_detail(parent,uid,item,disabled):
	var pad=MarginContainer.new()
	pad.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	for side in ["left","top","right","bottom"]:pad.add_theme_constant_override("margin_"+side,Tokens.SPACE_SM)
	parent.add_child(pad)
	var column=VBoxContainer.new()
	column.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",Tokens.SPACE_SM)
	pad.add_child(column)
	ui.pages.describe_gear(column,item.get("definition",item),true)
	if item.get("type")!="empty" and not item.get("occupied",false):
		var actions=column
		if packing():
			actions=ui.row(column)
			var blocked=disabled or not item.get("transferable",true)
			if ui.campaign().warehouseView.available:
				var deposit=ui.button(actions,"外して預ける",confirm_gear_deposit,blocked or not item.get("removable",true))
				deposit.name="BoardItemDeposit"
				deposit.theme_type_variation=&"ActionButton"
			ui.button(actions,"仲間に渡す",choose_recipient.bind(item),blocked or ui.campaign().selected.size()<2).name="BoardItemGive"
		var unequip=ui.button(actions,"外すだけ" if packing() else "装備を外す",perform.bind(uid,str(item.id),"unequip",null,1,item.equipped_slot),disabled or not item.get("removable",true))
		if not item.get("removable",true):unequip.tooltip_text="この装備は外せません"
		if not packing():unequip.theme_type_variation=&"ActionButton"
		unequip.name="UnequipItem"
		unequip.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
		Tokens.apply_button_size(unequip,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_MD)

func select_equipped(item: Dictionary):
	picked=item
	refresh()

func inventory(parent,member):
	var list_ui=preload("res://member_inventory.gd")
	var filter=list_ui.add_filter(ui,parent,member,inventory_filter,func(value):inventory_filter=value;picked={};refresh())
	filter.name="CharacterInventoryFilter"
	var list=ui.scroller(parent)
	ui.memory.watch(list.get_parent(),"items:"+owner+":"+inventory_filter)
	var entries=ui.campaign().get("inventoryByCharacter",{}).get(str(member.id),{}).get("entries",[])
	for entry in entries:
		if not list_ui.matches(entry,inventory_filter):continue
		var button=list_ui.add_row(ui,list,entry,func():picked=entry;refresh(),picked.get("id")==entry.id,busy,entry.kind!="equipment" and not packing())
		ui.memory.item(button,str(entry.id))
		button.tooltip_text=str(entry.name)
		if packing() and not busy and entry.kind not in ["equipment","quest"]:
			var hint="品名を選んで用途を確認"
			if entry.id == "bandage":
				hint += "（野営用・戦闘中は使用不可）"
			elif not entry.get("useTargets",[]).is_empty():hint+="（使う・渡すなど）"
			button.hover_body=hint+"\n"+button.hover_body
		Drag.source(button,func():return payload(entry,"transfer",null),str(entry.name),button.icon)
	if list.get_child_count()==0:ui.label_(list,"アイテムはありません")

func payload(item,action,slot,source_owner=owner) -> Dictionary:
	var allowed=[]
	for uid in ui.campaign().get("selected",[]):
		if str(uid)==source_owner:continue
		var inventory=ui.campaign().get("inventoryByCharacter",{}).get(uid,{})
		var capacity=inventory.get("capacity",{})
		if capacity.get("limit")==null or int(capacity.get("used",0))<int(capacity.get("limit",0)) or inventory.get("entries",[]).any(func(e):return e.id==item.id):allowed.append(str(uid))
	if (ui.page=="character" and tab=="inventory" or ui.page=="shop" and ui.pages.shop_view.sale_mode()) and action=="transfer" and item.get("equipSlots",[]).any(func(q):return q.ok):allowed.append(source_owner)
	return {"allowed":allowed,"kind":"character_transfer","owner":source_owner,"item":str(item.id),"action":action,"slot":slot,"count":int(item.get("count",1)),"token":ui.campaign().get("inventoryToken"),"epoch":ui.pages.epoch,"connection":ui.engine.connection_generation}
func drag_entry(data) -> Dictionary:
	if not data is Dictionary or data.get("kind")!="character_transfer" or data.get("action")!="transfer" or busy or ui.locked or ui.presenting or ui.modal_open():return {}
	if ui.page!="character" or tab!="inventory" or data.get("owner")!=owner or data.get("connection")!=ui.engine.connection_generation or data.get("epoch")!=ui.pages.epoch or data.get("token")!=ui.campaign().get("inventoryToken"):return {}
	for item in ui.campaign().get("inventoryByCharacter",{}).get(owner,{}).get("entries",[]):
		if item.id==data.get("item"):return item
	return {}

func outside_drop(data,point: Vector2):
	var item=drag_entry(data)
	if item.is_empty() or not item.get("discard",{}).get("ok",false) or not is_instance_valid(inventory_column):return
	if not ui.get_viewport_rect().has_point(point) or inventory_column.get_global_rect().has_point(point):return
	var roster=ui.content.find_child("PartyRoster",true,false)
	if is_instance_valid(roster) and roster.get_global_rect().has_point(point):return
	confirm_outside_drop.call_deferred(data)

func confirm_outside_drop(data):
	var item=drag_entry(data)
	if item.get("discard",{}).get("ok",false):confirm_discard(owner,item)

func drop(data,target):
	clear_single_drag_preview()
	if data.get("owner")==target:
		if ui.page=="shop":
			ui.pages.shop_view.preview_owned_drop(data)
			return
		var item=drag_entry(data)
		if not item.is_empty() and item.get("equipSlots",[]).any(func(q):return q.ok):
			picked=item;refresh()
		return
	if busy or data.get("token")!=ui.campaign().get("inventoryToken") or data.get("epoch")!=ui.pages.epoch:return
	var single=int(data.count)==1
	if not single or data.get("explicit",false) or (packing() and ui.mock_shell.character_origin=="board"):
		ui.dialog.open("受け渡し" if single else "個数",func(body,actions):
			if data.item == "bandage":
				var note = ui.label_(body, "%sに渡す包帯は野営の重点手当て用です。戦闘中は使用不可。" % ui.member_name(target))
				note.name = "BandageTransferNote"
				note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var count=SpinBox.new();count.min_value=1;count.max_value=int(data.count);count.value=int(data.count);body.add_child(count);count.visible=not single
			var confirm=ui.local_button(actions,"OK",func():
				if not current_dialog(body) or not transfer_current(data):return
				var amount=int(count.value)
				ui.dialog.close()
				commit_drop(data,target,amount))
			confirm.theme_type_variation=&"ActionButton"
			ui.local_button(actions,"キャンセル",ui.dialog.close)
			if (ui.page=="character" or data.has("guild_current")) and data.action in ["transfer","transferEquipped"]:
				var label=ui.label_(body,"");label.name="InventoryTransferLoad"
				label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
				var warning=ui.label_(body,"");warning.name="InventoryTransferWarning"
				warning.add_theme_color_override("font_color",Tokens.DANGER)
				warning.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
				var revision=[0]
				var refresh_quote=func(_amount):
					revision[0]+=1
					confirm.disabled=true
					label.text="受け渡し後のWtを確認中…";warning.text=""
					refresh_transfer_load.call_deferred(data,target,int(count.value),label,warning,confirm,revision,revision[0])
				count.value_changed.connect(refresh_quote)
				refresh_quote.call(count.value)
				if not single:count.get_line_edit().grab_focus.call_deferred())
	else:commit_drop(data,target,1)
func single_drag_nodes() -> Dictionary:
	var roster=ui.content.find_child("PartyRoster",true,false)
	if not is_instance_valid(roster):return {}
	var box=roster.find_child("InventoryDragLoadBox",true,false)
	var load=roster.find_child("InventoryDragLoadPreview",true,false)
	var warning=roster.find_child("InventoryDragLoadWarning",true,false)
	if not is_instance_valid(box) or not is_instance_valid(load) or not is_instance_valid(warning):return {}
	return {"box":box,"load":load,"warning":warning}
func clear_single_drag_preview():
	drag_preview_revision+=1
	drag_preview_key=""
	var nodes=single_drag_nodes()
	if nodes.is_empty():return
	nodes.load.text=""
	nodes.warning.text=""
	nodes.box.modulate.a=0.0
func single_drag_current(data: Dictionary,ticket: int) -> bool:
	return ticket==drag_preview_revision and ui.page=="character" and tab=="inventory" and not busy and not ui.locked and not ui.presenting and not ui.modal_open() and data.get("epoch")==ui.pages.epoch and data.get("connection")==ui.engine.connection_generation and data.get("token")==ui.campaign().get("inventoryToken")
func preview_single_drag(data: Dictionary,target: String):
	if ui.page!="character" or tab!="inventory" or busy or ui.locked or ui.presenting or ui.modal_open():return
	if int(data.get("count",0))!=1 or str(data.get("owner",""))==target:return
	var key="%s|%s|%s|%s" % [str(data.get("owner","")),str(data.get("item","")),target,str(data.get("token",""))]
	if key==drag_preview_key:return
	drag_preview_key=key
	drag_preview_revision+=1
	var nodes=single_drag_nodes()
	if nodes.is_empty():return
	nodes.load.text="受け渡し後のWtを確認中…"
	if data.item == "bandage":
		nodes.load.text = "包帯：野営用・戦闘中使用不可・Wt確認中…"
	nodes.warning.text=""
	nodes.box.modulate.a=1.0
	refresh_single_drag_load.call_deferred(data,target,drag_preview_revision)
func refresh_single_drag_load(data: Dictionary,target: String,ticket: int):
	while ui.engine.busy:
		if not single_drag_current(data,ticket):return
		await ui.get_tree().process_frame
	if not single_drag_current(data,ticket):return
	var response=await ui.engine.request({"op":"campaign","action":"inventoryQuote","args":[data.owner,data.item,data.action,target,1,data.slot,true,offer_id()]})
	if not single_drag_current(data,ticket):return
	var nodes=single_drag_nodes()
	if nodes.is_empty():return
	var quote=response.get("inventoryQuote",{})
	var load=quote.get("loadPreview")
	if not load is Dictionary:
		nodes.load.text=str(quote.get("reason","受け渡し後のWtを取得できません"))
		nodes.warning.text=""
		nodes.box.modulate.a=1.0
		return
	var heading = "包帯：野営用・戦闘中使用不可" if data.item == "bandage" else "受け渡し後のWt"
	nodes.load.text=load_heading(heading)+"\n%s：%s → %s\n%s：%s → %s" % [
		str(quote.ownerName),transfer_load_text(load.before.sender),transfer_load_text(load.after.sender),
		str(quote.targetName),transfer_load_text(load.before.receiver),transfer_load_text(load.after.receiver)]+Advice.comparison(load,str(quote.ownerName),str(quote.targetName))+arrival_change(load)
	if load.before.receiver.get("overloaded")==false and load.after.receiver.get("overloaded")==true:
		nodes.warning.text="受け取ると上限を超えます"
	else:
		nodes.warning.text=""
	nodes.box.modulate.a=1.0
func transfer_current(data) -> bool:
	return data.epoch==ui.pages.epoch and data.connection==ui.engine.connection_generation and data.token==ui.campaign().get("inventoryToken") and (not data.has("guild_current") or data.guild_current.call())

func transfer_preview_current(data,label,revision,ticket) -> bool:
	return current_dialog(label) and label.is_visible_in_tree() and revision[0]==ticket and transfer_current(data)
func arrival_change(load: Dictionary) -> String:
	if load.before.get("hours")==null or load.after.get("hours")==null:return ""
	var quest=ui.campaign().get("activeQuest")
	if not quest is Dictionary and not offer_id().is_empty():
		for offer in ui.campaign().get("board",[]):
			if offer.id==offer_id():quest=offer;break
	var destination=ui.town_name(quest.to)+"　" if quest is Dictionary and quest.has("to") and ui.campaign().phase=="town" else ""
	var text="\n%s最短到着　%d → %d時間後" % [destination,load.before.hours,load.after.hours]
	if load.after.has("opening"):
		var clock=preload("res://world_clock.gd")
		var eta=load.after.opening
		text+="\n変更後　初戦 %s ／ 納品 %s\n希望%d時間以内・最終期限なし（遅配も基本報酬あり）" % [clock.hour_text(int(eta.firstArrival)),clock.hour_text(int(eta.delivery)),load.after.deadline]
	return text
func load_heading(title: String) -> String:
	if offer_id().is_empty() or ui.campaign().get("activeQuest") is Dictionary:return title
	return title+"（受注前）"

func transfer_load_text(load: Dictionary) -> String:
	if load.get("total")==null:return "不明"
	var total := snappedf(float(load.total),0.001)
	return "%s/%d" % [str(int(total)) if total==floorf(total) else str(total),int(load.limit)]
func refresh_transfer_load(data,target,amount,label,warning,confirm,revision,ticket):
	while ui.engine.busy:
		if not transfer_preview_current(data,label,revision,ticket):return
		await ui.get_tree().process_frame
	if not transfer_preview_current(data,label,revision,ticket):return
	var response=await ui.engine.request({"op":"campaign","action":"inventoryQuote","args":[data.owner,data.item,data.action,target,amount,data.slot,true,offer_id()]})
	if not transfer_preview_current(data,label,revision,ticket):return
	var quote=response.get("inventoryQuote",{})
	var load=quote.get("loadPreview")
	if not quote.get("ok",false) or not load is Dictionary:
		label.text=str(quote.get("reason","受け渡し後のWtを取得できません"))
		confirm.disabled=true
		return
	label.text=str(quote.name)+"　"+load_heading("受け渡し後のWt")+"\n%s：%s → %s\n%s：%s → %s" % [
		str(quote.ownerName),transfer_load_text(load.before.sender),transfer_load_text(load.after.sender),
		str(quote.targetName),transfer_load_text(load.before.receiver),transfer_load_text(load.after.receiver)]+Advice.comparison(load,str(quote.ownerName),str(quote.targetName))+arrival_change(load)
	if load.before.receiver.get("overloaded")==false and load.after.receiver.get("overloaded")==true:
		warning.text="受け取ると上限を超えます"
	confirm.disabled=false
func commit_drop(data,target,count):
	if data.get("token")!=ui.campaign().get("inventoryToken") or data.get("epoch")!=ui.pages.epoch:toast("状態が変わりました。もう一度選んでください");return
	perform(data.owner,data.item,data.action,target,count,data.slot,data.get("guild_current",Callable()))
func perform(uid,item,action,target,count,slot,guild_current:=Callable()):
	if busy or ui.locked or ui.presenting:return
	busy=true
	var token=ui.campaign().get("inventoryToken");var epoch=ui.pages.epoch;var connection=ui.engine.connection_generation
	# A quick release may overlap the hover quote on the same bridge.
	var page=ui.page
	while ui.engine.busy:
		await ui.get_tree().process_frame
		var valid_source=guild_current.call() if guild_current.is_valid() else owner==uid
		if ui.closing or ui.locked or ui.page!=page or not valid_source or epoch!=ui.pages.epoch or connection!=ui.engine.connection_generation or token!=ui.campaign().get("inventoryToken"):
			busy=false
			return
	var response=await ui.engine.request({"op":"campaign","action":"inventoryQuote","args":[uid,item,action,target,count,slot]})
	var quote=response.get("inventoryQuote",{})
	if not quote.get("ok",false):busy=false;toast(str(quote.get("reason","操作できません")));return
	if token!=ui.campaign().get("inventoryToken") or epoch!=ui.pages.epoch or connection!=ui.engine.connection_generation:busy=false;return
	if guild_current.is_valid() and not guild_current.call():busy=false;return
	if action in ["depositEquipped","transferEquipped","transfer"]:moving_token=token
	var result=await ui.update({"op":"campaign","action":"inventoryAction","args":[uid,item,action,target,count,slot,quote.token]})
	moving_token=null
	busy=false
	if result.get("ok",false):
		if not guild_current.is_valid():picked={}
		if action=="unequip" and packing() and owner==uid:
			for entry in ui.campaign().inventoryByCharacter[uid].entries:
				if entry.id==item:
					tab="inventory";inventory_filter="all";picked=entry
					break
		if action=="depositEquipped":toast("%sを倉庫に預けました"%quote.name)
		elif action=="equip":ui.save_notice.display("%sが%sを装備しました" % [ui.member_name(uid),quote.name])
		else:toast(str(quote.name)+" ×"+str(count)+(" → "+ui.member_name(str(target)) if target!=null else "：更新しました"))
	else:toast(str(result.get("error","操作できません")))
	ui.render()
func toast(text):
	var existing=ui.get_node_or_null("InventoryToast")
	if is_instance_valid(existing):
		ui.remove_child(existing)
		existing.queue_free()
	var panel=PanelContainer.new();panel.name="InventoryToast";panel.mouse_filter=Control.MOUSE_FILTER_IGNORE;panel.add_theme_stylebox_override("panel",ui.mock_shell.surface_style());ui.add_child(panel);panel.z_index=90
	var grid=preload("res://screen_grid.gd")
	grid.place(panel,grid.cell_rect(ui.size,7,7,3,1) if packing() else grid.cell_rect(ui.size,5,1,4,1))
	var label=ui.label_(panel,text);label.mouse_filter=Control.MOUSE_FILTER_IGNORE;label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	var panel_ref: WeakRef = weakref(panel)
	ui.get_tree().create_timer(3).timeout.connect(func():
		var target: Variant = panel_ref.get_ref()
		if is_instance_valid(target):target.queue_free())
func preview(columns,text,member,item,equip):
	var chosen=equip_slot;var ticket=preview_generation;var token=ui.campaign().get("inventoryToken");var epoch=ui.pages.epoch;var connection=ui.engine.connection_generation
	text.text="比較を確認中…"
	while ui.engine.busy:
		await ui.get_tree().process_frame
		if not is_instance_valid(text) or ticket!=preview_generation:return
	if ticket!=preview_generation:return
	var result=await ui.engine.request({"op":"campaign","action":"previewGear","args":[member.id,item.id,chosen,false,ui.pages.quest_board.selected_id]})
	if not is_instance_valid(text) or not text.is_inside_tree() or ticket!=preview_generation or token!=ui.campaign().get("inventoryToken") or epoch!=ui.pages.epoch or connection!=ui.engine.connection_generation:return
	var quote=result.get("previewGear",{})
	if quote is Dictionary and quote.has("before"):
		# Keep skills visual; comparison heading identifies the exact selected slot.
		var comparison=ui.pages.shop_view.comparison_view
		var stats=["比較対象："+str(ui.campaign().get("slots",{}).get(chosen,chosen))]
		for change in comparison.stat_changes(member,quote):stats.append(comparison.change(change[0],change[1],change[2]))
		text.text="\n".join(stats).replace("#8ee6ab","#"+Tokens.POSITIVE.to_html(false)).replace("#ffb1a6","#"+Tokens.DANGER.to_html(false)).replace("#d5dbe2","#"+Tokens.MUTED_INK.to_html(false))
		text.hide()
		comparison.fill_columns(columns,quote)
		if quote.get("hours")!=null:ui.label_(columns[1],"最短到着　%d → %d時間後" % [quote.hours,quote.nextHours])
		if quote.has("transport"):ui.label_(columns[1],ui.pages.quest_board.transport_text(quote.transport))
		render_comparison_skills(columns[1],quote,columns[0])
		comparison.equipment_notes(columns[1],item.get("definition",item))
		equip.disabled=busy or not item.get("equipSlots",[]).any(func(q):return q.slot==chosen and q.ok);equip.set_meta("base_disabled",equip.disabled)
	else:
		text.show()
		text.text="比較を取得できません。選び直してください。"

func ability(parent,member,allow_allocation:=true):
	if allow_allocation and allocating:
		ui.pages.party_view.growth(parent,member)
		var back_btn=ui.button(parent,"戻る",end_allocation)
		Tokens.apply_button_size(back_btn,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_SM)
		return
	var values=parent
	var stats=member.get("stats",member)
	ui.label_(values,"HP %d/%d   MP %d/%d" % [int(member.get("hp",0)),int(member.get("max",0)),int(member.get("mp",0)),int(member.get("maxMp",0))])
	var battle_speed=member.get("battleSpeed",{})
	for key in ["str","int","agi","speed"]:
		if key=="speed" and battle_speed.get("overburdened",false):
			ui.label_(values,"戦闘SPD %s（補正前%s・Wt超過）" % [PartyLoad.number(battle_speed.speed),PartyLoad.number(stats.speed)]).name="EffectiveBattleSpeed"
			continue
		var value=int(stats.get(key,0));var breakdown=stats.get("attributeBreakdown",{}).get(key,{})
		var delta=int(breakdown.get("equipment",0)) if key in ["str","int"] else value-int(stats.get("agi",value)) if key=="speed" else 0
		var line=ui.row(values);line.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;var base_label=ui.label_(line,("SPD" if key=="speed" else key.to_upper())+"  "+str(value));base_label.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;base_label.autowrap_mode=TextServer.AUTOWRAP_OFF
		var mod=ui.label_(line,"(%+d)" % delta);mod.autowrap_mode=TextServer.AUTOWRAP_OFF;mod.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;mod.add_theme_color_override("font_color",Tokens.POSITIVE if delta>0 else Tokens.DANGER if delta<0 else Tokens.MUTED_INK)
	if member.has("xp"):
		var xp_text="EXP %d" % int(member.get("xp",0))
		if member.has("nextLevelXp"):xp_text+=" ／ 次Lvまで%d" % int(member.nextLevelXp)
		ui.label_(values,xp_text).name="CharacterExperience"
	if member.has("race") or member.has("job"):ui.pages.party_view.identity(values,member)
	var attack=ui.icons.line(ui,values,"attack","通常ATK %d / 射程 %d" % [ui.pages.normal_atk(stats,1),ui.pages.normal_reach(stats)]);attack.name="CharacterAttackProfile";attack.tooltip_text=ui.pages.attack_profile(stats);attack.mouse_filter=Control.MOUSE_FILTER_STOP
	if member.get("job")=="job_porter":
		attack.text="攻撃不可（ポーター）"
		attack.tooltip_text="手道具を替えても通常攻撃・攻撃スキルは使えません。"
	for defense in [false,true]:
		var line=ui.row(values);line.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
		line.name="CharacterDefense" if defense else "CharacterElementalAttack"
		if defense:ui.icons.line(ui,line,"defend","DEF 物%d" % stats.get("def",0))
		else:ui.label_(line,"属性ATK").autowrap_mode=TextServer.AUTOWRAP_OFF
		for element in ["fire","water","earth"]:
			preload("res://element_badges.gd").add(line,element)
			var label=preload("res://element_badges.gd").spec(element).label
			ui.label_(line,"%s%d" % [label,stats.get(("def" if defense else "atk")+element.capitalize(),0)]).autowrap_mode=TextServer.AUTOWRAP_OFF
	var points=int(member.get("statPoints",0))
	if allow_allocation:
		if member.get("practiceAdvanced",false) and int(member.level)==2:
			ui.label_(parent,"初便で前倒し済み。Lv2での追加は0点、Lv3で＋1点（累計4点）。")
		var advance=int(member.get("practicePoints",0))
		points+=advance
		var caption="初便を振り返る" if advance>0 else "能力を割り振る  "+str(points)
		var allocate=ui.button(parent,caption,func():allocating=true;refresh(),points<=0);allocate.name="CharacterAllocate";allocate.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;Tokens.apply_button_size(allocate,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_MD)
		if advance>0:
			ui.label_(parent,"能力%d点を前倒しして仮配分。STRは運べる重さ、AGIは速さに。未配分でも護衛を頼れます。" % advance)
	elif points>0:
		ui.label_(parent,"未割振ポイント  "+str(points))
func skills(parent,member,prefix:="CharacterSkill_"):
	var stats=member.get("stats",member);var names=ui.campaign().get("skillNames",{});var definitions=ui.campaign().get("skillDefinitions",{});var slot_names=ui.campaign().get("slots",{});var skill_text=preload("res://skill_text.gd")
	var columns=ui.scroller(parent)
	for group in [["active","アクティブスキル"],["passive","パッシブスキル"]]:
		if group[0]=="passive":columns.add_child(HSeparator.new())
		var content=VBoxContainer.new()
		content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		columns.add_child(content)
		var heading=ui.label_(content,group[1],true)
		heading.add_theme_font_size_override("font_size",Tokens.FONT_BODY)
		var grid=VBoxContainer.new();content.add_child(grid)
		var group_sources=[];var counts={}
		for source in stats.get("skillSources",member.get("skillSources",[])):
			var id=str(source.id);var classification=str(source.get("classification",definitions.get(id,{}).get("classification","passive")))
			if classification!=group[0]:continue
			group_sources.append(source)
			counts[id]=int(counts.get(id,0))+1
		for source in group_sources:
			var id=str(source.id);var level=int(source.get("level",1));var name=str(names.get(id,id));var slot_id=str(source.get("slot",""));var gear=member.get("equipmentDetails",{}).get(slot_id,{})
			var caption=name
			if int(counts.get(id,0))>1:
				var source_label=str(slot_names.get(slot_id,gear.get("name",slot_id)))
				var lv=" Lv%d" % level if skill_text.LEVELLED.has(id) else ""
				caption="%s%s（%s）" % [name,lv,source_label] if not source_label.is_empty() else "%s%s" % [name,lv]
			var button=ui.button(grid,caption,ui.show_skill_details.bind(id,name,level,gear));button.name=prefix+group[0]+"_"+id+"_"+slot_id;button.icon=ui.icons.texture(ui.icons.skill(id,level));button.expand_icon=true;button.clip_text=true;button.add_theme_constant_override("icon_max_width",40);button.custom_minimum_size=Vector2(280,Tokens.BUTTON_LG);button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			preload("res://comparison_skill_icon.gd").bind_hover(button,id,name,level,ui.campaign(),gear)
		if grid.get_child_count()==0:ui.label_(content,"なし")

func set_tab(value: String):
	if value==tab:
		ui.mock_shell.toggle_character()
		return
	if not ui.pages.party_view.guard_leave(set_tab.bind(value)):return
	tab=value;picked={};allocating=false;refresh()
func end_allocation():
	if not ui.pages.party_view.guard_leave(end_allocation):return
	allocating=false;refresh()
func open_portrait(member: Dictionary):
	if not ui.pages.party_view.guard_leave(open_portrait.bind(member)):return
	var uid = str(member.id)
	var entry: Dictionary = ui.portraits.metadata.characters.get(uid, {})
	var apply_image = func(updated):
		if ui.active_member(uid):
			ui.portraits.assign(uid, updated)
			if await ui.autosave():ui.render()
	var change_image = func(path):
		await ui.import_portrait(path, uid)
		if ui.active_member(uid):open_portrait(member)
	show_portrait_editor(member, entry, apply_image, change_image)

func show_portrait_editor(member: Dictionary, entry: Dictionary, apply_image: Callable, change_image: Callable, on_close: Callable = Callable(), registration_previews := false):
	ui.dialog.open(str(member.name)+"の画像",func(body,actions):
		var preview_h := clampf(ui.size.y * 0.54, 360.0, 580.0)
		if not entry.is_empty():
			var host=ui.row(body) if registration_previews else body
			var editor=preload("res://portrait_editor.gd").new();host.add_child(editor)
			editor.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			editor.name="PortraitFraming"
			editor.size_flags_vertical=Control.SIZE_EXPAND_FILL
			editor.setup(preload("res://portraits.gd").imported_image(entry),entry.get("framing",{"zoom":1.0,"x":0.0,"y":0.0}))
			editor.custom_minimum_size.y=preview_h
			if registration_previews:
				var samples=VBoxContainer.new();host.add_child(samples)
				ui.label_(samples,"隊員詳細は左の画像に反映")
				var pictures: Array[TextureRect]=[]
				for caption in ["顔アイコン","戦闘コマ"]:
					ui.label_(samples,caption)
					var picture=TextureRect.new();samples.add_child(picture)
					picture.custom_minimum_size=Vector2(96,96)
					picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
					picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
					pictures.append(picture)
				var source: Image=editor.image.duplicate()
				source.resize(maxi(1,roundi(384.0*source.get_width()/source.get_height())),384,Image.INTERPOLATE_BILINEAR)
				var update_samples=func():
					var cropped=preload("res://portraits.gd").framed_image(source,editor.framing)
					var token=ImageTexture.create_from_image(preload("res://portraits.gd").round_face(cropped))
					for picture in pictures:picture.texture=token
				editor.framing_changed.connect(update_samples)
				update_samples.call()
			var apply=ui.local_button(actions,"適用",func():
				var updated=entry.duplicate();updated.framing=editor.framing.duplicate()
				ui.dialog.close()
				apply_image.call(updated))
			apply.name="PortraitFramingApply";apply.theme_type_variation=&"ActionButton"
		else:
			var picture=ui.portrait(body,member,false,200);picture.custom_minimum_size=Vector2(300,preview_h);picture.size_flags_vertical=Control.SIZE_EXPAND_FILL
		ui.local_button(actions,"画像変更",func():
			ui.dialog.close()
			ui.file_dialog(FileDialog.FILE_MODE_OPEN_FILE,PackedStringArray([preload("res://portraits.gd").FILE_FILTER]),change_image)).name="StatusChangePortrait"
		ui.local_button(actions,"閉じる",ui.dialog.close),on_close,ui.preferences.overlay_rect(ui.size,Vector2(1400,860),16))
func render_comparison_skills(parent,quote: Dictionary,current=null):
	var helper=ui.pages.shop_view.comparison_view
	var before=quote.before.get("skillSources",[]);var after=quote.after.get("skillSources",[])
	for group in [["追加",helper.removed_sources(after,before),Tokens.POSITIVE],["失う",helper.removed_sources(before,after),Tokens.DANGER]]:
		if group[1].is_empty():continue
		var host=current if group[0]=="失う" and current!=null else parent
		ui.label_(host,group[0]+"スキル").add_theme_color_override("font_color",group[2])
		var line=HFlowContainer.new();line.add_theme_constant_override("h_separation",Tokens.SPACE_SM);host.add_child(line)
		for source in group[1]:
			var id=str(source.id);var level=int(source.get("level",1));var name_=str(ui.campaign().get("skillNames",{}).get(id,id))
			var gear=quote.get("gear",{}) if group[0]=="追加" else quote.get("current",{})
			var button=Button.new();line.add_child(button);button.name="CharacterComparisonSkill_"+group[0]+"_"+id;button.text="Lv%d" % level
			button.icon=helper.skill_texture(id,level);button.custom_minimum_size=Vector2(96,Tokens.BUTTON_LG);button.expand_icon=true;button.add_theme_constant_override("icon_max_width",40)
			preload("res://comparison_skill_icon.gd").bind_hover(button,id,name_,level,ui.campaign(),gear)
			button.pressed.connect(ui.show_skill_details.bind(id,name_,level,gear))

func confirm_discard(uid: String,item: Dictionary):
	if busy or ui.locked or ui.modal_open():return
	var token=ui.campaign().get("inventoryToken");var epoch=ui.pages.epoch;var connection=ui.engine.connection_generation
	ui.dialog.open("アイテムを捨てる",func(body,actions):
		ui.label_(body,str(item.name))
		var count=SpinBox.new();count.name="CharacterDiscardQuantity";count.min_value=1;count.max_value=int(item.count);count.value=1;body.add_child(count)
		var confirm=ui.local_button(actions,"捨てる",func():
			var amount=int(count.value);ui.dialog.close()
			if token!=ui.campaign().get("inventoryToken") or epoch!=ui.pages.epoch or connection!=ui.engine.connection_generation:toast("状態が変わりました。もう一度選んでください");return
			perform(uid,str(item.id),"discard",null,amount,null))
		confirm.name="CharacterDiscardConfirm";confirm.theme_type_variation=&"ActionButton"
		ui.local_button(actions,"キャンセル",ui.dialog.close))
