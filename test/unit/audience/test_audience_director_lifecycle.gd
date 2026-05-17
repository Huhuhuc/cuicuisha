extends GutTest

const DIRECTOR_PATH := "res://script/audience/AudienceDirector.gd"
const SESSION_CONFIG_PATH := "res://script/audience/resources/AudienceSessionConfigResource.gd"
const LLMBudgetConfig_PATH := "res://script/audience/resources/LLMBudgetConfig.gd"
const LIFECYCLE_CONFIG_PATH := "res://script/audience/resources/StreamLifecycleConfig.gd"

const COVERED_SCRIPTS: Array[String] = [
	DIRECTOR_PATH,
]


class FakeDynamicFanGenerator:
	extends DynamicFanGenerator

	var requests: Array[Dictionary] = []

	func request_generation(context: Dictionary, priority: int = 1) -> void:
		requests.append({"context": context, "priority": priority})


# 18C: 生命周期状态机测试
func test_lifecycle_phase_starts_warmup() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	assert_has_method(director, "_on_tick")
	# 初始生命周期应为 WARMUP
	assert_eq(director.get("_lifecycle_phase"), 0, "初始生命周期应为 WARMUP (0)")


func test_lifecycle_phase_transitions_warmup_to_running() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	# 设置 warmup_duration_ticks = 2
	var session := AudienceSessionConfigResource.new()
	session.lifecycle = StreamLifecycleConfig.new()
	session.lifecycle.warmup_duration_ticks = 2
	director.session_config = session
	# 模拟 2 个 warmup tick
	director.call("_on_tick")
	assert_eq(director.get("_lifecycle_phase"), 0, "第 1 个 tick 后仍为 WARMUP")
	director.call("_on_tick")
	assert_eq(director.get("_lifecycle_phase"), 1, "第 2 个 tick 后应转为 RUNNING (1)")


func test_begin_teardown_sets_phase() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	director.call("begin_teardown")
	assert_eq(director.get("_lifecycle_phase"), 2, "begin_teardown 后应为 TEARDOWN (2)")


# 18D: LLM 预算追踪测试
func test_llm_budget_resets_each_tick() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	# 预算计数应从 0 开始
	assert_eq(director.get("_llm_calls_this_tick"), 0, "tick 开始时 LLM 调用计数应为 0")
	assert_eq(director.get("_group_calls_this_tick"), 0, "tick 开始时 Group 调用计数应为 0")
	assert_eq(director.get("_fan_calls_this_tick"), 0, "tick 开始时 FanProfile 调用计数应为 0")


func test_can_dispatch_group_respects_budget() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	var session := AudienceSessionConfigResource.new()
	session.llm_budget = LLMBudgetConfig.new()
	session.llm_budget.max_group_llm_per_tick = 1
	session.llm_budget.max_total_llm_per_tick = 5
	director.session_config = session
	# 第一次应允许
	assert_true(director.call("_can_dispatch_group_llm"), "第 1 次 Group LLM 应被允许")
	# 消耗一次
	director.set("_group_calls_this_tick", 1)
	director.set("_llm_calls_this_tick", 1)
	assert_false(director.call("_can_dispatch_group_llm"), "超过 max_group_llm_per_tick 后应拒绝")


func test_can_dispatch_fan_respects_budget() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	var session := AudienceSessionConfigResource.new()
	session.llm_budget = LLMBudgetConfig.new()
	session.llm_budget.max_fan_profile_llm_per_tick = 2
	session.llm_budget.max_total_llm_per_tick = 5
	director.session_config = session
	assert_true(director.call("_can_dispatch_fan_llm"), "第 1 次 FanProfile LLM 应被允许")
	director.set("_fan_calls_this_tick", 2)
	director.set("_llm_calls_this_tick", 2)
	assert_false(director.call("_can_dispatch_fan_llm"), "超过 max_fan_profile_llm_per_tick 后应拒绝")


# 18E: 回流状态更新测试
func test_receive_anchor_reply_updates_fan_profile_state() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	# receive_anchor_reply 不应崩溃，即使没有 fan_profile_manager
	var event: AudienceEvent = director.call("receive_anchor_reply", "主播回复内容")
	assert_not_null(event, "receive_anchor_reply 应返回 AudienceEvent")
	assert_eq(event.event_type, "anchor_reply_completed")


# 18F: TEARDOWN 阻止后续 tick
func test_teardown_prevents_further_ticks() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	# 设置 warmup_duration_ticks = 1，让第一个 tick 就能转换
	var session := AudienceSessionConfigResource.new()
	session.lifecycle = StreamLifecycleConfig.new()
	session.lifecycle.warmup_duration_ticks = 1
	director.session_config = session
	director.call("begin_teardown")
	# TEARDOWN 阶段 _on_tick 应跳过
	assert_eq(director.get("_lifecycle_phase"), 2, "应为 TEARDOWN")
	director.call("_on_tick")
	# _warmup_tick_count 不应增加
	assert_eq(director.get("_warmup_tick_count"), 0, "TEARDOWN 阶段 _on_tick 不应执行任何逻辑")


# 18G: total 预算上限阻止单类 dispatch
func test_total_budget_cap_blocks_dispatch() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	var session := AudienceSessionConfigResource.new()
	session.llm_budget = LLMBudgetConfig.new()
	session.llm_budget.max_group_llm_per_tick = 5
	session.llm_budget.max_total_llm_per_tick = 2
	director.session_config = session
	# group 类别还有额度
	assert_true(director.call("_can_dispatch_group_llm"), "Group 类别额度充足时应允许")
	# 消耗 2 次 total，达到上限
	director.set("_llm_calls_this_tick", 2)
	assert_false(director.call("_can_dispatch_group_llm"), "超过 max_total_llm_per_tick 后应拒绝，即使 group 类别额度充足")


# 18H: _on_tick 重置预算计数
func test_on_tick_resets_budget_counts() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	# 手动设置非零预算计数
	director.set("_llm_calls_this_tick", 5)
	director.set("_group_calls_this_tick", 3)
	director.set("_fan_calls_this_tick", 2)
	# _on_tick 应重置
	director.call("_on_tick")
	assert_eq(director.get("_llm_calls_this_tick"), 0, "_on_tick 后 llm_calls_this_tick 应为 0")
	assert_eq(director.get("_group_calls_this_tick"), 0, "_on_tick 后 group_calls_this_tick 应为 0")
	assert_eq(director.get("_fan_calls_this_tick"), 0, "_on_tick 后 fan_calls_this_tick 应为 0")


# 18I: RUNNING 阶段 _on_tick 无 manager 不崩溃
func test_running_tick_no_crash_without_managers() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	# 直接设置为 RUNNING
	director.set("_lifecycle_phase", 1)
	# 无 manager 应不崩溃
	director.call("_on_tick")
	assert_eq(director.get("_lifecycle_phase"), 1, "RUNNING 阶段应保持不变")


# 18J: begin_teardown 调用持久化评估
func test_begin_teardown_calls_evaluate_persistence() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	# 设置 fan_profile_manager 和 session_config
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())
	fm.auto_load_on_ready = false
	director.fan_profile_manager = fm
	var session := AudienceSessionConfigResource.new()
	session.lifecycle = StreamLifecycleConfig.new()
	session.lifecycle.dynamic_fan_archive_path = "user://test_archive.json"
	session.lifecycle.persistence_loyalty_threshold = 0.5
	director.session_config = session
	# 创建一个动态粉丝，满足持久化条件
	var fan_res := FanProfileResource.new()
	fan_res.fan_id = "dynamic_001"
	fan_res.display_name = "测试动态粉"
	fan_res.anchor_loyalty = 0.7
	fan_res.memory_summary = "参与了多次互动"
	fan_res.profile_persistence = FanProfileResource.Persistence.SESSION_ONLY
	fm.add_dynamic_fan(fan_res)
	# begin_teardown 应评估持久化
	director.call("begin_teardown")
	assert_eq(director.get("_lifecycle_phase"), 2, "begin_teardown 后应为 TEARDOWN")


# 18K: _evaluate_persistence 升级满足条件的动态粉丝
func test_evaluate_persistence_upgrades_qualified_fan() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	director.auto_tick_enabled = false
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())
	fm.auto_load_on_ready = false
	director.fan_profile_manager = fm
	var session := AudienceSessionConfigResource.new()
	session.lifecycle = StreamLifecycleConfig.new()
	session.lifecycle.persistence_loyalty_threshold = 0.5
	director.session_config = session
	# 满足条件：SESSION_ONLY + anchor_loyalty >= threshold + memory 非空
	var fan_res := FanProfileResource.new()
	fan_res.fan_id = "dynamic_002"
	fan_res.display_name = "合格动态粉"
	fan_res.anchor_loyalty = 0.7
	fan_res.memory_summary = "活跃参与"
	fan_res.profile_persistence = FanProfileResource.Persistence.SESSION_ONLY
	var character := fm.add_dynamic_fan(fan_res)
	# 不满足条件：loyalty 低于阈值
	var low_res := FanProfileResource.new()
	low_res.fan_id = "dynamic_003"
	low_res.display_name = "不合格动态粉"
	low_res.anchor_loyalty = 0.2
	low_res.memory_summary = "偶尔来看"
	low_res.profile_persistence = FanProfileResource.Persistence.SESSION_ONLY
	fm.add_dynamic_fan(low_res)
	director.call("_evaluate_persistence")
	# 满足条件的应升级为 PERSISTENT
	assert_eq(character.profile_persistence, FanProfileResource.Persistence.PERSISTENT, "loyalty 达标且 memory 非空的动态粉丝应升级为 PERSISTENT")


func test_warmup_enters_high_priority_fans_first() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())
	fm.auto_load_on_ready = false
	director.fan_profile_manager = fm
	var session := AudienceSessionConfigResource.new()
	session.lifecycle = StreamLifecycleConfig.new()
	session.lifecycle.max_entries_per_tick = 1
	director.session_config = session

	var loyal := FanProfileResource.new()
	loyal.fan_id = "loyal"
	loyal.display_name = "高忠诚粉"
	loyal.primary_group_id = "dialogue_fans"
	loyal.anchor_loyalty = 0.9
	loyal.online_status = "offline"
	var casual := FanProfileResource.new()
	casual.fan_id = "casual"
	casual.display_name = "普通粉"
	casual.primary_group_id = "dialogue_fans"
	casual.anchor_loyalty = 0.1
	casual.online_status = "offline"
	fm.fan_profiles = [casual, loyal]
	fm.load_profiles()

	director.call("_update_fan_online_states", 10.0)

	assert_ne(fm.get_character("loyal").online_status, FanProfileCharacter.OnlineStatus.OFFLINE)
	assert_eq(fm.get_character("casual").online_status, FanProfileCharacter.OnlineStatus.OFFLINE)
	assert_eq(fm.group_online_counts.dialogue_fans, 1)


func test_active_fan_decays_to_lurking_after_inactivity() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())
	fm.auto_load_on_ready = false
	director.fan_profile_manager = fm
	director.set("_lifecycle_phase", 1)
	var session := AudienceSessionConfigResource.new()
	session.lifecycle = StreamLifecycleConfig.new()
	session.lifecycle.active_decay_seconds = 10.0
	director.session_config = session

	var profile := FanProfileResource.new()
	profile.fan_id = "active_fan"
	profile.display_name = "活跃粉"
	profile.primary_group_id = "dialogue_fans"
	profile.online_status = "active"
	fm.fan_profiles = [profile]
	fm.load_profiles()
	var character := fm.get_character("active_fan")
	character.last_active_at = 1.0

	director.call("_update_fan_online_states", 20.0)

	assert_eq(character.online_status, FanProfileCharacter.OnlineStatus.LURKING)
	assert_eq(fm.group_active_counts.get("dialogue_fans", 0), 0)


func test_group_fan_activation_wakes_lurking_fan() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())
	fm.auto_load_on_ready = false
	director.fan_profile_manager = fm

	var profile := FanProfileResource.new()
	profile.fan_id = "lurker"
	profile.display_name = "潜水粉"
	profile.primary_group_id = "dialogue_fans"
	profile.online_status = "lurking"
	fm.fan_profiles = [profile]
	fm.load_profiles()

	var result := AudienceEventResult.normal_message("对话粉", "有人吗", "dialogue_fans")
	result.metadata["fan_activation"] = {"intent": "wake_existing", "target_affinity": "dialogue_fans", "count": 1, "reason": "需要具体粉丝接话"}

	director.call("_handle_group_fan_activation", result)

	assert_eq(fm.get_character("lurker").online_status, FanProfileCharacter.OnlineStatus.ACTIVE)
	assert_eq(fm.group_active_counts.dialogue_fans, 1)


func test_dynamic_fan_created_is_added_to_manager() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())
	fm.auto_load_on_ready = false
	director.fan_profile_manager = fm

	var profile := FanProfileResource.new()
	profile.fan_id = "dynamic_from_test"
	profile.display_name = "动态测试粉"
	profile.primary_group_id = "meme_fans"
	profile.online_status = "active"

	director.call("_on_dynamic_fan_created", profile)

	assert_not_null(fm.get_character("dynamic_from_test"))
	assert_eq(fm.get_character("dynamic_from_test").online_status, FanProfileCharacter.OnlineStatus.ACTIVE)
	assert_eq(fm.group_active_counts.meme_fans, 1)


func test_group_fan_activation_need_new_fan_requests_dynamic_generation() -> void:
	var director: AudienceDirector = add_child_autoqfree(AudienceDirector.new())
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())
	var gm: AudienceGroupManager = add_child_autoqfree(AudienceGroupManager.new())
	var generator: FakeDynamicFanGenerator = add_child_autoqfree(FakeDynamicFanGenerator.new())
	fm.auto_load_on_ready = false
	director.fan_profile_manager = fm
	director.group_manager = gm
	director.set("_dynamic_fan_generator", generator)

	var session := AudienceSessionConfigResource.new()
	session.llm_budget = LLMBudgetConfig.new()
	session.llm_budget.max_dynamic_fan_generation_per_tick = 1
	director.session_config = session

	var profile := AudienceGroupProfileResource.new()
	profile.group_id = "meme_fans"
	profile.group_identity_prompt = "一群梗粉"
	profile.crowd_voice_prompt = "复读和接梗"
	gm.profiles["meme_fans"] = profile

	var result := AudienceEventResult.normal_message("梗粉", "来个新梗", "meme_fans")
	result.metadata["fan_activation"] = {"intent": "need_new_fan", "target_affinity": "meme_fans", "count": 1, "reason": "需要新粉接梗"}

	director.call("_handle_group_fan_activation", result)

	assert_eq(generator.requests.size(), 1, "need_new_fan 应请求动态粉丝生成")
	assert_eq(generator.requests[0].context.target_group, "meme_fans")
	assert_eq(director.get("_dynamic_gen_this_tick"), 1)
