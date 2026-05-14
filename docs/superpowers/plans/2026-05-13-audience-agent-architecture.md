# 观众 Agent 架构实施计划

> **给执行代理的要求：** 必须使用 `superpowers:subagent-driven-development`（推荐）或 `superpowers:executing-plans` 按任务执行。本计划使用复选框（`- [ ]`）追踪进度。

**目标：** 构建 LLM 驱动的观众 Agent 层，并通过 `AudienceDirector` 接入 `LiveStream`，同时保留现有 `BaseAICharacter`、`LLMConnect`、模型性能等级和 `BarrageHub` 流程。

**架构：** 新增继承 `BaseAICharacter` 的观众角色、管理这些角色的 Manager、事件/结果数据对象，以及唯一允许设置 `anchor_trigger` 的 `AudienceDirector`。在 `scene/LiveStream.tscn` 中用 `AudienceDirector`、`AudienceGroupManager`、`RankedViewerManager` 节点表达架构，并通过 Godot 编辑器或 Godot MCP Native 保存信号连接。本计划依赖 `docs/superpowers/plans/2026-05-13-audience-economy-model.md`。

**技术栈：** Godot 4.6 GDScript、现有 `BaseAICharacter`、现有 `LLMConnect`、`ConfigFile`、GUT 测试、用于最终场景接线的 Godot MCP。

---

## 文件结构

- 新建： `script/audience/events/AudienceEvent.gd`
- 新建： `script/audience/events/AudienceEventResult.gd`
- 新建： `script/audience/groups/AudienceGroupCharacter.gd`
- 新建： `script/audience/groups/AudienceGroupManager.gd`
- 新建： `script/audience/ranked_viewers/RankedViewerCharacter.gd`
- 新建： `script/audience/ranked_viewers/RankedViewerManager.gd`
- 新建： `script/audience/AudienceDirector.gd`
- 新建： `config/audience/groups.cfg`
- 新建： `config/audience/ranked_viewers.cfg`
- 修改： `script/livestream/LiveStream.gd`
- 修改： `scene/LiveStream.tscn`
- 新建： `test/unit/audience/test_audience_agent_architecture.gd`
- 参考： `docs/superpowers/specs/2026-05-13-audience-agent-architecture-design.md`
- 参考： `docs/superpowers/plans/2026-05-13-audience-economy-model.md`

## 场景节点与 MCP 执行约束

目标场景节点树：

```text
直播间 (LiveStream.gd)
├── Barrage (BarrageHub.gd)
│   ├── 本地模拟器 (LocalSimulator.gd)
│   └── 核心观众 (CoreAudienceCharacter.gd, legacy)
└── AudienceDirector (AudienceDirector.gd)
    ├── AudienceGroupManager (AudienceGroupManager.gd)
    └── RankedViewerManager (RankedViewerManager.gd)
```

执行场景步骤前必须使用 `godot-interactive` 校准当前 MCP 工具面。当前 Codex wrapper 已确认暴露 `add_node`、`save_scene`、`run_project` 等基础工具，但未暴露 `connect_signal`、`update_node_property`、`open_scene`、`get_scene_structure`。如果执行时仍缺少信号绑定工具，则节点添加可用 MCP 完成，信号连接必须通过 Godot 编辑器或 Native MCP 的 signal 工具完成并保存；不得默认手写大段 `.tscn`。

本计划要求写入场景的连接：

```text
Barrage.barrage_received -> 直播间._on_barrage_received
AudienceDirector.barrage_ready -> 直播间._on_audience_director_barrage_ready
虚拟主播.presentation_completed -> 直播间._on_vtuber_presentation_completed
虚拟主播.response_error -> 直播间._on_vtuber_response_error
```

## 任务 0：确认依赖计划已完成

**文件：**
- 读取： `script/audience/session/StreamSessionStats.gd`
- 读取： `script/audience/groups/AudienceGroupProfile.gd`
- 读取： `script/audience/ranked_viewers/RankedViewerWallet.gd`
- 读取： `script/audience/ranked_viewers/RankedViewerAction.gd`

- [ ] **步骤 1：确认数值模型类存在**

运行：

```bash
test -f script/audience/session/StreamSessionStats.gd
test -f script/audience/groups/AudienceGroupProfile.gd
test -f script/audience/ranked_viewers/RankedViewerWallet.gd
test -f script/audience/ranked_viewers/RankedViewerAction.gd
```

预期：所有命令退出码均为 `0`。

- [ ] **步骤 2：运行依赖测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_economy_model.gd -gexit
```

预期：PASS。如果失败，先停止本计划，完成 `2026-05-13-audience-economy-model.md`。

## 任务 1：新增事件与结果数据对象

**文件：**
- 新建： `script/audience/events/AudienceEvent.gd`
- 新建： `script/audience/events/AudienceEventResult.gd`
- 新建： `test/unit/audience/test_audience_agent_architecture.gd`

- [ ] **步骤 1：编写事件/结果元数据的失败测试**

创建 `test/unit/audience/test_audience_agent_architecture.gd`:

```gdscript
extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/audience/events/AudienceEvent.gd",
	"res://script/audience/events/AudienceEventResult.gd",
	"res://script/audience/groups/AudienceGroupCharacter.gd",
	"res://script/audience/groups/AudienceGroupManager.gd",
	"res://script/audience/ranked_viewers/RankedViewerCharacter.gd",
	"res://script/audience/ranked_viewers/RankedViewerManager.gd",
	"res://script/audience/AudienceDirector.gd",
]


func test_audience_event_uses_labels_not_raw_formula_values() -> void:
	var event := AudienceEvent.new()
	event.event_type = "live2d_motion_played"
	event.intensity_label = "high"
	event.live2d_appeal_label = "peak"
	event.metadata = {"raw_score": 0.91}
	var llm_context := event.to_llm_context()

	assert_eq(llm_context.event_type, "live2d_motion_played")
	assert_eq(llm_context.intensity_label, "high")
	assert_false(llm_context.has("raw_score"))
	assert_false(llm_context.has("metadata"))


func test_audience_event_result_anchor_trigger_requires_director_flag() -> void:
	var result := AudienceEventResult.ranked_viewer_message("榜一", "今天辛苦了", "fan_001", 15)
	assert_true(result.metadata.anchor_trigger)
	assert_eq(result.metadata.anchor_priority, 15)
	assert_eq(result.metadata.viewer_role, "ranked_viewer")

	var normal := AudienceEventResult.normal_message("颜值观众", "表情好可爱", "appearance")
	assert_false(normal.metadata.get("anchor_trigger", false))
```

- [ ] **步骤 2：运行事件/结果测试并确认失败**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=audience_event -gexit
```

预期： FAIL，包含 `Identifier "AudienceEvent" not declared`.

- [ ] **步骤 3：实现 `AudienceEvent.gd`**

创建 `script/audience/events/AudienceEvent.gd`:

```gdscript
class_name AudienceEvent
extends RefCounted

## 观众系统输入事件。
## 给 LLM 的上下文只包含语义标签，不包含原始评分、阈值或公式系数。

var event_type: String = ""
var timestamp: float = 0.0
var source: String = ""
var content_text: String = ""
var content_tags: Array[String] = []
var intensity_label: String = "normal"
var anchor_reply_quality_label: String = "normal"
var live2d_appeal_label: String = "normal"
var avatar_performance_label: String = "normal"
var expertise_label: String = "normal"
var social_interaction_label: String = "normal"
var gameplay_score_label: String = "normal"
var target_group: String = ""
var metadata: Dictionary = {}


func to_llm_context() -> Dictionary:
	return {
		"event_type": event_type,
		"source": source,
		"content_text": content_text,
		"content_tags": content_tags,
		"intensity_label": intensity_label,
		"anchor_reply_quality_label": anchor_reply_quality_label,
		"live2d_appeal_label": live2d_appeal_label,
		"avatar_performance_label": avatar_performance_label,
		"expertise_label": expertise_label,
		"social_interaction_label": social_interaction_label,
		"gameplay_score_label": gameplay_score_label,
		"target_group": target_group,
	}
```

- [ ] **步骤 4：实现 `AudienceEventResult.gd`**

创建 `script/audience/events/AudienceEventResult.gd`:

```gdscript
class_name AudienceEventResult
extends RefCounted

## 观众系统输出事件。
## 只有 AudienceDirector 应创建 anchor_trigger=true 的结果。

var result_type: String = "normal"
var viewer_name: String = ""
var text: String = ""
var amount: int = 0
var gift_id: String = ""
var priority: int = 0
var audience_group: String = ""
var viewer_id: String = ""
var spending_tier: String = ""
var reason: String = ""
var metadata: Dictionary = {}


static func normal_message(user: String, message: String, group_id: String) -> AudienceEventResult:
	var result := AudienceEventResult.new()
	result.result_type = "normal"
	result.viewer_name = user
	result.text = message
	result.audience_group = group_id
	result.metadata = {"type": "normal", "audience_group": group_id}
	return result


static func ranked_viewer_message(user: String, message: String, id: String, message_priority: int) -> AudienceEventResult:
	var result := AudienceEventResult.new()
	result.result_type = "ranked_viewer_message"
	result.viewer_name = user
	result.text = message
	result.viewer_id = id
	result.priority = message_priority
	result.metadata = {
		"type": "core_viewer",
		"viewer_id": id,
		"viewer_role": "ranked_viewer",
		"anchor_trigger": true,
		"anchor_priority": message_priority,
		"anchor_reason": "ranked_viewer_message",
	}
	return result
```

- [ ] **步骤 5：运行事件/结果测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=audience_event -gexit
```

预期： PASS。

- [ ] **步骤 6：提交 event DTOs**

```bash
git add script/audience/events/AudienceEvent.gd script/audience/events/AudienceEventResult.gd test/unit/audience/test_audience_agent_architecture.gd
git commit -m "feat: add audience event protocol"
```

## 任务 2：新增观众群体角色

**文件：**
- 新建： `script/audience/groups/AudienceGroupCharacter.gd`
- 扩展： `test/unit/audience/test_audience_agent_architecture.gd`

- [ ] **步骤 1：新增群体角色 JSON 解析与信号测试**

追加：

```gdscript
func test_audience_group_character_parses_json_response_without_anchor_trigger() -> void:
	var character := AudienceGroupCharacter.new()
	character.display_name = "颜值观众"
	character.group_id = "appearance"
	add_child_autoqfree(character)
	watch_signals(character)

	character._on_complete('{"reaction_type":"chat","mood":"excited","activity":"high","sample_messages":["这个动作好可爱"],"representative_question":"","reason":"Live2D 表现很好"}', "stop", {})

	assert_signal_emitted(character, "audience_result_ready")
	var params := get_signal_parameters(character, "audience_result_ready", 0)
	var result: AudienceEventResult = params[0]
	assert_eq(result.result_type, "normal")
	assert_eq(result.text, "这个动作好可爱")
	assert_false(result.metadata.get("anchor_trigger", false))
```

- [ ] **步骤 2：运行并确认失败**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=audience_group_character -gexit
```

预期： FAIL，包含 `Identifier "AudienceGroupCharacter" not declared`.

- [ ] **步骤 3：实现 `AudienceGroupCharacter.gd`**

创建：

```gdscript
@tool
class_name AudienceGroupCharacter
extends "res://script/vtuber/BaseCharacterLLM.gd"

## LLM 驱动的观众群体角色。
## 一个实例代表一类观众的群体意识，不代表单个用户。

signal audience_result_ready(result: AudienceEventResult)

@export var group_id: String = ""
@export var display_name: String = "观众群体"
@export_multiline var persona_prompt: String = ""
@export_multiline var preference_prompt: String = ""
@export var message_priority: int = 5


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = _build_system_prompt()
	super._ready()


func submit_audience_event(event: AudienceEvent, priority: int = -1) -> void:
	var request_priority := message_priority if priority < 0 else priority
	send_message(JSON.stringify(event.to_llm_context()), request_priority)


func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	var result := _parse_group_response(full_text)
	if result != null:
		audience_result_ready.emit(result)


func _build_system_prompt() -> String:
	return "%s\n%s\n只输出 JSON，不要输出解释。字段：reaction_type,mood,activity,sample_messages,representative_question,reason。" % [
		persona_prompt,
		preference_prompt
	]


func _parse_group_response(raw_text: String) -> AudienceEventResult:
	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("观众群体 LLM 输出不是 JSON: %s" % raw_text)
		return null
	var data: Dictionary = parsed
	var messages: Array = data.get("sample_messages", [])
	if messages.is_empty():
		return null
	var message := str(messages[0])
	if message.strip_edges().is_empty():
		return null
	return AudienceEventResult.normal_message(display_name, message, group_id)
```

- [ ] **步骤 4：运行群体角色测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=audience_group_character -gexit
```

预期： PASS。

- [ ] **步骤 5：提交群体角色**

```bash
git add script/audience/groups/AudienceGroupCharacter.gd test/unit/audience/test_audience_agent_architecture.gd
git commit -m "feat: add audience group character"
```

## 任务 3：新增榜上观众角色

**文件：**
- 新建： `script/audience/ranked_viewers/RankedViewerCharacter.gd`
- 扩展： `test/unit/audience/test_audience_agent_architecture.gd`

- [ ] **步骤 1：新增榜上观众输出测试**

追加：

```gdscript
func test_ranked_viewer_character_emits_anchor_trigger_message() -> void:
	var character := RankedViewerCharacter.new()
	character.viewer_id = "fan_001"
	character.display_name = "单推老哥"
	character.message_priority = 15
	add_child_autoqfree(character)
	watch_signals(character)

	character._on_complete('{"action_type":"message","message":"主播今天辛苦了","gift_id":"","amount_intent":0,"sc_speech_act":"expressive","memory_update":"主播很认真","reason":"想回应主播"}', "stop", {})

	assert_signal_emitted(character, "audience_result_ready")
	var params := get_signal_parameters(character, "audience_result_ready", 0)
	var result: AudienceEventResult = params[0]
	assert_eq(result.result_type, "ranked_viewer_message")
	assert_true(result.metadata.anchor_trigger)
	assert_eq(result.metadata.anchor_priority, 15)
	assert_eq(character.memory_summary, "主播很认真")
```

- [ ] **步骤 2：运行并确认失败**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=ranked_viewer_character -gexit
```

预期： FAIL，包含 `Identifier "RankedViewerCharacter" not declared`.

- [ ] **步骤 3：实现 `RankedViewerCharacter.gd`**

创建：

```gdscript
@tool
class_name RankedViewerCharacter
extends "res://script/vtuber/BaseCharacterLLM.gd"

## LLM 驱动的榜上观众角色。
## 人格与 history 复用 BaseAICharacter，钱包由 RankedViewerWallet 管理。

signal audience_result_ready(result: AudienceEventResult)

@export var viewer_id: String = ""
@export var display_name: String = "榜上观众"
@export_multiline var persona_prompt: String = ""
@export_multiline var speech_style: String = ""
@export_multiline var relationship_to_anchor: String = ""
@export_multiline var memory_summary: String = ""
@export var message_priority: int = 15

var wallet: RankedViewerWallet = RankedViewerWallet.new()


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = _build_system_prompt()
	super._ready()


func submit_audience_event(event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
	var request_priority := message_priority if priority < 0 else priority
	var context := event.to_llm_context()
	context["budget_labels"] = budget_labels
	send_message(JSON.stringify(context), request_priority)


func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	var action := RankedViewerAction.from_json_text(full_text)
	if not action.valid:
		push_warning("榜上观众 LLM 输出解析失败: %s" % action.error_message)
		return
	_apply_memory_update(action.memory_update)
	var result := _action_to_result(action)
	if result != null:
		audience_result_ready.emit(result)


func _build_system_prompt() -> String:
	return "%s\n%s\n%s\n当前记忆摘要：%s\n只输出 JSON，不要输出解释。字段：action_type,message,gift_id,amount_intent,sc_speech_act,memory_update,reason。" % [
		persona_prompt,
		speech_style,
		relationship_to_anchor,
		memory_summary
	]


func _apply_memory_update(update_text: String) -> void:
	var trimmed := update_text.strip_edges()
	if trimmed.is_empty():
		return
	memory_summary = trimmed


func _action_to_result(action: RankedViewerAction) -> AudienceEventResult:
	match action.action_type:
		"message":
			return AudienceEventResult.ranked_viewer_message(display_name, action.message, viewer_id, message_priority)
		"sc":
			var result := AudienceEventResult.ranked_viewer_message(display_name, action.message, viewer_id, message_priority)
			result.result_type = "sc"
			result.amount = action.amount_intent
			result.metadata["type"] = "sc"
			result.metadata["amount"] = action.amount_intent
			result.metadata["anchor_trigger"] = true
			result.metadata["anchor_priority"] = message_priority
			return result
		_:
			return null
```

- [ ] **步骤 4：运行榜上观众测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=ranked_viewer_character -gexit
```

预期： PASS。

- [ ] **步骤 5：提交榜上观众角色**

```bash
git add script/audience/ranked_viewers/RankedViewerCharacter.gd test/unit/audience/test_audience_agent_architecture.gd
git commit -m "feat: add ranked viewer character"
```

## 任务 4：新增 Manager 与配置

**文件：**
- 新建： `script/audience/groups/AudienceGroupManager.gd`
- 新建： `script/audience/ranked_viewers/RankedViewerManager.gd`
- 新建： `config/audience/groups.cfg`
- 新建： `config/audience/ranked_viewers.cfg`
- 扩展： `test/unit/audience/test_audience_agent_architecture.gd`

- [ ] **步骤 1：新增配置样例**

创建 `config/audience/groups.cfg`:

```ini
[appearance]
display_name="颜值观众"
persona_prompt="你代表关注虚拟形象、表情和动作的观众群体。"
preference_prompt="你更容易被 Live2D 表情、可爱动作和角色一致性触发。"
priority=5

[dialogue]
display_name="对话观众"
persona_prompt="你代表关注主播回复质量、陪伴感和接梗能力的观众群体。"
preference_prompt="你更容易被认真回应、记忆连续性和自然对话触发。"
priority=8

[gameplay]
display_name="游戏观众"
persona_prompt="你代表关注游戏高光、失败和节目效果的观众群体。"
preference_prompt="你更容易被翻盘、挑战成功和节目效果触发。"
priority=5
```

创建 `config/audience/ranked_viewers.cfg`:

```ini
[fan_001]
display_name="单推老哥"
persona_prompt="你是一个嘴硬但很护主播的老粉。"
speech_style="短句，偶尔吐槽，打赏时会假装不在意。"
relationship_to_anchor="你从早期就关注主播，习惯在主播疲惫时支持她。"
memory_summary="主播上次认真感谢了你的支持。"
priority=15
income_level="comfortable"
session_budget=800
monthly_spend_limit=2000
disposable_budget=800
```

- [ ] **步骤 2：新增 Manager 配置测试**

追加：

```gdscript
func test_group_and_ranked_viewer_managers_load_config() -> void:
	var group_manager := AudienceGroupManager.new()
	group_manager.config_path = "res://config/audience/groups.cfg"
	group_manager.load_config()
	assert_eq(group_manager.groups.size(), 3)
	assert_true(group_manager.groups.has("appearance"))

	var ranked_manager := RankedViewerManager.new()
	ranked_manager.config_path = "res://config/audience/ranked_viewers.cfg"
	ranked_manager.load_config()
	assert_eq(ranked_manager.viewers.size(), 1)
	assert_true(ranked_manager.viewers.has("fan_001"))
```

- [ ] **步骤 3：实现 `AudienceGroupManager.gd`**

创建：

```gdscript
class_name AudienceGroupManager
extends Node

## 管理观众群体角色。

@export_file_path("*.cfg")
var config_path: String = "res://config/audience/groups.cfg"

var groups: Dictionary = {}


func load_config() -> void:
	groups.clear()
	var config := ConfigFile.new()
	var err := config.load(config_path)
	if err != OK:
		push_warning("观众群体配置加载失败: %s" % config_path)
		return
	for section: String in config.get_sections():
		var character := AudienceGroupCharacter.new()
		character.group_id = section
		character.display_name = str(config.get_value(section, "display_name", section))
		character.persona_prompt = str(config.get_value(section, "persona_prompt", ""))
		character.preference_prompt = str(config.get_value(section, "preference_prompt", ""))
		character.message_priority = int(config.get_value(section, "priority", 5))
		groups[section] = character


func get_group(group_id: String) -> AudienceGroupCharacter:
	return groups.get(group_id, null)
```

- [ ] **步骤 4：实现 `RankedViewerManager.gd`**

创建：

```gdscript
class_name RankedViewerManager
extends Node

## 管理榜上观众角色。

@export_file_path("*.cfg")
var config_path: String = "res://config/audience/ranked_viewers.cfg"

var viewers: Dictionary = {}


func load_config() -> void:
	viewers.clear()
	var config := ConfigFile.new()
	var err := config.load(config_path)
	if err != OK:
		push_warning("榜上观众配置加载失败: %s" % config_path)
		return
	for section: String in config.get_sections():
		var character := RankedViewerCharacter.new()
		character.viewer_id = section
		character.display_name = str(config.get_value(section, "display_name", section))
		character.persona_prompt = str(config.get_value(section, "persona_prompt", ""))
		character.speech_style = str(config.get_value(section, "speech_style", ""))
		character.relationship_to_anchor = str(config.get_value(section, "relationship_to_anchor", ""))
		character.memory_summary = str(config.get_value(section, "memory_summary", ""))
		character.message_priority = int(config.get_value(section, "priority", 15))
		character.wallet.income_level = str(config.get_value(section, "income_level", "normal"))
		character.wallet.session_budget = int(config.get_value(section, "session_budget", 300))
		character.wallet.monthly_spend_limit = int(config.get_value(section, "monthly_spend_limit", 1000))
		character.wallet.disposable_budget = int(config.get_value(section, "disposable_budget", 300))
		viewers[section] = character


func get_viewer(viewer_id: String) -> RankedViewerCharacter:
	return viewers.get(viewer_id, null)
```

- [ ] **步骤 5：运行管理器测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=managers_load_config -gexit
```

预期： PASS。

- [ ] **步骤 6：提交管理器**

```bash
git add script/audience/groups/AudienceGroupManager.gd script/audience/ranked_viewers/RankedViewerManager.gd config/audience/groups.cfg config/audience/ranked_viewers.cfg test/unit/audience/test_audience_agent_architecture.gd
git commit -m "feat: add audience agent managers"
```

## 任务 5：新增 AudienceDirector

**文件：**
- 新建： `script/audience/AudienceDirector.gd`
- 扩展： `test/unit/audience/test_audience_agent_architecture.gd`

- [ ] **步骤 1：新增 anchor_trigger 权限测试**

追加：

```gdscript
func test_audience_director_forwards_results_and_tracks_anchor_context() -> void:
	var director := AudienceDirector.new()
	add_child_autoqfree(director)
	watch_signals(director)

	var result := AudienceEventResult.ranked_viewer_message("单推老哥", "主播辛苦了", "fan_001", 15)
	director.publish_result(result)

	assert_signal_emitted_with_parameters(director, "barrage_ready", [
		"单推老哥",
		"主播辛苦了",
		{"type": "core_viewer", "viewer_id": "fan_001", "viewer_role": "ranked_viewer", "anchor_trigger": true, "anchor_priority": 15, "anchor_reason": "ranked_viewer_message"},
	])
	assert_eq(director.active_anchor_context.viewer_id, "fan_001")


func test_audience_director_receive_anchor_reply_builds_event() -> void:
	var director := AudienceDirector.new()
	director.active_anchor_context = {"viewer_id": "fan_001", "audience_group": "", "viewer_role": "ranked_viewer"}

	var event := director.receive_anchor_reply("谢谢你一直支持我")

	assert_eq(event.event_type, "anchor_reply_completed")
	assert_eq(event.source, "anchor")
	assert_eq(event.content_text, "谢谢你一直支持我")
	assert_eq(event.metadata.viewer_id, "fan_001")


func test_audience_director_can_reference_manager_child_nodes() -> void:
	var director := AudienceDirector.new()
	var group_manager := AudienceGroupManager.new()
	var ranked_manager := RankedViewerManager.new()
	group_manager.name = "AudienceGroupManager"
	ranked_manager.name = "RankedViewerManager"
	director.add_child(group_manager)
	director.add_child(ranked_manager)
	add_child_autoqfree(director)
	director._ready()

	assert_same(director.group_manager, group_manager)
	assert_same(director.ranked_viewer_manager, ranked_manager)
```

- [ ] **步骤 2：实现 `AudienceDirector.gd`**

创建：

```gdscript
class_name AudienceDirector
extends Node

## 观众经营系统调度入口。
## 只有本节点可以把观众结果发布到 BarrageHub，并记录主播回复上下文。

signal barrage_ready(user: String, text: String, metadata: Dictionary)

@export var audience_economy_enabled: bool = true
@export var legacy_core_audience_enabled: bool = false

var group_manager: AudienceGroupManager
var ranked_viewer_manager: RankedViewerManager
var active_anchor_context: Dictionary = {}
var session_stats: StreamSessionStats = StreamSessionStats.new()


func _ready() -> void:
	group_manager = get_node_or_null("AudienceGroupManager") as AudienceGroupManager
	ranked_viewer_manager = get_node_or_null("RankedViewerManager") as RankedViewerManager


func publish_result(result: AudienceEventResult) -> void:
	if result == null:
		return
	_apply_result_to_stats(result)
	if bool(result.metadata.get("anchor_trigger", false)):
		active_anchor_context = {
			"viewer_id": result.viewer_id,
			"audience_group": result.audience_group,
			"viewer_role": str(result.metadata.get("viewer_role", "")),
		}
	barrage_ready.emit(result.viewer_name, result.text, result.metadata)


func receive_anchor_reply(full_text: String) -> AudienceEvent:
	var event := AudienceEvent.new()
	event.event_type = "anchor_reply_completed"
	event.source = "anchor"
	event.content_text = full_text
	event.intensity_label = "normal"
	event.anchor_reply_quality_label = "normal"
	event.metadata = active_anchor_context.duplicate()
	return event


func _apply_result_to_stats(result: AudienceEventResult) -> void:
	match result.result_type:
		"follow":
			session_stats.apply_follow_delta(1)
		"gift":
			session_stats.apply_gift(result.gift_id, result.amount)
		"sc":
			session_stats.apply_sc(result.amount)
```

- [ ] **步骤 3：运行 Director 测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=audience_director -gexit
```

预期： PASS。

- [ ] **步骤 4：提交 director**

```bash
git add script/audience/AudienceDirector.gd test/unit/audience/test_audience_agent_architecture.gd
git commit -m "feat: add audience director"
```

## 任务 6：将 LiveStream 接入 AudienceDirector

**文件：**
- 修改： `script/livestream/LiveStream.gd`
- 修改： `scene/LiveStream.tscn`
- 扩展： `test/unit/audience/test_audience_agent_architecture.gd`

- [ ] **步骤 1：新增 `anchor_trigger` 的 LiveStream 行为测试**

追加一个使用小型 fake subclass 的纯分发测试：

```gdscript
class FakeLiveStream:
	extends LiveStream

	var enqueued: Array[Dictionary] = []

	func _enqueue_llm(user: String, text: String, priority: int) -> void:
		enqueued.append({"user": user, "text": text, "priority": priority})

	func _render_chat_line(_user: String, _text: String, _color: Color) -> void:
		pass

	func _spawn_danmaku(_text: String, _color: Color) -> void:
		pass


func test_livestream_only_enqueues_audience_events_with_anchor_trigger() -> void:
	var stream := FakeLiveStream.new()
	stream._on_barrage_received("群体", "普通弹幕", {"type": "normal"})
	stream._on_barrage_received("榜一", "主播辛苦了", {"type": "core_viewer", "anchor_trigger": true, "anchor_priority": 15})

	assert_eq(stream.enqueued.size(), 1)
	assert_eq(stream.enqueued[0].user, "榜一")
	assert_eq(stream.enqueued[0].priority, 15)


func test_livestream_accepts_audience_director_scene_signal() -> void:
	var stream := FakeLiveStream.new()
	stream._on_audience_director_barrage_ready("榜一", "主播辛苦了", {"type": "core_viewer", "anchor_trigger": true, "anchor_priority": 15})

	assert_eq(stream.enqueued.size(), 1)
	assert_eq(stream.enqueued[0].user, "榜一")
	assert_eq(stream.enqueued[0].priority, 15)
```

- [ ] **步骤 2：修改 `LiveStream.gd` 分发规则**

在 `_on_barrage_received()` 中保持 `player` 行为不变，将 `core_viewer` 的无条件入队替换为 `anchor_trigger` 门控：

```gdscript
		"core_viewer":
			_render_chat_line(user, text, Color(0.65, 0.95, 1.0))
			_spawn_danmaku(text, Color(0.65, 0.95, 1.0))
			if bool(metadata.get("anchor_trigger", true)):
				_enqueue_llm(user, text, int(metadata.get("anchor_priority", metadata.get("priority", 10))))
		"follow":
			_render_chat_line(user, "关注了直播间", Color(0.7, 1.0, 0.7))
```

默认值 `true` 用于保留旧 `CoreAudienceCharacter` 行为，直到场景开关将其禁用。

- [ ] **步骤 3：新增 `AudienceDirector` onready 与场景信号回调**

在其他 `@onready` 字段附近新增：

```gdscript
@onready var audience_director: AudienceDirector = %AudienceDirector
```

新增场景信号回调方法。`AudienceDirector.barrage_ready` 在场景中连接到该方法，脚本只负责转发业务逻辑：

```gdscript
func _on_audience_director_barrage_ready(user: String, text: String, metadata: Dictionary) -> void:
	_on_barrage_received(user, text, metadata)
```

把 `_init_vtuber()` 中的 VTuber 信号连接移到场景连接后，函数只保留节点存在性校验：

```gdscript
func _init_vtuber() -> void:
	if vtuber == null:
		push_warning("LiveStream 缺少虚拟主播节点")
```

把 `_connect_signals()` 中的 `barrage.barrage_received.connect(_on_barrage_received)` 删除，`Barrage.barrage_received` 改由场景连接到 `LiveStream._on_barrage_received()`。UI 按钮与输入框连接暂时保留在脚本中：

```gdscript
func _connect_signals() -> void:
	send_button.pressed.connect(_on_send_button_pressed)
	gift_button.pressed.connect(_on_gift_button_pressed)
	line_edit.text_submitted.connect(_on_line_edit_text_submitted)
```

在 `_on_vtuber_presentation_completed()` 中，位于 `barrage.notify_anchor_reply(full_text)` 之后、`_try_send_next_llm_message()` 之前添加：

```gdscript
	if audience_director != null:
		audience_director.receive_anchor_reply(full_text)
```

保留现有 `barrage.notify_anchor_reply(full_text)` 调用，用于旧逻辑兼容。

- [ ] **步骤 4：通过 Godot MCP / 编辑器连接场景节点与信号**

执行时使用 `godot-interactive`。先校准当前 MCP 工具面；若有节点与信号工具，优先使用 MCP 完成。向 `scene/LiveStream.tscn` 添加节点：

```text
直播间
└── AudienceDirector
    ├── AudienceGroupManager
    └── RankedViewerManager
```

节点属性：

```text
AudienceDirector:
  type: Node
  script: res://script/audience/AudienceDirector.gd
  unique_name_in_owner: true

AudienceGroupManager:
  type: Node
  parent: AudienceDirector
  script: res://script/audience/groups/AudienceGroupManager.gd
  unique_name_in_owner: true

RankedViewerManager:
  type: Node
  parent: AudienceDirector
  script: res://script/audience/ranked_viewers/RankedViewerManager.gd
  unique_name_in_owner: true
```

使用 Godot signal 连接功能保存以下连接：

```text
Barrage.barrage_received -> 直播间._on_barrage_received
AudienceDirector.barrage_ready -> 直播间._on_audience_director_barrage_ready
虚拟主播.presentation_completed -> 直播间._on_vtuber_presentation_completed
虚拟主播.response_error -> 直播间._on_vtuber_response_error
```

如果当前 Codex MCP wrapper 只暴露 `add_node` / `save_scene` 而没有 `connect_signal`，则用 MCP 添加节点，再在 Godot 编辑器 Inspector 的 Node/Signals 面板完成信号连接并保存场景。记录 fallback 原因：`当前 MCP wrapper 未暴露 connect_signal`。

编辑后预期：

```bash
rg -n 'AudienceDirector|AudienceGroupManager|RankedViewerManager|res://script/audience/AudienceDirector.gd|res://script/audience/groups/AudienceGroupManager.gd|res://script/audience/ranked_viewers/RankedViewerManager.gd|signal="barrage_ready"|signal="barrage_received"|signal="presentation_completed"|signal="response_error"' scene/LiveStream.tscn
```

输出包含三个观众节点、三个脚本资源，以及四条 `[connection ...]` 连接。

- [ ] **步骤 5：运行 LiveStream 分发测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gunit_test_name=livestream_only_enqueues -gexit
```

预期： PASS。

- [ ] **步骤 6：提交 LiveStream integration**

```bash
git add script/livestream/LiveStream.gd scene/LiveStream.tscn test/unit/audience/test_audience_agent_architecture.gd
git commit -m "feat: connect audience director to livestream"
```

## 任务 7：校验 Agent 架构

**文件：**
- 校验本计划涉及的所有文件。

- [ ] **步骤 1：运行 Agent 架构测试**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gtest=res://test/unit/audience/test_audience_agent_architecture.gd -gexit
```

预期： PASS，0 个失败.

- [ ] **步骤 2：运行观众测试套件**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://test/unit/audience/ -gexit
```

预期：现有 `CoreAudienceCharacter` 测试以及新增观众架构/数值测试全部 PASS。

- [ ] **步骤 3：运行解析检查**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/audience/AudienceDirector.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/audience/groups/AudienceGroupCharacter.gd
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/audience/ranked_viewers/RankedViewerCharacter.gd
```

预期： 每条命令退出码均为 `0`.

- [ ] **步骤 4：确认场景节点和信号连接已保存**

运行：

```bash
rg -n 'node name="AudienceDirector"|node name="AudienceGroupManager"|node name="RankedViewerManager"|signal="barrage_ready"|signal="barrage_received"|signal="presentation_completed"|signal="response_error"' scene/LiveStream.tscn
```

预期：输出包含 3 个观众系统节点和 4 条场景信号连接。

- [ ] **步骤 5：使用 Godot MCP 运行直播场景**

执行时使用 `godot-interactive` 和当前可用 MCP 工具。优先运行：

```text
mcp__godot__.run_project(projectPath="/Users/lagdadsli/Programming Project/cuicuisha", scene="res://scene/LiveStream.tscn")
```

预期：场景启动，编辑器或调试输出中没有 `AudienceDirector`、`AudienceGroupManager`、`RankedViewerManager`、信号连接、缺失节点相关错误。

如果当前 MCP 调用因额度、连接或工具缺口失败，记录具体原因；不得把未运行说成已通过。可在 Godot 编辑器中手动运行同一场景并收集日志作为替代证据。

- [ ] **步骤 6：确认没有重复的 LLM 路由系统**

运行：

```bash
rg -n 'model_routing|fast|balanced|strong|custom LLM|HTTPClient' script/audience config/audience
```

预期：无匹配，仅允许明确说明不要添加这些概念的注释匹配。

- [ ] **步骤 7：按需提交校验修复**

如果校验需要修复：

```bash
git add script/audience script/livestream/LiveStream.gd scene/LiveStream.tscn test/unit/audience config/audience
git commit -m "fix: validate audience agent architecture"
```

如果校验后没有文件变化，则跳过此提交。

## 手动验收清单

- [ ] 新观众角色继承 `BaseAICharacter`。
- [ ] `scene/LiveStream.tscn` 用 `AudienceDirector`、`AudienceGroupManager`、`RankedViewerManager` 节点表达观众系统架构。
- [ ] `Barrage.barrage_received`、`AudienceDirector.barrage_ready`、`虚拟主播.presentation_completed`、`虚拟主播.response_error` 均通过 Godot 场景信号连接保存。
- [ ] `AudienceDirector` 是唯一发布 `anchor_trigger=true` 的节点。
- [ ] `LiveStream` 仅在 `metadata.anchor_trigger == true` 时把非玩家观众消息送入主播 LLM 队列。
- [ ] 旧 `CoreAudienceCharacter` 通过默认 `core_viewer` 行为保持兼容。
- [ ] 新系统启用后不会形成两个观众循环递归触发主播。
- [ ] LLM prompt 构造中不出现公式系数或原始钱包数字。

## 自审

- 规格覆盖：覆盖 `2026-05-13-audience-agent-architecture-design.md` 中的 Agent 继承、JSON 协议、事件/结果协议、主播触发规则、模型等级复用、调用预算和旧逻辑迁移策略。
- 占位扫描：不应保留占位符 token 或未定义的实现占位。
- 类型一致性：class name 应与数值模型计划和架构规格保持一致。
