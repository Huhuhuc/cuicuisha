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
	"res://script/audience/ranked_viewers/RankedViewerCharacter.gd",
	"res://script/audience/ranked_viewers/RankedViewerManager.gd",
	"res://script/audience/AudienceDirector.gd",
]


class FakeLiveStream:
	extends LiveStream

	var enqueued: Array[Dictionary] = []

	func _enqueue_llm(user: String, text: String, priority: int) -> void:
		enqueued.append({"user": user, "text": text, "priority": priority})

	func _render_chat_line(_user: String, _text: String, _color: Color) -> void:
		pass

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


func test_audience_group_character_parses_json_response_without_anchor_trigger() -> void:
	var character := AudienceGroupCharacter.new()
	character.system_prompt = "system"
	character._append_history_message(LLMMessage.new("system", "system"))
	character.display_name = "颜值观众"
	character.group_id = "appearance"
	add_child_autoqfree(character)
	watch_signals(character)

	character._on_complete('{"reaction_type":"chat","mood":"excited","activity":"high","sample_messages":["这个动作好可爱"],"representative_question":"","reason":"Live2D 表现很好"}', "stop", {})

	assert_signal_emitted(character, "audience_result_ready")
	var params: Array = get_signal_parameters(character, "audience_result_ready", 0)
	var result: AudienceEventResult = params[0]
	assert_eq(result.result_type, "normal")
	assert_eq(result.text, "这个动作好可爱")
	assert_false(result.metadata.get("anchor_trigger", false))


func test_ranked_viewer_character_updates_memory_and_emits_intent_only() -> void:
	var character := RankedViewerCharacter.new()
	character.system_prompt = "system"
	character._append_history_message(LLMMessage.new("system", "system"))
	character.viewer_id = "fan_001"
	character.display_name = "单推老哥"
	character.message_priority = 15
	add_child_autoqfree(character)
	watch_signals(character)

	character._on_complete('{"action_type":"message","message":"主播辛苦了","gift_id":"","amount_intent":0,"sc_speech_act":"expressive","memory_update":"主播很认真","reason":"支持"}', "stop", {})

	assert_signal_emitted(character, "audience_result_ready")
	var params: Array = get_signal_parameters(character, "audience_result_ready", 0)
	var result: AudienceEventResult = params[0]
	assert_eq(result.result_type, "ranked_viewer_message")
	assert_false(result.metadata.get("anchor_trigger", false))
	assert_eq(result.priority, 15)
	assert_eq(character.memory_summary, "主播很认真")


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


func test_livestream_only_enqueues_audience_events_with_anchor_trigger() -> void:
	var stream: FakeLiveStream = autofree(FakeLiveStream.new())
	stream._on_audience_event_received("群体", "普通弹幕", {"type": "normal"})
	stream._on_audience_event_received("榜一", "主播辛苦了", {"type": "core_viewer", "anchor_trigger": true, "anchor_priority": 15})
	stream._on_audience_event_received("榜二", "醒目留言", {"type": "sc", "amount": 50, "anchor_trigger": true, "anchor_priority": 20})
	stream._on_audience_event_received("榜三", "关注啦", {"type": "follow", "anchor_trigger": false, "anchor_priority": 12})

	assert_eq(stream.enqueued.size(), 2)
	assert_eq(stream.enqueued[0].user, "榜一")
	assert_eq(stream.enqueued[0].priority, 15)
	assert_eq(stream.enqueued[1].user, "榜二")
	assert_eq(stream.enqueued[1].priority, 20)
