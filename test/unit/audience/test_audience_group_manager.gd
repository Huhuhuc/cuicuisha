extends GutTest

const GROUP_MANAGER_PATH := "res://script/audience/groups/AudienceGroupManager.gd"

const COVERED_SCRIPTS: Array[String] = [
	GROUP_MANAGER_PATH,
]


# 直接测试 get_groups_with_online_fans 的聚合逻辑
func test_get_groups_with_online_fans_matches_online_counts() -> void:
	var gm: AudienceGroupManager = add_child_autoqfree(AudienceGroupManager.new())
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())
	fm.auto_load_on_ready = false

	var dialogue_profile := AudienceGroupProfileResource.new()
	dialogue_profile.group_id = "dialogue_fans"
	dialogue_profile.display_name = "对话粉"

	var meme_profile := AudienceGroupProfileResource.new()
	meme_profile.group_id = "meme_fans"
	meme_profile.display_name = "梗粉"

	gm.group_profiles = [dialogue_profile, meme_profile]

	# 直接设置 fan_manager 的在线计数，模拟运行时状态
	fm.group_online_counts = {"dialogue_fans": 3, "meme_fans": 0}

	var online_groups: Array = gm.get_groups_with_online_fans(fm)
	assert_has(online_groups, "dialogue_fans", "dialogue_fans 有在线粉丝，应出现在列表中")
	assert_does_not_have(online_groups, "meme_fans", "meme_fans 无在线粉丝，不应出现")


func test_get_groups_with_online_fans_returns_empty_when_all_zero() -> void:
	var gm: AudienceGroupManager = add_child_autoqfree(AudienceGroupManager.new())
	var fm: FanProfileManager = add_child_autoqfree(FanProfileManager.new())

	var profile := AudienceGroupProfileResource.new()
	profile.group_id = "dialogue_fans"
	profile.display_name = "对话粉"
	gm.group_profiles = [profile]

	fm.group_online_counts = {}

	var online_groups: Array = gm.get_groups_with_online_fans(fm)
	assert_eq(online_groups.size(), 0, "所有群体在线计数为 0 时应返回空数组")


func test_get_groups_with_online_fans_handles_null_fan_manager() -> void:
	var gm: AudienceGroupManager = add_child_autoqfree(AudienceGroupManager.new())
	var online_groups: Array = gm.get_groups_with_online_fans(null)
	assert_eq(online_groups.size(), 0, "fan_manager 为 null 时应返回空数组")
