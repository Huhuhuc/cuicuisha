extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/LLM/llm_message.gd",
	"res://script/vtuber/BaseCharacterLLM.gd",
]


class TestCharacter:
	extends BaseAICharacter


func test_history_and_history_str_stay_in_sync() -> void:
	var character: TestCharacter = autofree(TestCharacter.new())
	character._append_history_message(LLMMessage.new("system", "sys"))
	character._append_history_message(LLMMessage.new("user", "hello"))
	character._append_history_message(LLMMessage.new("assistant", "world", 3))

	assert_eq(character.history.size(), 3)
	assert_eq(character.history_str.size(), 3)
	assert_string_contains(character.history_str[1], "[user] hello")
	assert_string_contains(character.history_str[2], "[assistant] world")


func test_error_rolls_back_pending_user_message() -> void:
	var character: TestCharacter = autofree(TestCharacter.new())
	character._append_history_message(LLMMessage.new("system", "sys"))
	character._pending_user_message_index = character.history.size()
	character._append_history_message(LLMMessage.new("user", "pending"))

	character._on_error("boom")

	assert_eq(character.history.size(), 1)
	assert_eq(character.history[0].role, "system")
	assert_eq(character.history_str.size(), 1)


func test_compress_keeps_system_and_removes_complete_old_round() -> void:
	var character: TestCharacter = autofree(TestCharacter.new())
	character.max_context_length = 40
	character._append_history_message(LLMMessage.new("system", "sys"))
	character._append_history_message(LLMMessage.new("user", "old user message that is long"))
	character._append_history_message(LLMMessage.new("assistant", "old assistant message that is long"))
	character._append_history_message(LLMMessage.new("user", "new"))

	character.compress_history()

	assert_eq(character.history[0].role, "system")
	assert_eq(character.history.size(), character.history_str.size())
	assert_eq(character.history[-1].content, "new")
