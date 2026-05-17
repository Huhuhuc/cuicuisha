class_name CoreFanScorer
extends RefCounted

## 根据 FanProfile 运行时状态计算 CoreFan 分数。

@export_range(0.0, 1.0, 0.01) var threshold: float = 0.6
@export_range(0.0, 1.0, 0.01) var loyalty_weight: float = 0.25
@export_range(0.0, 1.0, 0.01) var affinity_weight: float = 0.20
@export_range(0.0, 1.0, 0.01) var activity_weight: float = 0.20
@export_range(0.0, 1.0, 0.01) var influence_weight: float = 0.15
@export_range(0.0, 1.0, 0.01) var wallet_weight: float = 0.10
@export_range(0.0, 1.0, 0.01) var memory_weight: float = 0.10
@export var promote_cooldown_seconds: float = 60.0
@export var demote_cooldown_seconds: float = 120.0


func calculate_score(fan: Object) -> float:
	if fan == null:
		return 0.0
	var score := 0.0
	score += float(fan.get("anchor_loyalty")) * loyalty_weight
	score += float(fan.get("anchor_affinity")) * affinity_weight
	score += float(fan.get("recent_activity")) * activity_weight
	score += float(fan.get("chat_influence")) * influence_weight
	score += _wallet_strength(fan.get("wallet")) * wallet_weight
	score += _memory_depth(fan) * memory_weight
	return clampf(score, 0.0, 1.0)


func is_core_fan(fan: Object, now_seconds: float) -> bool:
	if fan == null:
		return false
	var score := calculate_score(fan)
	var was_core := bool(fan.get("is_core_fan"))
	var last_change := float(fan.get("last_core_fan_change_at"))
	if score >= threshold:
		if not was_core and last_change > 0.0 and now_seconds - last_change < promote_cooldown_seconds:
			return false
		return true
	if was_core and last_change > 0.0 and now_seconds - last_change < demote_cooldown_seconds:
		return true
	return false


func _wallet_strength(wallet: Variant) -> float:
	if wallet == null:
		return 0.0
	if int(wallet.get("session_budget")) <= 0:
		return 0.0
	return clampf(float(wallet.call("get_available_budget")) / float(maxi(int(wallet.get("session_budget")), 1)), 0.0, 1.0)


func _memory_depth(fan: Object) -> float:
	var memory_summary := str(fan.get("memory_summary"))
	if memory_summary.strip_edges().is_empty():
		return 0.0
	return clampf(float(memory_summary.length()) / 80.0, 0.0, 1.0)
