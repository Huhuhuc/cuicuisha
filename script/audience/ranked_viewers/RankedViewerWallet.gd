class_name RankedViewerWallet
extends RefCounted

## 榜上观众钱包与打赏校准。
## 公式只驱动是否触发 LLM 和最终金额，不向 LLM 暴露内部预算数字。
## 删除条件：当榜上观众经济模型被重构或迁移到独立经济系统时。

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


## 计算当前可用预算，取会话剩余、月度剩余与可支配预算三者的最小值。
## 删除条件：当预算计算逻辑迁移到独立的经济引擎时。
func get_available_budget() -> int:
	var session_left := session_budget - spent_this_session
	var month_left := monthly_spend_limit - spent_this_month
	return maxi(mini(mini(session_left, month_left), disposable_budget), 0)


## 综合判断当前状态是否应触发 LLM 生成观众行动。
## 预算耗尽、疲劳过高、控制感过低或冷却中均会跳过。
## [param event_intensity] 事件强度 0-1。
## [param parasocial_affinity] 准社会亲密度 0-1。
## [param affection] 情感值 0-1。
## [param loyalty] 忠诚度 0-1。
## [param now_seconds] 当前时间戳（秒）。
## 删除条件：当触发判断逻辑迁移到独立的决策引擎时。
func should_trigger_llm(
	event_intensity: float,
	parasocial_affinity: float,
	affection: float,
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
	return _calculate_spend_score(event_intensity, parasocial_affinity, affection, loyalty) >= trigger_threshold


## 对 LLM 输出的金额意图进行校准，限制在可用预算与行动类型合理范围内。
## [param action_type] 行动类型（sc / gift / message）。
## [param amount_intent] LLM 输出的原始金额意图。
## [param _metadata] 预留元数据，当前未使用。
## 删除条件：当金额校准逻辑迁移到独立的审计层时。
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


## 记录一笔消费并更新疲劳度与冷却截止时间。
## [param amount] 实际消费金额。
## [param now_seconds] 当前时间戳（秒）。
## 删除条件：当消费记录迁移到独立的经济引擎时。
func apply_spending(amount: int, now_seconds: float) -> void:
	var final_amount := maxi(amount, 0)
	spent_this_session += final_amount
	spent_this_month += final_amount
	lifetime_spend += final_amount
	fatigue = clampf(fatigue + float(final_amount) / float(maxi(session_budget, 1)), 0.0, 1.0)
	cooldown_until = now_seconds + cooldown_after_spending


## 将钱包内部状态转换为语义标签字典，供 LLM 上下文使用。
## 不暴露具体数字，只提供 exhausted / tight / enough / abundant 等标签。
## 删除条件：当 LLM 上下文构建迁移到独立的上下文组装器时。
func to_llm_budget_labels() -> Dictionary:
	return {
		"budget_state": _budget_state_label(),
		"fatigue_state": _fatigue_state_label(),
		"visibility_motivation": _motivation_label(status_display_need * visibility_reward),
		"support_motivation": _motivation_label(support_motivation),
	}


## 综合事件强度、关系推力、社会推力与消费压力计算消费倾向评分。
## [param event_intensity] 事件强度 0-1。
## [param parasocial_affinity] 准社会亲密度 0-1。
## [param affection] 情感值 0-1。
## [param loyalty] 忠诚度 0-1。
## 删除条件：当评分公式迁移到独立的决策引擎或配置驱动时。
func _calculate_spend_score(
	event_intensity: float,
	parasocial_affinity: float,
	affection: float,
	loyalty: float
) -> float:
	var event_affordance := event_intensity * (1.0 - value_sensitivity)
	var relationship_push := parasocial_affinity * 0.25 + affection * 0.20 + loyalty * 0.20
	var social_push := support_motivation * 0.15 + status_display_need * visibility_reward * 0.15
	var emotion_push := relationship_push + social_push + impulse * 0.20 - fatigue * 0.40
	var spend_pressure := float(spent_this_session) / float(maxi(session_budget, 1))
	var control_penalty := 1.0 - perceived_control
	return event_affordance + emotion_push - spend_pressure - control_penalty * 0.25


## 根据行动类型返回最低合理金额，SC 最低 10，其余最低 1。
## [param action_type] 行动类型（sc / gift / message 等）。
## 删除条件：当最低金额改为配置驱动时。
func _get_min_reasonable_amount(action_type: String) -> int:
	if action_type == "sc":
		return maxi(base_tip_unit, 10)
	return maxi(base_tip_unit, 1)


## 将可用预算映射为语义标签：exhausted / tight / enough / abundant。
## 删除条件：当标签枚举迁移到共享常量或配置时。
func _budget_state_label() -> String:
	var available := get_available_budget()
	if available <= 0:
		return "exhausted"
	if available <= base_tip_unit * 2:
		return "tight"
	if available >= session_budget * 0.5:
		return "abundant"
	return "enough"


## 将疲劳度映射为语义标签：tired / normal / fresh。
## 删除条件：当标签枚举迁移到共享常量或配置时。
func _fatigue_state_label() -> String:
	if fatigue >= 0.7:
		return "tired"
	if fatigue <= 0.25:
		return "fresh"
	return "normal"


## 将动机数值映射为语义标签：high / normal / low。
## [param value] 动机计算值 0-1。
## 删除条件：当标签枚举迁移到共享常量或配置时。
func _motivation_label(value: float) -> String:
	if value >= 0.7:
		return "high"
	if value >= 0.35:
		return "normal"
	return "low"
