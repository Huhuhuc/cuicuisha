extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/audience/session/StreamSessionStats.gd",
	"res://script/audience/session/StreamStatsSnapshot.gd",
	"res://script/audience/groups/AudienceGroupProfile.gd",
	"res://script/audience/resources/AudienceGroupProfileResource.gd",
	"res://script/audience/resources/AudienceSessionConfigResource.gd",
	"res://script/audience/resources/RankedViewerProfileResource.gd",
	"res://script/audience/ranked_viewers/RankedViewerWallet.gd",
	"res://script/audience/ranked_viewers/RankedViewerAction.gd",
]


func test_stream_session_stats_tracks_confirmed_revenue_and_snapshot() -> void:
	var stats := StreamSessionStats.new()
	stats.stream_id = "session-a"
	stats.online_viewers = 120
	stats.heat = 30.0

	stats.apply_follow_delta(5)
	stats.apply_gift("heart", 10)
	stats.apply_sc(500)
	var snapshot := stats.to_snapshot()

	assert_eq(stats.followers_gained, 5)
	assert_eq(stats.revenue, 510)
	assert_eq(stats.total_gifts, 1)
	assert_eq(stats.total_sc, 1)
	assert_eq(snapshot.stream_id, "session-a")
	assert_eq(snapshot.online_viewers, 120)
	assert_eq(snapshot.revenue, 510)


func test_audience_group_profile_uses_formula_without_exposing_coefficients() -> void:
	var profile := AudienceGroupProfileResource.new()
	profile.group_id = "appearance"
	profile.display_name = "颜值观众"
	profile.group_size = 1000
	profile.activity = 0.5
	profile.satisfaction = 0.6
	profile.social_interaction_score = 0.7

	var score := profile.calculate_trigger_score(1.0, 0.8, 0.2, 0.6)
	var labels := profile.to_llm_context_labels(score)

	assert_gt(score, 0.0)
	assert_true(profile.should_trigger_llm(score))
	assert_eq(labels.event_intensity_label, "high")
	assert_eq(labels.group_mood, "positive")
	assert_false(labels.has("group_trigger_score"))
	assert_false(labels.has("group_trigger_threshold"))


func test_resource_assets_load_editor_visible_defaults() -> void:
	var group: AudienceGroupProfileResource = load("res://resources/audience/groups/appearance.tres")
	var viewer: RankedViewerProfileResource = load("res://resources/audience/ranked_viewers/fan_001.tres")
	var session: AudienceSessionConfigResource = load("res://resources/audience/session/default_session.tres")

	assert_eq(group.group_id, "appearance")
	assert_eq(group.display_name, "颜值观众")
	assert_eq(viewer.viewer_id, "fan_001")
	assert_gt(viewer.create_wallet().session_budget, 0)
	assert_eq(session.create_session_stats().stream_id, "local_session")


func test_ranked_viewer_wallet_clamps_sc_and_hides_raw_budget() -> void:
	var wallet := RankedViewerWallet.new()
	wallet.income_level = "low"
	wallet.session_budget = 100
	wallet.monthly_spend_limit = 100
	wallet.disposable_budget = 80
	wallet.max_single_sc = 50
	wallet.base_tip_unit = 10

	var result := wallet.clamp_action_amount("sc", 1000)
	var labels := wallet.to_llm_budget_labels()

	assert_true(result.valid)
	assert_eq(result.final_action_type, "sc")
	assert_eq(result.final_amount, 50)
	assert_false(labels.has("session_budget"))
	assert_false(labels.has("available_budget"))

	wallet.apply_spending(int(result.final_amount), 12.0)
	assert_eq(wallet.spent_this_session, 50)
	assert_gt(wallet.cooldown_until, 12.0)


func test_ranked_viewer_wallet_trigger_respects_budget_control_and_cooldown() -> void:
	var wallet := RankedViewerWallet.new()
	wallet.session_budget = 200
	wallet.monthly_spend_limit = 200
	wallet.disposable_budget = 200
	wallet.perceived_control = 0.8
	wallet.impulse = 0.8
	wallet.support_motivation = 0.8
	wallet.status_display_need = 0.7
	wallet.visibility_reward = 0.8

	assert_true(wallet.should_trigger_llm(1.0, 0.8, 0.8, 0.8, 0.0))
	wallet.cooldown_until = 30.0
	assert_false(wallet.should_trigger_llm(1.0, 0.8, 0.8, 0.8, 10.0))
	wallet.cooldown_until = 0.0
	wallet.perceived_control = 0.1
	assert_false(wallet.should_trigger_llm(1.0, 0.8, 0.8, 0.8, 40.0))


func test_ranked_viewer_action_parses_valid_json() -> void:
	var action := RankedViewerAction.from_json_text('{"action_type":"sc","message":"辛苦了","gift_id":"","amount_intent":100,"sc_speech_act":"expressive","memory_update":"记住主播感谢过我","reason":"想支持"}')

	assert_true(action.valid)
	assert_eq(action.action_type, "sc")
	assert_eq(action.message, "辛苦了")
	assert_eq(action.amount_intent, 100)
	assert_eq(action.memory_update, "记住主播感谢过我")


func test_ranked_viewer_action_rejects_invalid_json() -> void:
	var action := RankedViewerAction.from_json_text("not json")

	assert_false(action.valid)
	assert_ne(action.error_message, "")
