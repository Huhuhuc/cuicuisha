# Core Audience BarrageHub Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a BarrageHub node that owns both the local simulated barrage source and one LLM-driven core audience character, so the streamer only replies to the core audience and player input.

**Architecture:** `BarrageHub` is a lightweight livestream-domain coordinator under `LiveStream.tscn`. `LocalSimulator` remains a non-AI `BarrageSource`; `CoreAudienceCharacter` inherits `BaseAICharacter` and emits barrage events after its LLM completes. `LiveStream` connects only to `BarrageHub`, renders all barrage events, and only enqueues streamer LLM replies for `core_viewer` and `player`.

**Tech Stack:** Godot 4.6 GDScript, existing `BaseCharacterLLM.gd`, existing `LLMConnect` autoload, Godot text scene files, headless Godot validation. Per user instruction, this plan does not add GUT tests.

---

## File Structure

- Create: `config/audience.cfg`
  - Runtime configuration for the single core audience character.
- Create: `script/livestream/BarrageHub.gd`
  - Connects child barrage producers and forwards their events.
  - Starts/stops producers that expose `start()` / `stop()`.
  - Broadcasts streamer replies to children with `receive_anchor_reply()`.
- Create: `script/audience/CoreAudienceCharacter.gd`
  - Inherits `res://script/vtuber/BaseCharacterLLM.gd`.
  - Loads `config/audience.cfg`.
  - Generates one core viewer barrage message per LLM completion.
  - Maintains a small runtime state machine to prevent high-frequency recursion.
- Modify: `script/livestream/LiveStream.gd`
  - Replace direct `LocalSimulator` dependency with `BarrageHub`.
  - Route streamer replies back to `BarrageHub`.
  - Only enqueue LLM replies for `core_viewer` and `player`.
  - Remove affection logic from active flow; keep UI fields if scene cleanup is not part of this task.
- Modify: `scene/LiveStream.tscn`
  - Add `BarrageHub` as `%Barrage`.
  - Move/represent `LocalSimulator` as a child of `%Barrage`.
  - Add `CoreAudienceCharacter` as a child of `%Barrage`.
  - Add external resources for new scripts.

## Constraints

- Do not add GUT tests.
- Do not refactor `BaseCharacterLLM.gd`.
- Do not change `LLMConnect`, `LLMRequest`, or Provider loading.
- Do not remove existing user or generated uncommitted changes unless explicitly requested.
- Use Chinese doxygen-style Godot doc comments (`##`) for new documented members.
- Keep `CoreAudienceCharacter` as a `BaseAICharacter` subclass, not a `BarrageSource` subclass.

---

### Task 1: Add Core Audience Configuration

**Files:**
- Create: `config/audience.cfg`

- [ ] **Step 1: Create `config/audience.cfg`**

Add this exact file:

```ini
[core_viewer]
display_name="核心观众"
provider="deepseek"
model="deepseek-v4-flash"
min_cooldown=3.0
max_cooldown=8.0
max_memory_rounds=8
priority=10

[prompt]
system_prompt="你是直播间的一名核心观众。你会根据主播刚才的回复，发出自然、简短、有互动感的弹幕。只输出一条弹幕文本，不要输出动作描写、解释或多条候选。"

[seed]
initial_message="直播刚开始，请你作为核心观众发出第一条自然弹幕。"
reply_prefix="主播刚才回复你："
```

- [ ] **Step 2: Verify config file is readable**

Run:

```bash
sed -n '1,120p' config/audience.cfg
```

Expected:

- Output contains `[core_viewer]`, `[prompt]`, and `[seed]`.
- No API key or secret appears in the file.

- [ ] **Step 3: Commit**

```bash
git add config/audience.cfg
git commit -m "feat: add core audience config"
```

---

### Task 2: Add BarrageHub

**Files:**
- Create: `script/livestream/BarrageHub.gd`

- [ ] **Step 1: Create `script/livestream/BarrageHub.gd`**

Add this exact file:

```gdscript
class_name BarrageHub
extends Node

## 弹幕域汇聚节点。
## 负责连接所有子级弹幕生产者，并向直播间转发统一弹幕事件。

## 子级弹幕生产者生成消息时触发。
## [param user] 发言者名称。
## [param text] 弹幕文本。
## [param metadata] 弹幕元数据，至少包含 type。
signal barrage_received(user: String, text: String, metadata: Dictionary)


func _ready() -> void:
	_connect_child_sources()


## 启动所有具备 start() 方法的子级弹幕生产者。
func start() -> void:
	for child: Node in get_children():
		if child.has_method("start"):
			child.start()


## 停止所有具备 stop() 方法的子级弹幕生产者。
func stop() -> void:
	for child: Node in get_children():
		if child.has_method("stop"):
			child.stop()


## 将主播回复广播给具备 receive_anchor_reply() 方法的子级。
## [param full_text] 主播完整回复文本。
func notify_anchor_reply(full_text: String) -> void:
	for child: Node in get_children():
		if child.has_method("receive_anchor_reply"):
			child.receive_anchor_reply(full_text)


func _connect_child_sources() -> void:
	for child: Node in get_children():
		if child.has_signal("barrage_received"):
			child.barrage_received.connect(_on_child_barrage_received)


func _on_child_barrage_received(user: String, text: String, metadata: Dictionary) -> void:
	barrage_received.emit(user, text, metadata)
```

- [ ] **Step 2: Parse-check the script**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/livestream/BarrageHub.gd
```

Expected:

- Exit code `0`.
- No parse errors for `BarrageHub.gd`.

- [ ] **Step 3: Commit**

```bash
git add script/livestream/BarrageHub.gd
git commit -m "feat: add barrage hub"
```

---

### Task 3: Add CoreAudienceCharacter

**Files:**
- Create: `script/audience/CoreAudienceCharacter.gd`

- [ ] **Step 1: Create the audience script directory**

Run:

```bash
mkdir -p script/audience
```

- [ ] **Step 2: Create `script/audience/CoreAudienceCharacter.gd`**

Add this exact file:

```gdscript
class_name CoreAudienceCharacter
extends "res://script/vtuber/BaseCharacterLLM.gd"

## LLM 驱动的核心观众角色。
## 继承 BaseAICharacter 以复用 Provider、模型、对话历史和上下文压缩。

enum AudienceState {
	IDLE,
	GENERATING,
	WAITING_ANCHOR,
	COOLDOWN,
	ERROR_BACKOFF,
}

## 核心观众生成弹幕时触发。
## [param user] 观众显示名。
## [param text] 弹幕文本。
## [param metadata] 弹幕元数据。
signal barrage_received(user: String, text: String, metadata: Dictionary)

@export_file_path("*.cfg")
var config_path: String = "res://config/audience.cfg"

@export var display_name: String = "核心观众"
@export var min_cooldown: float = 3.0
@export var max_cooldown: float = 8.0
@export var max_memory_rounds: int = 8
@export var message_priority: int = 10

var _state: AudienceState = AudienceState.IDLE
var _initial_message: String = "直播刚开始，请你作为核心观众发出第一条自然弹幕。"
var _reply_prefix: String = "主播刚才回复你："
var _cooldown_timer: Timer = null


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_load_config()
	super._ready()
	if _provider != "" and _model != "":
		switch_provider(_provider, _model)
	_setup_cooldown_timer()


## 启动核心观众对话闭环。
func start() -> void:
	if _state != AudienceState.IDLE:
		return
	_generate_from_prompt(_initial_message)


## 停止核心观众生成。
func stop() -> void:
	if _cooldown_timer != null:
		_cooldown_timer.stop()
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null
	_state = AudienceState.IDLE


## 接收主播回复，并在冷却后生成下一条核心观众弹幕。
## [param full_text] 主播完整回复文本。
func receive_anchor_reply(full_text: String) -> void:
	if _state != AudienceState.WAITING_ANCHOR:
		return
	var trimmed := full_text.strip_edges()
	if trimmed.is_empty():
		_enter_error_backoff()
		return
	_state = AudienceState.COOLDOWN
	var wait_time := randf_range(min_cooldown, max_cooldown)
	_cooldown_timer.start(wait_time)
	history.append(LLMMessage.new("user", "%s%s" % [_reply_prefix, trimmed]))
	_trim_runtime_memory()


func _load_config() -> void:
	var config := ConfigFile.new()
	var err := config.load(config_path)
	if err != OK:
		push_warning("核心观众配置加载失败，使用默认值: %s" % config_path)
		system_prompt = "你是直播间的一名核心观众。只输出一条自然弹幕。"
		return

	display_name = str(config.get_value("core_viewer", "display_name", display_name))
	_provider = str(config.get_value("core_viewer", "provider", ""))
	_model = str(config.get_value("core_viewer", "model", ""))
	min_cooldown = float(config.get_value("core_viewer", "min_cooldown", min_cooldown))
	max_cooldown = float(config.get_value("core_viewer", "max_cooldown", max_cooldown))
	max_memory_rounds = int(config.get_value("core_viewer", "max_memory_rounds", max_memory_rounds))
	message_priority = int(config.get_value("core_viewer", "priority", message_priority))
	system_prompt = str(config.get_value("prompt", "system_prompt", "你是直播间的一名核心观众。只输出一条自然弹幕。"))
	_initial_message = str(config.get_value("seed", "initial_message", _initial_message))
	_reply_prefix = str(config.get_value("seed", "reply_prefix", _reply_prefix))


func _setup_cooldown_timer() -> void:
	_cooldown_timer = Timer.new()
	_cooldown_timer.one_shot = true
	_cooldown_timer.timeout.connect(_on_cooldown_timeout)
	add_child(_cooldown_timer)


func _generate_from_prompt(prompt: String) -> void:
	if _state == AudienceState.GENERATING:
		return
	_state = AudienceState.GENERATING
	send_message(prompt, message_priority)


func _on_cooldown_timeout() -> void:
	if _state != AudienceState.COOLDOWN:
		return
	_state = AudienceState.IDLE
	_generate_from_prompt("请根据刚才主播的回复，继续发一条自然、简短的弹幕。")


func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	var viewer_text := _sanitize_viewer_text(full_text)
	if viewer_text.is_empty():
		_enter_error_backoff()
		return
	_state = AudienceState.WAITING_ANCHOR
	_trim_runtime_memory()
	barrage_received.emit(display_name, viewer_text, {
		"type": "core_viewer",
		"priority": message_priority
	})


func _on_error(msg: String) -> void:
	super._on_error(msg)
	push_warning("核心观众 LLM 请求失败: %s" % msg)
	_enter_error_backoff()


func _enter_error_backoff() -> void:
	_state = AudienceState.ERROR_BACKOFF
	if _cooldown_timer != null:
		_cooldown_timer.start(max_cooldown)


func _sanitize_viewer_text(raw_text: String) -> String:
	var text := raw_text.strip_edges()
	text = text.replace("\n", " ")
	text = text.replace("\r", " ")
	if text.begins_with("\"") and text.ends_with("\"") and text.length() >= 2:
		text = text.substr(1, text.length() - 2).strip_edges()
	return text


func _trim_runtime_memory() -> void:
	var max_messages := maxi(1, max_memory_rounds) * 2 + 1
	while history.size() > max_messages:
		history.remove_at(1)
	if history_str.size() > 0:
		history_str.clear()
		for msg: LLMMessage in history:
			history_str.append(msg._to_string())
```

- [ ] **Step 3: Parse-check the script**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/audience/CoreAudienceCharacter.gd
```

Expected:

- Exit code `0`.
- No parse errors for `CoreAudienceCharacter.gd`.

- [ ] **Step 4: Commit**

```bash
git add script/audience/CoreAudienceCharacter.gd
git commit -m "feat: add core audience character"
```

---

### Task 4: Route LiveStream Through BarrageHub

**Files:**
- Modify: `script/livestream/LiveStream.gd`

- [ ] **Step 1: Replace the simulator reference with a BarrageHub reference**

In `script/livestream/LiveStream.gd`, replace:

```gdscript
@onready var simulator: LocalSimulator = %本地模拟器
```

with:

```gdscript
@onready var barrage: BarrageHub = %Barrage
```

- [ ] **Step 2: Update `_ready()` to start the hub**

Replace:

```gdscript
	simulator.start()
```

with:

```gdscript
	barrage.start()
```

- [ ] **Step 3: Update `_notification()` to stop the hub**

Replace:

```gdscript
	if what == NOTIFICATION_PREDELETE and simulator != null:
		simulator.stop()
```

with:

```gdscript
	if what == NOTIFICATION_PREDELETE and barrage != null:
		barrage.stop()
```

- [ ] **Step 4: Update signal connection**

Replace:

```gdscript
	simulator.barrage_received.connect(_on_barrage_received)
```

with:

```gdscript
	barrage.barrage_received.connect(_on_barrage_received)
```

- [ ] **Step 5: Restrict which barrage events trigger the streamer LLM**

Replace the whole `_on_barrage_received()` method with:

```gdscript
## 弹幕事件分发入口。根据 metadata.type 分流到对应的渲染和入队逻辑。
## 只有 core_viewer 和 player 会触发主播 LLM。
func _on_barrage_received(user: String, text: String, metadata: Dictionary) -> void:
	var event_type := str(metadata.get("type", "normal"))
	match event_type:
		"sc":
			_render_sc(user, text, int(metadata.get("amount", 0)))
			_render_chat_line(user, text, Color(1.0, 0.85, 0.25))
			_spawn_danmaku(text, Color(1.0, 0.85, 0.25))
		"gift":
			_render_gift(user, str(metadata.get("gift_id", text)))
		"player":
			_render_chat_line(user, text, Color.CYAN)
			_spawn_danmaku(text, Color.CYAN)
			_enqueue_llm(user, text, int(metadata.get("priority", 30)))
		"core_viewer":
			_render_chat_line(user, text, Color(0.65, 0.95, 1.0))
			_spawn_danmaku(text, Color(0.65, 0.95, 1.0))
			_enqueue_llm(user, text, int(metadata.get("priority", 10)))
		_:
			_render_chat_line(user, text, Color.WHITE)
			_spawn_danmaku(text, Color.WHITE)
```

- [ ] **Step 6: Notify BarrageHub when streamer presentation completes**

Replace:

```gdscript
func _on_vtuber_presentation_completed(full_text: String) -> void:
	_llm_busy = false
	_show_anchor_text(full_text)
	_try_send_next_llm_message()
```

with:

```gdscript
func _on_vtuber_presentation_completed(full_text: String) -> void:
	_llm_busy = false
	_show_anchor_text(full_text)
	if barrage != null:
		barrage.notify_anchor_reply(full_text)
	_try_send_next_llm_message()
```

- [ ] **Step 7: Parse-check `LiveStream.gd`**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/livestream/LiveStream.gd
```

Expected:

- Exit code `0`.
- No parse errors for `LiveStream.gd`.

- [ ] **Step 8: Commit**

```bash
git add script/livestream/LiveStream.gd
git commit -m "feat: route livestream through barrage hub"
```

---

### Task 5: Wire LiveStream Scene

**Files:**
- Modify: `scene/LiveStream.tscn`

- [ ] **Step 1: Add external script resources**

In `scene/LiveStream.tscn`, add these external resources near the existing script resources:

```ini
[ext_resource type="Script" path="res://script/livestream/BarrageHub.gd" id="4_barrage_hub"]
[ext_resource type="Script" path="res://script/audience/CoreAudienceCharacter.gd" id="5_core_audience"]
```

If the scene header has `load_steps`, increase it by `2`. If the header does not include `load_steps`, do not add it manually.

- [ ] **Step 2: Replace the root-level local simulator node with a Barrage container**

Replace this node:

```ini
[node name="本地模拟器" type="Node" parent="." unique_id=1072561377]
unique_name_in_owner = true
script = ExtResource("2_simulator")
```

with:

```ini
[node name="Barrage" type="Node" parent="." unique_id=1072561377]
unique_name_in_owner = true
script = ExtResource("4_barrage_hub")

[node name="本地模拟器" type="Node" parent="Barrage"]
script = ExtResource("2_simulator")

[node name="核心观众" type="Control" parent="Barrage"]
script = ExtResource("5_core_audience")
config_path = "res://config/audience.cfg"
```

- [ ] **Step 3: Validate scene references**

Run:

```bash
rg -n 'Barrage|本地模拟器|核心观众|BarrageHub|CoreAudienceCharacter|4_barrage_hub|5_core_audience' scene/LiveStream.tscn
```

Expected:

- Output contains `name="Barrage"`.
- Output contains `name="本地模拟器"`.
- Output contains `name="核心观众"`.
- Output contains both new external resource IDs.

- [ ] **Step 4: Open/check scene in headless Godot**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --quit
```

Expected:

- Exit code `0`.
- No parse error referencing `scene/LiveStream.tscn`, `BarrageHub.gd`, or `CoreAudienceCharacter.gd`.

- [ ] **Step 5: Commit**

```bash
git add scene/LiveStream.tscn
git commit -m "feat: wire core audience into livestream scene"
```

---

### Task 6: Manual Runtime Verification

**Files:**
- No file changes expected.

- [ ] **Step 1: Confirm branch and working tree**

Run:

```bash
git status --short --branch
```

Expected:

- Current branch is `dev-lagsli`.
- Only expected pre-existing unrelated local modifications remain.
- No unstaged changes from Tasks 1-5 remain.

- [ ] **Step 2: Run the main scene manually**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path .
```

Expected manual observations:

- The livestream scene opens.
- Background local barrage still appears.
- One core audience message appears after startup.
- The streamer replies to the core audience message.
- After streamer presentation completes, the core audience waits for cooldown and generates another message.
- Normal background barrage no longer triggers streamer replies.
- Player input still triggers streamer replies.

- [ ] **Step 3: Check console output**

Expected:

- No parse errors.
- No missing-node errors for `%Barrage`.
- No missing method errors for `notify_anchor_reply`.
- If `config/model_secrets.local.cfg` lacks API keys, LLM requests may fail; in that case the scene should show/log request failure without crashing.

- [ ] **Step 4: Push the implementation branch**

```bash
git push origin dev-lagsli
```

Expected:

- Push succeeds.
- `origin/dev-lagsli` contains the plan commit plus implementation commits.

---

## Final Acceptance Checklist

- [ ] `config/audience.cfg` exists and contains no secrets.
- [ ] `BarrageHub.gd` forwards child `barrage_received` signals.
- [ ] `CoreAudienceCharacter.gd` inherits `BaseAICharacter`.
- [ ] `CoreAudienceCharacter.gd` emits `metadata.type == "core_viewer"`.
- [ ] `LiveStream.gd` connects `%Barrage`, not `%本地模拟器`.
- [ ] `LiveStream.gd` only enqueues streamer LLM replies for `core_viewer` and `player`.
- [ ] `LiveStream.gd` calls `barrage.notify_anchor_reply(full_text)` after streamer presentation completes.
- [ ] `LiveStream.tscn` contains `Barrage` with child `本地模拟器` and child `核心观众`.
- [ ] Background `normal` barrage is visual-only.
- [ ] No GUT tests were added.
