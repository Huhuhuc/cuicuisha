extends GutTest

const FAN_ACTION_PATH := "res://script/audience/fans/FanAction.gd"
const CORE_FAN_SCORER_PATH := "res://script/audience/fans/CoreFanScorer.gd"
const FAN_PROFILE_CHARACTER_PATH := "res://script/audience/fans/FanProfileCharacter.gd"
const FAN_PROFILE_MANAGER_PATH := "res://script/audience/fans/FanProfileManager.gd"
const LLM_BUDGET_CONFIG_PATH := "res://script/audience/resources/LLMBudgetConfig.gd"
const LIFECYCLE_CONFIG_PATH := "res://script/audience/resources/StreamLifecycleConfig.gd"
const SUBMIT_FAN_TOOL_PATH := "res://script/audience/tools/SubmitFanProfileActionTool.gd"
const GENERATE_FAN_TOOL_PATH := "res://script/audience/tools/GenerateFanProfileTool.gd"
const DYNAMIC_FAN_CHARACTER_PATH := "res://script/audience/fans/DynamicFanGenerationCharacter.gd"
const DYNAMIC_FAN_GENERATOR_PATH := "res://script/audience/fans/DynamicFanGenerator.gd"

const COVERED_SCRIPTS: Array[String] = [
	FAN_ACTION_PATH,
	CORE_FAN_SCORER_PATH,
	FAN_PROFILE_CHARACTER_PATH,
	FAN_PROFILE_MANAGER_PATH,
	LLM_BUDGET_CONFIG_PATH,
	LIFECYCLE_CONFIG_PATH,
	SUBMIT_FAN_TOOL_PATH,
	GENERATE_FAN_TOOL_PATH,
	DYNAMIC_FAN_CHARACTER_PATH,
	DYNAMIC_FAN_GENERATOR_PATH,
	"res://script/audience/events/AudienceEventResult.gd",
	"res://script/audience/resources/AudienceSessionConfigResource.gd",
	"res://script/audience/resources/AudienceGroupProfileResource.gd",
	"res://script/audience/tools/SubmitAudienceGroupReactionTool.gd",
]


func test_fan_action_parses_status_change_and_rejects_invalid_actions() -> void:
	var script: Script = load(FAN_ACTION_PATH)
	assert_not_null(script, "FanAction 脚本应可加载")
	if script == null:
		return

	var valid_action: RefCounted = script.from_dictionary({
		"action_type": "sc",
		"message": "今天也支持你",
		"gift_id": "",
		"amount_intent": 100,
		"sc_speech_act": "expressive",
		"memory_update": "主播感谢过我",
		"status_change": "go_lurking",
		"reason": "想支持后继续潜水",
	})
	assert_true(valid_action.get("valid"))
	assert_eq(valid_action.get("status_change"), "go_lurking")
	assert_eq(valid_action.get("amount_intent"), 100)

	var invalid_action: RefCounted = script.from_dictionary({"action_type": "unknown"})
	assert_false(invalid_action.get("valid"))
	assert_string_contains(invalid_action.get("error_message"), "未知行动类型")


func test_fan_profile_tools_emit_structured_actions_and_generation_payloads() -> void:
	var submit_script: Script = load(SUBMIT_FAN_TOOL_PATH)
	var generate_script: Script = load(GENERATE_FAN_TOOL_PATH)
	assert_not_null(submit_script, "SubmitFanProfileActionTool 脚本应可加载")
	assert_not_null(generate_script, "GenerateFanProfileTool 脚本应可加载")
	if submit_script == null or generate_script == null:
		return

	var actions: Array[RefCounted] = []
	var action_tool: LLMTool = submit_script.new(func(action: RefCounted) -> void:
		actions.append(action)
	)
	var action_message := action_tool.execute({
		"action_type": "message",
		"message": "主播说得对",
		"gift_id": "",
		"amount_intent": 0,
		"sc_speech_act": "",
		"memory_update": "认同主播观点",
		"status_change": "stay_active",
		"reason": "继续互动",
	})
	assert_eq(action_message, "行动已提交")
	assert_eq(action_tool.name, "submit_fan_profile_action")
	assert_eq(actions.size(), 1)
	assert_eq(actions[0].get("status_change"), "stay_active")

	var profiles: Array[Dictionary] = []
	var gen_tool: LLMTool = generate_script.new(func(profile: Dictionary) -> void:
		profiles.append(profile)
	)
	var gen_message := gen_tool.execute({
		"display_name": "新粉",
		"persona": "喜欢接梗的新观众",
		"speech_style": "短句，爱复读",
		"primary_group_id": "meme_fans",
		"group_affinities": {"meme_fans": 1.2, "dialogue_fans": -0.5},
		"relationship_to_anchor": "刚进直播间",
		"reason": "补足梗粉代表",
	})
	assert_eq(gen_message, "粉丝档案已生成")
	assert_eq(profiles.size(), 1)
	assert_eq(profiles[0].group_affinities.meme_fans, 1.0)
	assert_eq(profiles[0].group_affinities.dialogue_fans, 0.0)


func test_core_fan_scorer_and_character_status_flow() -> void:
	var character_script: Script = load(FAN_PROFILE_CHARACTER_PATH)
	var scorer_script: Script = load(CORE_FAN_SCORER_PATH)
	assert_not_null(character_script, "FanProfileCharacter 脚本应可加载")
	assert_not_null(scorer_script, "CoreFanScorer 脚本应可加载")
	if character_script == null or scorer_script == null:
		return

	var profile := FanProfileResource.new()
	profile.fan_id = "fan_core"
	profile.display_name = "核心粉"
	profile.primary_group_id = "dialogue_fans"
	profile.anchor_loyalty = 0.9
	profile.anchor_affinity = 0.8
	profile.chat_influence = 0.7
	profile.recent_activity = 0.8
	profile.memory_summary = "多次被主播感谢"
	profile.disposable_budget = 900
	profile.session_budget = 900

	var character: Node = add_child_autoqfree(character_script.new())
	character.call("load_from_resource", profile)
	character.set("online_status", 2)

	var scorer: RefCounted = scorer_script.new()
	character.call("update_core_fan_status", scorer, 200.0)

	assert_true(character.get("is_core_fan"))
	assert_gt(character.get("core_fan_score"), 0.6)


func test_session_and_group_resources_expose_new_planning_fields() -> void:
	var budget_script: Script = load(LLM_BUDGET_CONFIG_PATH)
	var lifecycle_script: Script = load(LIFECYCLE_CONFIG_PATH)
	assert_not_null(budget_script, "LLMBudgetConfig 脚本应可加载")
	assert_not_null(lifecycle_script, "StreamLifecycleConfig 脚本应可加载")
	if budget_script == null or lifecycle_script == null:
		return

	var session := AudienceSessionConfigResource.new()
	session.llm_budget = budget_script.new()
	session.lifecycle = lifecycle_script.new()
	session.base_fan_actions = 1
	session.fan_actions_viewer_unit = 50
	session.fan_actions_per_unit = 0.5
	session.heat_bonus_max = 2
	session.activity_bonus_max = 2

	assert_eq(session.calculate_fan_profile_trigger_count(200, 1.0, 1.0), 7)
	assert_eq(session.fan_profile_llm_window_seconds, 30.0)
	assert_true(session.fan_message_triggers_anchor)

	var group := AudienceGroupProfileResource.new()
	group.group_identity_prompt = "一群梗粉"
	group.crowd_voice_prompt = "复读和接梗"
	group.topic_momentum = 0.6
	group.fan_activation_policy = "aggressive"
	group.trigger_keywords = ["梗"]

	assert_eq(group.group_identity_prompt, "一群梗粉")
	assert_eq(group.crowd_voice_prompt, "复读和接梗")
	assert_eq(group.trigger_keywords, ["梗"])


func test_audience_event_result_and_group_tool_emit_fan_profile_metadata() -> void:
	var event_result_script: Script = load("res://script/audience/events/AudienceEventResult.gd")
	var message: RefCounted = event_result_script.call(
		"fan_profile_message",
		"粉丝",
		"主播辛苦了",
		"fan_001",
		15,
		true
	)
	var sc: RefCounted = event_result_script.call(
		"fan_profile_sc",
		"粉丝",
		"加油",
		"fan_001",
		100,
		20
	)
	assert_eq(message.result_type, "fan_profile_message")
	assert_eq(message.metadata.type, "fan_profile_intent")
	assert_eq(message.metadata.fan_id, "fan_001")
	assert_true(message.metadata.is_core_fan)
	assert_eq(sc.metadata.action_type, "sc")
	assert_eq(sc.metadata.amount_intent, 100)

	var group_results: Array[AudienceEventResult] = []
	var group_tool := SubmitAudienceGroupReactionTool.new("梗粉", "meme_fans", func(result: AudienceEventResult) -> void:
		group_results.append(result)
	)
	group_tool.execute({
		"reaction_type": "chat",
		"mood": "excited",
		"activity": "high",
		"sample_messages": ["哈哈哈", "这也太会接了"],
		"representative_question": "",
		"fan_activation": {"intent": "wake_existing", "target_affinity": "meme_fans", "count": 1, "reason": "梗粉该出场"},
		"satisfaction_delta": "up",
		"topic_shift": "继续玩梗",
		"reason": "氛围变热",
	})
	assert_eq(group_results.size(), 1)
	assert_eq(group_results[0].metadata.fan_activation.intent, "wake_existing")
	assert_eq(group_results[0].metadata.satisfaction_delta, "up")
	assert_eq(group_results[0].metadata.topic_shift, "继续玩梗")


func test_fan_profile_manager_loads_profiles_and_archives_dynamic_persistent_fans() -> void:
	var manager_script: Script = load(FAN_PROFILE_MANAGER_PATH)
	assert_not_null(manager_script, "FanProfileManager 脚本应可加载")
	if manager_script == null:
		return

	var profile := FanProfileResource.new()
	profile.fan_id = "fan_manager"
	profile.display_name = "管理粉"
	profile.primary_group_id = "dialogue_fans"
	profile.online_status = "active"
	profile.profile_persistence = FanProfileResource.Persistence.PERSISTENT

	var manager: Node = add_child_autoqfree(manager_script.new())
	var profiles: Array[FanProfileResource] = [profile]
	manager.set("fan_profiles", profiles)
	manager.call("load_profiles")

	assert_eq(manager.call("get_character", "fan_manager").display_name, "管理粉")
	assert_eq(manager.call("get_online_fans").size(), 1)
	assert_eq(manager.get("group_online_counts").dialogue_fans, 1)

	var dynamic_profile := FanProfileResource.new()
	dynamic_profile.fan_id = "dynamic_test"
	dynamic_profile.display_name = "动态粉"
	dynamic_profile.primary_group_id = "meme_fans"
	var dynamic_character: Node = manager.call("add_dynamic_fan", dynamic_profile)
	dynamic_character.profile_persistence = FanProfileResource.Persistence.PERSISTENT
	dynamic_character.memory_summary = "本场被主播记住"
	dynamic_character.anchor_loyalty = 0.8

	var archive_path := "user://test_fan_archive.json"
	manager.call("archive_persistent_fans", archive_path)
	assert_true(FileAccess.file_exists(archive_path), "动态粉丝存档应写入 user://")

	var reloaded_manager: Node = add_child_autoqfree(manager_script.new())
	reloaded_manager.call("load_archived_fans", archive_path)
	assert_not_null(reloaded_manager.call("get_character", "dynamic_test"), "归档粉丝应能在下一场回读")

	dynamic_character.profile_persistence = FanProfileResource.Persistence.SESSION_ONLY
	manager.call("clear_session_only_fans")
	assert_null(manager.call("get_character", "dynamic_test"), "未升级的 session_only 粉丝应在下播后清理")


func test_dynamic_fan_generator_callback_creates_profile_with_group_defaults() -> void:
	var generator: DynamicFanGenerator = add_child_autoqfree(DynamicFanGenerator.new())
	watch_signals(generator)

	generator.call("_on_profile_generated", {
		"display_name": "新梗粉",
		"persona": "喜欢接梗的新观众",
		"speech_style": "短句复读",
		"group_id": "meme_fans",
		"group_affinities": {},
		"relationship_to_anchor": "刚进直播间",
		"spending_power": 0.8,
	})

	assert_signal_emitted(generator, "generation_completed")
	var params: Array = get_signal_parameters(generator, "generation_completed", 0)
	var profile: FanProfileResource = params[0]
	assert_not_null(profile)
	assert_eq(profile.primary_group_id, "meme_fans")
	assert_eq(profile.group_affinities.meme_fans, 1.0)
	assert_eq(profile.income_level, "high")
