extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/livestream/LiveStream.gd",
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


func test_livestream_queue_is_serial() -> void:
	var live: LiveStream = autofree(LiveStream.new())
	var fake: FakeVtuber = autofree(FakeVtuber.new())
	live.vtuber = fake
	live.subtitle_area = autofree(Label.new())

	live._enqueue_llm("A", "one", 1)
	live._enqueue_llm("B", "two", 10)

	assert_eq(fake.submitted.size(), 1)
	assert_string_contains(fake.submitted[0], "A: one")
	assert_eq(live._message_queue.size(), 1)

	live._on_vtuber_presentation_completed("reply")

	assert_eq(fake.submitted.size(), 2)
	assert_string_contains(fake.submitted[1], "B: two")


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
