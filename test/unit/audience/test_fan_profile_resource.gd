extends GutTest

const FAN_PROFILE_SCRIPT_PATH := "res://script/audience/fans/FanProfileResource.gd"
const FAN_WALLET_SCRIPT_PATH := "res://script/audience/fans/FanWallet.gd"

const COVERED_SCRIPTS: Array[String] = [
	FAN_PROFILE_SCRIPT_PATH,
	FAN_WALLET_SCRIPT_PATH,
]


func test_fan_profile_resource_creates_fan_wallet_with_identity_and_online_state() -> void:
	assert_true(FileAccess.file_exists(FAN_PROFILE_SCRIPT_PATH), "FanProfileResource 脚本应存在")
	assert_true(FileAccess.file_exists(FAN_WALLET_SCRIPT_PATH), "FanWallet 脚本应存在")

	var profile_script: Script = load(FAN_PROFILE_SCRIPT_PATH)
	assert_not_null(profile_script, "FanProfileResource 脚本应可加载")
	if profile_script == null:
		return

	var profile: Resource = profile_script.new()
	profile.set("fan_id", "fan_tdd")
	profile.set("display_name", "测试粉丝")
	profile.set("primary_group_id", "girlfriend_fans")
	profile.set("online_status", "active")
	profile.set("group_affinities", {
		"girlfriend_fans": 0.9,
		"dialogue_fans": 0.4,
	})
	profile.set("income_level", "comfortable")
	profile.set("disposable_budget", 900)
	profile.set("session_budget", 800)
	profile.set("monthly_spend_limit", 3000)
	profile.set("base_tip_unit", 30)
	var preferred_gift_ids: Array = profile.get("preferred_gift_ids")
	preferred_gift_ids.assign(["rocket"])
	profile.set("preferred_gift_ids", preferred_gift_ids)
	profile.set("max_single_sc", 600)
	profile.set("spending_impulse", 0.72)
	profile.set("risk_tolerance", 0.65)
	profile.set("value_sensitivity", 0.2)
	profile.set("perceived_control", 0.7)
	profile.set("spending_fatigue", 0.15)
	profile.set("cooldown_after_spending", 18.0)
	profile.set("visibility_reward", 0.8)
	profile.set("status_display_need", 0.75)
	profile.set("support_motivation", 0.85)
	profile.set("trigger_threshold", 0.5)

	var wallet: RefCounted = profile.call("create_wallet")

	assert_not_null(wallet, "FanProfileResource 应创建 FanWallet")
	assert_eq(wallet.get_script().resource_path, FAN_WALLET_SCRIPT_PATH)
	assert_eq(wallet.get("income_level"), "comfortable")
	assert_eq(wallet.get("session_budget"), 800)
	assert_eq(wallet.get("base_tip_unit"), 30)
	assert_eq(wallet.get("preferred_gift_ids"), ["rocket"])
	assert_eq(wallet.get("impulse"), 0.72)
	assert_eq(wallet.get("fatigue"), 0.15)
	assert_eq(profile.get("online_status"), "active")
	assert_eq(profile.get("group_affinities").girlfriend_fans, 0.9)
