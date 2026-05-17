class_name FanWallet
extends RefCounted

## 粉丝钱包与打赏校准。
## 公式只驱动是否触发 LLM 和最终金额，不向 LLM 暴露内部预算数字。

const DEFAULT_TRIGGER_THRESHOLD: float = 0.45

var income_level: String = "normal"
var disposable_budget: int = 300
var session_budget: int = 300
var monthly_spend_limit: int = 1000
var spent_this_session: int = 0
var spent_this_month: int = 0
var lifetime_spend: int = 0
var base_tip_unit: int = 10
var preferred_gift_ids: Array[String] = ["heart", "star"]
var max_single_sc: int = 200
var risk_tolerance: float = 0.5
var impulse: float = 0.4
var value_sensitivity: float = 0.4
var perceived_control: float = 0.8
var visibility_reward: float = 0.5
var status_display_need: float = 0.4
var support_motivation: float = 0.5
var fatigue: float = 0.0
var cooldown_after_spending: float = 10.0
var cooldown_until: float = 0.0
var trigger_threshold: float = DEFAULT_TRIGGER_THRESHOLD


func get_available_budget() -> int:
	var session_left := session_budget - spent_this_session
	var month_left := monthly_spend_limit - spent_this_month
	return maxi(mini(mini(session_left, month_left), disposable_budget), 0)


func should_trigger_llm(
	event_intensity: float,
	parasocial_affinity: float,
	loyalty: float,
	now_seconds: float
) -> bool:
	if get_available_budget() <= 0:
		return false
	if fatigue >= 0.9:
		return false
	if perceived_control < 0.2:
		return false
	if now_seconds < cooldown_until:
		return false
	return _calculate_spend_score(event_intensity, parasocial_affinity, loyalty) >= trigger_threshold


func clamp_action_amount(action_type: String, amount_intent: int, _metadata: Dictionary = {}) -> Dictionary:
	var available_budget := get_available_budget()
	if available_budget <= 0:
		return {"valid": false, "final_action_type": "none", "final_amount": 0}
	if fatigue >= 0.95 or perceived_control < 0.2:
		return {"valid": true, "final_action_type": "message", "final_amount": 0}
	var max_amount := mini(max_single_sc, available_budget)
	var min_amount := _get_min_reasonable_amount(action_type)
	var final_amount := clampi(amount_intent, min_amount, max_amount)
	if final_amount <= 0:
		return {"valid": true, "final_action_type": "message", "final_amount": 0}
	return {"valid": true, "final_action_type": action_type, "final_amount": final_amount}


func apply_spending(amount: int, now_seconds: float) -> void:
	var final_amount := maxi(amount, 0)
	spent_this_session += final_amount
	spent_this_month += final_amount
	lifetime_spend += final_amount
	fatigue = clampf(fatigue + float(final_amount) / float(maxi(session_budget, 1)), 0.0, 1.0)
	cooldown_until = now_seconds + cooldown_after_spending


func to_llm_budget_labels() -> Dictionary:
	return {
		"budget_state": _budget_state_label(),
		"fatigue_state": _fatigue_state_label(),
		"visibility_motivation": _motivation_label(status_display_need * visibility_reward),
		"support_motivation": _motivation_label(support_motivation),
	}


func _calculate_spend_score(
	event_intensity: float,
	parasocial_affinity: float,
	loyalty: float
) -> float:
	var event_affordance := event_intensity * (1.0 - value_sensitivity)
	var relationship_push := parasocial_affinity * 0.35 + loyalty * 0.30
	var social_push := support_motivation * 0.15 + status_display_need * visibility_reward * 0.15
	var emotion_push := relationship_push + social_push + impulse * 0.20 - fatigue * 0.40
	var spend_pressure := float(spent_this_session) / float(maxi(session_budget, 1))
	var control_penalty := 1.0 - perceived_control
	return event_affordance + emotion_push - spend_pressure - control_penalty * 0.25


func _get_min_reasonable_amount(action_type: String) -> int:
	if action_type == "sc":
		return maxi(base_tip_unit, 10)
	return maxi(base_tip_unit, 1)


func _budget_state_label() -> String:
	var available := get_available_budget()
	if available <= 0:
		return "exhausted"
	if available <= base_tip_unit * 2:
		return "tight"
	if available >= session_budget * 0.5:
		return "abundant"
	return "enough"


func _fatigue_state_label() -> String:
	if fatigue >= 0.7:
		return "tired"
	if fatigue <= 0.25:
		return "fresh"
	return "normal"


func _motivation_label(value: float) -> String:
	if value >= 0.7:
		return "high"
	if value >= 0.35:
		return "normal"
	return "low"
