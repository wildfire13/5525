extends RefCounted
const ElementBadges=preload("res://element_badges.gd")
const Tokens=preload("res://ui_tokens.gd")
var owner_ref: WeakRef
var pages:
	get:return owner_ref.get_ref()
var ui
var workspace
var draft_uid := ""
var draft_token := ""
var draft: Dictionary={"str":0,"int":0,"agi":0}
var committing := false
var leave_pending := false
func _init(owner):
	owner_ref=weakref(owner)
	ui=owner.ui
	workspace=preload("res://character_workspace.gd").new(ui)
func l(parent,text,large:=false):return ui.label_(parent,str(text),large)
func b(parent,text,fn,disabled:=false):return ui.button(parent,text,fn,disabled)
func open_camp_inventory(tab: String="inventory"):
	if not guard_leave(open_camp_inventory.bind(tab)):return
	workspace.tab=tab;workspace.picked={};workspace.allocating=false
	ui.navigate("character")
func render_page(parent):
	workspace.render(parent)
func render(parent):
	if pages.warehouse_view.available():pages.warehouse_view.render(parent);return
	if pages.c().get("guildAvailable",false):pages.guild_view.render(parent);return
	render_page(parent)
func equipment_name(e: Dictionary) -> String:
	return str(e.get("name","なし")).trim_prefix(str(e.label)+":").trim_prefix(str(e.label)+"：").strip_edges()
func available_points(u: Dictionary) -> int:
	return int(u.get("statPoints",0))+int(u.get("practicePoints",0))
func growth(parent,u: Dictionary):
	ensure_draft(u)
	var stats=u.get("stats",u)
	var remaining=available_points(u)-draft_total();var editable=pages.c().get("phase")=="town" and ui.active_member(str(u.id)) and not committing
	var points=ui.row(parent)
	var info=ui.icons.apply(b(points,"ポイント説明",point_help),"attribute_points");info.name="AttributePointHelp";Tokens.apply_button_size(info)
	var count=l(points,"残り %d点" % remaining,true);count.name="AllocationRemaining"
	for stat in ["str","int","agi"]:
		var row=ui.row(parent);ui.icons.add(row,{"str":"strength","int":"intelligence","agi":"speed"}[stat],24)
		var value=l(row,"%s  %d → %d（＋%d）" % [stat.to_upper(),stats.get(stat,0),stats.get(stat,0)+draft[stat],draft[stat]])
		value.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var plus=b(row,"＋1",change_draft.bind(u,stat,1),not editable or remaining<=0);Tokens.apply_button_size(plus);ui.memory.key(plus,"allocate_"+stat)
		var minus=b(row,"−1",change_draft.bind(u,stat,-1),not editable or draft[stat]<=0);Tokens.apply_button_size(minus);ui.memory.key(minus,"allocate_minus_"+stat)
	var confirm=b(parent,"確定",confirm_allocation.bind(u),not editable or draft_total()==0);confirm.name="AllocationConfirm";confirm.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;Tokens.apply_button_size(confirm,Tokens.BUTTON_MD,true,Tokens.BUTTON_W_MD);ui.memory.key(confirm,"allocation_confirm")
	confirm.theme_type_variation=&"ActionButton"
	if u.get("practicePoints",0)>0:
		l(parent,"初便の振り返り（任意）\n前倒し%d点を含む。Lv3までの累計は4点です。" % u.practicePoints)
	if editable and draft_total()>0:
		var forecast=l(parent,"")
		forecast.name="GrowthForecast"
		preview_growth(u,forecast,draft.duplicate())
	elif editable:
		for q in pages.c().get("board",[]):
			for carrier in q.get("transport",[]):
				if carrier.id==u.id:l(parent,"雪道救出\n"+pages.quest_board.transport_text(carrier))
	if not editable:l(parent,"控えは編成してから操作できます。" if not ui.active_member(str(u.id)) else "成長の配分は町にいる時だけ編集できます。" if pages.c().get("phase")!="town" else "確定結果を確認しています。")
	l(parent,pages.stats_text(stats,str(u.id)));l(parent,"Wt上限はSTR。戦闘終了後、生存者が戦闘不能者の装備と荷物の重量を分担します。SPD（行動速度）はAGIと装備補正から算出します。")
	pages.elemental_combat_line(parent,stats)
func skills(parent,u: Dictionary,show_summary:=true):
	var s=u.get("stats",u);var names=pages.c().get("skillNames",{})
	if show_summary:
		l(parent,"使用可能: "+" / ".join(u.get("activeSkillNames",[])))
		l(parent,"効果: "+" / ".join(u.get("effectNames",[])))
	var seen={}
	for source in s.get("skillSources",[]):
		var id=str(source.id);var level=int(source.get("level",1))
		var occurrence=int(seen.get(id,0));seen[id]=occurrence+1
		var heading=ui.row(parent)
		var title=str(names.get(id,id))+(" Lv%d" % level if preload("res://skill_text.gd").LEVELLED.has(id) else "")
		ui.icons.line(ui,heading,ui.icons.skill(id,level),title,true)
		var gear=u.get("equipmentDetails",{}).get(source.slot,{})
		var button=ui.local_button(heading,"説明",ui.show_skill_details.bind(id,str(names.get(id,id)),level,gear));button.name="PartySkillDetails_"+id+("_%d" % occurrence if occurrence>0 else "")
		Tokens.apply_button_size(button,Tokens.BUTTON_SM)
		preload("res://comparison_skill_icon.gd").bind_hover(button,id,str(names.get(id,id)),level,pages.c(),gear)
		l(parent,preload("res://skill_text.gd").plain(preload("res://skill_text.gd").document(id,str(names.get(id,id)),level,pages.c(),gear)))
		l(parent,"由来: "+str(pages.c().slots.get(source.slot,source.slot))+" / "+str(gear.get("name",source.itemId)))

	if u.get("job")=="job_porter":l(parent,"ポーターは武器交換後も攻撃・攻撃スキルを使用できません。陣形強化は既存条件に従います。")

func identity(parent,u: Dictionary):
	var r=ui.row(parent)
	var race=str(u.get("race",""));var job=str(u.get("job",""))
	if not race.is_empty():ui.icons.add(r,ui.icons.race(race),24)
	ui.icons.add(r,ui.icons.job(job),24)
	ElementBadges.add(r,str(u.get("element","none")),28)
	var label=l(r,{"human":"人間","elf":"エルフ","dwarf":"ドワーフ"}.get(race,"種族未取得")+" / "+str(u.get("role",job)))
	label.autowrap_mode=TextServer.AUTOWRAP_OFF
func draft_total() -> int:return int(draft.str)+int(draft.int)+int(draft.agi)
func clear_draft():draft={"str":0,"int":0,"agi":0};draft_uid="";draft_token=""
func reset():clear_draft();committing=false;leave_pending=false
func ensure_draft(u: Dictionary):
	if draft_uid!=str(u.id) or draft_token!=str(u.get("allocationToken","")):
		clear_draft();draft_uid=str(u.id);draft_token=str(u.get("allocationToken",""))
func change_draft(u: Dictionary,stat: String,amount: int):
	if ui.locked or committing or pages.c().get("phase")!="town" or not ui.active_member(str(u.id)):return
	ensure_draft(u)
	if amount>0 and draft_total()>=available_points(u) or amount<0 and int(draft[stat])<=0:return
	draft[stat]+=amount;workspace.refresh()
func preview_growth(member: Dictionary,label: Label,delta: Dictionary):
	var token=draft_token
	var connection=ui.engine.connection_generation
	while ui.engine.busy and not ui.closing:
		await ui.get_tree().process_frame
		if not is_instance_valid(label) or delta!=draft or token!=draft_token:return
	if ui.closing or connection!=ui.engine.connection_generation:return
	var reply=await ui.engine.request({"op":"campaign","action":"growthPreview","args":[member.id,delta,token,pages.quest_board.selected_id]})
	if ui.handle_connection_loss(reply,connection):return
	if not is_instance_valid(label) or not label.is_inside_tree() or delta!=draft or token!=draft_token or member.id!=draft_uid:return
	var info=reply.get("growth")
	if not info is Dictionary:return
	var changes=[]
	for v in info.changes:changes.append("%s %s → %s" % [v.label,workspace.cargo_wt(v.before),workspace.cargo_wt(v.after)])
	var lines=["　".join(changes)]
	if info.hours!=null:lines.append("最短　%d → %d時間" % [info.hours,info.nextHours])
	if info.has("transport"):lines.append("雪道救出\n"+pages.quest_board.transport_text(info.transport))
	if not info.gear.is_empty():lines.append("新たに能力条件を満たした装備　"+"・".join(info.gear))
	label.text="\n".join(lines)
func point_help():
	var dialog=ui.confirm("レベルアップで獲得し、STR・INT・AGIに配分できる未使用ポイントです。\n確定前の＋／−だけを調整できます。",func():pass)
	dialog.ok_button_text="閉じる";dialog.get_cancel_button().hide();dialog.get_ok_button().grab_focus()
	dialog.get_ok_button().theme_type_variation=&""
func confirm_allocation(u: Dictionary):
	if ui.locked or committing or draft_total()<=0 or pages.c().get("phase")!="town" or not ui.active_member(str(u.id)):return
	var delta=draft.duplicate(true);var token=draft_token;var uid=str(u.id)
	var text="ステータスポイントの割り振りを確定しますか？\n%s\nSTR＋%d / INT＋%d / AGI＋%d\n使用 %d点 / 確定後の残り %d点" % [u.name,delta.str,delta.int,delta.agi,draft_total(),maxi(0,int(u.statPoints)-draft_total())]
	var advance=draft_total()>int(u.statPoints)
	if advance:
		text="初便の振り返りで、今後の能力%d点を前倒ししますか？\n%s　STR＋%d / INT＋%d / AGI＋%d\n使用%d点・残り%d点。確定後の振り直しはできません。\n%sLv3で残り1点が加わり、通常と同じ累計4点になります。" % [u.practicePoints,u.name,delta.str,delta.int,delta.agi,draft_total(),available_points(u)-draft_total(),"Lv2では追加0点、" if int(u.level)==1 else ""]
	var dialog=ui.confirm(text,submit_allocation.bind(uid,delta,token,advance));dialog.name="AllocationConfirmation";dialog.ok_button_text="割り振りを確定";dialog.cancel_button_text="キャンセル";dialog.get_cancel_button().grab_focus()
func submit_allocation(uid: String,delta: Dictionary,token: String,advance:=false):
	if committing or ui.locked or uid!=draft_uid or token!=draft_token or not ui.active_member(uid):return
	committing=true
	var reply=await ui.act("allocateBatch",[uid,delta,token,advance])
	committing=false
	if reply is Dictionary and reply.get("ok",false):clear_draft()
	ui.render()
func guard_leave(next: Callable) -> bool:
	if committing or ui.locked:return false
	if draft_total()==0:return true
	if leave_pending:return false
	leave_pending=true
	var dialog=ui.confirm("未確定の配分があります。破棄して戻りますか？",func():leave_pending=false;clear_draft();next.call())
	dialog.name="DiscardAllocation";dialog.ok_button_text="破棄して戻る";dialog.cancel_button_text="編集を続ける"
	dialog.canceled.connect(func():leave_pending=false)
	return false
func face_bar(parent):
	var strip=preload("res://party_strip.gd").new();parent.add_child(strip);strip.build(self)
	return strip
func open_inventory(uid: String):
	if ui.locked or ui.presenting or ui.modal_open() or not ui.active_member(uid):return
	if not guard_leave(open_inventory.bind(uid)):return
	pages.party_uid=uid
	var inventory=pages.c().inventoryByCharacter[uid]
	var opening=pages.quest_board.selected_id=="astaris-east-0-0" and inventory.weight.get("equipment",0)>inventory.weightLimit
	open_camp_inventory("equipment" if ui.page=="board" and (inventory.entries.is_empty() or opening) else "inventory")
