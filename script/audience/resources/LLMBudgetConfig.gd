class_name LLMBudgetConfig
extends Resource

## 观众系统 LLM 调用预算配置。

## 单个 tick 最多触发的 FanProfile LLM 调用数，包含动态生成和粉丝行动。
@export_range(1, 10, 1) var max_fan_profile_llm_per_tick: int = 3
## 单个 tick 最多触发的 Group LLM 调用数。
@export_range(1, 10, 1) var max_group_llm_per_tick: int = 1
## 单个 tick 总 LLM 调用上限（Group + FanProfile + Dynamic 的总和）。
@export_range(1, 20, 1) var max_total_llm_per_tick: int = 5
## 单个 tick 最多动态生成的 FanProfile 数。
@export_range(0, 5, 1) var max_dynamic_fan_generation_per_tick: int = 1
## 超过预算的候选是否直接丢弃，避免跨 tick 堆积雪崩。
@export var drop_over_budget_candidates: bool = true


func create_tick_budget() -> Dictionary:
	return {
		"fan_profile": max_fan_profile_llm_per_tick,
		"group": max_group_llm_per_tick,
		"dynamic_fan_generation": max_dynamic_fan_generation_per_tick,
		"total": max_total_llm_per_tick,
	}
