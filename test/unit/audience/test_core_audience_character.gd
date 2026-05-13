extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/audience/CoreAudienceCharacter.gd",
]


func _make_character() -> CoreAudienceCharacter:
	var character := CoreAudienceCharacter.new()
	character.system_prompt = "system"
	character._append_history_message(LLMMessage.new("system", "system"))
	return character


func test_sanitize_viewer_text_trims_quotes_and_newlines() -> void:
	var character: CoreAudienceCharacter = autofree(_make_character())

	assert_eq(character._sanitize_viewer_text("  \"hello\nworld\"  "), "hello world")
	assert_eq(character._sanitize_viewer_text("  plain text  "), "plain text")


func test_on_complete_emits_sanitized_barrage_and_waits_for_anchor() -> void:
	var character: CoreAudienceCharacter = autofree(_make_character())
	character.display_name = "核心观众A"
	character.message_priority = 12
	watch_signals(character)

	character._on_complete("  \"自然弹幕\"  ", "stop", {"completion_tokens": 2, "prompt_tokens": 10})

	assert_eq(character._state, CoreAudienceCharacter.AudienceState.WAITING_ANCHOR)
	assert_signal_emitted_with_parameters(character, "barrage_received", [
		"核心观众A",
		"自然弹幕",
		{"type": "core_viewer", "priority": 12},
	])


func test_on_empty_complete_enters_error_backoff() -> void:
	var character: CoreAudienceCharacter = autofree(_make_character())

	character._on_complete("   ", "stop", {})

	assert_eq(character._state, CoreAudienceCharacter.AudienceState.ERROR_BACKOFF)


func test_trim_runtime_memory_preserves_system_and_latest_rounds() -> void:
	var character: CoreAudienceCharacter = autofree(_make_character())
	character.max_memory_rounds = 1
	character._append_history_message(LLMMessage.new("user", "old question"))
	character._append_history_message(LLMMessage.new("assistant", "old answer"))
	character._append_history_message(LLMMessage.new("user", "new question"))
	character._append_history_message(LLMMessage.new("assistant", "new answer"))

	character._trim_runtime_memory()

	assert_eq(character.history.size(), 3)
	assert_eq(character.history[0].role, "system")
	assert_eq(character.history[1].content, "new question")
	assert_eq(character.history[2].content, "new answer")
	assert_eq(character.history.size(), character.history_str.size())


func test_load_config_reads_core_audience_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("core_viewer", "display_name", "观众甲")
	config.set_value("core_viewer", "provider", "local")
	config.set_value("core_viewer", "model", "chat")
	config.set_value("core_viewer", "min_cooldown", 1.5)
	config.set_value("core_viewer", "max_cooldown", 2.5)
	config.set_value("core_viewer", "max_memory_rounds", 3)
	config.set_value("core_viewer", "priority", 15)
	config.set_value("prompt", "system_prompt", "只输出一条弹幕")
	config.set_value("seed", "initial_message", "开场")
	config.set_value("seed", "reply_prefix", "主播回复：")
	var path := "user://core_audience_test.cfg"
	assert_eq(config.save(path), OK)
	var character: CoreAudienceCharacter = autofree(_make_character())
	character.config_path = path

	character._load_config()

	assert_eq(character.display_name, "观众甲")
	assert_eq(character._provider, "local")
	assert_eq(character._model, "chat")
	assert_eq(character.min_cooldown, 1.5)
	assert_eq(character.max_cooldown, 2.5)
	assert_eq(character.max_memory_rounds, 3)
	assert_eq(character.message_priority, 15)
	assert_eq(character.system_prompt, "只输出一条弹幕")
