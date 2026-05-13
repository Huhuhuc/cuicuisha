# 观众经营数值模型实施计划

> **给执行代理的要求：** 必须使用 `superpowers:subagent-driven-development`（推荐）或 `superpowers:executing-plans` 按任务执行。本计划使用复选框（`- [ ]`）追踪进度。

**目标：** 构建纯 GDScript 观众经营数值层，用于决定何时触发观众 LLM，并在不向 LLM 暴露公式或原始钱包数字的前提下校准打赏与礼物行为。

**架构：** 在 `script/audience/session/`、`script/audience/groups/`、`script/audience/ranked_viewers/` 下实现职责集中的 `RefCounted` 数据与模型类。数值层只返回语义标签和校验后的结果，不调用 LLM，不接触 `BarrageHub`，不渲染 UI。

**技术栈：** Godot 4.6 GDScript、`ConfigFile`、现有 `config/gift_types.cfg`、`test/unit/audience/` 下的 GUT 测试、headless Godot 解析检查。

---

## 文件结构

- 新建： `script/audience/session/StreamSessionStats.gd`
  -本场直播账本：在线人数、热度、关注增长、收入、礼物/SC 统计。
- 新建： `script/audience/session/StreamStatsSnapshot.gd`
  - 只读快照对象，供 UI 或调试读取。
- 新建： `script/audience/groups/AudienceGroupProfile.gd`
  - 观众群体配置和运行期数值。
- 新建： `script/audience/ranked_viewers/RankedViewerWallet.gd`
  - 榜上观众钱包、触发公式、金额校准、消费后账本更新。
- 新建： `script/audience/ranked_viewers/RankedViewerAction.gd`
  - 榜上观众 LLM 输出解析后的行动对象。
- 新建： `config/audience/session.cfg`
  - 第一版数值调参默认值。
- 新建： `test/unit/audience/test_audience_economy_model.gd`
  - 纯逻辑 GUT 测试。
- 参考： `docs/superpowers/specs/2026-05-13-audience-economy-model-design.md`
- 参考： `docs/reference/audience-economy-research.md`

## 任务 1：新增本场直播账本

**文件：**
- 新建： `script/audience/session/StreamSessionStats.gd`
- 新建： `script/audience/session/StreamStatsSnapshot.gd`
- 新建： `test/unit/audience/test_audience_economy_model.gd`

- [ ] **步骤 1：编写本场账本的失败测试**

向 `test/unit/audience/test_audience_economy_model.gd`:

```gdscript
extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/audience/session/StreamSessionStats.gd",
	"res://script/audience/session/StreamStatsSnapshot.gd",
	"res://script/audience/groups/AudienceGroupProfile.gd",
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
```

- [ ] **步骤 2：运行新测试并确认失败**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gexit
```

预期： FAIL，包含 `Identifier "StreamSessionStats" not declared`.

- [ ] **步骤 3：实现 `StreamStatsSnapshot.gd`**

创建 `script/audience/session/StreamStatsSnapshot.gd`:

```gdscript
class_name StreamStatsSnapshot
extends RefCounted

## 本场直播数值快照。
## 由 StreamSessionStats 生成，供 UI 或调试读取。

var stream_id: String = ""
var elapsed_seconds: float = 0.0
var online_viewers: int = 0
var heat: float = 0.0
var followers_gained: int = 0
var revenue: int = 0
var total_gifts: int = 0
var total_sc: int = 0
var average_satisfaction: float = 0.0
var average_activity: float = 0.0
```

- [ ] **步骤 4：实现 `StreamSessionStats.gd`**

创建 `script/audience/session/StreamSessionStats.gd`:

```gdscript
class_name StreamSessionStats
extends RefCounted

## 本场直播账本。
## 只记录已经通过 AudienceDirector 校验的收入、关注和热度变化。

var stream_id: String = ""
var elapsed_seconds: float = 0.0
var online_viewers: int = 0
var heat: float = 0.0
var followers_gained: int = 0
var revenue: int = 0
var total_gifts: int = 0
var total_sc: int = 0
var average_satisfaction: float = 0.0
var average_activity: float = 0.0


## 应用关注增量，负数会被忽略。
func apply_follow_delta(delta: int) -> void:
	followers_gained += maxi(delta, 0)


## 记录一次合法礼物消费。
func apply_gift(_gift_id: String, price: int) -> void:
	revenue += maxi(price, 0)
	total_gifts += 1


## 记录一次合法 SC 消费。
func apply_sc(amount: int) -> void:
	revenue += maxi(amount, 0)
	total_sc += 1


## 应用热度变化，热度最低为 0。
func apply_heat_delta(delta: float) -> void:
	heat = maxf(0.0, heat + delta)


## 生成只读语义快照。
func to_snapshot() -> StreamStatsSnapshot:
	var snapshot := StreamStatsSnapshot.new()
	snapshot.stream_id = stream_id
	snapshot.elapsed_seconds = elapsed_seconds
	snapshot.online_viewers = online_viewers
	snapshot.heat = heat
	snapshot.followers_gained = followers_gained
	snapshot.revenue = revenue
	snapshot.total_gifts = total_gifts
	snapshot.total_sc = total_sc
	snapshot.average_satisfaction = average_satisfaction
	snapshot.average_activity = average_activity
	return snapshot
```

- [ ] **步骤 5：运行本场账本测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gunit_test_name=stream_session_stats -gexit
```

预期：`test_stream_session_stats_tracks_confirmed_revenue_and_snapshot` 通过。

- [ ] **步骤 6：提交 session stats**

```bash
git add script/audience/session/StreamSessionStats.gd script/audience/session/StreamStatsSnapshot.gd test/unit/audience/test_audience_economy_model.gd
git commit -m "feat: add audience session stats"
```

## 任务 2：新增观众群体数值档案

**文件：**
- 新建： `script/audience/groups/AudienceGroupProfile.gd`
- 扩展： `test/unit/audience/test_audience_economy_model.gd`

- [ ] **步骤 1：新增群体触发标签的失败测试**

追加到 `test/unit/audience/test_audience_economy_model.gd`:

```gdscript
func test_audience_group_profile_uses_formula_without_exposing_coefficients() -> void:
	var profile := AudienceGroupProfile.new()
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
```

- [ ] **步骤 2：运行群体测试并确认失败**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gunit_test_name=audience_group_profile -gexit
```

预期： FAIL，包含 `Identifier "AudienceGroupProfile" not declared`.

- [ ] **步骤 3：实现 `AudienceGroupProfile.gd`**

创建 `script/audience/groups/AudienceGroupProfile.gd`:

```gdscript
class_name AudienceGroupProfile
extends RefCounted

## 观众群体数值档案。
## 公式只用于触发 LLM；输出给 LLM 的内容必须先降维成语义标签。

const DEFAULT_TRIGGER_THRESHOLD: float = 0.45

var group_id: String = ""
var display_name: String = ""
var group_size: int = 0
var activity: float = 0.0
var satisfaction: float = 0.0
var spending_power: float = 0.0
var parasocial_affinity: float = 0.0
var social_interaction_score: float = 0.0
var support_motivation: float = 0.0
var status_display_need: float = 0.0
var follow_intent_cache: float = 0.0
var gift_intent_cache: float = 0.0
var group_trigger_threshold: float = DEFAULT_TRIGGER_THRESHOLD


## 计算群体 LLM 触发评分。该分数不得进入 LLM prompt。
func calculate_trigger_score(
	event_match: float,
	event_intensity: float,
	satisfaction_delta_abs: float,
	heat_pressure: float
) -> float:
	return clampf(
		event_match * 0.30
		+ event_intensity * 0.25
		+ satisfaction_delta_abs * 0.15
		+ social_interaction_score * 0.15
		+ heat_pressure * 0.15,
		0.0,
		1.0
	)


## 判断是否应该调用群体 LLM。
func should_trigger_llm(score: float) -> bool:
	return score >= group_trigger_threshold


## 转换为 LLM 可见标签，不包含公式系数、阈值或原始评分。
func to_llm_context_labels(score: float) -> Dictionary:
	return {
		"event_intensity_label": _label_from_score(score),
		"group_mood": _mood_label(),
		"interaction_state": _activity_label(),
		"budget_context": "low_spending_group",
	}


func _label_from_score(score: float) -> String:
	if score >= 0.85:
		return "surge"
	if score >= 0.60:
		return "high"
	if score >= 0.30:
		return "normal"
	return "low"


func _mood_label() -> String:
	if satisfaction >= 0.75:
		return "excited"
	if satisfaction >= 0.50:
		return "positive"
	if satisfaction >= 0.25:
		return "neutral"
	return "negative"


func _activity_label() -> String:
	if activity >= 0.70:
		return "active"
	if activity >= 0.30:
		return "normal"
	return "quiet"
```

- [ ] **步骤 4：运行群体档案测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gunit_test_name=audience_group_profile -gexit
```

预期： PASS。

- [ ] **步骤 5：提交 group profile**

```bash
git add script/audience/groups/AudienceGroupProfile.gd test/unit/audience/test_audience_economy_model.gd
git commit -m "feat: add audience group trigger model"
```

## 任务 3：新增榜上观众行动解析

**文件：**
- 新建： `script/audience/ranked_viewers/RankedViewerAction.gd`
- 扩展： `test/unit/audience/test_audience_economy_model.gd`

- [ ] **步骤 1：新增行动 JSON 解析的失败测试**

追加：

```gdscript
func test_ranked_viewer_action_parses_valid_json_and_rejects_free_text() -> void:
	var json_text := '{"action_type":"sc","message":"主播今天很棒","gift_id":"","amount_intent":500,"sc_speech_act":"expressive","memory_update":"主播认真回应了我","reason":"想支持主播"}'
	var action := RankedViewerAction.from_json_text(json_text)

	assert_true(action.valid)
	assert_eq(action.action_type, "sc")
	assert_eq(action.amount_intent, 500)
	assert_eq(action.sc_speech_act, "expressive")

	var invalid := RankedViewerAction.from_json_text("我想打钱")
	assert_false(invalid.valid)
	assert_string_contains(invalid.error_message, "JSON")
```

- [ ] **步骤 2：运行并确认失败**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gunit_test_name=ranked_viewer_action -gexit
```

预期： FAIL，包含 `Identifier "RankedViewerAction" not declared`.

- [ ] **步骤 3：实现 `RankedViewerAction.gd`**

创建：

```gdscript
class_name RankedViewerAction
extends RefCounted

## 榜上观众 LLM 行动输出。
## 只接受 JSON，不能接受自由文本协议。

const ALLOWED_ACTIONS: Array[String] = ["none", "message", "gift", "sc", "follow"]
const ALLOWED_SPEECH_ACTS: Array[String] = ["expressive", "assertive", "directive", "commissive"]

var valid: bool = false
var error_message: String = ""
var action_type: String = "none"
var message: String = ""
var gift_id: String = ""
var amount_intent: int = 0
var sc_speech_act: String = "expressive"
var memory_update: String = ""
var reason: String = ""


static func from_json_text(raw_text: String) -> RankedViewerAction:
	var action := RankedViewerAction.new()
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		action.error_message = "LLM 输出不是 JSON object"
		return action

	var data: Dictionary = parsed
	action.action_type = str(data.get("action_type", "none"))
	action.message = str(data.get("message", ""))
	action.gift_id = str(data.get("gift_id", ""))
	action.amount_intent = int(data.get("amount_intent", 0))
	action.sc_speech_act = str(data.get("sc_speech_act", "expressive"))
	action.memory_update = str(data.get("memory_update", ""))
	action.reason = str(data.get("reason", ""))

	if not ALLOWED_ACTIONS.has(action.action_type):
		action.error_message = "未知 action_type: %s" % action.action_type
		return action
	if not ALLOWED_SPEECH_ACTS.has(action.sc_speech_act):
		action.error_message = "未知 sc_speech_act: %s" % action.sc_speech_act
		return action

	action.valid = true
	return action
```

- [ ] **步骤 4：运行行动解析测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gunit_test_name=ranked_viewer_action -gexit
```

预期： PASS。

- [ ] **步骤 5：提交行动解析**

```bash
git add script/audience/ranked_viewers/RankedViewerAction.gd test/unit/audience/test_audience_economy_model.gd
git commit -m "feat: add ranked viewer action parser"
```

## 任务 4：新增榜上观众钱包

**文件：**
- 新建： `script/audience/ranked_viewers/RankedViewerWallet.gd`
- 扩展： `test/unit/audience/test_audience_economy_model.gd`

- [ ] **步骤 1：新增钱包触发与金额校准测试**

追加：

```gdscript
func test_ranked_viewer_wallet_blocks_llm_when_budget_or_control_is_too_low() -> void:
	var wallet := RankedViewerWallet.new()
	wallet.session_budget = 100
	wallet.spent_this_session = 100
	wallet.monthly_spend_limit = 1000
	wallet.disposable_budget = 1000
	wallet.perceived_control = 0.8

	assert_false(wallet.should_trigger_llm(1.0, 0.9, 0.9, 0.5, 0.2))

	wallet.spent_this_session = 0
	wallet.perceived_control = 0.1
	assert_false(wallet.should_trigger_llm(1.0, 0.9, 0.9, 0.5, 0.2))


func test_ranked_viewer_wallet_clamps_student_sc_to_reasonable_amount() -> void:
	var wallet := RankedViewerWallet.new()
	wallet.income_level = "low"
	wallet.session_budget = 100
	wallet.monthly_spend_limit = 200
	wallet.disposable_budget = 80
	wallet.max_single_sc = 50

	var result := wallet.clamp_action_amount("sc", 1000, {"heart": 10, "star": 50, "gift_box": 200, "rocket": 1000})

	assert_eq(result.final_amount, 50)
	assert_eq(result.final_action_type, "sc")
	assert_true(result.valid)


func test_ranked_viewer_wallet_downgrades_when_fatigued() -> void:
	var wallet := RankedViewerWallet.new()
	wallet.fatigue = 0.95
	wallet.session_budget = 1000
	wallet.monthly_spend_limit = 1000
	wallet.disposable_budget = 1000

	var result := wallet.clamp_action_amount("sc", 500, {"heart": 10, "star": 50})

	assert_eq(result.final_action_type, "message")
	assert_eq(result.final_amount, 0)
	assert_true(result.valid)
```

- [ ] **步骤 2：运行并确认钱包测试失败**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gunit_test_name=ranked_viewer_wallet -gexit
```

预期： FAIL，包含 `Identifier "RankedViewerWallet" not declared`.

- [ ] **步骤 3：实现 `RankedViewerWallet.gd`**

创建：

```gdscript
class_name RankedViewerWallet
extends RefCounted

## 榜上观众钱包。
## 负责判断是否触发 LLM、校准金额，并保证打赏符合观众经济画像。

var income_level: String = "normal"
var disposable_budget: int = 300
var session_budget: int = 300
var monthly_spend_limit: int = 1000
var spent_this_session: int = 0
var spent_this_month: int = 0
var lifetime_spend: int = 0
var base_tip_unit: int = 10
var preferred_gift_ids: Array[String] = ["heart", "star"]
var max_single_sc: int = 100
var risk_tolerance: float = 0.5
var impulse: float = 0.3
var value_sensitivity: float = 0.5
var perceived_control: float = 0.7
var visibility_reward: float = 0.3
var status_display_need: float = 0.3
var fatigue: float = 0.0
var cooldown_after_spending: float = 10.0
var cooldown_until: float = 0.0
var trigger_threshold: float = 0.55


func get_available_budget() -> int:
	var available_session_budget := session_budget - spent_this_session
	var available_month_budget := monthly_spend_limit - spent_this_month
	return maxi(0, mini(disposable_budget, mini(available_session_budget, available_month_budget)))


func should_trigger_llm(
	event_intensity: float,
	parasocial_affinity: float,
	affection: float,
	loyalty: float,
	now_seconds: float
) -> bool:
	if get_available_budget() <= 0:
		return false
	if fatigue >= 0.9:
		return false
	if perceived_control < 0.2:
		return false
	if now_seconds < cooldown_until:
		return false
	return calculate_spend_score(event_intensity, parasocial_affinity, affection, loyalty) >= trigger_threshold


func calculate_spend_score(
	event_intensity: float,
	parasocial_affinity: float,
	affection: float,
	loyalty: float
) -> float:
	var event_affordance := event_intensity * (1.0 - value_sensitivity)
	var relationship_push := parasocial_affinity * 0.25 + affection * 0.20 + loyalty * 0.20
	var social_push := status_display_need * visibility_reward * 0.15
	var emotion_push := relationship_push + social_push + impulse * 0.20 - fatigue * 0.40
	var spend_pressure := float(spent_this_session) / float(maxi(session_budget, 1))
	var control_penalty := 1.0 - perceived_control
	return event_affordance + emotion_push - spend_pressure - control_penalty * 0.25


func clamp_action_amount(action_type: String, amount_intent: int, gift_prices: Dictionary) -> Dictionary:
	if fatigue >= 0.9 or get_available_budget() <= 0:
		return {"valid": true, "final_action_type": "message", "final_amount": 0}

	var final_action_type := action_type
	var max_reasonable_amount := _max_reasonable_amount_for(action_type)
	var final_amount := clampi(amount_intent, 0, max_reasonable_amount)
	final_amount = mini(final_amount, get_available_budget())

	if final_action_type == "gift":
		final_amount = _nearest_allowed_gift_price(final_amount, gift_prices)
		if final_amount <= 0:
			final_action_type = "message"
	if final_action_type == "sc" and final_amount <= 0:
		final_action_type = "message"

	return {
		"valid": true,
		"final_action_type": final_action_type,
		"final_amount": final_amount,
	}


func apply_spending(final_amount: int, now_seconds: float) -> void:
	if final_amount <= 0:
		return
	spent_this_session += final_amount
	spent_this_month += final_amount
	lifetime_spend += final_amount
	fatigue = clampf(fatigue + _fatigue_delta_for(final_amount), 0.0, 1.0)
	cooldown_until = now_seconds + cooldown_after_spending


func to_llm_budget_labels() -> Dictionary:
	var available := get_available_budget()
	return {
		"budget_state": _budget_label(available),
		"fatigue_state": _fatigue_label(),
		"visibility_motivation": _motivation_label(status_display_need * visibility_reward),
		"support_motivation": _motivation_label(1.0 - value_sensitivity),
	}


func _max_reasonable_amount_for(action_type: String) -> int:
	if action_type == "sc":
		return mini(max_single_sc, _tier_single_payment_cap())
	if action_type == "gift":
		return _tier_single_payment_cap()
	return 0


func _tier_single_payment_cap() -> int:
	match income_level:
		"low":
			return 50
		"normal":
			return 100
		"comfortable":
			return 300
		"wealthy":
			return 1000
		"whale":
			return 5000
		_:
			return 100


func _nearest_allowed_gift_price(amount: int, gift_prices: Dictionary) -> int:
	var best_price := 0
	for gift_id: String in gift_prices.keys():
		if not preferred_gift_ids.is_empty() and not preferred_gift_ids.has(gift_id):
			continue
		var price := int(gift_prices[gift_id])
		if price <= amount and price > best_price:
			best_price = price
	return best_price


func _fatigue_delta_for(amount: int) -> float:
	return clampf(float(amount) / float(maxi(session_budget, 1)), 0.05, 0.45)


func _budget_label(available: int) -> String:
	if available <= 0:
		return "exhausted"
	if available <= base_tip_unit * 3:
		return "tight"
	if available >= session_budget * 0.6:
		return "abundant"
	return "enough"


func _fatigue_label() -> String:
	if fatigue >= 0.7:
		return "tired"
	if fatigue >= 0.3:
		return "normal"
	return "fresh"


func _motivation_label(value: float) -> String:
	if value >= 0.7:
		return "high"
	if value >= 0.3:
		return "normal"
	return "low"
```

- [ ] **步骤 4：运行钱包测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gunit_test_name=ranked_viewer_wallet -gexit
```

预期： PASS。

- [ ] **步骤 5：提交钱包模型**

```bash
git add script/audience/ranked_viewers/RankedViewerWallet.gd test/unit/audience/test_audience_economy_model.gd
git commit -m "feat: add ranked viewer wallet model"
```

## 任务 5：新增默认配置

**文件：**
- 新建： `config/audience/session.cfg`
- 扩展： `test/unit/audience/test_audience_economy_model.gd`

- [ ] **步骤 1：新增配置文件**

创建 `config/audience/session.cfg`:

```ini
[session]
initial_online_viewers=120
initial_heat=20.0

[group_trigger]
default_threshold=0.45

[ranked_viewer_wallet]
default_trigger_threshold=0.55
default_cooldown_after_spending=10.0
```

- [ ] **步骤 2：新增配置存在性测试**

追加：

```gdscript
func test_audience_session_config_has_required_sections() -> void:
	var config := ConfigFile.new()
	assert_eq(config.load("res://config/audience/session.cfg"), OK)
	assert_true(config.has_section("session"))
	assert_true(config.has_section("group_trigger"))
	assert_true(config.has_section("ranked_viewer_wallet"))
	assert_gt(float(config.get_value("group_trigger", "default_threshold", 0.0)), 0.0)
```

- [ ] **步骤 3：运行配置测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gunit_test_name=audience_session_config -gexit
```

预期： PASS。

- [ ] **步骤 4：提交 config**

```bash
git add config/audience/session.cfg test/unit/audience/test_audience_economy_model.gd
git commit -m "feat: add audience economy config"
```

## 任务 6：校验数值模型

**文件：**
- 校验本计划涉及的所有文件。

- [ ] **步骤 1：运行数值模型 GUT 测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gexit
```

预期： PASS，0 个失败.

- [ ] **步骤 2：运行新增脚本解析检查**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/audience/session/StreamSessionStats.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/audience/groups/AudienceGroupProfile.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/audience/ranked_viewers/RankedViewerWallet.gd
```

预期： 每条命令退出码均为 `0`.

- [ ] **步骤 3：确认 LLM 隐藏字段仍被隐藏**

运行：

```bash
rg -n 'group_trigger_score|group_trigger_threshold|available_budget|session_budget|monthly_spend_limit|spend_score|trigger_threshold' script/audience/groups script/audience/ranked_viewers
```

预期：匹配只出现在模型脚本和测试中，不出现在 prompt 文本或角色 `system_prompt` 字符串中。

- [ ] **步骤 4：按需提交校验修复**

如果校验需要修复：

```bash
git add script/audience/session script/audience/groups script/audience/ranked_viewers test/unit/audience/test_audience_economy_model.gd config/audience/session.cfg
git commit -m "fix: validate audience economy model"
```

如果校验后没有文件变化，则跳过此提交。

## 手动验收清单

- [ ] `RankedViewerWallet.should_trigger_llm()` 是榜上观众 LLM 调用的唯一数值门控。
- [ ] `AudienceGroupProfile.should_trigger_llm()` 是群体 LLM 调用的唯一数值门控。
- [ ] LLM 可见字典只包含语义标签，不包含原始公式分数。
- [ ] 学生型钱包不能直接产生大额 SC。
- [ ] 疲劳、冷却和预算可以把消费降级为消息、关注或沉默。
- [ ] 没有新增自定义 LLM 客户端或模型等级系统。

## 自审

- 规格覆盖：覆盖 `StreamSessionStats`、`AudienceGroupProfile`、`RankedViewerWallet`、LLM 触发公式、金额校准，以及 `2026-05-13-audience-economy-model-design.md` 中“隐藏系数”的要求。
- 占位扫描：本计划不应保留占位符 token 或未定义的未来任务。
- 类型一致性：所有 class name 与 file path 均应匹配两份 2026-05-13 观众系统规格。
