extends GutTest

const GROUP_CHARACTER_PATH := "res://script/audience/groups/AudienceGroupCharacter.gd"
const GROUP_PROFILE_PATH := "res://script/audience/resources/AudienceGroupProfileResource.gd"

const COVERED_SCRIPTS: Array[String] = [
	GROUP_CHARACTER_PATH,
]


func test_build_system_prompt_uses_group_identity_and_crowd_voice() -> void:
	var script: Script = load(GROUP_CHARACTER_PATH)
	assert_not_null(script, "AudienceGroupCharacter 脚本应可加载")
	if script == null:
		return

	var character: Node = add_child_autoqfree(script.new())
	character.set("group_identity_prompt", "新群体身份")
	character.set("crowd_voice_prompt", "新群体声音")
	character.set("display_name", "测试群体")

	var prompt: String = character.call("_build_system_prompt")
	assert_string_contains(prompt, "新群体身份", "应包含 group_identity_prompt")
	assert_string_contains(prompt, "新群体声音", "应包含 crowd_voice_prompt")


func test_build_system_prompt_has_no_legacy_fallback_fields() -> void:
	var script: Script = load(GROUP_CHARACTER_PATH)
	assert_not_null(script, "AudienceGroupCharacter 脚本应可加载")
	if script == null:
		return

	var character: Node = add_child_autoqfree(script.new())
	character.set("group_identity_prompt", "")
	character.set("crowd_voice_prompt", "")
	character.set("display_name", "测试群体")

	var prompt: String = character.call("_build_system_prompt")
	assert_false("旧人设fallback" in prompt)
	assert_false("旧偏好fallback" in prompt)


# Task 14: group_identity_prompt 和 crowd_voice_prompt 应能从外部设置
func test_group_character_has_group_identity_and_crowd_voice_exports() -> void:
	var script: Script = load(GROUP_CHARACTER_PATH)
	assert_not_null(script, "AudienceGroupCharacter 脚本应可加载")
	if script == null:
		return

	var character: Node = add_child_autoqfree(script.new())
	assert_has_method(character, "_build_system_prompt")

	character.set("group_identity_prompt", "测试身份")
	character.set("crowd_voice_prompt", "测试声音")
	assert_eq(character.get("group_identity_prompt"), "测试身份")
	assert_eq(character.get("crowd_voice_prompt"), "测试声音")
