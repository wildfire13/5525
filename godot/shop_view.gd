extends RefCounted
## Payment consent and recipient choice are session-only; Campaign commits once.
const Tokens=preload("res://ui_tokens.gd")
const PRODUCT_USES={
	"swift-boots":"通常移動＋1マス",
	"bridge-stake-shield":"敵を1マス押して防御",
	"outpost-recon-boots":"戦闘で最初の移動力＋1",
}
var owner_ref: WeakRef
var pages:
	get:return owner_ref.get_ref()
var ui
var stage := "S0"
var unknown := false
var quote_worker := false
var background: Array[String]=[]
var return_from_party := false
var from_party := false
var filter_slot := "all"
var filter_location := ""
var generation := 0
var message := ""
var consent: Dictionary={}
var receipt: Dictionary={}
var transaction: Dictionary={}
var comparison_view
var sale
var inventory_tab := "inventory"
var selection_kind := ""
var selected_equipment: Dictionary={}
var purchase_quantity := 1
var inventory_column: Control
var catalog_column: Control
var transaction_column: Control
func _init(owner):owner_ref=weakref(owner);ui=owner.ui;sale=preload("res://facility_sale.gd").new(self);comparison_view=preload("res://shop_comparison.gd").new(self)
func c() -> Dictionary:return pages.c()
func l(parent,text,large:=false):return ui.label_(parent,str(text),large)
func b(parent,text,fn,disabled:=false,preset:=""):return ui.button(parent,text,fn,disabled,preset)
func busy() -> bool:return stage!="S0" or unknown or ui.locked or ui.presenting or ui.closing or ui.engine.disconnected or sale.busy() or pages.party_view.workspace.busy
func reset():
	if comparison_view!=null:comparison_view.invalidate()
	stage="S0";unknown=false;consent={};receipt={};transaction={};message="";generation+=1;sale.reset()
	filter_slot="all";filter_location="";background.clear();return_from_party=false;from_party=false;inventory_tab="inventory";selection_kind="";selected_equipment={}
	if ui.dialog!=null:ui.dialog.close(false)
func slots() -> Array:
	if c().location=="bridge_outpost":return ["leftHand"]
	return ["rightHand","leftHand"] if c().get("location")=="east" else ["accessory1","accessory2"] if c().get("location")=="north" else ["head","upperBody","lowerBody","feet"]
const WEAPON_NAMES={"sword":"剣","greatsword":"両手剣","spear":"槍","bow":"弓","hammer":"槌","staff":"杖","shield":"盾","dagger":"短剣","book":"本","gun":"銃","fist":"拳","rope":"鉤縄"}
func offered() -> Array:
	# Legacy slot-specific IDs stay valid in owned inventories and save files.
	# Only the canonical product is offered for new purchases.
	return c().get("shop",[]).filter(func(g):
		if g.get("shopProductId",g.id)!=g.id:return false
		if g.get("type")=="empty":return false
		if filter_slot=="all":return true
		if c().get("location")=="east":return g.get("type","")==filter_slot
		if c().get("location")=="south":return g.id==filter_slot
		var allowed=g.get("allowedSlots",["rightHand"] if g.get("hands",1)==2 else ["rightHand","leftHand"] if g.slot=="weapon" else ["upperBody"] if g.slot=="armor" else [g.slot])
		return allowed.has(filter_slot))
func product_filter(parent):
	if filter_location!=str(c().get("location","")):filter_location=str(c().get("location",""));filter_slot="all"
	var options=[]
	if c().get("location") in ["east","south"]:
		var seen={}
		for item in c().get("shop",[]):
			if item.get("type")=="empty":continue
			var id=str(item.get("type","")) if c().location=="east" else str(item.id)
			if seen.has(id):continue
			seen[id]=true;options.append([id,str(WEAPON_NAMES.get(id,id)) if c().location=="east" else str(item.name),ui.icons.WEAPONS.get(id,"items") if c().location=="east" else id])
	elif c().get("location")=="north":
		options.append(["accessory1","装飾品","accessory"])
	else:
		for id in slots():options.append([id,str(c().get("slots",{}).get(id,id)),ui.icons.slot(id)])
	var slot=OptionButton.new();slot.name="ShopSlotFilter";slot.custom_minimum_size=Vector2(280,Tokens.BUTTON_MD);slot.size_flags_horizontal=Control.SIZE_EXPAND_FILL;slot.fit_to_longest_item=false;slot.clip_text=true;parent.add_child(slot)
	slot.add_item("すべて");slot.set_item_metadata(0,"all")
	for option in options:
		slot.add_icon_item(ui.icons.texture(option[2]),str(option[1]));slot.set_item_metadata(slot.item_count-1,option[0])
		if filter_slot==option[0]:slot.select(slot.item_count-1)
	slot.add_theme_constant_override("icon_max_width",24);slot.disabled=busy()
	slot.item_selected.connect(func(i):select_slot(str(slot.get_item_metadata(i))));ui.memory.key(slot,"shop_filter")
func sale_mode() -> bool:
	return ui.page=="shop" and pages.facility_entry.view!="top" and c().get("phase")=="town"
func selected_owner() -> String:return ui.shop_uid if sale_mode() else ""
func owner_pressed(uid: String) -> bool:
	if not sale_mode():return false
	if busy() or ui.modal_open():return true
	if not c().get("selected",[]).has(uid):return true
	ui.shop_uid=uid;pages.party_uid=uid;sale.apply_owner(uid);selected_equipment={}
	if comparison_view!=null:comparison_view.invalidate()
	if selection_kind!="buy":selection_kind=""
	ui.render();return true
func render(parent):
	if not c().get("selected",[]).has(ui.shop_uid):
		ui.shop_uid=str(c().get("selected",[""])[0])
	if sale.owner_id!=ui.shop_uid:sale.apply_owner(ui.shop_uid)
	var layout=ui.mock_shell.columns(parent);layout.name="ShopWorkspace";layout.custom_minimum_size.y=ui.mock_shell.content_height()
	layout.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	var column=preload("res://member_loadout_column.gd").new()
	layout.add_child(column)
	inventory_column=column
	render_inventory_column(column)
	var middle=make_panel(layout,"ShopTransaction",0)
	transaction_column=middle
	var stock=make_panel(layout,"ShopCatalog",ui.mock_shell.grid_cell().x*2)
	catalog_column=stock
	backdrop(stock,pages.facility_art.npc.texture,"ShopKeeperArt")
	render_transaction(middle)
	render_catalog(stock)
func render_inventory_column(column):
	var person={}
	for member in ui.roster():
		if member.id==ui.shop_uid:person=member;break
	column.build(ui,person,inventory_tab,set_inventory_tab,"ShopInventoryTab_",busy(),true,true)
	column.panel.name="ShopInventory"
	column.portrait.name="ShopCustomerArt"
	var slot=selected_equipment.get("equipped_slot","") if selection_kind=="equipment" else ""
	if selection_kind=="buy" and c().location!="south":slot=ui.shop_slot
	if selection_kind=="equipment" and not person.get("equipmentSlots",[]).any(func(s):return s.slot==slot and s.id==selected_equipment.id):
		selected_equipment={};selection_kind="";slot=""
	if inventory_tab=="equipment":
		column.equipment(ui,person,slot,"ShopEquipped_",select_equipment,pages.party_view.workspace.payload.bind(ui.shop_uid),busy(),false)
		for entry in person.get("equipmentSlots",[]):
			var button=column.find_child("ShopEquipped_"+str(entry.slot),true,false)
			if button==null:continue
			var item=column.slot_item(ui,person,entry)
			var payload=func():
				if busy() or item.get("type")=="empty" or item.occupied:return null
				return pages.party_view.workspace.payload(item,"transferEquipped",entry.slot,ui.shop_uid)
			preload("res://item_drag.gd").source(button,payload,str(item.name),button.icon,can_drop_product.bind(ui.shop_uid),drop_equipment.bind(str(entry.slot)))
	elif inventory_tab=="inventory":
		var overlay=column.inventory_overlay()
		preload("res://item_drag.gd").target(overlay,can_drop_product.bind(ui.shop_uid),drop_inventory)
		var filter=preload("res://member_inventory.gd").add_filter(ui,overlay,person,sale.inventory_filter,sale.change_filter)
		filter.name="ShopInventoryFilter"
		filter.disabled=busy()
		var inventory=ui.scroller(overlay)
		inventory.get_parent().name="ShopInventoryScroll"
		preload("res://item_drag.gd").target(inventory,can_drop_product.bind(ui.shop_uid),drop_inventory)
		preload("res://item_drag.gd").target(inventory.get_parent(),can_drop_product.bind(ui.shop_uid),drop_inventory)
		ui.memory.watch(inventory.get_parent(),"shop_inventory_"+inventory_tab)
		sale.render_inventory(inventory)
	elif inventory_tab=="ability":
		column.render_ability(ui,person,false,"ShopAbilityValues","shop_inventory_ability")
	elif inventory_tab=="skills":
		column.render_skills(ui,person,"ShopSkill_","ShopSkillList")
func has_active_transaction() -> bool:
	if selection_kind=="sell":return not sale.selected().is_empty()
	if selection_kind=="owned":return not sale.selected().is_empty()
	if selection_kind=="equipment":return not selected_equipment.is_empty()
	if selection_kind=="buy":return not pages.gear_id.is_empty()
	return false
func render_transaction(middle):
	var active=has_active_transaction()
	var panel=middle.get_parent() as PanelContainer
	if panel!=null:
		panel.add_theme_stylebox_override("panel",Tokens.box(Tokens.SURFACE,Tokens.BORDER,Tokens.RADIUS_SM,Tokens.SPACE_NONE,Tokens.BORDER_WIDTH) if active else StyleBoxEmpty.new())
	if active:
		var heading=l(middle,"購入" if selection_kind=="buy" else "売却" if selection_kind=="sell" else "取引を確認")
		heading.name="ShopTransactionHeading"
		heading.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		var heading_style=StyleBoxFlat.new()
		heading_style.bg_color=Color.TRANSPARENT
		heading_style.border_color=Tokens.BORDER
		heading_style.border_width_bottom=Tokens.BORDER_WIDTH
		heading_style.content_margin_left=Tokens.SPACE_SM
		heading_style.content_margin_right=Tokens.SPACE_SM
		heading_style.content_margin_top=Tokens.SPACE_SM
		heading_style.content_margin_bottom=Tokens.SPACE_SM
		heading.add_theme_stylebox_override("normal",heading_style)
	var detail=ui.scroller(middle);detail.get_parent().name="ShopTransactionScroll"
	# Purchase/owned comparisons share a column split. Reserve the same gutter
	# whether or not notes need a scrollbar, including immediately after a buy.
	if selection_kind in ["buy","owned"]:
		detail.get_parent().vertical_scroll_mode=ScrollContainer.SCROLL_MODE_RESERVE
	else:
		detail.get_parent().vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_NEVER
	detail.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	var operations=VBoxContainer.new();operations.name="ShopTransactionFooter";operations.add_theme_constant_override("separation",Tokens.SPACE_NONE);middle.add_child(operations)
	if selection_kind!="buy":operations.custom_minimum_size.y=ui.mock_shell.grid_cell().y*2
	if active:
		var footer_divider=ColorRect.new();footer_divider.name="ShopFooterDivider";footer_divider.color=Tokens.BORDER;footer_divider.custom_minimum_size.y=Tokens.BORDER_WIDTH;footer_divider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;footer_divider.mouse_filter=Control.MOUSE_FILTER_IGNORE;operations.add_child(footer_divider)
	var footer_margin=MarginContainer.new();footer_margin.size_flags_vertical=Control.SIZE_EXPAND_FILL;footer_margin.add_theme_constant_override("margin_left",Tokens.SPACE_SM);footer_margin.add_theme_constant_override("margin_right",Tokens.SPACE_SM);footer_margin.add_theme_constant_override("margin_top",Tokens.SPACE_XS);footer_margin.add_theme_constant_override("margin_bottom",Tokens.SPACE_XS);operations.add_child(footer_margin)
	var footer_body=VBoxContainer.new();footer_body.size_flags_vertical=Control.SIZE_EXPAND_FILL;footer_body.add_theme_constant_override("separation",Tokens.SPACE_XS);footer_margin.add_child(footer_body)
	# Grow feedback and payment details upward, keeping the action row under the pointer.
	footer_body.alignment=BoxContainer.ALIGNMENT_END
	render_notice(footer_body)
	var footer=ui.row(footer_body);footer.alignment=BoxContainer.ALIGNMENT_END
	if selection_kind=="sell":
		sale.render_detail(detail,footer)
		b(footer,"商品一覧へ",func():selection_kind="";ui.render(),busy(),"md")
	elif selection_kind=="owned" and not sale.selected().is_empty():
		var member=ui.roster().filter(func(u):return u.id==ui.shop_uid)[0]
		pages.party_view.workspace.owned_comparison(detail,footer_body,member,sale.selected(),cancel_owned_comparison)
	elif selection_kind=="equipment":
		if not selected_equipment.is_empty():
			pages.party_view.workspace.equipped_detail(detail,ui.shop_uid,selected_equipment,busy())
	elif selection_kind=="buy" and not pages.gear_id.is_empty():
		if pages.gear_id=="north-silver" and c().get("location")=="north":render_north_silver_selection(detail,footer)
		elif c().get("location")=="south":render_consumable_selection(detail,footer)
		else:
			if comparison_view==null:comparison_view=preload("res://shop_comparison.gd").new(self)
			comparison_view.render_inline(detail,footer,pages.gear_id,ui.shop_uid)
	var finish=b(footer,"取引終了",finish_trading,busy(),"md");finish.name="ShopExit";finish.size_flags_horizontal=Control.SIZE_SHRINK_END
func render_catalog(stock):
	preload("res://item_drag.gd").target(stock,can_drop_sale,drop_sale)
	l(stock,"商品リスト").name="ShopCatalogHeading";product_filter(stock)
	var products=ui.scroller(stock);products.get_parent().name="ShopProductsScroll";ui.memory.watch(products.get_parent(),"shop_products")
	preload("res://item_drag.gd").target(products,can_drop_sale,drop_sale)
	preload("res://item_drag.gd").target(products.get_parent(),can_drop_sale,drop_sale)
	sync_product_rows(products)

func sync_product_rows(products: Control):
	var items=offered()
	var visible_ids={}
	for index in range(items.size()):
		var item=items[index]
		var key="Product_"+str(item.id)
		var control=products.get_node_or_null(key)
		if control==null:
			render_product(products,item)
			control=products.get_node(key)
		visible_ids[key]=true
		if control.get_index()!=index:products.move_child(control,index)
	for control in products.get_children():
		control.visible=visible_ids.has(str(control.name))
	var silver_var: Variant = c().get("northSilverOffer", null)
	if str(c().get("location", "")) == "north" and silver_var is Dictionary and filter_slot == "all":
		var silver_offer: Dictionary = silver_var
		var silver_key: String = "Product_north-silver"
		var silver_node: Node = products.get_node_or_null(silver_key)
		if silver_node == null:
			render_north_silver_product(products, silver_offer)
			silver_node = products.get_node_or_null(silver_key)
		if silver_node is Control:
			(silver_node as Control).visible = true
			products.move_child(silver_node, 0)
		visible_ids[silver_key] = true
	if items.is_empty() and not visible_ids.has("Product_north-silver"):
		var empty=products.get_node_or_null("EmptyStock")
		if empty==null:
			empty=l(products,"販売品はありません")
			empty.name="EmptyStock"
		empty.show()

func make_panel(parent: Control,node_name: String,width: float) -> VBoxContainer:
	var panel=PanelContainer.new();panel.name=node_name;panel.custom_minimum_size.x=width;panel.size_flags_vertical=Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL if width==0 else Control.SIZE_FILL
	var style=Tokens.box(Tokens.SURFACE,Tokens.BORDER,Tokens.RADIUS_SM,Tokens.SPACE_NONE,Tokens.BORDER_WIDTH);panel.add_theme_stylebox_override("panel",style);parent.add_child(panel)
	var body=VBoxContainer.new();body.add_theme_constant_override("separation",Tokens.SPACE_NONE);body.size_flags_vertical=Control.SIZE_EXPAND_FILL;panel.add_child(body)
	return body
func backdrop(body: Control,texture: Texture2D,node_name: String):
	if texture==null:return
	var image=TextureRect.new();image.name=node_name;image.texture=texture;image.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;image.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;image.modulate.a=.2;image.mouse_filter=Control.MOUSE_FILTER_IGNORE
	# A plain Control is outside the VBox flow, so artwork never changes row sizes.
	var layer=Control.new();layer.name=node_name+"Layer";layer.mouse_filter=Control.MOUSE_FILTER_IGNORE;body.get_parent().add_child(layer);body.get_parent().move_child(layer,0);layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);
	layer.add_child(image);image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);image.offset_top=64;image.offset_bottom=-8
func set_inventory_tab(value: String):
	if busy() or value==inventory_tab:return
	inventory_tab=value
	if not is_instance_valid(inventory_column) or not inventory_column.is_inside_tree():
		ui.render();return
	ui.refresh_panel(func():
		ui.clear(inventory_column)
		render_inventory_column(inventory_column))
func render_product(parent: Control,item: Dictionary):
	var choose=b(parent,"",open_comparison.bind(str(item.id)),busy());choose.name="Product_"+str(item.id);choose.custom_minimum_size=Vector2(0,68);choose.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var margin=MarginContainer.new();margin.mouse_filter=Control.MOUSE_FILTER_IGNORE;choose.add_child(margin);margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);margin.add_theme_constant_override("margin_left",Tokens.SPACE_SM);margin.add_theme_constant_override("margin_right",Tokens.SPACE_SM)
	ui.mock_shell.bind_button_text(choose,margin)
	var line=HBoxContainer.new();line.add_theme_constant_override("separation",Tokens.SPACE_SM);line.mouse_filter=Control.MOUSE_FILTER_IGNORE;margin.add_child(line)
	ui.icons.add(line,str(item.id) if c().location=="south" else ui.icons.equipment(item),36)
	var title=l(line,str(item.name));title.add_theme_font_size_override("font_size",Tokens.FONT_SM);title.mouse_filter=Control.MOUSE_FILTER_IGNORE;title.autowrap_mode=TextServer.AUTOWRAP_OFF;title.clip_text=true;choose.tooltip_text=str(item.name)
	if PRODUCT_USES.has(item.id):title.text+="\n"+str(PRODUCT_USES[item.id])
	var values=VBoxContainer.new()
	values.mouse_filter=Control.MOUSE_FILTER_IGNORE
	values.alignment=BoxContainer.ALIGNMENT_CENTER
	values.add_theme_constant_override("separation",Tokens.SPACE_NONE)
	line.add_child(values)
	var price=l(values,"%d G" % int(item.price))
	var weight=l(values,"Wt %s" % (str(item.weight) if item.get("weight")!=null else "不明"))
	price.add_theme_font_size_override("font_size",Tokens.FONT_SM)
	weight.add_theme_font_size_override("font_size",Tokens.FONT_SM)
	for label in [price,weight]:
		label.autowrap_mode=TextServer.AUTOWRAP_OFF
		label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
		label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	ui.mark_selected(choose,selection_kind=="buy" and pages.gear_id==str(item.id));ui.memory.key(choose,"product_"+str(item.id))
	preload("res://equipment_tooltip.gd").bind_hover(choose,{"id":item.id,"name":item.name,"kind":"item" if c().location=="south" else "equipment","count":1,"definition":item},c())
	choose.tooltip_text=str(item.name)
	preload("res://item_drag.gd").source(choose,func():
		if busy():return null
		return {"kind":"shop_product","item":str(item.id),"connection":ui.engine.connection_generation,"token":c().get("inventoryToken"),"epoch":pages.epoch},str(item.name),ui.icons.texture(str(item.id) if c().location=="south" else ui.icons.equipment(item)),can_drop_sale,drop_sale)
func mark_comparison_slot(slot: String):
	if not is_instance_valid(inventory_column) or inventory_tab!="equipment":return
	for button in inventory_column.find_children("ShopEquipped_*","Button",true,false):
		ui.mark_selected(button,button.name=="ShopEquipped_"+slot)

func select_equipment(gear: Dictionary):
	if busy():return
	var slot=str(gear.get("equipped_slot",""))
	# While a product is being compared, clicking an equipped slot switches the
	# comparison target instead of replacing the inline comparison with details.
	if selection_kind=="buy" and c().location!="south" and slot!=ui.shop_slot and comparison_view.slots_for(comparison_view.item()).has(slot):
		comparison_view.switch_target(ui.shop_uid,slot)
		return
	ui.shop_slot=slot
	selection_kind="equipment";selected_equipment=gear;sale.item_id="";ui.render()
func checkout_fields(actions: Control,unit_price: int,changed: Callable) -> Label:
	return transaction_fields(actions,true,unit_price,purchase_quantity,99,func(value):
		purchase_quantity=int(value)
		changed.call())

func transaction_fields(actions: Control,buying: bool,unit_price: int,amount: int,limit: int,changed: Callable) -> Label:
	var total=actions.get_parent()
	var quantity_line=ui.row(total)
	total.move_child(quantity_line,actions.get_index())
	var caption=ui.label_(quantity_line,"購入数" if buying else "売却数")
	caption.autowrap_mode=TextServer.AUTOWRAP_OFF
	caption.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
	var quantity=SpinBox.new();quantity.name="ShopPurchaseQuantity" if buying else "FacilitySaleQuantity";quantity.min_value=1;quantity.max_value=limit;quantity.value=amount;quantity.editable=not busy();quantity_line.add_child(quantity)
	ui.label_(quantity_line,"単価 %d G" % unit_price)
	quantity.value_changed.connect(changed)
	var money=ui.icons.line(ui,total,"money","金額を確認中…");money.name="ShopComparisonPayment" if buying else "FacilitySaleTotals"
	actions.get_parent().move_child(money.get_parent(),actions.get_index())
	return money

func wt_number(value) -> String:
	return "?" if value==null else String.num(value,2).trim_suffix(".0")

func purchase_weight_text(uid: String,load_info: Dictionary) -> String:
	var before=load_info.before;var after=load_info.after
	var text="%s　Wt %s / %s → %s / %s" % [ui.member_name(uid),wt_number(before.total),int(before.limit),wt_number(after.total),int(after.limit)]
	if after.fallenShare>0:
		text+="\n本人 %s → %s Wt ＋ 搬送分 %s Wt" % [wt_number(before.own),wt_number(after.own),wt_number(after.fallenShare)]
	if after.over:text+="\n上限超過：戦闘SPD半減・区間移動時間2倍"
	return text

func display_payment(money: Label,buy: Button,cost: Dictionary,requires_confirmation:=true):
	money.text="所持金 %d G − 購入 %d G = 残金 %d G" % [cost.goldBefore,cost.cost,cost.afterGold] if cost.get("ok",false) else "購入不可："+str(cost.reason)
	var receiver=cost.get("loads",{}).keys()[0] if cost.get("loads",{}).size()==1 else ui.shop_uid
	if cost.get("loads",{}).has(receiver):
		money.text+="\n"+purchase_weight_text(receiver,cost.loads[receiver])
	money.add_theme_color_override("font_color",Tokens.INK if cost.get("ok",false) else Tokens.DANGER)
	buy.text=("%d個の購入へ" if requires_confirmation else "%d個購入する") % cost.count
	buy.disabled=not cost.get("ok",false) or busy();buy.set_meta("base_disabled",buy.disabled)
	buy.tooltip_text="購入品はインベントリへ入ります。" if not buy.disabled else str(cost.get("reason","購入できません"))
func consumable_payment(item: Dictionary,uid: String) -> Dictionary:
	var limits=c().itemLimits[uid][item.id]
	var cost=int(item.price)*purchase_quantity
	var reason=""
	if purchase_quantity>limits.funds:reason="所持金が不足しています"
	elif purchase_quantity+limits.stock>99:reason="所持数の上限を超えます"
	elif not limits.space:reason="選択した人物のインベントリに空きがありません"
	var before=c().shopLoads[uid]
	var after=before.duplicate()
	after.own+=item.weight*purchase_quantity
	after.total=after.own+after.fallenShare
	after.over=c().characters[uid].hp>0 and after.total>after.limit
	return {"ok":reason.is_empty(),"reason":reason,"count":purchase_quantity,"cost":cost,"goldBefore":c().gold,"afterGold":int(c().gold)-cost,
		"loads":{uid:{"before":before,"after":after}}}

func render_consumable_selection(parent: Control,actions: Control):
	var items=c().get("shop",[]).filter(func(item):return item.id==pages.gear_id)
	if items.is_empty():return
	var item=items[0]
	var title=ui.icons.line(ui,parent,str(item.id),str(item.name),true)
	title.add_theme_font_size_override("font_size",Tokens.FONT_DISPLAY)
	var definitions=c().get("itemDefinitions",[]).filter(func(entry):return entry.id==item.id)
	if not definitions.is_empty():
		var definition=definitions[0]
		l(parent,preload("res://item_menu.gd").effect(definition))
	var uid: String=ui.shop_uid
	var held=int(c().characters[uid].inventory.get(item.id,0))
	var owned=l(parent,"")
	owned.name="ShopRecipientStock"
	var buy=b(actions,"購入へ",confirm_purchase.bind(str(item.id),uid),true,"md")
	buy.theme_type_variation=&"ActionButton"
	buy.name="ProductBuy_"+str(item.id)+"_1"
	buy.size_flags_horizontal=Control.SIZE_SHRINK_END
	var update=func():
		var limits=c().itemLimits[uid][item.id]
		var capacity=c().inventoryByCharacter[uid].capacity
		var slots="制限なし" if capacity.limit==null else "空き%d枠" % maxi(0,int(capacity.limit-capacity.used))
		owned.text="%sの所持数　%d → %d個（%s）\n購入上限 %d個 ／ 所持金で%d個 ／ 倉庫込み %d/99個" % [ui.member_name(uid),held,held+purchase_quantity,slots,int(limits.max),int(limits.funds),int(limits.stock)]
		display_payment(actions.get_parent().find_child("ShopComparisonPayment",true,false),buy,consumable_payment(item,uid))
	checkout_fields(actions,item.price,update)
	update.call()

func render_north_silver_product(parent: Control, offer: Dictionary) -> void:
	var choose: Button = b(parent, "", open_comparison.bind("north-silver"), busy())
	choose.name = "Product_north-silver"
	choose.custom_minimum_size = Vector2(0, 68)
	choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	choose.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", Tokens.SPACE_SM)
	margin.add_theme_constant_override("margin_right", Tokens.SPACE_SM)
	ui.mock_shell.bind_button_text(choose, margin)
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", Tokens.SPACE_SM)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(line)
	ui.icons.add(line, "items", 36)
	var title: Label = l(line, "%s\n素材（回上限 %d個・町信用 %d）" % [str(offer.get("name", "北の銀")), int(offer.get("limit", 1)), int(offer.get("credit", 0))])
	title.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.clip_text = true
	var values: VBoxContainer = VBoxContainer.new()
	values.mouse_filter = Control.MOUSE_FILTER_IGNORE
	values.alignment = BoxContainer.ALIGNMENT_CENTER
	values.add_theme_constant_override("separation", Tokens.SPACE_NONE)
	line.add_child(values)
	var price_lbl: Label = l(values, "%d G" % int(offer.get("price", 60)))
	var wt_lbl: Label = l(values, "Wt %d" % int(offer.get("weight", 2)))
	price_lbl.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	wt_lbl.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	for lbl in [price_lbl, wt_lbl]:
		lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.mark_selected(choose, selection_kind == "buy" and pages.gear_id == "north-silver")

func render_north_silver_selection(parent: Control, actions: Control) -> void:
	var offer_var: Variant = c().get("northSilverOffer", null)
	if not (offer_var is Dictionary):
		return
	var offer: Dictionary = offer_var
	var unit_price: int = int(offer.get("price", 60))
	var limit: int = maxi(1, int(offer.get("limit", 1)))
	var owned: int = int(offer.get("owned", 0))
	var gold_now: int = int(c().get("gold", 0))
	var uid: String = ui.shop_uid
	var title: Label = l(parent, "%s（素材）" % str(offer.get("name", "北の銀")), true)
	title.add_theme_font_size_override("font_size", Tokens.FONT_DISPLAY)
	l(parent, "工房製作（銀製の軽鎧＋1）や在庫納品に使える素材。\n現在の町信用：%d ／ 1回の上限：%d個 ／ 所持合計：%d個" % [int(offer.get("credit", 0)), limit, owned]).name = "NorthSilverInfo"
	purchase_quantity = clampi(purchase_quantity, 1, limit)
	var buy_btn: Button = b(actions, "北の銀を購入", func():
		if busy(): return
		await ui.act("buyNorthSilver", [uid, purchase_quantity])
	, true, "md")
	buy_btn.theme_type_variation = &"ActionButton"
	buy_btn.name = "ProductBuy_north-silver"
	buy_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	var total_parent: Control = actions.get_parent()
	var qty_row: HBoxContainer = ui.row(total_parent)
	total_parent.move_child(qty_row, actions.get_index())
	l(qty_row, "購入数").autowrap_mode = TextServer.AUTOWRAP_OFF
	var qty_box: SpinBox = SpinBox.new()
	qty_box.name = "NorthSilverQuantity"
	qty_box.min_value = 1
	qty_box.max_value = limit
	qty_box.value = purchase_quantity
	qty_box.editable = not busy()
	qty_row.add_child(qty_box)
	l(qty_row, "単価 %d G" % unit_price)
	var money_lbl: Label = l(total_parent, "")
	money_lbl.name = "NorthSilverPayment"
	total_parent.move_child(money_lbl, actions.get_index())
	var update_fn: Callable = func() -> void:
		var cost: int = unit_price * purchase_quantity
		var affordable: bool = gold_now >= cost
		var ok: bool = affordable and bool(offer.get("canBuy", false)) and purchase_quantity <= limit
		money_lbl.text = "所持金 %d G − 購入 %d G = 残金 %d G" % [gold_now, cost, gold_now - cost] if affordable else "所持金不足（必要 %d G）" % cost
		money_lbl.add_theme_color_override("font_color", Tokens.INK if ok else Tokens.DANGER)
		buy_btn.text = "%d個購入する" % purchase_quantity
		buy_btn.disabled = not ok or busy()
	qty_box.value_changed.connect(func(val: float) -> void:
		purchase_quantity = clampi(int(val), 1, limit)
		update_fn.call()
	)
	update_fn.call()

func finish_trading():
	if busy() or ui.modal_open():return
	if comparison_view!=null:comparison_view.invalidate()
	pages.gear_id="";selection_kind="";selected_equipment={};sale.reset();consent={};receipt={};transaction={};message=""
	pages.facility_entry.back()
func open_comparison(id: String):
	if busy() or ui.modal_open():return
	var previous_product=pages.gear_id
	var was_buy=selection_kind=="buy"
	selection_kind="buy";pages.gear_id=id;purchase_quantity=1;sale.item_id="";sale.quote={};sale.generation+=1;sale.previewing=false
	if comparison_view!=null:comparison_view.invalidate()
	if not was_buy or not is_instance_valid(transaction_column) or not transaction_column.is_inside_tree() or not is_instance_valid(catalog_column) or not catalog_column.is_inside_tree():
		ui.render();return
	ui.refresh_panel(func():
		ui.clear(transaction_column)
		render_transaction(transaction_column)
		if previous_product!=id:
			for product in [previous_product,id]:
				var control=catalog_column.find_child("Product_"+str(product),true,false)
				if control!=null:ui.mark_selected(control,product==id))
func render_notice(parent):
	if message.is_empty():return
	var host: Control=parent
	if not has_active_transaction():
		var frame=PanelContainer.new();frame.add_theme_stylebox_override("panel",Tokens.surface_box(Tokens.SURFACE,false,Tokens.RADIUS_SM,Tokens.SPACE_SM));parent.add_child(frame);host=frame
	var notice=l(host,message);notice.name="ShopNotice";notice.add_theme_color_override("font_color",Tokens.DANGER)
func record_sale(q: Dictionary):
	transaction={"kind":"sell","ownerId":q.ownerId,"text":"%sの%s×%dを売却 / 受取 %d G" % [q.ownerName,q.name,q.count,q.proceeds]};message="";ui.save_notice.display(str(transaction.text))
func cancel_pending():
	# Quotes are pure; an in-flight committed purchase must not be discarded here.
	if stage!="S1":return
	generation+=1;stage="S0";consent={}
func valid_ticket(ticket: int,epoch: int,connection: int,place: String) -> bool:
	if ticket!=generation or epoch!=pages.epoch or connection!=ui.engine.connection_generation or ui.closing:return false
	if ui.page!="shop" or c().get("phase")!="town" or str(c().get("location"))!=place or stage=="S1" and (ui.modal_open() or ui.locked):
		cancel_pending();return false
	return true
func cancel_purchase(ticket: int):
	if ticket!=generation or stage=="S5":return
	generation+=1;consent={};stage="S0";ui.render()
func confirm_purchase(id: String="",recipient: String="",count: int=1,direct:=false):
	if busy() or id.is_empty():return
	if not recipient.is_empty() and not c().get("selected",[]).has(recipient):return
	if c().get("location")=="south":
		confirm_consumable(id,recipient);return
	stage="S1";generation+=1;var ticket=generation;var epoch=pages.epoch;var connection=ui.engine.connection_generation;var place=str(c().get("location"))
	var reply=await ui.engine.request({"op":"campaign","action":"purchaseQuote","args":[id,null if recipient.is_empty() else recipient,count]})
	if not valid_ticket(ticket,epoch,connection,place):return
	if reply.get("connection_lost",false):unknown=true;stage="S7";message="接続が失われました。購入は確定していません。";ui.handle_connection_loss(reply,connection);return
	var q: Dictionary=reply.get("purchaseQuote",{})
	if not reply.get("ok",false) or not q.get("ok",false):stage="S0";message=str(q.get("reason",reply.get("error","購入できません")));ui.render();return
	if direct and not recipient.is_empty():
		stage="S9"
		await buy(q,recipient,ticket)
		return
	consent=q.duplicate(true);stage="S4"
	ui.dialog.open("購入の確認",func(body,actions):
		l(body,"%s / %d個" % [q.gear.name,q.count],true)
		l(body,"支払 %d G / 所持金 %d → %d G" % [q.cost,q.goldBefore,q.afterGold],true).name="PurchasePayment"
		if q.get("loads",{}).has(recipient):l(body,purchase_weight_text(recipient,q.loads[recipient])).name="PurchaseWeight"
		l(body,ui.member_name(recipient)+"のインベントリへ購入しますか？" if not recipient.is_empty() else "購入しますか？ 同意後に受取人を選びます。自動装備はしません。")
		b(actions,"キャンセル",ui.dialog.close).name="PurchaseDecline"
		ui.primary(b(actions,"購入する",func():
			if ticket!=generation or stage!="S4":return
			ui.dialog.close(false);stage="S9"
			if recipient.is_empty():choose_recipient(ticket)
			else:buy(q,recipient,ticket))).name="PurchaseAgree",
		cancel_purchase.bind(ticket))
func choose_recipient(ticket: int):
	if ticket!=generation or stage!="S9":return
	ui.dialog.open("受取人の選択",func(body,actions):
		l(body,"%s / %d個" % [consent.gear.name,consent.count],true)
		l(body,"支払 %d G / 所持金 %d → %d G" % [consent.cost,consent.goldBefore,consent.afterGold]).name="RecipientPayment"
		l(body,"誰のインベントリに入れますか？ 受取確定まで所持金は減りません。")
		for person in ui.roster():
			if not c().get("selected",[]).has(person.id):continue
			var load_info=consent.loads.get(person.id)
			var line=ui.row(body);ui.portrait(line,person,false,56)
			var recipient=b(line,str(person.name)+"のインベントリへ",buy.bind(consent.duplicate(true),str(person.id),ticket))
			recipient.disabled=load_info==null
			if load_info!=null:l(line,purchase_weight_text(person.id,load_info))
			recipient.name="PurchaseRecipient_"+str(person.id);recipient.theme_type_variation=&"ActionButton"
		b(actions,"取り消す",ui.dialog.close).name="PurchaseRecipientCancel",
		cancel_purchase.bind(ticket))
func buy(q: Dictionary,uid: String,ticket: int):
	if stage!="S9" or ticket!=generation or ui.locked or unknown:return
	stage="S5";var epoch=pages.epoch;var connection=ui.engine.connection_generation;var place=str(c().get("location"))
	var before=int(c().get("characters",{}).get(uid,{}).get("inventory",{}).get(q.gearId,0))
	ui.dialog.close(false);consent={};ui.render()
	var result=await ui.update({"op":"campaign","action":"buyInventory","args":[uid,q.gearId,q.token,q.count]})
	if not valid_ticket(ticket,epoch,connection,place):return
	var after=int(c().get("characters",{}).get(uid,{}).get("inventory",{}).get(q.gearId,0))
	if result.get("ok",false) and after==before+int(q.count) and c().get("gold")==q.afterGold:
		stage="S0";receipt=q.duplicate(true);receipt.characterId=uid;message=""
		transaction={"kind":"buy","ownerId":uid,"text":"%sへ %s×%d / 支払 %d G" % [ui.member_name(uid),q.gear.name,q.count,q.cost]}
		ui.save_notice.display(str(transaction.text))
		ui.render()
		# The link belongs to this purchase's controls and expires with them.
		var received=ui.row(transaction_column)
		transaction_column.move_child(received,transaction_column.get_node("ShopTransactionFooter").get_index())
		l(received,"%sが受け取りました（未装備）" % ui.member_name(uid)).name="ShopRecipientStatus"
		var link=b(received,"%sのインベントリを開く" % ui.member_name(uid),open_recipient_inventory.bind(uid),false,"md")
		link.name="ShopOpenRecipientInventory"
		link.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN
		return
	unknown=result.get("connection_lost",false) or result.get("ok",false);stage="S7" if unknown else "S0"
	message="購入結果を確認できません。再送せず保存済みの進行を読み込んで確認してください。" if unknown else "購入を確定できませんでした。所持金・在庫を確認して選び直してください。"
	ui.render()
var shop_return_ctx: Dictionary = {}
func open_recipient_inventory(uid: String):
	if busy() or ui.modal_open() or not c().get("selected",[]).has(uid):return
	shop_return_ctx = {"location":str(c().get("location","")),"uid":uid,"item":str(pages.gear_id),"filter":str(filter_slot),"offer":str(pages.quest_board.selected_id),"epoch":int(pages.epoch)}
	pages.party_uid=uid
	pages.party_view.workspace.inventory_filter="all"
	ui.mock_shell.character_origin="shop"
	pages.party_view.open_camp_inventory()
func start_trial(id: String=""):
	if busy() or id.is_empty():return
	stage="S1";generation+=1;var ticket=generation;var epoch=pages.epoch;var connection=ui.engine.connection_generation;var place=str(c().get("location"))
	var candidates=[]
	var item: Dictionary={}
	for gear in c().get("shop",[]):
		if gear.id==id:item=gear;break
	if item.is_empty():stage="S0";return
	var options=comparison_view.slots_for(item)
	var slot=str(ui.shop_slot if options.has(ui.shop_slot) else options[0])
	for person in ui.roster():
		if not c().get("selected",[]).has(person.id):continue
		var reply=await ui.engine.request({"op":"campaign","action":"previewGear","args":[person.id,id,slot]})
		if not valid_ticket(ticket,epoch,connection,place):return
		if reply.get("connection_lost",false):stage="S7";unknown=true;ui.handle_connection_loss(reply,connection);return
		var q: Dictionary=reply.get("previewGear",{});candidates.append({"id":person.id,"person":person,"ok":reply.get("ok",false) and q.get("eligible",false) and q.get("available",false),"reason":q.get("reason","試用できません")})
	stage="S4"
	ui.dialog.open("木人で試す人物",func(body,actions):
		l(body,str(item.name),true);l(body,"誰で試しますか？ 試用後は元の所持金・在庫・装備へ戻ります。")
		for candidate in candidates:
			var line=ui.row(body);ui.portrait(line,candidate.person,false,56)
			var caption=str(candidate.person.name)+(" / "+str(candidate.reason) if not candidate.ok else "")
			b(line,caption,run_trial.bind(str(candidate.id),id,slot,ticket),not candidate.ok).name="TrialRecipient_"+str(candidate.id)
		b(actions,"取り消す",ui.dialog.close).name="TrialRecipientCancel",
		cancel_purchase.bind(ticket))
func run_trial(uid: String,id: String,slot: String,ticket: int):
	if ticket!=generation or stage!="S4" or ui.locked:return
	stage="S8";ui.dialog.close(false);ui.shop_uid=uid;ui.shop_slot=slot;pages.gear_id=id
	await ui.act("trial",[uid,id,slot])
	if ui.data.get("trial")==null:stage="S0";ui.render()
func back_list():
	if stage=="S5" or unknown:return
	generation+=1;stage="S0";consent={};pages.invalidate_quote();ui.render()
func select_slot(id: String):
	if busy() or id==filter_slot:return
	filter_slot=id
	if not is_instance_valid(catalog_column) or not catalog_column.is_inside_tree():
		ui.render()
		return
	var selector=catalog_column.get_node("ShopSlotFilter")
	for index in range(selector.item_count):
		if selector.get_item_metadata(index)==id:selector.select(index);break
	var scroll=catalog_column.get_node("ShopProductsScroll")
	ui.refresh_panel(func():
		ui.memory.scrolls.erase("shop_products")
		sync_product_rows(scroll.get_child(0))
		scroll.scroll_vertical=0)
func select_member(id: String):
	if not busy():ui.shop_uid=id
func select_product(id: String):
	pages.gear_id=id;back_list()
func escape() -> bool:
	if ui.page!="shop":return false
	if stage in ["S1","S5"] or unknown:return true
	if stage!="S0":back_list();return true
	return false

func can_drop_product(data: Dictionary,uid: String) -> bool:
	return not busy() and not ui.modal_open() and ui.page=="shop" and c().get("selected",[]).has(uid) and data.get("kind")=="shop_product" and data.get("connection")==ui.engine.connection_generation and data.get("epoch")==pages.epoch and data.get("token")==c().get("inventoryToken") and offered().any(func(item):return item.id==data.get("item"))

func preview_owned_drop(data: Dictionary):
	if not can_drop_sale(data) or data.get("action")!="transfer":return
	for item in sale.entries():
		if item.id==data.get("item") and item.get("equipSlots",[]).any(func(option):return option.ok):
			sale.apply_owner(ui.shop_uid)
			sale.item_id=str(item.id)
			selection_kind="owned"
			ui.render()
			return
func cancel_owned_comparison():
	selection_kind="";sale.item_id="";ui.render()

func drop_inventory(data: Dictionary):
	if not can_drop_product(data,ui.shop_uid):return
	purchase_quantity=1
	confirm_purchase(str(data.item),ui.shop_uid)

func drop_equipment(data: Dictionary,slot: String):
	if not can_drop_product(data,ui.shop_uid):return
	var uid=ui.shop_uid;var id=str(data.item);var token=data.token
	stage="S1";generation+=1;var ticket=generation;var epoch=pages.epoch;var connection=ui.engine.connection_generation;var place=str(c().get("location"))
	var reply=await ui.engine.request({"op":"campaign","action":"previewGear","args":[uid,id,slot,true]})
	if not valid_ticket(ticket,epoch,connection,place):return
	if reply.get("connection_lost",false):
		unknown=true;stage="S7";ui.handle_connection_loss(reply,connection);return
	var q: Dictionary=reply.get("previewGear") if reply.get("previewGear") is Dictionary else {}
	if token!=c().get("inventoryToken") or not reply.get("ok",false) or not q.get("eligible",false) or not q.get("available",false) or not q.get("affordable",false) or q.get("same",false):
		stage="S0"
		message="装備・所持品が変わりました。選び直してください。"
		if q.is_empty():message="この部位には装備できません。"
		elif not q.get("eligible",false):message=str(q.get("reason","装備条件を満たしていません。"))
		elif not q.get("affordable",false):message="所持金が不足しています。"
		elif q.get("same",false):message="同じ装備を使用中です。"
		ui.render();return
	if not q.get("load") is Dictionary:
		stage="S0";message="この購入は確定できません。";ui.render();return
	stage="S4"
	ui.dialog.open("購入して装備",func(body,actions):
		l(body,"%s / %s / 支払 %d G" % [ui.member_name(uid),q.gear.name,int(q.cost)],true)
		l(body,purchase_weight_text(uid,q.load)).name="PurchaseWeight"
		l(body,"選んだ部位に装備します。交換前の装備はインベントリに残ります。")
		b(actions,"キャンセル",ui.dialog.close).name="PurchaseDecline"
		var agree=b(actions,"購入して装備",func():
			if stage!="S4" or not valid_ticket(ticket,epoch,connection,place):return
			stage="S5";ui.dialog.close(false)
			var result=await ui.update({"op":"campaign","action":"buyGear","args":[uid,id,slot,token]})
			if not valid_ticket(ticket,epoch,connection,place):return
			unknown=result.get("connection_lost",false);stage="S7" if unknown else "S0"
			message="" if result.get("ok",false) else "購入・装備を確定できませんでした。状態を確認して選び直してください。"
			if result.get("ok",false):ui.save_notice.display("購入して装備しました")
			ui.render())
		agree.name="PurchaseAgree";agree.theme_type_variation=&"ActionButton",
		cancel_purchase.bind(ticket))

func can_drop_sale(data: Dictionary) -> bool:
	return not busy() and not ui.modal_open() and sale_mode() and data.get("kind")=="character_transfer" and data.get("owner")==ui.shop_uid and data.get("epoch")==pages.epoch and data.get("token")==c().get("inventoryToken") and data.get("connection")==ui.engine.connection_generation

func drop_sale(data: Dictionary):
	if not can_drop_sale(data):return
	if data.get("action")!="transfer":
		message="装備中の品は先に外してください。";ui.render();return
	sale.select_item(str(data.item))
	var ticket=sale.generation
	while sale.previewing:
		await ui.get_tree().process_frame
		if ticket!=sale.generation or not sale_mode():return
	if ticket==sale.generation:sale.confirm_sale()

func confirm_consumable(id: String,uid: String):
	var products=offered().filter(func(item):return item.id==id)
	if products.is_empty() or uid.is_empty() or not c().get("selected",[]).has(uid):return
	var item=products[0];var token=c().get("inventoryToken");var count=purchase_quantity;var cost=int(item.price)*count
	var payment=consumable_payment(item,uid)
	if not payment.ok:message=str(payment.get("reason","所持金・インベントリの空きを確認してください。"));ui.render();return
	generation+=1;var ticket=generation;stage="S4"
	ui.dialog.open("購入の確認",func(body,actions):
		l(body,"%s ×%d / 支払 %d G / %sのインベントリへ" % [item.name,count,cost,ui.member_name(uid)],true)
		b(actions,"キャンセル",ui.dialog.close).name="PurchaseDecline"
		l(body,purchase_weight_text(uid,payment.loads[uid])).name="PurchaseWeight"
		var agree=b(actions,"購入する",func():
			if stage!="S4" or ticket!=generation:return
			stage="S5";ui.dialog.close(false)
			var reply=await ui.update({"op":"campaign","action":"buyItem","args":[id,count,uid,token]})
			if ticket==generation:
				unknown=reply.get("connection_lost",false);stage="S7" if unknown else "S0"
				if reply.get("ok",false):
					transaction={"kind":"buy","ownerId":uid,"text":"%sへ %s×%d / 支払 %d G" % [ui.member_name(uid),item.name,count,cost]};message="";ui.save_notice.display(str(transaction.text))
				else:message=str(reply.get("error","購入結果を確認してください。"))
				ui.render())
		agree.name="PurchaseAgree";agree.theme_type_variation=&"ActionButton",
		cancel_purchase.bind(ticket))

func show_consumable_details(id: String):
	var products=offered().filter(func(item):return item.id==id)
	if products.is_empty():return
	var entry={"id":id,"name":products[0].name,"kind":"consumable","count":c().get("characters",{}).get(ui.shop_uid,{}).get("inventory",{}).get(id,0),"definition":c().get("itemDefinitions",[]).filter(func(item):return item.id==id)[0]}
	ui.show_equipment_details(entry)
