extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/livestream/LiveStream.gd",
	"res://script/livestream/AnchorRuntime.gd",
	"res://script/vtuber/Live2DController.gd",
	"res://script/vtuber/resources/VtuberCharacterConfigResource.gd",
]


class FakeVtuber:
	extends Node

	signal presentation_completed(full_text: String)
	signal response_error(msg: String)

	var submitted: Array[Dictionary] = []

	func submit_chat_message(content: String, priority: int = 0) -> void:
		submitted.append({
			"type": "chat",
			"content": content,
			"priority": priority,
		})

	func submit_gift_sc_response(event: Dictionary) -> void:
		submitted.append({
			"type": "gift_sc",
			"event": event,
		})


class FakeAudienceEvents:
	extends AudienceEventHub

	var replies: Array[String] = []

	func notify_anchor_reply(full_text: String) -> void:
		replies.append(full_text)


func _make_runtime(fake: FakeVtuber = null, audience: FakeAudienceEvents = null) -> AnchorRuntime:
	var runtime: AnchorRuntime = autofree(AnchorRuntime.new())
	if fake == null:
		fake = autofree(FakeVtuber.new())
	runtime.anchor_character = fake
	runtime.audience_events = audience
	runtime._connect_anchor_character_signals()
	return runtime


func test_livestream_audience_transcript_formats_speaker_lines() -> void:
	var stream: LiveStream = autofree(LiveStream.new())

	assert_eq(stream._format_audience_transcript_line("小明", "这个布丁听起来好吃", {"type": "normal"}), "小明: 这个布丁听起来好吃")
	assert_eq(stream._format_audience_transcript_line("小明", "主播加油", {"type": "sc", "amount": 50}), "小明: [SC 50] 主播加油")
	assert_eq(stream._format_audience_transcript_line("小明", "", {"type": "gift", "gift_id": "rocket", "amount": 2}), "小明: 送出 rocket x2")
	assert_eq(stream._format_audience_transcript_line("小明", "", {"type": "follow"}), "小明: 关注了直播间")
	assert_eq(stream._format_audience_transcript_line("小明", "第一句\n第二句", {"type": "normal"}), "小明: 第一句\n小明: 第二句")


func test_anchor_runtime_transcript_formats_complete_anchor_text() -> void:
	var runtime := _make_runtime()

	assert_eq(runtime._format_anchor_transcript_line("第一段\n第二段"), "主播: 第一段\n主播: 第二段")
	assert_eq(runtime._format_anchor_transcript_line("  "), "")


func test_anchor_runtime_system_messages_queue_while_busy() -> void:
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	var runtime := _make_runtime(fake)

	runtime.enqueue_anchor_message("A", "one", 1)
	runtime.enqueue_anchor_message("B", "two", 10)

	assert_eq(fake.submitted.size(), 1)
	assert_string_contains(fake.submitted[0].content, "A: one")
	assert_eq(runtime._system_message_queue.size(), 1)

	fake.presentation_completed.emit("reply")

	assert_eq(fake.submitted.size(), 2)
	assert_string_contains(fake.submitted[1].content, "B: two")


func test_anchor_runtime_self_driven_cycle_starts_without_audience() -> void:
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	var runtime := _make_runtime(fake)

	runtime._send_self_driven_cycle()

	assert_eq(fake.submitted.size(), 1)
	assert_eq(runtime._current_turn_mode, "self_driven")
	assert_string_contains(fake.submitted[0].content, "没有新的弹幕")


func test_self_driven_reply_does_not_notify_audience_without_context() -> void:
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	var audience: FakeAudienceEvents = autofree(FakeAudienceEvents.new())
	var runtime := _make_runtime(fake, audience)

	runtime._send_self_driven_cycle()
	fake.presentation_completed.emit("纯自驱")

	assert_eq(audience.replies, [])
	assert_eq(fake.submitted.size(), 2)


func test_buffer_audience_event_splits_chat_and_gift() -> void:
	var runtime := _make_runtime()

	runtime.buffer_audience_event("路人", "普通弹幕", {"type": "normal"})
	runtime.buffer_audience_event("榜一", "", {"type": "gift", "gift_id": "heart"})

	assert_eq(runtime._audience_buffer.size(), 1)
	assert_eq(runtime._gift_sc_queue.size(), 1)
	assert_eq(runtime._audience_buffer[0].user, "路人")
	assert_eq(runtime._gift_sc_queue[0].metadata.gift_id, "heart")


func test_threshold_response_round_notifies_when_context_exists() -> void:
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	var audience: FakeAudienceEvents = autofree(FakeAudienceEvents.new())
	var runtime := _make_runtime(fake, audience)
	var config := AudienceSessionConfigResource.new()
	config.audience_buffer_weight_threshold = 2.0
	runtime._session_config = config

	runtime.buffer_audience_event("榜一", "第一条", {"type": "fan_profile_intent", "action_type": "message", "fan_id": "fan_001", "is_core_fan": true})
	runtime._send_self_driven_cycle()

	assert_eq(runtime._current_turn_mode, "audience_response")
	assert_string_contains(fake.submitted[0].content, "请回应上述观众消息")

	fake.presentation_completed.emit("回应榜一")

	assert_eq(audience.replies, ["回应榜一"])
	assert_eq(runtime._audience_buffer.size(), 0)


func test_weighted_buffer_ignores_normal_count_when_weight_threshold_enabled() -> void:
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	var runtime := _make_runtime(fake)
	var config := AudienceSessionConfigResource.new()
	config.audience_buffer_weight_threshold = 5.0
	runtime._session_config = config

	runtime.buffer_audience_event("路人", "普通弹幕", {"type": "normal"})
	runtime._send_self_driven_cycle()

	assert_eq(runtime._current_turn_mode, "self_driven")
	assert_string_contains(fake.submitted[0].content, "你可以自然地回应")


func test_gift_sc_response_uses_independent_request_and_notifies_with_context() -> void:
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	var audience: FakeAudienceEvents = autofree(FakeAudienceEvents.new())
	var runtime := _make_runtime(fake, audience)

	runtime.buffer_audience_event("榜一", "谢谢", {"type": "sc", "fan_id": "fan_001", "amount": 50})
	runtime._send_gift_sc_response()

	assert_eq(fake.submitted.size(), 1)
	assert_eq(fake.submitted[0].type, "gift_sc")
	assert_eq(runtime._current_turn_mode, "gift_sc_response")

	fake.presentation_completed.emit("谢谢榜一的 SC")

	assert_eq(audience.replies, ["谢谢榜一的 SC"])


func test_error_threshold_pauses_without_fast_retry() -> void:
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	var runtime := _make_runtime(fake)
	runtime.max_consecutive_errors = 1
	watch_signals(runtime)

	runtime.enqueue_anchor_message("A", "one", 1)
	fake.response_error.emit("bad")

	assert_signal_emitted(runtime, "subtitle_error")
	assert_eq(runtime._consecutive_error_count, 1)
	assert_eq(fake.submitted.size(), 1)
	assert_false(runtime._anchor_busy)


func test_control_context_does_not_duplicate_current_assistant() -> void:
	var recent: Array = [
		LLMMessage.new("user", "old question"),
		LLMMessage.new("assistant", "old answer"),
	]
	var context := Live2DController.build_control_context_text("current answer", "prompt", recent)

	assert_string_contains(context, "用户: old question")
	assert_string_contains(context, "角色: old answer")
	assert_eq(context.count("current answer"), 1)
	assert_string_contains(context, "```")
