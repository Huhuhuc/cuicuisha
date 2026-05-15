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

	var submitted: Array[String] = []

	func submit_chat_message(content: String, _priority: int = 0) -> void:
		submitted.append(content)


class FakeAudienceEvents:
	extends AudienceEventHub

	var replies: Array[String] = []

	func notify_anchor_reply(full_text: String) -> void:
		replies.append(full_text)


func test_anchor_runtime_queue_is_serial() -> void:
	var runtime: AnchorRuntime = autofree(AnchorRuntime.new())
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	runtime.anchor_character = fake
	runtime._connect_anchor_character_signals()

	runtime.enqueue_anchor_message("A", "one", 1)
	runtime.enqueue_anchor_message("B", "two", 10)

	assert_eq(fake.submitted.size(), 1)
	assert_string_contains(fake.submitted[0], "A: one")
	assert_eq(runtime._message_queue.size(), 1)

	fake.presentation_completed.emit("reply")

	assert_eq(fake.submitted.size(), 2)
	assert_string_contains(fake.submitted[1], "B: two")


func test_anchor_runtime_notifies_audience_when_reply_completes() -> void:
	var runtime: AnchorRuntime = autofree(AnchorRuntime.new())
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	var audience: FakeAudienceEvents = autofree(FakeAudienceEvents.new())
	runtime.anchor_character = fake
	runtime.audience_events = audience
	runtime._connect_anchor_character_signals()
	watch_signals(runtime)

	runtime.enqueue_anchor_message("A", "one", 1)
	fake.presentation_completed.emit("谢谢")

	assert_signal_emitted(runtime, "anchor_reply_completed")
	assert_eq(audience.replies, ["谢谢"])


func test_anchor_runtime_error_unlocks_queue_and_reports_subtitle_error() -> void:
	var runtime: AnchorRuntime = autofree(AnchorRuntime.new())
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	runtime.anchor_character = fake
	runtime._connect_anchor_character_signals()
	watch_signals(runtime)

	runtime.enqueue_anchor_message("A", "one", 1)
	runtime.enqueue_anchor_message("B", "two", 10)
	fake.response_error.emit("bad")

	assert_signal_emitted(runtime, "subtitle_error")
	assert_eq(fake.submitted.size(), 2)
	assert_string_contains(fake.submitted[1], "B: two")


func test_anchor_runtime_handles_audience_event_triggers() -> void:
	var runtime: AnchorRuntime = autofree(AnchorRuntime.new())
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	runtime.anchor_character = fake
	runtime._connect_anchor_character_signals()

	runtime.handle_audience_event("普通观众", "路过", {"type": "normal"})
	runtime.handle_audience_event("我", "你好", {"type": "player", "priority": 30})
	runtime.handle_audience_event("榜一", "辛苦了", {"type": "core_viewer", "anchor_trigger": true, "anchor_priority": 15})

	assert_eq(fake.submitted.size(), 1)
	assert_string_contains(fake.submitted[0], "我: 你好")
	assert_eq(runtime._message_queue.size(), 1)
	assert_eq(runtime._message_queue[0].user, "榜一")


func test_control_context_does_not_duplicate_current_assistant() -> void:
	var recent: Array = [
		LLMMessage.new("user", "old question"),
		LLMMessage.new("assistant", "old answer")
	]
	var context := Live2DController.build_control_context_text("current answer", "prompt", recent)

	assert_string_contains(context, "用户: old question")
	assert_string_contains(context, "角色: old answer")
	assert_eq(context.count("current answer"), 1)
	assert_string_contains(context, "```")
