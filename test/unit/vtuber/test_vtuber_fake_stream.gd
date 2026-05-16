extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/vtuber/VtuberCharacter.gd",
	"res://script/vtuber/tools/SpeakTool.gd",
	"res://script/vtuber/resources/VtuberCharacterConfigResource.gd",
]

const VtuberScript := preload("res://script/vtuber/VtuberCharacter.gd")


func _make_vtuber() -> Node:
	var vtuber: Node = autofree(VtuberScript.new())
	vtuber.character_config = VtuberCharacterConfigResource.new()
	return vtuber


func test_self_driven_chunk_does_not_update_subtitle() -> void:
	var vtuber := _make_vtuber()
	watch_signals(vtuber)

	vtuber._on_chunk_received("hello")

	assert_eq(vtuber._displayed_text, "")
	assert_signal_not_emitted(vtuber, "subtitle_changed")


func test_gift_mode_chunk_updates_subtitle() -> void:
	var vtuber := _make_vtuber()
	vtuber._is_gift_sc_mode = true
	watch_signals(vtuber)

	vtuber._on_chunk_received("谢谢")

	assert_eq(vtuber._displayed_text, "谢谢")
	assert_signal_emitted(vtuber, "subtitle_changed")


func test_speak_callback_records_queue_and_full_segments() -> void:
	var vtuber := _make_vtuber()

	vtuber._on_speak_callback("第一段")
	vtuber._on_speak_callback("第二段")

	assert_eq(vtuber._speech_queue, ["第一段", "第二段"])
	assert_eq(vtuber._speech_segments, ["第一段", "第二段"])
	assert_eq(vtuber._build_full_speech_text(), "第一段\n第二段")


func test_complete_with_speak_segments_records_full_text_and_emits_full_presentation() -> void:
	var vtuber := _make_vtuber()
	vtuber.fake_stream_enabled = false
	vtuber._presentation_finished = false
	vtuber._on_speak_callback("第一段")
	vtuber._on_speak_callback("第二段")
	watch_signals(vtuber)

	vtuber._on_complete("", "tool_calls", {})

	assert_signal_emitted_with_parameters(vtuber, "presentation_completed", ["第一段\n第二段"])
	assert_eq(vtuber.history[vtuber.history.size() - 1].content, "第一段\n第二段")
	assert_eq(vtuber._speech_queue.size(), 0)
	assert_eq(vtuber._speech_segments.size(), 0)


func test_speak_prompt_requires_tool_call_without_plain_text_format() -> void:
	var vtuber := _make_vtuber()

	var prompt: String = vtuber._build_speak_prompt_message("继续直播")

	assert_string_contains(prompt, "必须且只能调用 speak 工具")
	assert_string_contains(prompt, "不要输出普通文本")
	assert_false(prompt.contains("speak(\"语段内容\")"))


func test_complete_falls_back_to_full_text_when_speak_missing() -> void:
	var vtuber := _make_vtuber()
	vtuber.fake_stream_enabled = false
	vtuber._presentation_finished = false
	watch_signals(vtuber)

	vtuber._on_complete("直接文本", "stop", {})

	assert_signal_emitted_with_parameters(vtuber, "presentation_completed", ["直接文本"])
	assert_eq(vtuber.history[vtuber.history.size() - 1].content, "直接文本")


func test_error_resets_speech_state() -> void:
	var vtuber := _make_vtuber()
	vtuber._presentation_finished = false
	vtuber._is_gift_sc_mode = true
	vtuber._speech_queue.append("待显示")
	vtuber._speech_segments.append("完整")
	vtuber._displayed_text = "字幕"
	watch_signals(vtuber)

	vtuber._on_error("bad")

	assert_true(vtuber._presentation_finished)
	assert_false(vtuber._is_gift_sc_mode)
	assert_eq(vtuber._speech_queue.size(), 0)
	assert_eq(vtuber._speech_segments.size(), 0)
	assert_eq(vtuber._displayed_text, "")
	assert_signal_emitted(vtuber, "response_error")


func test_vtuber_character_config_resource_applies_prompt_stream_content_and_model() -> void:
	var vtuber := _make_vtuber()
	var config := VtuberCharacterConfigResource.new()
	config.default_system_prompt = "resource prompt"
	config.stream_content = "今天聊布丁"
	config.dialogue_provider = "deepseek"
	config.dialogue_model = "deepseek-v4-flash"
	vtuber.character_config = config

	vtuber._apply_character_config()

	assert_string_contains(vtuber.system_prompt, "resource prompt")
	assert_string_contains(vtuber.system_prompt, "今天聊布丁")
	assert_eq(vtuber.get("current_provider"), "deepseek")
	assert_eq(vtuber.get("current_model"), "deepseek-v4-flash")
