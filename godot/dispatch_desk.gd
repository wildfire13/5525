extends RefCounted
## Gate 2 uses the existing town shell. Responses never change persistent focus.
const Grid=preload("res://screen_grid.gd")
var ui
var tab="orders"
var selected=""
var prior_offer={}
var temporary={}
var transfer={}
var origin="hub"
var busy=false
var message=""
var snapshot=""

func _init(game):
	ui=game

func reset():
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
	tab=mode
	selected=id
	transfer={}
	message=""
	ui.render()

func select_offer(q):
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
	temporary={}
	transfer={}
	ui.render()
	return_to_selection()

func preview(q):
	transfer=q
	ui.render()

func run(cmd,args=[],key=""):
	if busy or ui.locked or ui.saving_slot:return
	busy=true
	var response=await ui.act("desk",[cmd,key if key!="" else snapshot]+args)
	busy=false
	temporary={}
	transfer={}
	if response is Dictionary and response.get("ok",false):
		message={"split":"第2隊を編成しました。受付で隊ごとに受注できます。","handoff":"荷渡し完了　1個","accept":"受注しました。「指示」で行き先を選んでください。","move":"移動を登録しました。進めるまでは取り消せます。","rest":"休憩を登録しました。","respond":"対応しました。","merge":"第1隊に合流しました。"}.get(cmd,"")
		if cmd=="focus" or cmd=="merge":selected=""
		if cmd=="respond" and args.size()>1:
			for p in ui.campaign().desk.parties:
				if p.id==args[0] and p.settlement is Dictionary and p.settlement.at==ui.campaign().worldTime:
					message=receipt(p.settlement)
	else:message="状態を確認して、もう一度選んでください。"
	ui.render()
	if cmd=="respond":return_to_selection()

func btn(parent,id,text,fn,disabled=false):
	var b=ui.button(parent,text,fn,disabled)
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
func event_name(kind):return {"road":"道中の分岐","arrival":"到着","rest":"休憩完了","delivery":"納品・精算","battle":"戦闘"}.get(kind,kind)
func receipt(r):return "精算済み　%d G　%d RP　%d EXP　%s"%[r.gold,r.rp,r.xp,"遅配" if r.outcome=="late" else "希望条件達成"]
func wt(load):return "Wt %s / %d"%[String.num(load.total,2),load.limit]
func effect(load):return "超過　本人の戦闘SPD半減・隊の移動時間2倍" if load.overloaded else "上限内"

func render(body):
	var v=ui.campaign().desk
	if snapshot!=v.key:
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
	var modal=not temporary.is_empty() or not transfer.is_empty()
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
		var line=ui.row(left)
		var pick=btn(line,"Focus"+p.id,team(p.id)+("　操作中" if active else "　切替"),run.bind("focus",[p.id]),modal or active)
		ui.mark_selected(pick,active)
		ui.label_(line,town(p.location)+(" → "+town(p.destination) if p.destination else "")+"　"+next).name="Progress"+p.id
		var note="、".join(p.names)
		if p.quest is Dictionary:note+="　／　"+p.quest.cargo
		ui.label_(left,note)
	if v.parties.size()==1:
		btn(left,"DeskBack","町・受付へ戻る",ui.navigate.bind(origin))
	else:
		btn(left,"Advance","次の出来事まで進める",run.bind("advance"),modal or v.next!=null or not v.parties.any(func(p):return p.order!=null))
	title(queue,"保留中の出来事")
	if v.pending.is_empty():ui.label_(queue,"指示の登録や隊の切替では時間は進みません。")
	var list=ui.scroller(queue)
	for e in v.pending:
		var row=ui.row(list)
		ui.label_(row,"%s　%d時間目　%s"%[team(e.partyId),e.at,event_name(e.kind)])
		var required=e.kind in ["delivery","road","battle"]
		btn(row,"Event"+str(int(e.id)),"対応する" if required else "確認",respond.bind(e) if required else run.bind("respond",[e.partyId,e.id]),modal or (required and v.next!=e.id))
	if not temporary.is_empty():
		show_event(right,v)
		return
	if not transfer.is_empty():
		show_transfer(right)
		return
	if v.parties.size()==1:
		title(right,"ギルド　／　第2隊を編成")
		ui.label_(right,"アスタリスで待機中のポーターを選びます。第1隊にもポーターが必要です。")
		if v.recruits.is_empty():ui.label_(right,"受注中の便や未確認の通知を終え、拠点で編成してください。")
		var people=ui.scroller(right)
		for r in v.recruits:
			btn(people,"Split"+r.id,r.name+"　／　初日 %d G　編成する"%r.cost,run.bind("split",[r.id]),r.cost>ui.campaign().gold)
		return
	var tabs=ui.row(right)
	for pair in [["orders","指示"],["board","依頼受付"],["goods","荷渡し"]]:
		var b=btn(tabs,"Tab"+pair[0],pair[1],choose.bind(pair[0]))
		ui.mark_selected(b,tab==pair[0])
	if v.merge:
		btn(tabs,"Formation","編成",choose.bind("formation"))
		btn(tabs,"Merge","隊を統合",run.bind("merge"))
	title(right,team(current.id)+"　／　"+town(current.location))
	if not message.is_empty():ui.label_(right,message)
	var area=ui.scroller(right)
	ui.memory.watch(area.get_parent(),"desk_"+current.id+"_"+tab)
	match tab:
		"formation":
			ui.label_(area,"主人公と各隊のポーターを残して、待機中の隊員をもう一方へ移せます。")
			for id in current.assignable:
				btn(area,"Assign"+id,ui.member_name(id)+" を別隊へ",run.bind("assign",[id]))
		"board":show_board(area,current,v)
		"goods":show_goods(area,v)
		_:show_orders(area,current,v)

func show_orders(area,p,v):
	for i in p.selected.size():
		var load=p.loads[p.selected[i]]
		ui.label_(area,p.names[i]+"　"+wt(load)+"　"+effect(load))
	if p.settlement is Dictionary:ui.label_(area,receipt(p.settlement))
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
			btn(area,"Move"+r.to,"%sへ移動　最短 %d時間　到着見込 %d時間目"%[town(r.to),r.duration,v.now+r.duration],run.bind("move",[r.to]))
		ui.label_(area,"道中の分岐で一時停止します。移動は登録後、左の「進める」で開始します。")

func show_board(area,p,v):
	if p.quest is Dictionary:
		ui.label_(area,"受注中　"+p.quest.cargo+" → "+town(p.quest.to))
		return
	if selected!="" and prior_offer.get("id","")==selected and not p.offers.any(func(q):return q.id==selected):
		ui.label_(area,"選択中　"+prior_offer.cargo+" → "+town(prior_offer.to)+"　／　掲示更新で受付終了").name="ExpiredOffer"
	if p.offers.is_empty():ui.label_(area,"待機中に受注可能な通常便を表示します。")
	for q in p.offers:
		var b=btn(area,"Offer"+q.id,town(q.to)+"　"+q.cargo+"　／　希望 %d時間　%d %s"%[q.deadline,q.reward,"EXP" if q.rewardType=="experience" else "G"],select_offer.bind(q))
		ui.mark_selected(b,selected==q.id)
		if selected==q.id:
			ui.label_(area,"受注後　"+ui.member_name(q.carrier)+"　"+wt(q.load)+"　"+effect(q.load)).name="OfferLoad"
			ui.label_(area,"最短 %d時間　到着見込 %d時間目　%s"%[q.hours,v.now+q.hours,"希望期限を超える見込み" if q.hours>q.deadline else "希望期限内"])
			btn(area,"Accept",team(p.id)+"で受注",run.bind("accept",[q.id]))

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
	ui.label_(area,"経過時間　0時間")
	btn(area,"GiveConfirm","1個渡す",run.bind("handoff",[q.from,q.to,q.item],q.key))
	btn(area,"Cancel","取消",cancel)

func show_event(area,v):
	var e=temporary
	var p=v.parties.filter(func(x):return x.id==e.partyId)[0]
	title(area,team(p.id)+"に一時対応　／　"+event_name(e.kind))
	ui.label_(area,"確定・取消で"+team(v.focus)+"の元の画面に戻ります。")
	if e.kind=="road":
		ui.label_(area,town(p.destination)+"方面　残り %d時間"%p.remaining)
		btn(area,"Resolve","近道を続行",run.bind("respond",[p.id,e.id,"short"]))
		btn(area,"Detour","安全道へ迂回　＋%d時間"%p.detour,run.bind("respond",[p.id,e.id,"safe"]))
	elif e.kind=="delivery":
		ui.label_(area,"%s　到着 %d時間目　%s"%[p.quest.cargo,e.at,"遅配" if p.quest.elapsedHours>p.quest.deadline else "希望条件達成"])
		btn(area,"Resolve","納品・精算",run.bind("respond",[p.id,e.id]))
	btn(area,"Cancel","取消",cancel)
