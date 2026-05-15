extends GutTest

const AudienceModelSelectorScript := preload("res://script/audience/AudienceModelSelector.gd")

const COVERED_SCRIPTS: Array[String] = [
	"res://script/audience/AudienceEventHub.gd",
	"res://script/audience/AudienceModelSelector.gd",
	"res://script/audience/events/AudienceEvent.gd",
	"res://script/audience/events/AudienceEventResult.gd",
	"res://script/audience/groups/AudienceGroupCharacter.gd",
	"res://script/audience/groups/AudienceGroupManager.gd",
	"res://script/audience/resources/AudienceGroupProfileResource.gd",
	"res://script/audience/resources/AudienceSessionConfigResource.gd",
	"res://script/audience/resources/RankedViewerProfileResource.gd",
	"res://script/audience/tools/SubmitAudienceGroupReactionTool.gd",
	"res://script/audience/tools/SubmitRankedViewerActionTool.gd",
	"res://script/audience/ranked_viewers/RankedViewerAction.gd",
	"res://script/audience/ranked_viewers/RankedViewerCharacter.gd",
	"res://script/audience/ranked_viewers/RankedViewerManager.gd",
	"res://script/audience/AudienceDirector.gd",
]


class FakeLiveStream:
	extends LiveStream

	var rendered: Array[Dictionary] = []

	func _render_chat_line(_user: String, _text: String, _color: Color) -> void:
		rendered.append({"user": _user, "text": _text})

	func _spawn_danmaku(_text: String, _color: Color) -> void:
		pass

	func _render_sc(_user: String, _text: String, _amount: int) -> void:
		pass

	func _render_gift(_user: String, _gift_id: String) -> void:
		pass

	func _add_affection(_points: int) -> void:
		pass


class FakeRankedViewerManager:
	extends RankedViewerManager

	var submissions: Array[Dictionary] = []

	func submit_to_viewer(viewer_id: String, event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
		submissions.append({
			"viewer_id": viewer_id,
			"event": event,
			"budget_labels": budget_labels,
			"priority": priority,
		})


func test_audience_event_uses_labels_not_raw_formula_values() -> void:
	var event := AudienceEvent.new()
	event.event_type = "live2d_motion_played"
	event.intensity_label = "high"
	event.live2d_appeal_label = "peak"
	event.metadata = {"raw_score": 0.91}
	var llm_context := event.to_llm_context()

	assert_eq(llm_context.event_type, "live2d_motion_played")
	assert_eq(llm_context.intensity_label, "high")
	assert_false(llm_context.has("raw_score"))
	assert_false(llm_context.has("metadata"))


func test_audience_event_result_does_not_set_anchor_trigger_directly() -> void:
	var result := AudienceEventResult.ranked_viewer_message("榜一", "今天辛苦了", "fan_001", 15)
	assert_false(result.metadata.get("anchor_trigger", false))
	assert_false(result.metadata.has("anchor_priority"))
	assert_eq(result.metadata.viewer_role, "ranked_viewer")

	var normal := AudienceEventResult.normal_message("颜值观众", "表情好可爱", "appearance")
	assert_false(normal.metadata.get("anchor_trigger", false))


func test_audience_group_character_emits_tool_result_without_anchor_trigger() -> void:
	var character := AudienceGroupCharacter.new()
	character.system_prompt = "system"
	character._append_history_message(LLMMessage.new("system", "system"))
	character.display_name = "颜值观众"
	character.group_id = "appearance"
	add_child_autoqfree(character)
	watch_signals(character)

	var tool := SubmitAudienceGroupReactionTool.new(character.display_name, character.group_id, Callable(character, "_on_group_tool_result"))
	tool.execute({
		"reaction_type": "chat",
		"mood": "excited",
		"activity": "high",
		"sample_messages": ["这个动作好可爱", "表情也跟上了"],
		"representative_question": "",
		"reason": "Live2D 表现很好",
	})
	character._on_complete("", "tool_calls", {})

	assert_signal_emitted(character, "audience_result_ready")
	var params: Array = get_signal_parameters(character, "audience_result_ready", 0)
	var result: AudienceEventResult = params[0]
	assert_eq(result.result_type, "normal")
	assert_eq(result.text, "这个动作好可爱")
	assert_false(result.metadata.get("anchor_trigger", false))


func test_ranked_viewer_character_updates_memory_from_tool_action_and_emits_intent_only() -> void:
	var character := RankedViewerCharacter.new()
	character.system_prompt = "system"
	character._append_history_message(LLMMessage.new("system", "system"))
	character.viewer_id = "fan_001"
	character.display_name = "单推老哥"
	character.message_priority = 15
	add_child_autoqfree(character)
	watch_signals(character)

	var tool := SubmitRankedViewerActionTool.new(Callable(character, "_on_ranked_viewer_tool_action"))
	tool.execute({
		"action_type": "message",
		"message": "主播辛苦了",
		"gift_id": "",
		"amount_intent": 0,
		"sc_speech_act": "expressive",
		"memory_update": "主播很认真",
		"reason": "支持",
	})
	character._on_complete("", "tool_calls", {})

	assert_signal_emitted(character, "audience_result_ready")
	var params: Array = get_signal_parameters(character, "audience_result_ready", 0)
	var result: AudienceEventResult = params[0]
	assert_eq(result.result_type, "ranked_viewer_message")
	assert_false(result.metadata.get("anchor_trigger", false))
	assert_eq(result.priority, 15)
	assert_eq(character.memory_summary, "主播很认真")


func test_audience_tools_reject_empty_outputs() -> void:
	var group_results: Array[AudienceEventResult] = []
	var group_callback := func(result: AudienceEventResult) -> void:
		group_results.append(result)
	var group_tool := SubmitAudienceGroupReactionTool.new("颜值观众", "appearance", group_callback)
	var group_message := group_tool.execute({
		"reaction_type": "chat",
		"mood": "neutral",
		"activity": "normal",
		"sample_messages": ["只有一条"],
		"representative_question": "",
		"reason": "",
	})
	assert_string_contains(group_message, "sample_messages")
	assert_true(group_results.is_empty())

	var action_results: Array[RankedViewerAction] = []
	var action_callback := func(action: RankedViewerAction) -> void:
		action_results.append(action)
	var ranked_tool := SubmitRankedViewerActionTool.new(action_callback)
	var action_message := ranked_tool.execute({
		"action_type": "message",
		"message": "",
		"gift_id": "",
		"amount_intent": 0,
		"sc_speech_act": "expressive",
		"memory_update": "",
		"reason": "",
	})
	assert_string_contains(action_message, "消息不能为空")
	assert_true(action_results.is_empty())


func test_audience_group_prompt_requires_tool_and_multiple_messages() -> void:
	var character: AudienceGroupCharacter = autofree(AudienceGroupCharacter.new())
	character.persona_prompt = "你代表颜值观众。"
	character.preference_prompt = "你关注动作和表情。"

	var prompt := character._build_system_prompt()

	assert_string_contains(prompt, "submit_audience_group_reaction")
	assert_string_contains(prompt, "2-5 条")
	assert_string_contains(prompt, "禁止输出普通文本")
	assert_string_contains(prompt, "非空短弹幕")


func test_ranked_viewer_prompt_requires_tool_and_none_action() -> void:
	var character: RankedViewerCharacter = autofree(RankedViewerCharacter.new())
	character.persona_prompt = "你是榜上观众。"
	character.speech_style = "短句。"
	character.relationship_to_anchor = "老粉。"
	character.memory_summary = "记得主播感谢过你。"

	var prompt := character._build_system_prompt()

	assert_string_contains(prompt, "submit_ranked_viewer_action")
	assert_string_contains(prompt, "none、message、gift、sc、follow")
	assert_string_contains(prompt, "必须提交 none")
	assert_string_contains(prompt, "禁止输出普通文本")


func test_group_and_ranked_viewer_managers_load_resource_profiles() -> void:
	var group_manager := AudienceGroupManager.new()
	group_manager.group_profiles = [
		load("res://resources/audience/groups/appearance.tres"),
		load("res://resources/audience/groups/dialogue.tres"),
		load("res://resources/audience/groups/gameplay.tres"),
	]
	add_child_autoqfree(group_manager)
	group_manager.load_profiles()
	assert_eq(group_manager.groups.size(), 3)
	assert_true(group_manager.groups.has("appearance"))
	assert_eq(group_manager.get_child_count(), 3)
	assert_eq(group_manager.get_group("appearance").name, "颜值观众")
	assert_false(str(group_manager.get_group("appearance").get("current_model")).is_empty())

	var ranked_manager := RankedViewerManager.new()
	ranked_manager.ranked_viewer_profiles = [load("res://resources/audience/ranked_viewers/fan_001.tres")]
	add_child_autoqfree(ranked_manager)
	ranked_manager.load_profiles()
	assert_eq(ranked_manager.viewers.size(), 1)
	assert_true(ranked_manager.viewers.has("fan_001"))
	assert_eq(ranked_manager.get_child_count(), 1)
	assert_eq(ranked_manager.get_viewer("fan_001").name, "单推老哥")
	assert_false(str(ranked_manager.get_viewer("fan_001").get("current_model")).is_empty())


func test_audience_model_selector_reuses_existing_performance_levels() -> void:
	var low_selection: Dictionary = AudienceModelSelectorScript.select_model_by_performance(1)
	var high_selection: Dictionary = AudienceModelSelectorScript.select_model_by_performance(4)

	assert_false(low_selection.is_empty())
	assert_false(high_selection.is_empty())
	assert_true(int(low_selection.performance_level) >= 1)
	assert_true(int(high_selection.performance_level) >= 4)
	assert_true(int(low_selection.performance_level) <= int(high_selection.performance_level))


func test_audience_director_forwards_results_and_tracks_anchor_context() -> void:
	var director := AudienceDirector.new()
	add_child_autoqfree(director)
	watch_signals(director)

	var result := AudienceEventResult.ranked_viewer_message("单推老哥", "主播辛苦了", "fan_001", 15)
	director.publish_result(result)

	assert_signal_emitted_with_parameters(director, "audience_event_ready", [
		"单推老哥",
		"主播辛苦了",
		{"type": "core_viewer", "viewer_id": "fan_001", "viewer_role": "ranked_viewer", "anchor_trigger": true, "anchor_priority": 15, "anchor_reason": "ranked_viewer_message"},
	])
	assert_eq(director.active_anchor_context.viewer_id, "fan_001")


func test_audience_director_auto_tick_starts_timer_when_enabled() -> void:
	var director := AudienceDirector.new()
	director.auto_tick_enabled = true
	director.initial_tick_delay_seconds = 0.2
	add_child_autoqfree(director)

	assert_not_null(director._tick_timer)
	assert_false(director._tick_timer.is_stopped())
	assert_between(director._tick_timer.time_left, 0.0, 0.2)


func test_audience_director_queues_group_sample_messages_as_atmosphere() -> void:
	var director := AudienceDirector.new()
	add_child_autoqfree(director)
	watch_signals(director)

	var result := AudienceEventResult.normal_message("颜值观众", "第一条", "appearance")
	result.metadata["sample_messages"] = ["第一条", "第二条", "第三条"]
	director.publish_result(result)

	assert_signal_emit_count(director, "audience_event_ready", 1)
	var first_params: Array = get_signal_parameters(director, "audience_event_ready", 0)
	assert_eq(first_params[1], "第一条")
	assert_eq(first_params[2].type, "normal")
	assert_false(first_params[2].anchor_trigger)
	assert_true(first_params[2].atmosphere)
	assert_eq(director._atmosphere_queue.size(), 2)

	director._publish_next_atmosphere_message()
	director._publish_next_atmosphere_message()

	assert_signal_emit_count(director, "audience_event_ready", 3)
	var third_params: Array = get_signal_parameters(director, "audience_event_ready", 2)
	assert_eq(third_params[1], "第三条")
	assert_false(third_params[2].anchor_trigger)


func test_audience_group_tool_failure_enters_short_backoff_without_locking() -> void:
	var character := AudienceGroupCharacter.new()
	character.system_prompt = "system"
	character._append_history_message(LLMMessage.new("system", "system"))
	character.tool_failure_backoff_seconds = 0.1
	add_child_autoqfree(character)
	watch_signals(character)

	character._on_complete("我只是普通文本", "stop", {})

	assert_eq(character.tool_failure_count, 1)
	assert_gt(character._tool_failure_backoff_until_msec, Time.get_ticks_msec())
	assert_null(character._pending_tool_result)
	assert_signal_emit_count(character, "audience_result_ready", 0)

	character._tool_failure_backoff_until_msec = 0
	character._on_group_tool_result(AudienceEventResult.normal_message("颜值观众", "恢复发言", "appearance"))
	character._on_complete("", "tool_calls", {})

	assert_eq(character.tool_failure_count, 0)
	assert_signal_emitted(character, "audience_result_ready")


func test_audience_director_clamps_ranked_viewer_sc_before_publish() -> void:
	var director := AudienceDirector.new()
	var ranked_manager := RankedViewerManager.new()
	var viewer := RankedViewerCharacter.new()
	viewer.viewer_id = "fan_001"
	viewer.wallet.income_level = "low"
	viewer.wallet.session_budget = 100
	viewer.wallet.monthly_spend_limit = 100
	viewer.wallet.disposable_budget = 80
	viewer.wallet.max_single_sc = 50
	ranked_manager.viewers["fan_001"] = viewer
	ranked_manager.add_child(viewer)
	director.add_child(ranked_manager)
	ranked_manager.name = "榜上观众管理器"
	add_child_autoqfree(director)
	director._ready()
	watch_signals(director)

	var result := AudienceEventResult.ranked_viewer_message("单推老哥", "主播辛苦了", "fan_001", 15)
	result.result_type = "sc"
	result.metadata["amount_intent"] = 1000
	director.publish_result(result)

	assert_signal_emitted_with_parameters(director, "audience_event_ready", [
		"单推老哥",
		"主播辛苦了",
		{"type": "sc", "viewer_id": "fan_001", "viewer_role": "ranked_viewer", "amount": 50, "anchor_trigger": true, "anchor_priority": 15, "anchor_reason": "ranked_viewer_sc"},
	])
	assert_eq(viewer.wallet.spent_this_session, 50)


func test_audience_director_receive_anchor_reply_builds_event() -> void:
	var director: AudienceDirector = autofree(AudienceDirector.new())
	director.active_anchor_context = {"viewer_id": "fan_001", "audience_group": "", "viewer_role": "ranked_viewer"}

	var event := director.receive_anchor_reply("谢谢你一直支持我")

	assert_eq(event.event_type, "anchor_reply_completed")
	assert_eq(event.source, "anchor")
	assert_eq(event.content_text, "谢谢你一直支持我")
	assert_eq(event.metadata.viewer_id, "fan_001")


func test_audience_director_routes_anchor_reply_back_to_ranked_viewer() -> void:
	var director := AudienceDirector.new()
	var ranked_manager := FakeRankedViewerManager.new()
	var viewer := RankedViewerCharacter.new()
	viewer.viewer_id = "fan_001"
	ranked_manager.viewers["fan_001"] = viewer
	ranked_manager.add_child(viewer)
	ranked_manager.name = "榜上观众管理器"
	director.add_child(ranked_manager)
	add_child_autoqfree(director)
	director.active_anchor_context = {"viewer_id": "fan_001", "viewer_role": "ranked_viewer"}

	var event := director.receive_anchor_reply("谢谢你一直支持我")

	assert_eq(ranked_manager.submissions.size(), 1)
	assert_eq(ranked_manager.submissions[0].viewer_id, "fan_001")
	assert_eq(ranked_manager.submissions[0].event, event)


func test_audience_director_connects_manager_result_signals() -> void:
	var director := AudienceDirector.new()
	var group_manager := AudienceGroupManager.new()
	group_manager.name = "观众群体管理器"
	director.add_child(group_manager)
	add_child_autoqfree(director)
	director._ready()
	watch_signals(director)

	var result := AudienceEventResult.normal_message("颜值观众", "表情好可爱", "appearance")
	group_manager.audience_result_ready.emit(result)

	assert_signal_emitted_with_parameters(director, "audience_event_ready", [
		"颜值观众",
		"表情好可爱",
		{"type": "normal", "audience_group": "appearance"},
	])


func test_audience_director_uses_group_formula_gate_before_llm_dispatch() -> void:
	var director := AudienceDirector.new()
	var group_manager := AudienceGroupManager.new()
	var character := AudienceGroupCharacter.new()
	character.group_id = "appearance"
	group_manager.groups["appearance"] = character
	group_manager.add_child(character)
	director.add_child(group_manager)
	group_manager.name = "观众群体管理器"
	add_child_autoqfree(director)
	director._ready()

	var profile := AudienceGroupProfileResource.new()
	profile.group_trigger_threshold = 0.9
	var event := AudienceEvent.new()
	var before_history_size := character.history.size()
	director.dispatch_group_event("appearance", event, profile, 0.2)

	assert_eq(character.history.size(), before_history_size)


func test_audience_event_hub_forwards_director_events_and_anchor_reply() -> void:
	var hub := AudienceEventHub.new()
	var director := AudienceDirector.new()
	hub.add_child(director)
	add_child_autoqfree(hub)
	watch_signals(hub)

	director.audience_event_ready.emit("榜一", "主播辛苦了", {"type": "core_viewer", "anchor_trigger": true, "anchor_priority": 15})
	hub.notify_anchor_reply("谢谢你")

	assert_signal_emitted_with_parameters(hub, "audience_event_received", [
		"榜一",
		"主播辛苦了",
		{"type": "core_viewer", "anchor_trigger": true, "anchor_priority": 15},
	])


func test_livestream_renders_audience_events_without_anchor_logic() -> void:
	var stream: FakeLiveStream = autofree(FakeLiveStream.new())
	stream._on_audience_event_received("群体", "普通弹幕", {"type": "normal"})
	stream._on_audience_event_received("榜一", "主播辛苦了", {"type": "core_viewer", "anchor_trigger": true, "anchor_priority": 15})
	stream._on_audience_event_received("榜二", "醒目留言", {"type": "sc", "amount": 50, "anchor_trigger": true, "anchor_priority": 20})
	stream._on_audience_event_received("榜三", "关注啦", {"type": "follow", "anchor_trigger": false, "anchor_priority": 12})

	assert_eq(stream.rendered.size(), 4)
	assert_eq(stream.rendered[0].user, "群体")
	assert_eq(stream.rendered[1].user, "榜一")
	assert_eq(stream.rendered[2].user, "榜二")
	assert_eq(stream.rendered[3].user, "榜三")
