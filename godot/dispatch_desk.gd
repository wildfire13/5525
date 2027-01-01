extends RefCounted
## Gate 2 uses the existing town shell. Responses never change persistent focus.
const Grid=preload("res://screen_grid.gd")
var ui
var tab="orders"
var selected=""
var prior_offer={}
var carrier_pick={}
var temporary={}
var transfer={}
var handed={}
var interrupting=false
var origin="hub"
var busy=false
var message=""
var snapshot=""

func _init(game):
	ui=game

func reset():
	handed={}
	interrupting=false
	temporary={}
	transfer={}
	tab="orders"
	selected=""
	prior_offer={}
	message=""

func enter():
	origin=ui.page
	reset()
	ui.navigate("dispatch")

func choose(mode,id=""):
	handed={}
	interrupting=false
	carrier_pick={}
	tab=mode
	selected=id
	transfer={}
	message=""
	ui.render()

func pick_carrier(key,id,member):
	if snapshot!=key or selected!=id or busy:return
	carrier_pick={"snapshot":key,"offer":id,"member":member}
	ui.render()

func select_offer(q):
	carrier_pick={}
	prior_offer=q
	choose("board",q.id)

func respond(event):
	temporary=event
	ui.render()

func return_to_selection():
	# The other party may have settled a quest and refreshed the postings.
	var id="Tab"+tab
	if tab=="board" and selected!="" and ui.find_child("Offer"+selected,true,false)!=null:
		id="Offer"+selected
	var target=ui.find_child(id,true,false)
	if target is Button and target.is_visible_in_tree() and not target.disabled:
		target.grab_focus()
		ui.memory.request_focus("desk_"+id,true)

func cancel():
	interrupting=false
	temporary={}
	transfer={}
	ui.render()
	return_to_selection()

func preview(q):
	transfer=q
	ui.render()

func run(cmd,args=[],key=""):
	if busy or ui.locked or ui.saving_slot:return
	var settling=cmd=="respond" and temporary.get("kind")=="delivery"
	var offered=transfer
	var workshop_label=""
	var gold_before=int(ui.campaign().get("gold",0))
	if cmd=="workshop" and args.size()==2:
		for row in ui.campaign().desk.get("workshopActions",[]):
			if row.id==args[0] and row.ownerId==args[1]:workshop_label=str(row.label);break
	busy=true
	var response=await ui.act("desk",[cmd,key if key!="" else snapshot]+args)
	busy=false
	handed={}
	interrupting=false
	temporary={}
	transfer={}
	if not ui.campaign().has("desk"):return
	if cmd in ["rescue","pickup","drop","interrupt","return","lodge","skipRescue"]:tab="rescue"
	if response is Dictionary and response.get("ok",false):
		message={"split":"第2隊を編成しました。受付で隊ごとに受注できます。","handoff":"荷渡し完了　1個","accept":"受注しました。「指示」で行き先を選んでください。","move":"移動を登録しました。進めるまでは取り消せます。","rest":"休憩を登録しました。","respond":"対応しました。","merge":"第1隊に合流しました。"}.get(cmd,"")
		if cmd=="handoff":handed=offered
		if cmd=="focus" or cmd=="merge":selected=""
		if cmd=="lodge":message="宿で復帰しました。再編成の条件を確認してください。"
		if cmd=="reform":message="拠点で再編成しました。"
		if cmd=="workshop":
			message=workshop_label+"　完了" if not workshop_label.is_empty() else "装備・工房の操作が完了しました。"
			var paid=gold_before-int(ui.campaign().get("gold",0))
			if paid>0:message+="（支払%dG）" % paid
		if settling:
			# The active orders panel already owns its receipt. A temporary
			# response for another party still needs its own labelled result.
			for p in ui.campaign().desk.parties:
				if p.id==args[0] and p.settlement is Dictionary and p.settlement.at==ui.campaign().worldTime:
					message="" if tab=="orders" and p.id==ui.campaign().desk.focus else team(p.id)+"　"+receipt(p.settlement)
	else:message="状態を確認して、もう一度選んでください。"
	ui.render()
	if cmd=="respond":return_to_selection()

func btn(parent,id,text,fn,disabled=false):
	# The summary describes the restored state. Dismiss only this
	# transient summary on intentional input, never a save error or warning.
	var b=ui.button(parent,text,func():
		if ui.save_notice.visible and ui.save_notice.caption.text.begins_with("再開　"):
			ui.save_notice.dismiss()
		fn.call()
	,disabled)
	b.name=id
	ui.memory.key(b,"desk_"+id)
	return b

func title(parent,text):
	var l=ui.label_(parent,text,true)
	l.add_theme_font_size_override("font_size",26)
	return l

func panel(parent,rect,id):
	var box=PanelContainer.new()
	box.name=id
	box.add_theme_stylebox_override("panel",ui.mock_shell.surface_style())
	parent.add_child(box)
	Grid.place(box,rect)
	var v=VBoxContainer.new()
	v.add_theme_constant_override("separation",12)
	box.add_child(v)
	return v

func team(id):return "第"+str(id).get_slice("-",1)+"隊"
func town(id):return ui.town_name(str(id))
func event_name(kind):return {"road":"道中の分岐","arrival":"到着","rest":"休憩完了","delivery":"納品・精算","battle":"戦闘","linkup":"同街道の連結"}.get(kind,kind)
func receipt(r):
	if r.outcome=="failed":
		if r.get("freightFailed",false) and r.get("battleWon",false):return "戦闘勝利 ／ 便失敗　配送報酬 0G・0RP・0EXP ／ 戦利品%dG・戦闘%dEXP" % [int(r.get("battleGold",0)),int(r.get("battleXp",0))]
		return "便失敗　報酬 0 G　依頼荷物喪失"
	var silver=preload("res://journey_advice.gd").silver_reward(r)
	return "精算済み　%d G　%d RP　%d EXP　%s"%[r.gold,r.rp,r.xp,"遅配" if r.outcome=="late" else "希望条件達成"]+("　"+r.quality if r.get("quality") is String else "")+("　"+silver if not silver.is_empty() else "")
func wt(load):return "Wt %s / %d"%[String.num(load.total,2),load.limit]
func effect(load):return "超過　本人の戦闘SPD半減・隊の移動時間2倍" if load.overloaded else "上限内"

func render(body):
	var v=ui.campaign().desk
	if snapshot!=v.key:
		handed={}
		interrupting=false
		temporary={}
		transfer={}
	snapshot=v.key
	var root=Control.new()
	root.name="DispatchDesk"
	root.custom_minimum_size.y=ui.mock_shell.content_height()
	body.add_child(root)
	var size=ui.get_viewport_rect().size
	var left=panel(root,Grid.cell_rect(size,0,0,4,4),"DispatchRoster")
	var queue=panel(root,Grid.cell_rect(size,0,4,4,4),"DispatchQueue")
	var right=panel(root,Grid.cell_rect(size,4,0,6,8),"DispatchActions")
	var modal=interrupting or not temporary.is_empty() or not transfer.is_empty()
	var r=v.rescue
	var travelling=r is Dictionary and r.trip is Dictionary
	var current=v.parties[0]
	title(left,"隊一覧　／　並行配送")
	for p in v.parties:
		var active=p.id==v.focus
		if active:current=p
		var next="待機中"
		if not p.waiting.is_empty():next=event_name(p.waiting[0].kind)+"に対応　残り %d時間"%p.remaining
		elif p.order is Dictionary:
			var stops=p.order.stops
			next=("休憩完了" if p.order.kind=="rest" else "到着見込")+"まで %d時間"%p.remaining
			if not stops.is_empty():next=event_name(stops[0].kind)+"まで %d時間"%(stops[0].after-p.order.done)
		if p.quest==null and p.order==null and p.get("settlement") is Dictionary and p.settlement.get("freightFailed",false):next="便失敗・荷物喪失 0G"
		var lost=r is Dictionary and r.lost==p.id
		if lost:next="便失敗・荷物喪失　0 G　／　"+("救助待ち" if r.open else "救助地点終了")
		elif travelling:next="救助行程　残り %d時間"%r.trip.left
		var line=ui.row(left)
		var pick=btn(line,"Focus"+p.id,team(p.id)+("　操作中" if active else ("" if lost else "　切替")),run.bind("focus",[p.id]),modal or active or lost or travelling)
		ui.mark_selected(pick,active)
		ui.label_(line,(town(p.location)+(" → "+town(p.destination) if p.destination else "")+"　" if not lost else "")+next).name="Progress"+p.id
		var note="、".join(p.names)
		if p.has("roleSummary"):
			var rs: Dictionary = p.roleSummary
			note += "　／　ポーター%d・護衛%d" % [int(rs.porters),int(rs.escorts)]
			if not rs.missing.is_empty():note += "（不足："+("・".join(rs.missing))+"）"
		if p.get("blockedReason")!=null:note += "　／　"+str(p.blockedReason)
		if p.quest is Dictionary:note+="　／　"+p.quest.cargo
		if p.get("quality")!=null:note+="　／　"+str(p.quality)
		if lost:note=town(r.origin)+" ↔ "+town(r.destination)+"　"+rescue_deadlines(r)
		var rescue_notes: Array=[]
		for m in ui.campaign().get("roster",[]):
			if not p.selected.has(m.id) or m.get("hp",1)>0:continue
			if m.get("dead",false):rescue_notes.append(str(m.name)+" 死亡")
			elif m.get("rescueHours")!=null:rescue_notes.append(str(m.name)+" 救命残%d時間" % int(m.rescueHours))
		if not rescue_notes.is_empty():note+="　／　"+"、".join(rescue_notes)
		ui.label_(left,note).name="DeskPartyNote_"+str(p.id)
	if v.parties.size()==1:
		btn(left,"DeskBack","町・受付へ戻る",ui.navigate.bind(origin))
	else:
		var blocked=v.next!=null or not v.parties.any(func(p):return p.order!=null)
		if travelling:blocked=r.trip.stage=="pick"
		btn(left,"Advance","次の出来事まで進める",run.bind("advance"),modal or blocked)
	title(queue,"保留中の出来事")
	if travelling:
		ui.label_(queue,"救助行程を終えると保留に対応できます。")
	elif v.priority is Dictionary:
		var first=v.priority
		var hint="先に対応　%sの%s　／　確定後に次へ"%[team(first.partyId),event_name(first.kind)]
		ui.label_(queue,hint).name="DeskPriority"
	if r is Dictionary:
		var caption="救助地点・宿"
		if r.open:caption="救助地図　到着見込 %d時間目"%r.eta
		if travelling:caption="救助行程を確認"
		btn(queue,"RescueMap",caption,choose.bind("rescue"),modal)
	if v.pending.is_empty() and not travelling:ui.label_(queue,"指示の登録や隊の切替では時間は進みません。")
	var list=ui.scroller(queue)
	for e in v.inbox:
		var row=ui.row(list)
		ui.label_(row,"%s　%d時間目　%s"%[team(e.partyId),e.at,"到着・精算" if e.get("includesArrival",false) else event_name(e.kind)])
		var required=e.kind in ["delivery","road","battle","linkup"]
		btn(row,"Event"+str(int(e.id)),"対応する" if required else "確認",respond.bind(e) if required else run.bind("respond",[e.partyId,e.id]),modal or travelling or (required and v.next!=e.id))
	if interrupting:
		show_interrupt(right,r)
		return
	if not temporary.is_empty():
		show_event(right,v)
		return
	if not transfer.is_empty():
		show_transfer(right)
		return
	if v.parties.size()==1:
		title(right,"ギルド　／　第2隊を編成")
		ui.label_(right,"アスタリスで待機中のポーターを選びます。第1隊にもポーターが必要です。")
		if v.recruits.is_empty():
			var access=ui.campaign().get("dispatchAccess",{})
			ui.label_(right,access.hint.trim_prefix("R2相当（暫定）　") if access.get("ready")==false else "受注中の便や未確認の通知を終え、拠点で編成してください。")
		var people=ui.scroller(right)
		for recruit in v.recruits:
			btn(people,"Split"+recruit.id,recruit.name+"　／　初日 %d G　編成する"%recruit.cost,run.bind("split",[recruit.id]),recruit.cost>ui.campaign().gold)
		return
	var tabs=ui.row(right)
	for pair in [["orders","指示"],["board","依頼受付"],["goods","荷渡し"]]:
		var b=btn(tabs,"Tab"+pair[0],pair[1],choose.bind(pair[0]))
		ui.mark_selected(b,tab==pair[0])
		if travelling:b.disabled=true
	if travelling:tab="rescue"
	if v.merge:
		btn(tabs,"Formation","編成",choose.bind("formation"))
		btn(tabs,"Merge","隊を統合",run.bind("merge"))
	title(right,team(current.id)+"　／　"+town(current.location))
	# Keep both objectives outside the scroll area and retain them on other tabs.
	var goals=preload("res://campaign_panels.gd")
	ui.label_(right,goals.story_goal(ui.campaign())).name="DeskStoryObjective"
	var pin=goals.emma_goal(ui.campaign(),true)
	if not pin.is_empty():ui.label_(right,pin).name="DeskEmmaPin"
	if not message.is_empty():ui.label_(right,message)
	var area=ui.scroller(right)
	ui.memory.watch(area.get_parent(),"desk_"+current.id+"_"+tab)
	if tab=="goods" and not handed.is_empty():
		var q=handed
		for i in 2:
			var party=v.parties.filter(func(row):return row.id==q.direction[i])[0]
			var who=q.from if i==0 else q.to
			var load=party.loads[who]
			var count=q.sourceLeft if i==0 else q.targetCount
			ui.label_(area,"%s %s　%s ×%d　%s　%s"%[team(party.id),q.source if i==0 else q.target,q.label,count,wt(load),effect(load)]).name="Handed"+party.id
		btn(area,"GoodsAgain","荷渡し一覧に戻る",choose.bind("goods"))
		return
	if tab=="rescue" and r is Dictionary:
		show_rescue(area,r,v)
		return
	match tab:
		"formation":
			ui.label_(area,"主人公と各隊のポーターを残して、待機中の隊員をもう一方へ移せます。")
			var details: Array = current.get("assignDetails",[])
			if not details.is_empty():
				for info in details:
					var cap: String = "%s（%s）を別隊へ　残：ポーター%d・護衛%d" % [str(info.name),str(info.role),int(info.remainingPorters),int(info.remainingEscorts)]
					if bool(info.allowed):
						btn(area,"Assign"+str(info.id),cap,run.bind("assign",[str(info.id)]))
					else:
						var blocked_lbl: Label = ui.label_(area,"%s（%s）：%s" % [str(info.name),str(info.role),str(info.blocked)])
						blocked_lbl.name="AssignBlockedHint_"+str(info.id)
						blocked_lbl.add_theme_color_override("font_color",preload("res://ui_tokens.gd").MUTED_INK)
			else:
				for id in current.assignable:
					btn(area,"Assign"+id,ui.member_name(id)+" を別隊へ",run.bind("assign",[id]))
		"board":show_board(area,current,v)
		"goods":show_goods(area,v)
		"workshop":show_workshop(area,current,v)
		_:show_orders(area,current,v)

func workshop_ready() -> bool:
	var v=ui.campaign().get("desk")
	if not v is Dictionary or v.parties.size()!=2 or v.focus!="party-1" or v.get("rescue")!=null:return false
	var p=v.parties[0]
	return p.get("idle",false) and p.get("quest")==null and ui.campaign().get("phase")=="town"

func workshop_reserves(v: Dictionary) -> Array:
	var assigned=[]
	for p in v.parties:assigned+=p.selected
	var busy_members=ui.campaign().get("reserveTraining",{}).keys()
	var craft=ui.campaign().get("workshop",{}).get("active")
	if craft is Dictionary:busy_members.append(craft.get("assistantId"))
	return ui.roster().filter(func(member):return not assigned.has(member.id) and not busy_members.has(member.id) and not member.get("dead",false) and not member.get("buried",false) and int(member.get("hp",0))>0)

func workshop_picker():
	if not workshop_ready() or busy or ui.locked or ui.modal_open():return
	var v=ui.campaign().desk
	var reserves=workshop_reserves(v)
	var current=v.parties[0]
	ui.dialog.open("装備の目的・工房の準備",func(body,actions):
		ui.label_(body,"第1隊の装備対象と、必要なら控えの補佐を選んで比較します。閲覧だけでは時間・資金は変化しません。")
		var target=OptionButton.new();target.name="DispatchWorkshopTarget";body.add_child(target)
		for id in current.selected:
			target.add_item(ui.member_name(id));target.set_item_metadata(target.item_count-1,id)
		var reserve=OptionButton.new();reserve.name="DispatchWorkshopAssistant";body.add_child(reserve)
		reserve.add_item("補佐未選択（比較のみ）");reserve.set_item_metadata(0,"")
		for row in reserves:
			reserve.add_item(row.name);reserve.set_item_metadata(reserve.item_count-1,row.id)
		var cmp=ui.local_button(actions,"装備の比較・工房",func():
			if not workshop_ready() or ui.campaign().desk.key!=v.key:return
			var who=str(target.get_item_metadata(target.selected));var assistant=str(reserve.get_item_metadata(reserve.selected))
			ui.dialog.close();ui.pages.guild_view.open_workshop_for(who,assistant,true),"md")
		cmp.name="DispatchWorkshopCompare"
		var train=ui.local_button(actions,"控え訓練",func():
			if not workshop_ready() or ui.campaign().desk.key!=v.key:return
			var assistant=str(reserve.get_item_metadata(reserve.selected))
			ui.dialog.close();ui.pages.guild_view.open_training_for(assistant,true),"md")
		train.name="DispatchWorkshopTraining";train.disabled=current.location!="astaris"
		ui.local_button(actions,"閉じる",ui.dialog.close,"md").name="DispatchWorkshopCancel"
	)

func show_workshop(area,p,v):
	if not workshop_ready():
		ui.label_(area,"第1隊を静止・未受注の状態にすると装備準備を行えます。")
		return
	var guidance="同じ装備を、手持ち・購入・素材便から選べます。"
	if ui.campaign().get("emmaWorkshop") is Dictionary:guidance+="エマの納品には鎧は不要です。"
	ui.label_(area,guidance).name="DispatchWorkshopGuidance"
	btn(area,"DispatchWorkshopPicker","装備の比較・工房／控え訓練",workshop_picker)
	for row in v.get("workshopActions",[]):
		btn(area,"WorkshopAction_"+row.id+"_"+row.ownerId,str(row.label),run.bind("workshop",[row.id,row.ownerId],v.key))
	btn(area,"DispatchWorkshopBack","指示に戻る",choose.bind("orders"))

func show_emma_goal(area,p,v):
	var c=ui.campaign()
	var goals=preload("res://campaign_panels.gd")
	var text=goals.emma_goal(c)
	if text.is_empty():return
	ui.label_(area,text).name="DeskEmmaObjective"
	preload("res://emma_loom_view.gd").attach(ui,area)
	var goal=c.emmaWorkshop
	if goal.stage=="available":
		var jobs=p.get("offers",[]).filter(func(q):return q.id==goal.offerId)
		if not jobs.is_empty():btn(area,"DeskEmmaOffer","エマの依頼を確認",select_offer.bind(jobs[0]))
		elif v.parties.any(func(other):return other.get("offers",[]).any(func(q):return q.id==goal.offerId)):
			ui.label_(area,"もう一方の隊で受付可能です。隊を切り替えて確認してください。")

func show_orders(area,p,v):
	show_emma_goal(area,p,v)
	if workshop_ready():btn(area,"DispatchWorkshop","装備・工房の準備",choose.bind("workshop"))
	for i in p.selected.size():
		var load=p.loads[p.selected[i]]
		ui.label_(area,p.names[i]+"　"+wt(load)+"　"+effect(load))
	var supply=v.get("supply",{})
	if supply is Dictionary and supply.get("partyId")==p.id and not supply.get("urgent",[]).is_empty():
		show_supply_guidance(area,supply)
	if p.settlement is Dictionary:
		ui.label_(area,team(p.id)+"　"+receipt(p.settlement))
		var split=preload("res://delivery_results.gd").award_line(p.settlement,true)
		if not split.is_empty():ui.label_(area,split)
		var emma=p.settlement.get("emmaWorkshop")
		if emma is Dictionary:ui.label_(area,str(emma.title)+"\n"+str(emma.text)).name="DispatchEmmaReceipt"
		var freight=preload("res://results_view.gd").freight_detail_text(p.settlement.get("freightDetail"))
		if not freight.is_empty():ui.label_(area,freight).name="DispatchFreightDetail"
	if p.quest is Dictionary:
		ui.label_(area,"%sへ %s　希望期限まで %d時間"%[town(p.quest.to),p.quest.cargo,p.quest.deadline-p.quest.get("elapsedHours",0)])
	if not p.waiting.is_empty():
		ui.label_(area,"左の保留一覧から対応してください。")
	elif p.order is Dictionary:
		ui.label_(area,"残り %d時間"%p.remaining)
		if p.order.done==0:btn(area,"CancelOrder","指示を取り消す",run.bind("cancel"))
	else:
		btn(area,"Rest","休憩　2時間　HP＋60・MP＋2",run.bind("rest"))
		for r in p.routes:
			btn(area,"Move"+r.to,("回送　" if not p.quest else "")+"%sへ移動　最短 %d時間　到着見込 %d時間目"%[town(r.to),r.duration,v.now+r.duration],run.bind("move",[r.to]))
		ui.label_(area,"道中の分岐で一時停止します。移動は登録後、左の「進める」で開始します。")

func cargo_label(q: Dictionary) -> String:
	if q.get("name") is String and (q.get("materialReward") is Dictionary or q.id=="astaris-west-emma" or q.name.begins_with("エマの布に包んで")):
		return q.name+"（"+q.cargo+"）"
	return q.cargo

func show_board(area,p,v):
	for other in v.parties:
		if other.id!=p.id and other.get("blockedReason")!=null:
			var warn: Label = ui.label_(area,"%sは停止中（%s）／ %sで受注可" % [team(other.id),str(other.blockedReason),team(p.id)])
			warn.name="OtherSquadBlockedNote"
			warn.add_theme_color_override("font_color",preload("res://ui_tokens.gd").DANGER)
	if p.quest is Dictionary:
		ui.label_(area,"受注中　"+cargo_label(p.quest)+" → "+town(p.quest.to))
		return
	if selected!="" and prior_offer.get("id","")==selected and not p.offers.any(func(q):return q.id==selected):
		ui.label_(area,"選択中　"+cargo_label(prior_offer)+" → "+town(prior_offer.to)+"　／　掲示更新で受付終了").name="ExpiredOffer"
	if p.offers.is_empty():ui.label_(area,"待機中に受注可能な通常便を表示します。")
	for q in p.offers:
		var b=btn(area,"Offer"+q.id,town(q.to)+"　"+cargo_label(q)+"　／　希望 %d時間　%d %s"%[q.deadline,q.reward,"EXP" if q.rewardType=="experience" else "G"],select_offer.bind(q))
		ui.mark_selected(b,selected==q.id)
		if selected==q.id:
			if q.get("text") is String and (q.id=="astaris-west-emma" or str(q.get("name","")).begins_with("エマの布に包んで")):
				ui.label_(area,q.text).name="DeskEmmaOfferText"
			var silver=preload("res://journey_advice.gd").silver_reward(q)
			if not silver.is_empty():ui.label_(area,"納品報酬　"+silver)
			var xp: Dictionary=q.get("rewards",{}).get("characterXp",{})
			if not xp.is_empty() and q.get("rewardType")!="experience":ui.label_(area,"同行者の納品EXP　定時%d／遅配%d" % [int(xp.onTime),int(xp.late)]).name="DeskOfferCharacterXp"
			var terms=q.get("rewards",{})
			if not terms.is_empty():
				var unit="EXP" if q.rewardType=="experience" else "G"
				ui.label_(area,"基本 %d %s・%d RP ／ 希望条件 ＋%d %s・%d RP"%[terms.base,unit,terms.baseRP,terms.bonus,unit,terms.bonusRP])
			var carrier=q.get("carrier","")
			if q.candidates.size()>1:
				if carrier_pick.get("snapshot")==snapshot and carrier_pick.get("offer")==q.id:carrier=carrier_pick.member
				ui.label_(area,"運搬者を選択")
				for row in q.candidates:
					var pick=btn(area,"DeskCarrier"+row.carrier,ui.member_name(row.carrier)+"　"+wt(row.load),pick_carrier.bind(snapshot,q.id,row.carrier))
					ui.mark_selected(pick,row.carrier==carrier)
			var chosen=q.candidates.filter(func(row):return row.carrier==carrier)
			if not chosen.is_empty():
				var quote=chosen[0]
				ui.label_(area,"受注後　"+ui.member_name(carrier)+"　"+wt(quote.load)+"　"+effect(quote.load)).name="OfferLoad"
				ui.label_(area,"最短 %d時間　到着見込 %d時間目　%s"%[quote.hours,v.now+quote.hours,"希望期限を超える見込み" if quote.hours>q.deadline else "希望期限内"])
			btn(area,"Accept",team(p.id)+"で受注",run.bind("accept",[q.id,carrier],snapshot),chosen.is_empty())

func show_goods(area,v):
	if not v.together:
		ui.label_(area,"同じ町で両隊が待機中のときに渡せます。")
		return
	ui.label_(area,"操作中の隊から相手の隊へ通常品を1個渡します。逆方向は隊を切り替えてください。")
	if v.handoffs.is_empty():ui.label_(area,"渡せる通常品がありません。")
	for q in v.handoffs:
		btn(area,"Give_"+q.from+"_"+q.to+"_"+q.item,q.source+" → "+q.target+"　"+q.label+" ×1",preview.bind(q))

func show_transfer(area):
	var q=transfer
	title(area,"荷渡し　／　"+q.label+" ×1")
	ui.label_(area,team(q.direction[0])+" "+q.source+" → "+team(q.direction[1])+" "+q.target)
	ui.label_(area,"受取後　"+wt(q.before)+" → "+wt(q.after)+"　"+effect(q.after)).name="TransferWeight"
	var note = "　／　包帯は野営用・戦闘中は使用不可" if q.item == "bandage" else ""
	ui.label_(area, "経過時間　0時間" + note)
	btn(area,"GiveConfirm","1個渡す",run.bind("handoff",[q.from,q.to,q.item],q.key))
	btn(area,"Cancel","取消",cancel)

func show_event(area,v):
	var e=temporary
	var p=v.parties.filter(func(x):return x.id==e.partyId)[0]
	title(area,team(p.id)+"に一時対応　／　"+event_name(e.kind))
	ui.label_(area,"確定・取消で"+team(v.focus)+"の元の画面に戻ります。")
	if e.kind=="road":
		ui.label_(area,town(p.destination)+"方面　残り %d時間"%p.remaining)
		for other in v.parties:
			if other.id!=p.id and other.arrivalAt!=null:
				ui.label_(area,"%s　%sまで残り %d時間　到着見込 %s"%[team(other.id),town(other.destination),other.remaining,clock_text(other.arrivalAt)]).name="OtherArrival"
		var road=p.get("roadChoices",{})
		var probability_trial: bool=road.get("short",{}).has("encounterPercent")
		if v.combat and not v.rescue and not probability_trial:
			btn(area,"Fight","街道の敵と戦う　／　配置へ",run.bind("respond",[p.id,e.id,"fight"]))
		for item in [["Resolve","short","そのまま進む"],["Detour","safe","遠回り（時間調整）"]]:
			var choice=road.get(item[1],{})
			btn(area,item[0],str(choice.get("label",item[2])),run.bind("respond",[p.id,e.id,item[1]]))
			if not choice.is_empty():
				var slack=choice.get("slack")
				var deadline="期限なし" if slack==null else "期限%d時間超過" % -int(slack) if slack<0 else "期限ちょうど" if slack==0 else "期限余裕%d時間" % int(slack)
				var detail="追加 %d時間 ／ 残り %d時間 ／ 到着見込 %s ／ %s" % [int(choice.extraHours),int(choice.remaining),clock_text(choice.arrivalAt),deadline]
				if choice.has("encounterPercent"):detail+="\n遭遇 %d%% ／ 交戦時 %s着" % [int(choice.encounterPercent),clock_text(choice.arrivalIfBattle)]
				ui.label_(area,detail).name="RoadChoice_"+item[1]
	elif e.kind=="delivery":
		ui.label_(area,"%s　到着 %d時間目　所要 %d / 希望 %d時間"%[p.quest.cargo,e.at,p.quest.get("elapsedHours",0),p.quest.deadline]).name="ReceiptArrival"
		var gap=p.quest.get("elapsedHours",0)-p.quest.deadline
		ui.label_(area,("遅配 %d時間"%gap if gap>0 else "希望条件達成")+("　"+p.quality if p.get("quality") else "")).name="ReceiptCondition"
		btn(area,"Resolve","納品・精算",run.bind("respond",[p.id,e.id]))
	elif e.kind=="linkup":
		var lp: Dictionary = v.get("linkupPreview",{})
		if not lp.is_empty():
			var any_grantable: bool = false
			var any_used: bool = false
			for row_var in lp.get("parties",[]):
				if not (row_var is Dictionary): continue
				var row: Dictionary = row_var
				if bool(row.get("qualityGuardGrantable", row.get("qualityGuard", false))):
					any_grantable = true
				if bool(row.get("qualityGuardUsed", false)):
					any_used = true
				var ddl_txt: String = clock_text(row.deadline) if row.get("deadline")!=null else "期限なし"
				var slack: int = int(row.get("slackBenefit", 0))
				var eta_note: String = ("（-%dh）" % slack) if slack > 0 else "（±0h）"
				ui.label_(area,"%s　到着 %s → %s%s ／ %s ／ %s → %s" % [str(row.name),clock_text(row.etaBefore),clock_text(row.etaAfter),eta_note,ddl_txt,str(row.qualityBefore),str(row.qualityAfter)]).name="Linkup_"+str(row.id)
			var link_label: String = "足並みを揃える（連結：品質S保護・条件付き-1h）"
			if not any_grantable and any_used:
				link_label = "足並みを揃える（連結：品質S保護は消費済み・条件付き-1hのみ）"
			btn(area,"ResolveLink",link_label,run.bind("respond",[p.id,e.id,"link"]))
		else:
			btn(area,"ResolveLink","足並みを揃える（連結：品質S保護・条件付き-1h）",run.bind("respond",[p.id,e.id,"link"]))
		btn(area,"ResolvePass","そのまま通過（効果なし）",run.bind("respond",[p.id,e.id,"pass"]))
	btn(area,"Cancel","取消",cancel)

const Map=preload("res://town_map.gd")
func rescue_deadlines(r):
	var parts=[]
	for x in r.people:
		if x.status=="waiting":
			parts.append(x.name+("　歩行可" if x.until==null else "　期限 %d時"%x.until))
	return "、".join(parts)

func rescue_map(area,r):
	var chart=TextureRect.new()
	chart.name="RescueSiteMap"
	chart.texture=Map.TERRAIN
	chart.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	chart.custom_minimum_size.y=ui.mock_shell.grid_cell().y*2
	area.add_child(chart)
	var a=Map.POS[r.origin]
	var b=Map.POS[r.destination]
	for marker in [[a,town(r.origin)],[b,town(r.destination)],[(a+b)*0.5,"救助待ち"]]:
		var tag=Label.new()
		tag.text=marker[1]
		tag.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		tag.add_theme_color_override("font_color",Color.WHITE)
		tag.add_theme_color_override("font_outline_color",Color.BLACK)
		tag.add_theme_constant_override("outline_size",7)
		chart.add_child(tag)
		tag.anchor_left=marker[0].x
		tag.anchor_top=marker[0].y
		tag.offset_left=-70
		tag.offset_top=-15 if marker[1]!="救助待ち" else -46
		tag.size=Vector2(140,30)

func show_rescue(area,r,v):
	var stage=r.trip.stage if r.trip is Dictionary else ""
	if r.open and stage=="":
		rescue_map(area,r)
		ui.label_(area,"救助到着見込 %d時間目"%r.eta)
	if r.example is Dictionary:
		var plan=r.example
		var who="%s が自力で歩く"%plan.person if plan.walking else "%s が %s を搬送"%[plan.by,plan.person]
		ui.label_(area,"1人の例　%s　Wt %s / %d　帰着 %d時間目"%[who,String.num(plan.total,2),plan.limit,r.eta+plan.back]).name="RescueExample"
	elif stage=="pick":
		ui.label_(area,"選択中の隊員で帰着 %d時間目"%(v.now+r.back))
	if r.open and stage=="" and not r.example:
		ui.label_(area,"到着時に回収できる隊員がいません。")
	if r.comparison is Dictionary and (r.example or stage!=""):
		var c=r.comparison
		var direct=clock_text(c.direct.at) if c.direct else "記録なし"
		ui.label_(area,"自便の期限 %s　／　受注は継続"%clock_text(c.deadline))
		ui.label_(area,"直行 %s　→　救助経由 %s"%[direct,clock_text(c.via.at)]).name="DeliveryForecast"
		ui.label_(area,"直行 %s　／　救助経由 %s"%[delay_text(c.direct),delay_text(c.via)]).name="DeliveryDelay"
	for x in r.people:
		var state={"ready":"拠点で待機","home":"戦闘不能　宿で復帰可","lost":"期限切れ・離脱","carried":"同行中","waiting":"歩行可　期限なし"}[x.status]
		if x.status=="waiting" and x.until!=null and stage in ["","out","pick"]:
			state="期限 %d時間目　%s"%[x.until,"間に合う" if r.eta<=x.until else "間に合わない"]
		elif x.status=="waiting" and x.until!=null:state="現地で待機　期限 %d時間目"%x.until
		if x.status=="carried" and x.until!=null:
			var assigned=r.carriers.filter(func(c):return c.id==x.carrier)[0]
			state="%s が搬送中　%s　残り %d時間を保留"%[assigned.name,wt(assigned),x.remaining]
		ui.label_(area,x.name+"　"+state)
		if stage=="pick":
			if x.status=="carried":btn(area,"Drop"+x.id,"搬送を取り消す",run.bind("drop",[x.id]))
			if x.status=="waiting":
				for c in r.carriers:
					var option=c.options.filter(func(o):return o.id==x.id)[0]
					var weight=c.total+option.extra
					var text="%s が %s と同行　本人が荷物を持って歩く　帰着 %d時間目"%[c.name,x.name,v.now+option.back]
					if x.until!=null:
						text="%s が %s を搬送　＋%d Wt＋手荷物 %s　計 %s / %d　%s　帰着 %d時間目"%[c.name,x.name,r.burden,option.extra-r.burden,weight,c.limit,"超過・移動2倍" if weight>c.limit else "上限内",v.now+option.back]
					btn(area,"Pickup"+x.id+"_"+c.id,text,run.bind("pickup",[x.id,c.id]))
	var carrying=r.people.any(func(x):return x.status=="carried")
	if stage=="pick":
		btn(area,"Return","選んだ人とアスタリスへ　%d時間"%r.back,run.bind("return"),not carrying)
		btn(area,"SkipRescue","回収せず戻る",run.bind("skipRescue"),carrying)
	elif stage!="":
		ui.label_(area,{"out":"救助地点へ","back":"アスタリスへ搬送","rejoin":"元の行程へ復帰"}[stage]+"　残り %d時間　左の「進める」で移動"%r.trip.left)
		if r.interruption is Dictionary:
			ui.label_(area,interrupt_text(r.interruption)).name="InterruptCost"
			btn(area,"Interrupt","搬送中断の確認",confirm_interrupt)
	else:
		if r.open:
			btn(area,"Rescue","救助に向かう　／　自便を一時停止",run.bind("rescue"),not r.available)
			btn(area,"Continue","見送って自便を続ける",choose.bind("orders"))
			if v.next==null and not v.parties.any(func(p):return p.order!=null):
				btn(area,"Wait","1時間待機",run.bind("wait"))
		if r.lodge.patients:
			btn(area,"Lodge","① 宿で%d人復帰　%d G"%[r.lodge.patients,r.innPrice],run.bind("lodge"),not r.lodge.available)
			if not r.lodge.available:ui.label_(area,"宿代が足りません。")
		elif r.people.any(func(x):return x.status=="ready"):
			ui.label_(area,"① 復帰済み・拠点待機").name="Recovered"
		if r.reform:btn(area,"Reform","② ギルドで再編成",run.bind("reform"))
		else:ui.label_(area,"② 再編成まで　"+"、".join(r.reformReasons)).name="ReformRequires"

func clock_text(at):
	var n=int(at)
	return "%d時間目"%n+("（%d日目 %02d時）"%[floori(n/24.0)+1,n%24] if n>=24 else "")

func delay_text(plan):
	if not plan:return "記録なし"
	if plan.late>0:return "%d時間遅れ"%plan.late
	return "期限ちょうど" if plan.margin==0 else "%d時間の余裕"%plan.margin

func interrupt_text(info):
	var grace="期限なし" if info.grace==null else "最短猶予%d時間"%info.grace
	return "引き返し＋%d時間　／　%d人を降ろす　／　%s"%[info.hours,info.count,grace]

func confirm_interrupt():
	interrupting=true
	ui.render()

func show_interrupt(area,r):
	title(area,"搬送を中断しますか？")
	ui.label_(area,interrupt_text(r.interruption)).name="InterruptionDetails"
	ui.label_(area,"救助地点で降ろした時点から猶予が再開します。")
	btn(area,"InterruptCancel","取消・搬送を続ける",cancel)
	btn(area,"InterruptConfirm","引き返して降ろす",run.bind("interrupt"))

func show_supply_guidance(area,supply: Dictionary):
	var box=ui.card(area)
	box.get_parent().name="SupplyGuidance"
	var head=ui.label_(box,"薬・手当ての案内　／　"+str(supply.get("reason","")),true)
	head.name="SupplyReason"
	var mode=str(supply.get("mode","none"))
	for u in supply.get("urgent",[]):
		var detail="%s　HP %d/%d" % [u.name,int(u.hp),int(u.max)]
		if u.get("poisoned",false):
			detail+="　毒（毎時−%d・あと約%d時間）" % [int(u.perHour),int(u.hoursToDown)]
		ui.label_(box,detail)
	if mode=="self":
		var own=[]
		for h in supply.get("ownHolders",[]):own.append("%s×%d" % [h.name,int(h.count)])
		ui.label_(box,"自隊の所持者："+("、".join(own))).name="SupplyOwnHolders"
	elif mode=="same_town":
		for row in supply.get("sameTown",[]):
			var holders=[]
			for h in row.holders:holders.append("%s×%d" % [h.name,int(h.count)])
			ui.label_(box,"%s（%s待機）：%s" % [team(row.partyId),town(row.location),"、".join(holders)]).name="SupplySameTown"
			if row.get("canHandoff",false):
				btn(box,"SupplyOpenGoods","荷渡しタブへ（総数・時間不変）",choose.bind("goods"))
	elif mode=="other_town":
		for row in supply.get("otherTown",[]):
			var holders=[]
			for h in row.holders:holders.append("%s×%d" % [h.name,int(h.count)])
			var eta_txt="到着 %s" % clock_text(row.eta) if row.get("eta")!=null else ("最短約 %d時間" % int(row.estimateHours) if row.get("estimateHours")!=null else "別町へ移動中")
			ui.label_(box,"%s（%s）：%s　／　%s" % [team(row.partyId),town(row.location),"、".join(holders),eta_txt]).name="SupplyOtherTown"
		if not supply.get("safeToInn",true):
			var warn=ui.label_(box,"負傷中の隊が宿へ移動すると到着前に倒れる恐れがあります。宿への移動は非推奨。")
			warn.name="SupplyInnUnsafe"
			warn.add_theme_color_override("font_color",preload("res://ui_tokens.gd").DANGER)
	elif mode=="interrupt":
		var own=[]
		for h in supply.get("ownHolders",[]):own.append("%s×%d" % [h.name,int(h.count)])
		ui.label_(box,"今すぐ使える薬："+("なし" if own.is_empty() else "、".join(own))).name="SupplyInterruptOwn"
	else:
		if int(supply.get("warehousePotions",0))>0:
			ui.label_(box,"共通倉庫にポーション %d個" % int(supply.warehousePotions)).name="SupplyWarehouse"
