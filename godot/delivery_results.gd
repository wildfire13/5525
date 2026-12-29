extends "res://results_view.gd"

# Both immediate and restored receipts enter the same queue before replay.
static func award_line(result,include_bill=false):
	var a=result.get("awardDetail")
	if not a is Dictionary:return ""
	var lines:=PackedStringArray()
	for key in ["base","extra"]:
		var row=a[key]
		var label="基本" if key=="base" else "希望条件の追加"
		lines.append("%s %d G・%d RP・%d EXP"%[label,row.gold,row.rp,row.xp])
	if not a.names.is_empty():lines.append("EXPは各自　"+"、".join(a.names))
	for item in a.items:lines.append("%s ×%d → %s"%[item.name,item.count,item.owner])
	if include_bill and a.bill.paid>0:
		lines.append("雇用費 −%d G　%s %d G　残債 %d G"%[a.bill.paid,"手取り" if a.bill.net>=0 else "所持金の増減",a.bill.net,a.bill.remaining])
	return " ／ ".join(lines)

func enqueue(receipt: Dictionary):
	if receipt.get("kind")=="quest":
		var result=ui.campaign().get("result")
		if result is Dictionary and result.has("rewardType"):
			receipt=receipt.duplicate(true)
			var bill=result.get("settlement")
			var detail=""
			if bill is Dictionary:
				receipt.gold_gain=bill.net
				receipt.show_nonpositive_net=bill.net<=0 and bill.paid>0
				if bill.paid>0:detail=result.settlementText
			else:
				# Legacy ordinary delivery records only contain the gross reward.
				receipt.gold_gain=0
				if result.rewardType=="money":
					detail="契約報酬 %d G ／ 旧記録のため控除額・手取り・残債は不明" % int(result.gold)
			var split=award_line(result) if bill is Dictionary else ""
			if not split.is_empty():detail=(split+"\n"+detail).strip_edges()
			if not detail.is_empty():
				receipt.work_detail=(detail+"\n"+str(receipt.get("work_detail",""))).strip_edges()
	super.enqueue(receipt)

func _build():
	super._build()
	if current.get("show_nonpositive_net",false):
		var summary=body.get_node("ResultSummary")
		var net=int(current.gold_gain)
		var title="所持金の増減" if net<0 else "手取り"
		var value="−%d G" % -net if net<0 else "0 G"
		_summary(summary,title,value,"ResultNet")
		var position=1 if summary.has_node("ResultExperience") else 0
		summary.move_child(summary.get_node("ResultNet"),position)
