extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/vtuber/VtuberCharacter.gd",
	"res://script/vtuber/resources/VtuberCharacterConfigResource.gd",
]

const VtuberScript := preload("res://script/vtuber/VtuberCharacter.gd")


func _make_vtuber() -> Node:
	var vtuber: Node = VtuberScript.new()
	vtuber.character_config = VtuberCharacterConfigResource.new()
	add_child_autoqfree(vtuber)
	return vtuber


func test_dialogue_chunk_only_buffers_text() -> void:
	var vtuber := _make_vtuber()
	watch_signals(vtuber)

	vtuber._on_chunk_received("hello")

	assert_eq(vtuber._response_buffer, "hello")
	assert_signal_not_emitted(vtuber, "subtitle_changed")


func test_expression_started_runs_fake_stream() -> void:
	var vtuber := _make_vtuber()
	vtuber.fake_stream_chars_per_second = 80.0
	vtuber.fake_stream_punctuation_pause = 0.0
	vtuber._final_response_text = "abc"
	vtuber._control_finished = true
	vtuber._presentation_finished = false
	watch_signals(vtuber)

	vtuber._on_expression_started("exp_07")
	await wait_seconds(0.2)

	assert_signal_emitted(vtuber.presentation_completed)
	assert_signal_emitted_with_parameters(vtuber, "presentation_completed", ["abc"])
	assert_signal_emitted(vtuber, "subtitle_changed")


func test_control_complete_falls_back_when_no_expression_started() -> void:
	var vtuber := _make_vtuber()
	vtuber.fake_stream_enabled = false
	vtuber._final_response_text = "fallback"
	vtuber._presentation_finished = false
	watch_signals(vtuber)

	vtuber._on_control_complete("")

	assert_signal_emitted(vtuber, "subtitle_changed")
	assert_signal_emitted(vtuber.presentation_completed)
	assert_signal_emitted_with_parameters(vtuber, "presentation_completed", ["fallback"])


func test_non_stream_full_text_can_be_presented() -> void:
	var vtuber := _make_vtuber()
	vtuber.fake_stream_enabled = false

	vtuber._response_buffer = ""
	vtuber._final_response_text = "full text"
	vtuber._control_finished = true
	vtuber._start_fake_stream_if_needed()

	assert_eq(vtuber._displayed_text, "full text")


func test_vtuber_can_present_without_label() -> void:
	var vtuber := _make_vtuber()
	vtuber.fake_stream_enabled = false
	vtuber._final_response_text = "signal only"
	vtuber._presentation_finished = false
	watch_signals(vtuber)

	vtuber._on_control_complete("")

	assert_signal_emitted(vtuber, "subtitle_changed")
	assert_signal_emitted(vtuber.presentation_completed)


func test_vtuber_character_config_resource_applies_prompt_and_model() -> void:
	var vtuber := _make_vtuber()
	var config := VtuberCharacterConfigResource.new()
	config.default_system_prompt = "resource prompt"
	config.dialogue_provider = "deepseek"
	config.dialogue_model = "deepseek-v4-flash"
	vtuber.character_config = config

	vtuber._apply_character_config()

	assert_eq(vtuber.system_prompt, "resource prompt")
	assert_eq(vtuber.get("current_provider"), "deepseek")
	assert_eq(vtuber.get("current_model"), "deepseek-v4-flash")
