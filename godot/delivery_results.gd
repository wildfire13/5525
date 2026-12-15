extends "res://results_view.gd"

# Both immediate and restored receipts enter the same queue before replay.
func enqueue(receipt: Dictionary):
	if receipt.get("kind")=="quest":
		var result=ui.campaign().get("result")
		if result is Dictionary and result.has("rewardType"):
			receipt=receipt.duplicate(true)
			var bill=result.get("settlement")
			var detail=""
			if bill is Dictionary:
				receipt.gold_gain=bill.net
				receipt.show_zero_net=bill.net<=0 and bill.paid>0
				if bill.paid>0:detail=result.settlementText
			else:
				# Legacy ordinary delivery records only contain the gross reward.
				receipt.gold_gain=0
				if result.rewardType=="money":
					detail="契約報酬 %d G ／ 旧記録のため控除額・手取り・残債は不明" % int(result.gold)
			if not detail.is_empty():
				receipt.work_detail=(detail+"\n"+str(receipt.get("work_detail",""))).strip_edges()
	super.enqueue(receipt)

func _build():
	super._build()
	if current.get("show_zero_net",false):
		var summary=body.get_node("ResultSummary")
		_summary(summary,"手取り","%d G" % int(current.gold_gain),"ResultNet")
		summary.move_child(summary.get_node("ResultNet"),0)
