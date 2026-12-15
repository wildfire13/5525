extends "res://quest_board.gd"

var offer: Dictionary
var explained := false

func render_detail(parent,q: Dictionary,active: bool):
	offer=q
	explained=false
	super.render_detail(parent,q,active)
	offer={}

func field(parent,caption: String,value: String,icon: String=""):
	if offer.get("id")=="relay-waymarks" and caption=="当日便":
		value="%02d:00までに点検完了。出発時刻以降、ウエスで受注中の依頼がない時に掲示板を確認（荷札合わせ・任意・1時間で25G）。" % int(offer.courierHour)
	super.field(parent,caption,value,icon)

func render(parent):
	super.render(parent)
	var status=ui.campaign().get("inspectionNotice","")
	if not status.is_empty() and ui.campaign().location in ["west","relay_post"]:
		var list=parent.find_child("QuestList",true,false).get_child(0)
		var note=pages.l(list,status)
		note.name="InspectionNotice"
		list.move_child(note,0)

func reward_line(parent,caption: String,kind: String,amount: int,rp: int):
	var rewards=offer.get("rewards",{})
	var bonus=offer.get("deadline")!=null and (rewards.get("bonus",0)>0 or rewards.get("bonusRP",0)>0)
	if explained and not bonus and amount==0 and rp==0:return
	var row=pages.row(parent)
	row.name="QuestRewardRow_"+caption
	var label=pages.l(row,caption)
	label.name="QuestRewardCaption"
	label.custom_minimum_size.x=150
	label.size_flags_horizontal=Control.SIZE_FILL
	label.add_theme_font_size_override("font_size",Tokens.FONT_SM)
	label.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	ui.icons.add(row,"experience" if kind=="experience" else "money",28)
	var value=pages.l(row,"×%d" % amount)
	value.name="QuestRewardAmount"
	value.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	value.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	if rp>0:
		var rank=pages.l(row,"RP ×%d" % rp)
		rank.name="QuestRewardRP"
		rank.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		rank.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
	if not explained:
		var help="EXPは編成中の生存メンバー各人が受け取る経験値です。" if kind=="experience" else "Gはパーティの所持金に入ります。"
		if rp>0 or rewards.get("bonusRP",0)>0:help+="\nRPはパーティの評価に加算されます。"
		if rewards.get("legacyXP",false):help+="\nEXPは各メンバーの経験値です。"
		if bonus:help+="\n希望条件（納期）を守ると追加報酬があります。"
		HelpBadge.attach(row,"報酬の受取先",help,"HelpQuestRewards",26)
		explained=true
	separator(parent,"QuestRewardSeparator")
