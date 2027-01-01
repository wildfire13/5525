extends CanvasLayer
## Guided tutorial scenario walking the player through the full 5525 game cycle:
## Hub -> Party/Board -> Quest Accept -> World Map -> Road -> Deployment/Battle -> Delivery.

const Camp = preload("res://campaign_panels.gd")
const Tokens = preload("res://ui_tokens.gd")
const Grid = preload("res://screen_grid.gd")
const UiMotion = preload("res://ui_motion.gd")
const HelpBadge = preload("res://help_badge.gd")

var ui
var banner: PanelContainer
var step_badge: Label
var breakthrough_icon: TextureRect
var guide_label: Label
var skip_button: Button
var _last_step := ""
var _max_step_rank := 0
var _max_step_info: Dictionary = {}
var _tracked_epoch := -1
var _last_phase := ""
var _had_quest := false
var _dialogue_busy := false
var _completion_queued := false


func _init(frontend) -> void:
	ui = frontend
	name = "TutorialGuideLayer"
	layer = 1400


func _ensure_banner() -> void:
	if is_instance_valid(banner):
		return
	banner = PanelContainer.new()
	banner.name = "TutorialBanner"
	banner.theme = ui.theme
	banner.mouse_filter = Control.MOUSE_FILTER_PASS
	var style := Tokens.elevate(
		Tokens.box(Tokens.NOTICE_BG, Tokens.NOTICE_BORDER, Tokens.RADIUS_SM, Tokens.SPACE_SM, Tokens.BORDER_WIDTH),
		8,
		3.0,
		Tokens.SHADOW_ELEVATED
	)
	# Four body lines must fit within the same row as the resume notice.
	style.content_margin_top = Tokens.SPACE_XS
	style.content_margin_bottom = Tokens.SPACE_XS
	style.content_margin_left = Tokens.SPACE_MD
	style.content_margin_right = Tokens.SPACE_MD
	banner.add_theme_stylebox_override("panel", style)
	add_child(banner)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Tokens.SPACE_SM)
	banner.add_child(row)

	step_badge = Label.new()
	step_badge.name = "TutorialStepBadge"
	step_badge.add_theme_font_size_override("font_size", Tokens.FONT_XS)
	step_badge.add_theme_color_override("font_color", Tokens.NOTICE_BORDER)
	row.add_child(step_badge)

	breakthrough_icon = ui.icons.add(row, "breakthrough", 32)
	guide_label = Label.new()
	guide_label.name = "TutorialGuideText"
	guide_label.add_theme_constant_override("line_spacing", 0)
	guide_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_label.add_theme_font_size_override("font_size", Tokens.FONT_SM)
	guide_label.add_theme_color_override("font_color", Tokens.INK_INVERSE)
	row.add_child(guide_label)

	HelpBadge.attach(
		row,
		"チュートリアル進行ガイド",
		"アスタリスで依頼を受け、街道を通ってイースへ荷物を届けるまでの一連のゲームサイクルを案内します。いつでも右の「スキップ」で終了できます。",
		"TutorialHelpBadge",
		26
	)

	skip_button = Button.new()
	skip_button.name = "TutorialSkipButton"
	skip_button.text = "スキップ"
	skip_button.focus_mode = Control.FOCUS_NONE
	skip_button.custom_minimum_size = Vector2(96, 32)
	skip_button.add_theme_font_size_override("font_size", Tokens.FONT_XS)
	skip_button.pressed.connect(func():
		ui.act("tutorialAction", ["skip"])
	)
	row.add_child(skip_button)

	banner.minimum_size_changed.connect(_layout, CONNECT_DEFERRED)
	if not ui.resized.is_connected(_layout):
		ui.resized.connect(_layout)
	_layout()


func _layout() -> void:
	if not is_instance_valid(banner):
		return
	# The dispatch board has two navigation buttons to the left of the guide.
	var start := 5 if ui.page=="board" and ui.campaign().has("desk") else 4
	var area := Grid.cell_rect(ui.size, start, 0, 8-start, 1)
	if ui.top.visible and ui.save_notice.visible:
		area=Grid.cell_rect(ui.size,6,0,3,1)
	Grid.place(banner, ui.mock_shell.header_overlay(area))


func _player_name() -> String:
	var profile: Dictionary = ui.campaign().get("playerProfile", {})
	var n := str(profile.get("name", "")).strip_edges()
	return n if not n.is_empty() else "隊長"


# Only suggest open, adjacent escort positions on the ordinary first road.
# Compare committed positions to the saved setup, never to a drag preview.
func placement_hint() -> Dictionary:
	var s=ui.state()
	if not s.get("deploying",false) or s.has("field") or ui.data.get("formationStatus",{}).get("formed",false):return {}
	var guards=[]
	var porter=-1
	for start in s.get("deploymentInitial",[]):
		var unit=ui.hud.unit(start.id)
		if unit.is_empty() or unit.hp<=0 or int(unit.pos)!=int(start.pos):return {}
		if unit.get("job")=="job_porter":porter=int(unit.pos)
		else:guards.append(unit)
	if porter<0 or guards.is_empty():return {}
	var cells=[]
	for cell in [porter+1,porter-10,porter+10,porter-1]:
		if cell>=0 and cell<50 and cell%10<5 and ui.board.unit_at(cell).is_empty():cells.append(cell)
	if cells.is_empty():return {}
	for guard in guards:
		if guard.id==ui.selected:return {"id":guard.id,"origin":int(guard.pos),"cells":cells}
	return {"id":guards[0].id,"origin":int(guards[0].pos),"cells":cells}

func _adjacent_guard() -> bool:
	for u in ui.state().get("units",[]):
		if u.side!="ally" or u.job!="job_porter" or u.hp<=0:continue
		var pos=int(u.pos)
		for other in ui.state().units:
			if other.side!="ally" or other.job=="job_porter" or other.hp<=0:continue
			var cell=int(other.pos)
			if absi(pos%10-cell%10)+absi(floori(pos/10.0)-floori(cell/10.0))==1:return true
	return false

func sync() -> void:
	if is_instance_valid(ui.board) and not ui.board.tutorial_placement.is_empty():
		ui.board.tutorial_placement={}
		ui.board.queue_redraw()
	var c: Dictionary = ui.campaign()
	if c.is_empty() or (c.get("phase")=="deployment" and ui.page=="character"):
		hide_banner()
		return
	var tut: Dictionary = c.get("tutorial", {})
	if not bool(tut.get("active", false)):
		hide_banner()
		_last_step = ""
		_max_step_rank = 0
		_max_step_info = {}
		_tracked_epoch = -1
		_last_phase = ""
		_had_quest = false
		_completion_queued = false
		return
	var epoch := int(ui.pages.epoch)
	var phase_now := str(c.get("phase", "town"))
	var has_quest := c.get("activeQuest") is Dictionary
	if epoch != _tracked_epoch:
		_tracked_epoch = epoch
		_max_step_rank = 0
		_max_step_info = {}
		_last_step = ""
	elif _last_phase in ["deployment", "battle", "result"] and phase_now == "town" and not has_quest:
		# Reset only after a real retreat/abort back to pre-accept town.
		_max_step_rank = 0
		_max_step_info = {}
	_last_phase = phase_now
	_had_quest = has_quest

	# The ordinary failure receipt uses the campaign page, not results_view.
	# Keep phase tracking above, but never replay a battle step over rescue notices.
	if phase_now == "result":
		hide_banner()
		return

	# 1. Opening welcome dialogue right after character creation.
	if not bool(tut.get("introShown", false)):
		hide_banner()
		if not _dialogue_busy and not ui.modal_open() and ui.pages.quest_board.dialogue == null:
			_dialogue_busy = true
			var pname := _player_name()
			var intro_story := {
				"sceneLabel": "チュートリアル：初仕事へ",
				"portrait": "merchant",
				"cast": ["merchant"],
				"story": [
					["merchant", "%s、アスタリス隊商ギルドへようこそ！ これから最初の配達依頼に挑戦しよう。" % pname],
					["merchant", "基本の流れは『掲示板で依頼を受ける → ワールドマップから出発 → 街道を切り抜けて目的地で納品』だ。"],
					["merchant", "まずは広場の『掲示板』を開いて、イース行きの配達依頼を確認してみよう！"],
				],
			}
			var dlg = preload("res://quest_dialogue.gd").new(ui, ui.pages.quest_board)
			ui.pages.quest_board.dialogue = dlg
			ui.add_child(dlg)
			dlg.open(intro_story, Callable(), func():
				ui.pages.quest_board.dialogue = null
				_dialogue_busy = false
				ui.act("tutorialAction", ["intro_done"])
			)
		return

	# 2. Completion dialogue once the first quest has been delivered!
	if int(c.get("completed", 0)) >= 1:
		hide_banner()
		if not _completion_queued and not _dialogue_busy and not ui.results_view.active and ui.pages.quest_board.dialogue == null and str(c.get("phase", "")) == "town":
			_completion_queued = true
			_dialogue_busy = true
			var pname := _player_name()
			var outro_story := {
				"sceneLabel": "チュートリアル完了",
				"portrait": "merchant",
				"cast": ["merchant"],
				"story": [
					["merchant", "見事だ、%s！ 最初の配達をやり遂げたな。" % pname],
					["merchant", "これで『依頼受注・出発・街道選択・配置と戦闘・施設での納品』の一通りを体験できたぞ。"],
					["merchant", "納品で案内は終わりだ。帰り荷を探すのも自由だぞ。" if c.get("difficulty")=="hard" or not c.get("firstBandageDelivered",false) else "納品で案内は終わりだ。アスタリスに初めて戻ったら、広場の「初便の振り返り」で能力を配分できるぞ。配分は任意だ。"],
				],
			}
			var dlg = preload("res://quest_dialogue.gd").new(ui, ui.pages.quest_board)
			ui.pages.quest_board.dialogue = dlg
			ui.add_child(dlg)
			dlg.open(outro_story, Callable(), func():
				ui.pages.quest_board.dialogue = null
				_dialogue_busy = false
				ui.act("tutorialAction", ["complete"])
			)
		return

	# Hide banner during blocking overlays/results/menus
	if ui.results_view.active or not ui.results_view.pending.is_empty() or ui.modal_open() or (is_instance_valid(ui.menu) and ui.menu.visible):
		hide_banner()
		return

	if c.get("phase") == "camp" and _first_trip(c) and not c.journey.get("rested", false) and not tut.get("campShown", false):
		hide_banner()
		if not _dialogue_busy and ui.pages.quest_board.dialogue == null and ui.content.find_child("CampRest",true,false)!=null:
			_dialogue_busy = true
			var dlg = preload("res://quest_dialogue.gd").new(ui, ui.pages.quest_board)
			ui.pages.quest_board.dialogue = dlg
			ui.add_child(dlg)
			dlg.open({"sceneLabel":"街道の野営地", "story":[["narration","風の当たらない岩陰に腰を下ろした。ようやく息が整ってきた。"],["narration","「『野営の手当て』で回復方法を見ておこう。手当てが要らなければ『次の区間へ』で進めるよ」"]]}, Callable(), func():
				ui.pages.quest_board.dialogue = null
				await ui.act("tutorialAction", ["camp_seen"])
				_dialogue_busy = false
			)
		return

	_ensure_banner()
	banner.find_child("TutorialHelpBadge",true,false).set_meta("battle_guide",phase_now=="battle")
	var step_info := _monotonic_step(_current_step(c), c)
	banner.show()
	step_badge.text = str(step_info["badge"])
	breakthrough_icon.visible = step_info["id"] == "bandit_chief"
	guide_label.text = str(step_info["text"])
	_layout()
	var key := str(step_info["id"])
	if key != _last_step:
		_last_step = key
		UiMotion.reveal(banner, ui, UiMotion.BASE, 1.0)
	sync_battle_status()

# Keep transient receipts out of the saved high-water tutorial step.
# Submission refreshes the side panels directly, without a full render.
func sync_battle_status() -> void:
	if not _last_step.begins_with("battle_") or not is_instance_valid(banner) or not banner.is_visible_in_tree():return
	if ui.locked and not ui.hud.submission_text.is_empty():
		guide_label.text=ui.hud.submission_text
	elif ui.presenting or ui.data.get("presentation") is Dictionary:
		guide_label.text="処理中・入力不可"
	elif ui.preview_pending and ui.pending!=null:
		guide_label.text=ui.hud.forecast_status()

func _first_trip(c: Dictionary) -> bool:
	var quest = c.get("activeQuest")
	return c.get("playerProfile", {}).get("firstLife", false) and c.get("completed", 0) == 0 and c.get("journey") is Dictionary and not c.journey.get("returning", false) and not (quest is Dictionary and quest.get("scenario", false))


func _current_step(c: Dictionary) -> Dictionary:
	var phase := str(c.get("phase", "town"))
	var quest: Variant = c.get("activeQuest")
	var loc := str(c.get("location", "astaris"))
	var page := str(ui.page)
	var journey: Variant = c.get("journey")
	var stage := int(journey.get("stage", 0)) if journey is Dictionary else 0
	if phase == "arrival":
		return {"id": "arrival", "badge": "STEP 6/6", "text": "【到着】目的地の目前です！『街へ入る』を押して街に入り、依頼の荷物を納品しましょう。"}
	if phase == "camp":
		var rested := journey is Dictionary and bool(journey.get("rested", false))
		var tip := "野営の手当ては済みました。『%s』から先へ進めます。" % Camp.CAMP_ONWARD if rested else "HP/MPを回復するなら『%s』、そのまま進むなら『%s』。" % [Camp.CAMP_REST, Camp.CAMP_ONWARD]
		if ui.pages.is_first_camp(c) and not rested:tip="回復は『%s』、進むなら『%s』。" % [Camp.CAMP_CARE, Camp.CAMP_ONWARD]
		return {"id": "camp", "badge": "STEP 5/6", "text": "【野営】" + tip}
	if phase == "road":
		if stage == 1 and journey.get("banditAmbush", false) and not journey.get("returning", false):
			return {"id": "road_ambush", "badge": "STEP 5/6", "text": "【街道 2区間目】峠の近道か、川沿いの迂回路を選びましょう。"}
		if stage >= 1:
			return {"id": "road_2", "badge": "STEP 5/6", "text": "【街道 2区間目】今回は川沿いなら時間はかかりますが戦闘を避けられます。"}
		return {"id": "road_1", "badge": "STEP 4/6", "text": "【街道 1区間目】ルートを選びましょう（近道は早いが敵が多く、川沿いは時間がかかるが安全寄りです）。"}
	if phase in ["deployment", "battle"]:
		var badge := "STEP 5/6" if stage >= 1 else "STEP 4/6"
		var prefix := "2区間目" if stage >= 1 else "1区間目"
		var battle: Dictionary = c.get("battle", {})
		if phase=="battle":
			if ui.presenting or ui.data.get("presentation") is Dictionary:
				return {"id":"battle_%d" % stage,"badge":badge,"text":"処理中・入力不可"}
			if ui.state().get("result")!=null:
				return {"id":"battle_end","badge":badge,"text":"【決着】右の「%s」へ。" % ui.hud.finish_caption()}
		if battle.has("banditChiefId"):
			for unit in battle.get("units", []):
				if unit.id == battle.banditChiefId and unit.hp > 0:
					return {"id": "bandit_chief", "badge": badge, "text": "山賊の頭目ガンザが街道を封鎖しています。頭目を倒すと、ポーターが敵陣最奥から突破できます。"}
		if phase == "deployment":
			if stage == 0 and _first_trip(c) and c.get("selected", []).size() == 1 and quest is Dictionary:
				return {"id":"first_retreat", "badge":badge, "text":"単独でも開戦できます。「撤退」で%sに戻り、掲示板で依頼を受け直せます。" % ui.pages.town(journey.origin)}
			if stage==0 and _first_trip(c) and quest is Dictionary:
				var tip=placement_hint()
				if not tip.is_empty():
					ui.board.tutorial_placement=tip
					ui.board.queue_redraw()
					var name_text=ui.member_name(tip.id)
					var prompt="緑の点線へ移動" if tip.id==ui.selected else "緑枠の%sを選択" % name_text
					return {"id":"deploy_coach","badge":badge,"text":"【任意】%s。ポーターの隣へ（ドラッグ可）。" % prompt}
				if not ui.state().has("field") and not ui.data.get("formationStatus",{}).get("formed",false) and _adjacent_guard():
					return {"id":"deploy_adjacent","badge":badge,"text":"隣接配置済み。護送陣には所定の3マスに護衛が必要です。"}
			return {"id": "deploy_%d" % stage, "badge": badge, "text": "【配置・%s】味方をドラッグで移動できます。準備ができたら右下の『戦闘開始』を押しましょう。" % prefix}
		var hint=ui.hud.enemy_click_hint()
		var action_tip: String
		if ui.hud.range_reference or ui.hud.item_list or ui.hud.skill_list:action_tip="一覧を確認。取消で戻る。"
		elif ui.hud.control_actor().is_empty():action_tip="行動順を確認しましょう。"
		elif ui.hud.action_menu and ui.hud.porter_turn():action_tip="ポーターは通常攻撃不可。敵をクリックで調べる。"
		elif ui.hud.action_menu:action_tip="敵を"+hint+"。攻撃は左から選択。"
		elif ui.command=="action_move":action_tip="移動先を選択。"
		elif not hint.is_empty():action_tip="攻撃可能な敵を"+hint+"。"
		else:action_tip="対象を選んで確認。" if ui.preferences.confirm_battle_action else "有効な対象を選択。"
		if int(ui.state().get("apVersion",0))==2:
			var cost_text="移動はAP1" if ui.hud.porter_turn() else "移動・攻撃はAP1"
			var tip_text = "【戦闘】" + cost_text + "。手番終了で残りAP持越し。敵も連続行動。\n"
			return {"id": "battle_%d" % stage, "badge": badge, "text": tip_text + action_tip}
		return {"id": "battle_%d" % stage, "badge": badge, "text": "【戦闘・%s】" % prefix + action_tip}
	if phase=="town" and page=="character" and ui.mock_shell.character_origin=="board" and ui.pages.quest_board.selected_id=="astaris-east-0-0":
		return {"id":"board_packing","badge":"STEP 2/6","text":"【荷造りは任意】装備を外すだけでは総Wtは変わりません。仲間に渡すか倉庫に預け、左下の「依頼に戻る」へ。"}
	if phase=="town" and page=="character":
		return {"id":"close_party","badge":"STEP %d/6" % maxi(_max_step_rank,3 if quest is Dictionary else 1),"text":"【パーティ情報】確認が済んだら左下の「%s」で元の画面に戻れます。" % ui.footer_party_button.text}
	if phase=="town" and quest is Dictionary and loc==quest.get("to"):
		var facility=ui.pages.hub_view.FACILITIES.get(quest.get("deliveryFacility",""),[])
		var entry=ui.pages.facility_entry
		var tip="広場の「荷物を届ける」で納品しましょう。"
		if not facility.is_empty():
			tip="広場の「%s」に入りましょう。" % facility[0]
			if entry.delivery_here(page):
				tip="「納品する」で荷物を渡しましょう。" if entry.at_top() else "「戻る」で店頭の納品メニューへ。"
		if not c.get("cargoAboard",false):tip="荷物を持つポーターの同行を確認しましょう。"
		return {"id":"deliver","badge":"STEP 6/6","text":"【納品】"+tip}
	if phase == "town" and c.get("firstDelivery",false) and page in ["map","hub","party","board"]:
		var packing: Dictionary = c.get("packingLoads",{})
		var warehouse = ui.pages.warehouse_view
		if not packing.is_empty():
			var id = warehouse.owner_id if warehouse.available() and packing.has(warehouse.owner_id) else packing.keys()[0]
			var load_info: Dictionary = packing[id]
			var weight = "%s　Wt %s/%s（上限を%s Wt超過）" % [ui.member_name(id),str(load_info.total).trim_suffix(".0"),str(load_info.limit).trim_suffix(".0"),str(load_info.total-load_info.limit).trim_suffix(".0")]
			var hint = "急ぐならギルドの倉庫へ。今の荷重でも川沿いで配達できます。"
			if page=="map":
				hint = "急ぐなら「荷物を整理」。"
				if c.get("inventoryOverflow",[]).is_empty():hint += "目的地選択済み。「出発する」へ。" if quest is Dictionary and ui.destination==quest.to else "今のまま出発もできます。"
			elif warehouse.available():
				hint = warehouse.packing_hint() if warehouse.owner_id==id else "名簿で%sを選ぶと荷造りできます。" % ui.member_name(id)
			elif page=="party" and ui.pages.facility_entry.at_top():
				hint = "「倉庫を利用する」で荷造りできます。"
			return {"id":"packing","badge":"STEP 3/6","text":weight+"\n"+hint}
		if warehouse.available():
			return {"id":"packed","badge":"STEP 3/6","text":"今の編成なら、休息なしで最短%d時間。街道口から出発できます。" % int(c.departureHours)}
	if quest is Dictionary:
		var dest := str(quest.get("to", "east"))
		if page == "map":
			if ui.destination==dest and c.get("inventoryOverflow",[]).is_empty():
				return {"id":"depart","badge":"STEP 3/6","text":"【出発】%sを選択済み。「出発する」で街道へ進みましょう。" % ui.pages.town(dest)}
			return {"id": "depart", "badge": "STEP 3/6", "text": "【出発】緑枠のクエスト目的地を選び、『出発する』で街道へ旅立ちましょう。"}
		return {"id": "to_map", "badge": "STEP 3/6", "text": "【出発準備】『出発の準備へ』または広場の『出発の準備・街道口』から目的地へ出発しましょう。"}
	if page == "board":
		return {"id": "accept", "badge": "STEP 2/6", "text": "【依頼受注】『イースへ、急ぎの鍛冶場の包帯』を選び、ポーターに荷物を託して引き受けましょう。"}
	return {"id": "hub", "badge": "STEP 1/6", "text": "【拠点】まずは『掲示板』で最初の配達依頼を確認しましょう（左下の『パーティ情報』で装備も確認できます）。"}


func _step_rank(step_info: Dictionary) -> int:
	var badge := str(step_info.get("badge", ""))
	if badge.begins_with("STEP "):
		var parts := badge.substr(5).split("/")
		if parts.size() >= 1 and parts[0].is_valid_int():
			return int(parts[0])
	return 0

func _monotonic_step(step_info: Dictionary, c: Dictionary) -> Dictionary:
	var rank := _step_rank(step_info)
	if rank >= _max_step_rank:
		_max_step_rank = rank
		_max_step_info = step_info.duplicate()
		return step_info
	# Preserve the highest reached STEP badge when navigating backward
	# (e.g. board -> hub or map -> hub), showing a forward-oriented hint.
	var phase := str(c.get("phase", "town"))
	var quest: Variant = c.get("activeQuest")
	if phase == "town" and quest == null and _max_step_rank == 2:
		return {"id": "return_board", "badge": "STEP 2/6", "text": "【依頼受注】『掲示板』に戻って最初の配達依頼を選び、ポーターに荷物を託しましょう。"}
	if phase == "town" and quest is Dictionary and _max_step_rank == 3:
		return {"id": "return_map", "badge": "STEP 3/6", "text": "【出発準備】『出発の準備・街道口』から目的地へ出発しましょう。"}
	if not _max_step_info.is_empty():
		return _max_step_info
	return step_info

func hide_banner() -> void:
	if is_instance_valid(banner):
		banner.hide()
