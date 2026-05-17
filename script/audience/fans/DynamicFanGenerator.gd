class_name DynamicFanGenerator
extends Node

## LLM 驱动的动态 FanProfile 生成器。

signal fan_created(profile: FanProfileResource)
signal generation_completed(profile: FanProfileResource)

@export var min_performance_level: int = 3

var generation_character: DynamicFanGenerationCharacter


func _ready() -> void:
	if generation_character == null:
		generation_character = DynamicFanGenerationCharacter.new()
		add_child(generation_character)
		generation_character.fan_profile_generated.connect(_on_profile_generated)


func request_generation(context: Dictionary, priority: int = 1) -> void:
	if generation_character == null:
		_ready()
	generation_character.generate(context, priority)


func create_profile_from_data(data: Dictionary) -> FanProfileResource:
	var profile := FanProfileResource.new()
	profile.fan_id = "dynamic_%d" % Time.get_unix_time_from_system()
	profile.display_name = str(data.get("display_name", "新粉丝"))
	profile.profile_persistence = FanProfileResource.Persistence.SESSION_ONLY
	profile.primary_group_id = str(data.get("primary_group_id", data.get("group_id", data.get("target_group", ""))))
	profile.persona_prompt = str(data.get("persona", ""))
	profile.speech_style = str(data.get("speech_style", ""))
	profile.relationship_to_anchor = str(data.get("relationship_to_anchor", ""))
	profile.group_affinities = data.get("group_affinities", {})
	if profile.primary_group_id != "" and not profile.group_affinities.has(profile.primary_group_id):
		profile.group_affinities[profile.primary_group_id] = 1.0
	profile.online_status = "active"
	profile.anchor_loyalty = 0.2
	profile.anchor_affinity = 0.1
	profile.memory_summary = "本场直播中被 %s 群体氛围带入直播间。" % profile.primary_group_id
	_apply_default_wallet(profile, float(data.get("spending_power", 0.35)))
	return profile


func _on_profile_generated(data: Dictionary) -> void:
	if data.is_empty():
		fan_created.emit(null)
		generation_completed.emit(null)
		return
	var profile := create_profile_from_data(data)
	fan_created.emit(profile)
	generation_completed.emit(profile)


## 根据群体消费能力给动态粉丝补足初始钱包参数。
func _apply_default_wallet(profile: FanProfileResource, spending_power: float) -> void:
	var power := clampf(spending_power, 0.0, 1.0)
	var budget := int(lerpf(80.0, 600.0, power))
	if power >= 0.7:
		profile.income_level = "high"
	elif power <= 0.25:
		profile.income_level = "low"
	else:
		profile.income_level = "normal"
	profile.disposable_budget = budget
	profile.session_budget = budget
	profile.monthly_spend_limit = budget * 3
	profile.max_single_sc = maxi(int(float(budget) * 0.35), profile.base_tip_unit * 2)
