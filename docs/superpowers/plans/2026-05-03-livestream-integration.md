# 直播间整合实现计划

> **给执行代理的要求：** 必须使用 `superpowers:subagent-driven-development`（推荐）或 `superpowers:executing-plans` 逐任务执行本计划。所有步骤使用复选框（`- [ ]`）追踪状态。

**目标：** 构建一个可运行的 Godot 直播间场景，将 `third_party/live-scene/` 的 UI 行为与 `scene/Vtuber.tscn` 整合，把弹幕事件送入 VTuber 的 LLM 管线，并在 Live2D 控制阶段完成后更新直播间 UI。

**架构：** 保持 `Vtuber.tscn` 作为可复用的 Live2D + LLM 预制体，新增 `LiveStream.tscn` 作为 Control 根节点和 UI 协调器。弹幕事件先进入轻量的事件源抽象，再由 `LiveStream.gd` 渲染 UI、管理好感度，并通过队列串行化会触发 LLM 的消息，避免普通弹幕取消正在进行的请求。

**技术栈：** Godot 4.6 GDScript、GDCubism 扩展、现有 `BaseCharacterLLM` 与 `Live2DController`、现有 `third_party/live-scene` UI 资产。

---

## 文件结构

- 新建：`script/livestream/BarrageSource.gd`
  - 弹幕事件源抽象契约。
  - 为普通弹幕、SC、礼物、玩家输入发出 `barrage_received(user, text, metadata)`。
- 新建：`script/livestream/LocalSimulator.gd`
  - 基于 Timer 的本地模拟源，用于模拟普通弹幕、SC 和礼物。
  - 复用 `third_party/live-scene/LiveScene.gd` 中的消息与礼物数据。
- 迁移：`third_party/live-scene/assets/*.svg` → `assets/livestream/`
  - 将直播间 UI 所需的 SVG 资产从 third_party 迁移到主项目 assets 目录。
  - 包括礼物图标、弹幕背景、SC 背景、直播框等 SVG 文件。
- 新建：`script/livestream/LiveStream.gd`
  - 根场景协调脚本。
  - 渲染弹幕列表、飘屏弹幕、SC 面板、礼物特效、好感度 UI 和字幕。
  - 持有 LLM 输入队列，避免活跃 VTuber 请求被后续弹幕意外取消。
  - 礼物图标引用迁移后的 `res://assets/livestream/` 路径。
- 新建：`scene/LiveStream.tscn`
  - 直播间主 Control 场景。
  - 在 `LiveFrame` 中实例化 `scene/Vtuber.tscn`。
- 修改：`script/vtuber/VtuberCharacter.gd`
  - 增加表现完成信号，信号在 Live2D 控制分析完成后触发。
  - 将 `label` 改为可选，让直播间 UI 持有字幕显示职责。
  - 增加供 `LiveStream.gd` 调用的公开提交方法。
- 修改：`scene/Vtuber.tscn`
  - 移除内置 `LineEdit` 及其信号连接。
  - 保留并隐藏内置 `Label`，作为兼容性兜底。
- 修改：`project.godot`
  - 场景验证通过后，将 `run/main_scene` 切换到 `scene/LiveStream.tscn`。

---

### 任务 1：新增弹幕事件源脚本

**文件：**
- 新建：`script/livestream/BarrageSource.gd`
- 新建：`script/livestream/LocalSimulator.gd`

- [ ] **步骤 1：创建 `script/livestream/BarrageSource.gd`**

使用以下完整文件内容：

```gdscript
class_name BarrageSource
extends Node

## 弹幕事件源基类。
## metadata.type 取值为 normal、sc、gift、player。
signal barrage_received(user: String, text: String, metadata: Dictionary)


## 启动事件源。
func start() -> void:
	pass


## 停止事件源。
func stop() -> void:
	pass
```

- [ ] **步骤 2：创建 `script/livestream/LocalSimulator.gd`**

使用以下完整文件内容：

```gdscript
class_name LocalSimulator
extends BarrageSource

@export_range(0.5, 30.0, 0.1)
var min_interval: float = 2.0

@export_range(0.5, 30.0, 0.1)
var max_interval: float = 5.0

var _timer: Timer

var _viewer_names: Array[String] = [
	"单推狂魔",
	"DD头子",
	"草上飞",
	"kksk酱",
	"贴贴狂魔",
	"棉花糖",
	"烤肉man",
	"混沌势",
	"清楚代表"
]

var _viewer_messages: Array[String] = [
	"草",
	"kksk",
	"贴贴！",
	"主播好清楚啊",
	"又是混沌的一天",
	"单推了单推了",
	"救命，主播太可爱了",
	"awsl",
	"只有我是DD吗？",
	"主播唱歌要命",
	"今天的直播也是满分！",
	"给大佬递茶",
	"打钱打钱"
]

var _sc_messages: Array[Dictionary] = [
	{"user": "单推老哥", "text": "红色SC！主播求你骂我一句", "amount": 1000},
	{"user": "石油王", "text": "打钱，不听歌，主播快去休息！", "amount": 2000},
	{"user": "结婚候补", "text": "这是明天的饭钱，拿去买好吃的！", "amount": 500},
	{"user": "DD之王", "text": "虽然我是DD，但我这一刻只爱你一个！", "amount": 800},
	{"user": "棉花糖达人", "text": "主播今天也辛苦了，早点休息哦", "amount": 300}
]

var _gift_ids: Array[String] = ["heart", "star", "gift_box", "rocket"]


func _ready() -> void:
	randomize()
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_timeout)
	add_child(_timer)


func start() -> void:
	_schedule_next()


func stop() -> void:
	if _timer != null:
		_timer.stop()


func _schedule_next() -> void:
	_timer.wait_time = randf_range(min_interval, max_interval)
	_timer.start()


func _on_timeout() -> void:
	var roll := randf()
	if roll > 0.95:
		var sc: Dictionary = _sc_messages.pick_random()
		barrage_received.emit(sc.user, sc.text, {
			"type": "sc",
			"amount": int(sc.amount),
			"priority": 20
		})
	elif roll > 0.85:
		var gift_id := _pick_gift_id()
		barrage_received.emit(_viewer_names.pick_random(), gift_id, {
			"type": "gift",
			"gift_id": gift_id,
			"priority": 0
		})
	else:
		barrage_received.emit(_viewer_names.pick_random(), _viewer_messages.pick_random(), {
			"type": "normal",
			"priority": 1
		})

	_schedule_next()


func _pick_gift_id() -> String:
	var weight_roll := randf()
	if weight_roll > 0.98:
		return "rocket"
	if weight_roll > 0.90:
		return "gift_box"
	if weight_roll > 0.60:
		return "star"
	return "heart"
```

- [ ] **步骤 3：运行解析验证**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/livestream/LocalSimulator.gd
```

预期：命令退出码为 `0`，且 `BarrageSource.gd` 与 `LocalSimulator.gd` 没有解析错误。

- [ ] **步骤 4：提交**

```bash
git add script/livestream/BarrageSource.gd script/livestream/LocalSimulator.gd
git commit -m "feat: add livestream barrage sources"
```

---

### 任务 2：使 VTuber 预制体适配直播间

**文件：**
- 修改：`script/vtuber/VtuberCharacter.gd`
- 修改：`scene/Vtuber.tscn`

- [ ] **步骤 1：更新 `script/vtuber/VtuberCharacter.gd`**

用以下实现替换整个文件：

```gdscript
## 虚拟主播类，挂载到 vtuber 场景下。
##
## 管理两阶段 LLM 管线：对话完成后触发控制 LLM，
## 两阶段均完成后同步呈现文本和 Live2D 表情/动作。
@tool
extends "res://script/vtuber/BaseCharacterLLM.gd"

@export_file_path("*.cfg")
var config_path: String = "res://config/vtuber_config.cfg"

@export var label: Label

## Live2D 表现阶段完成后触发，供父级 UI 更新最终字幕。
signal presentation_completed(full_text: String)

## Live2D 控制器实例，无模型节点时为 null。
var _live2d_controller: Live2DController = null

## 第一阶段流式文本缓冲，两阶段完成后统一输出到 UI。
var _response_buffer: String = ""


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	var config: ConfigFile = ConfigFile.new()
	config.load(config_path)
	self.system_prompt = config.get_value("prompt", "default_system_prompt")
	super._ready()

	_live2d_controller = get_node_or_null("GDCubismUserModel/Live2dController")


## 从外部 UI 提交用户或弹幕文本。
func submit_chat_message(new_text: String, priority: int = 0) -> void:
	print("输入: %s" % new_text)
	_response_buffer = ""
	if label != null:
		label.text = "响应中...."
	send_message(new_text, priority)


func _on_line_edit_text_submitted(new_text: String) -> void:
	submit_chat_message(new_text)


func _on_chunk_received(delta: String) -> void:
	_response_buffer += delta


func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, _finish_reason, usage)

	if _live2d_controller != null:
		var recent: Array = []
		var rounds: int = _live2d_controller._context_rounds
		var start_idx: int = maxi(1, history.size() - rounds * 2)
		for i: int in range(start_idx, history.size()):
			recent.append(history[i])
		_live2d_controller.analyze_and_apply(full_text, system_prompt, recent, _on_control_complete)
	else:
		_finish_presentation()


## 控制阶段完成回调。两阶段均完成，文本和表情同步呈现。
## [param error_msg] 错误信息，空字符串表示成功。
func _on_control_complete(error_msg: String = "") -> void:
	if error_msg != "":
		push_warning("Live2D控制失败: %s，仅输出文本" % error_msg)
	_finish_presentation()


func _finish_presentation() -> void:
	var final_text := _response_buffer
	if label != null:
		label.text = final_text
	_response_buffer = ""
	presentation_completed.emit(final_text)
```

- [ ] **步骤 2：更新 `scene/Vtuber.tscn`**

移除 `LineEdit` 节点块，以及以下连接：

```text
[connection signal="text_submitted" from="LineEdit" to="." method="_on_line_edit_text_submitted"]
```

保留 `Label` 节点，并在它的节点块中添加 `visible = false` 将其隐藏：

```text
[node name="Label" type="Label" parent="." unique_id=378291095]
visible = false
offset_left = 639.0
offset_top = 56.0
offset_right = 937.0
offset_bottom = 309.0
text = "等待响应...."
autowrap_mode = 3
```

- [ ] **步骤 3：验证内置 LineEdit 已移除**

运行：

```bash
rg -n 'LineEdit|text_submitted' scene/Vtuber.tscn script/vtuber/VtuberCharacter.gd
```

预期：输出只在 `script/vtuber/VtuberCharacter.gd` 中包含 `_on_line_edit_text_submitted`；`scene/Vtuber.tscn` 中没有 `LineEdit` 或 `text_submitted` 匹配项。

- [ ] **步骤 4：运行解析验证**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/vtuber/VtuberCharacter.gd
```

预期：命令退出码为 `0`，没有解析错误。

- [ ] **步骤 5：提交**

```bash
git add script/vtuber/VtuberCharacter.gd scene/Vtuber.tscn
git commit -m "feat: make vtuber prefab reusable in livestream"
```

---

### 任务 3：迁移直播间资产

**文件：**
- 迁移：`third_party/live-scene/assets/*.svg` → `assets/livestream/`

- [ ] **步骤 1：创建目标目录并复制资产**

运行：

```bash
mkdir -p assets/livestream
cp third_party/live-scene/assets/heart.svg assets/livestream/
cp third_party/live-scene/assets/star.svg assets/livestream/
cp third_party/live-scene/assets/gift.svg assets/livestream/
cp third_party/live-scene/assets/rocket.svg assets/livestream/
cp third_party/live-scene/assets/bullet_bg.svg assets/livestream/
cp third_party/live-scene/assets/sc_bg.svg assets/livestream/
cp third_party/live-scene/assets/live_frame.svg assets/livestream/
```

- [ ] **步骤 2：验证资产已复制**

运行：

```bash
ls assets/livestream/
```

预期：输出包含 `heart.svg`、`star.svg`、`gift.svg`、`rocket.svg`、`bullet_bg.svg`、`sc_bg.svg`、`live_frame.svg` 共 7 个文件。

- [ ] **步骤 3：提交**

```bash
git add assets/livestream/
git commit -m "feat: migrate livestream SVG assets to main project"
```

---

### 任务 4：新增直播间协调脚本

**前置：** 任务 3 已完成（资产已迁移到 `assets/livestream/`）。

**文件：**
- 新建：`script/livestream/LiveStream.gd`

- [ ] **步骤 1：创建 `script/livestream/LiveStream.gd`**

使用以下完整文件内容：

```gdscript
extends Control

const VTUBER_SCENE := preload("res://scene/Vtuber.tscn")

@onready var info_bar: Label = %InfoBar
@onready var affection_bar: ProgressBar = %AffectionBar
@onready var affection_label: Label = %AffectionLabel
@onready var live_frame: Control = %LiveFrame
@onready var barrage_overlay: Control = %BarrageOverlay
@onready var subtitle_area: Label = %SubtitleArea
@onready var sc_msg_area: VBoxContainer = %SCMsgArea
@onready var chat_display: ScrollContainer = %ChatDisplay
@onready var chat_list: VBoxContainer = %ChatList
@onready var line_edit: LineEdit = %LineEdit
@onready var send_button: Button = %SendButton
@onready var gift_button: Button = %GiftButton
@onready var simulator: LocalSimulator = %LocalSimulator

var gift_types := {
	"heart": {"name": "小爱心", "icon": "res://assets/livestream/heart.svg", "price": 10, "affection": 2},
	"star": {"name": "闪耀星星", "icon": "res://assets/livestream/star.svg", "price": 50, "affection": 10},
	"gift_box": {"name": "超级礼盒", "icon": "res://assets/livestream/gift.svg", "price": 200, "affection": 50},
	"rocket": {"name": "大火箭", "icon": "res://assets/livestream/rocket.svg", "price": 1000, "affection": 200}
}

var affection_points: int = 0
var _vtuber: Node = null
var _llm_busy: bool = false
var _message_queue: Array[Dictionary] = []


func _ready() -> void:
	randomize()
	_spawn_vtuber()
	_connect_signals()
	_update_ui()
	simulator.start()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and simulator != null:
		simulator.stop()


func _spawn_vtuber() -> void:
	_vtuber = VTUBER_SCENE.instantiate()
	live_frame.add_child(_vtuber)
	_position_vtuber()
	live_frame.resized.connect(_position_vtuber)
	if _vtuber.has_signal("presentation_completed"):
		_vtuber.presentation_completed.connect(_on_vtuber_presentation_completed)
	if _vtuber.has_signal("response_error"):
		_vtuber.response_error.connect(_on_vtuber_response_error)


func _position_vtuber() -> void:
	if _vtuber == null:
		return
	_vtuber.position = Vector2(live_frame.size.x * 0.5, live_frame.size.y * 0.62)
	var base_height := 1080.0
	var scale_factor: float = maxf(0.08, live_frame.size.y / base_height * 0.18)
	_vtuber.scale = Vector2(scale_factor, scale_factor)


func _connect_signals() -> void:
	send_button.pressed.connect(_on_send_button_pressed)
	gift_button.pressed.connect(_on_gift_button_pressed)
	line_edit.text_submitted.connect(_on_line_edit_text_submitted)
	simulator.barrage_received.connect(_on_barrage_received)


func _update_ui() -> void:
	info_bar.text = "主播: 虚拟女孩 | 在线人数: 1234 | Token: 500 | 时长: 00:12:34"
	affection_bar.value = affection_points
	affection_label.text = "好感度: %d" % affection_points


func _on_barrage_received(user: String, text: String, metadata: Dictionary) -> void:
	var event_type := str(metadata.get("type", "normal"))
	match event_type:
		"sc":
			_render_sc(user, text, int(metadata.get("amount", 0)))
			_render_chat_line(user, text, Color(1.0, 0.85, 0.25))
			_spawn_danmaku(text, Color(1.0, 0.85, 0.25))
			_add_affection(int(metadata.get("amount", 0)) / 10)
			_enqueue_llm(user, text, int(metadata.get("priority", 20)))
		"gift":
			_render_gift(user, str(metadata.get("gift_id", text)))
		"player":
			_render_chat_line(user, text, Color.CYAN)
			_spawn_danmaku(text, Color.CYAN)
			_enqueue_llm(user, text, int(metadata.get("priority", 30)))
		_:
			_render_chat_line(user, text, Color.WHITE)
			_spawn_danmaku(text, Color.WHITE)
			_enqueue_llm(user, text, int(metadata.get("priority", 1)))


func _render_chat_line(user: String, text: String, color: Color) -> void:
	var label := Label.new()
	label.text = "%s: %s" % [user, text]
	label.modulate = color
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chat_list.add_child(label)
	await get_tree().process_frame
	chat_display.scroll_vertical = chat_display.get_v_scroll_bar().max_value


func _spawn_danmaku(text: String, color: Color) -> void:
	var label := Label.new()
	label.text = text
	label.modulate = color
	label.add_theme_constant_override("outline_size", 2)
	barrage_overlay.add_child(label)

	var container_height := maxf(80.0, barrage_overlay.size.y)
	var random_y := randf_range(20.0, container_height - 40.0)
	label.position = Vector2(barrage_overlay.size.x, random_y)

	var duration := randf_range(4.0, 6.0)
	var tween := create_tween()
	tween.tween_property(label, "position:x", -label.size.x - 500.0, duration)
	tween.finished.connect(func() -> void: label.queue_free())


func _render_sc(user: String, text: String, amount: int) -> void:
	var sc_panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	var bg_color := Color(0.1, 0.5, 0.8, 0.9)
	if amount >= 1000:
		bg_color = Color(0.8, 0.2, 0.2, 0.9)
	elif amount >= 500:
		bg_color = Color(0.9, 0.5, 0.1, 0.9)
	elif amount >= 100:
		bg_color = Color(0.8, 0.7, 0.1, 0.9)
	style.bg_color = bg_color
	style.set_corner_radius_all(5)
	style.border_width_left = 4
	style.border_color = Color(1, 1, 1, 0.3)
	sc_panel.add_theme_stylebox_override("panel", style)

	var v_box := VBoxContainer.new()
	var name_label := Label.new()
	name_label.text = "￥%d | %s" % [amount, user]
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.modulate = Color(1, 1, 1, 0.8)
	var content_label := Label.new()
	content_label.text = text
	content_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content_label.add_theme_font_size_override("font_size", 16)

	v_box.add_child(name_label)
	v_box.add_child(content_label)
	sc_panel.add_child(v_box)
	sc_msg_area.add_child(sc_panel)


func _render_gift(user: String, gift_id: String) -> void:
	if not gift_types.has(gift_id):
		gift_id = "heart"
	var gift: Dictionary = gift_types[gift_id]
	_add_affection(int(gift.affection))
	_render_chat_line(user, "赠送了%s" % str(gift.name), Color(1.0, 0.5, 0.9))

	var icon := TextureRect.new()
	if FileAccess.file_exists(str(gift.icon)):
		icon.texture = load(str(gift.icon))
	else:
		icon.texture = load("res://icon.svg")
	icon.custom_minimum_size = Vector2(64, 64)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	barrage_overlay.add_child(icon)

	icon.position = Vector2(barrage_overlay.size.x * 0.5 - 32.0, barrage_overlay.size.y)
	var target_scale := 1.5
	if int(gift.price) >= 1000:
		target_scale = 3.0
	elif int(gift.price) >= 200:
		target_scale = 2.0

	var tween := create_tween().set_parallel(true)
	tween.tween_property(icon, "position:y", barrage_overlay.size.y * 0.5 - 32.0 * target_scale, 1.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(icon, "scale", Vector2(target_scale, target_scale), 0.5)

	await get_tree().create_timer(1.5).timeout
	var fade := create_tween()
	fade.tween_property(icon, "modulate:a", 0.0, 0.5)
	fade.finished.connect(func() -> void: icon.queue_free())


func _add_affection(points: int) -> void:
	affection_points = clampi(affection_points + points, 0, 100)
	_update_ui()


func _enqueue_llm(user: String, text: String, priority: int) -> void:
	_message_queue.append({
		"user": user,
		"text": text,
		"priority": priority
	})
	_message_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.priority) > int(b.priority)
	)
	_try_send_next_llm_message()


func _try_send_next_llm_message() -> void:
	if _llm_busy or _message_queue.is_empty() or _vtuber == null:
		return
	var item: Dictionary = _message_queue.pop_front()
	_llm_busy = true
	subtitle_area.text = "响应中...."
	var content := "%s: %s" % [str(item.user), str(item.text)]
	if _vtuber.has_method("submit_chat_message"):
		_vtuber.submit_chat_message(content, int(item.priority))
	else:
		_vtuber.send_message(content, int(item.priority))


func _on_vtuber_presentation_completed(full_text: String) -> void:
	_llm_busy = false
	_show_anchor_text(full_text)
	_try_send_next_llm_message()


func _on_vtuber_response_error(msg: String) -> void:
	_llm_busy = false
	subtitle_area.text = "响应异常: %s" % msg
	_try_send_next_llm_message()


func _show_anchor_text(text: String) -> void:
	subtitle_area.text = text
	subtitle_area.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(subtitle_area, "modulate:a", 1.0, 0.3)


func _on_send_button_pressed() -> void:
	var text := line_edit.text.strip_edges()
	if text.is_empty():
		return
	line_edit.clear()
	_on_barrage_received("我", text, {"type": "player", "priority": 30})


func _on_line_edit_text_submitted(new_text: String) -> void:
	var text := new_text.strip_edges()
	if text.is_empty():
		return
	line_edit.clear()
	_on_barrage_received("我", text, {"type": "player", "priority": 30})


func _on_gift_button_pressed() -> void:
	var keys := gift_types.keys()
	_on_barrage_received("我", keys.pick_random(), {"type": "gift", "gift_id": keys.pick_random()})
```

- [ ] **步骤 2：修正送礼按钮的随机选择**

在 `_on_gift_button_pressed()` 中，将末尾函数替换为以下版本，确保渲染使用的礼物 ID 稳定一致：

```gdscript
func _on_gift_button_pressed() -> void:
	var keys := gift_types.keys()
	var gift_id: String = keys.pick_random()
	_on_barrage_received("我", gift_id, {"type": "gift", "gift_id": gift_id})
```

- [ ] **步骤 3：运行解析验证**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/livestream/LiveStream.gd
```

预期：命令退出码为 `0`，没有解析错误。

- [ ] **步骤 4：提交**

```bash
git add script/livestream/LiveStream.gd
git commit -m "feat: add livestream coordinator"
```

---

### 任务 5：新增直播间主场景

**文件：**
- 新建：`scene/LiveStream.tscn`

- [ ] **步骤 1：创建 `scene/LiveStream.tscn`**

使用以下完整场景文件内容：

```text
[gd_scene load_steps=3 format=3 uid="uid://livestream_main_scene"]

[ext_resource type="Script" path="res://script/livestream/LiveStream.gd" id="1_livestream"]
[ext_resource type="Script" path="res://script/livestream/LocalSimulator.gd" id="2_simulator"]

[node name="LiveStreamUI" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
script = ExtResource("1_livestream")

[node name="Background" type="ColorRect" parent="."]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
color = Color(0.06, 0.07, 0.08, 1)

[node name="HBoxContainer" type="HBoxContainer" parent="."]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
offset_left = 10.0
offset_top = 10.0
offset_right = -10.0
offset_bottom = -10.0
grow_horizontal = 2
grow_vertical = 2
theme_override_constants/separation = 15

[node name="LeftPanel" type="VBoxContainer" parent="HBoxContainer"]
layout_mode = 2
size_flags_horizontal = 3
theme_override_constants/separation = 10

[node name="InfoBar" type="Label" parent="HBoxContainer/LeftPanel"]
unique_name_in_owner = true
layout_mode = 2
theme_override_font_sizes/font_size = 18
text = "主播信息栏"

[node name="AffectionBar" type="ProgressBar" parent="HBoxContainer/LeftPanel"]
unique_name_in_owner = true
custom_minimum_size = Vector2(0, 20)
layout_mode = 2
max_value = 100.0
show_percentage = false

[node name="AffectionLabel" type="Label" parent="HBoxContainer/LeftPanel/AffectionBar"]
unique_name_in_owner = true
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
theme_override_colors/font_shadow_color = Color(0, 0, 0, 1)
theme_override_font_sizes/font_size = 14
text = "好感度: 0"
horizontal_alignment = 1
vertical_alignment = 1

[node name="LiveFrame" type="Control" parent="HBoxContainer/LeftPanel"]
unique_name_in_owner = true
clip_contents = true
custom_minimum_size = Vector2(0, 640)
layout_mode = 2
size_flags_vertical = 3

[node name="SubtitleArea" type="Label" parent="HBoxContainer/LeftPanel"]
unique_name_in_owner = true
custom_minimum_size = Vector2(0, 80)
layout_mode = 2
theme_override_font_sizes/font_size = 24
text = "主播回话区域"
horizontal_alignment = 1
vertical_alignment = 1
autowrap_mode = 2

[node name="RightPanel" type="VBoxContainer" parent="HBoxContainer"]
custom_minimum_size = Vector2(350, 0)
layout_mode = 2
theme_override_constants/separation = 10

[node name="SCHeader" type="Label" parent="HBoxContainer/RightPanel"]
layout_mode = 2
text = "醒目留言 (SC)"

[node name="SCMsgArea" type="VBoxContainer" parent="HBoxContainer/RightPanel"]
unique_name_in_owner = true
custom_minimum_size = Vector2(0, 100)
layout_mode = 2
theme_override_constants/separation = 5

[node name="HSeparator" type="HSeparator" parent="HBoxContainer/RightPanel"]
layout_mode = 2

[node name="ChatHeader" type="Label" parent="HBoxContainer/RightPanel"]
layout_mode = 2
text = "弹幕列表"

[node name="ChatDisplay" type="ScrollContainer" parent="HBoxContainer/RightPanel"]
unique_name_in_owner = true
layout_mode = 2
size_flags_vertical = 3
horizontal_scroll_mode = 0

[node name="ChatList" type="VBoxContainer" parent="HBoxContainer/RightPanel/ChatDisplay"]
unique_name_in_owner = true
layout_mode = 2
size_flags_horizontal = 3
size_flags_vertical = 3
theme_override_constants/separation = 5

[node name="InputArea" type="HBoxContainer" parent="HBoxContainer/RightPanel"]
layout_mode = 2
theme_override_constants/separation = 10

[node name="LineEdit" type="LineEdit" parent="HBoxContainer/RightPanel/InputArea"]
unique_name_in_owner = true
layout_mode = 2
size_flags_horizontal = 3
placeholder_text = "输入弹幕..."

[node name="SendButton" type="Button" parent="HBoxContainer/RightPanel/InputArea"]
unique_name_in_owner = true
layout_mode = 2
text = "发送"

[node name="GiftButton" type="Button" parent="HBoxContainer/RightPanel/InputArea"]
unique_name_in_owner = true
layout_mode = 2
text = "送礼"

[node name="BarrageOverlay" type="Control" parent="."]
unique_name_in_owner = true
clip_contents = true
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
mouse_filter = 2
z_index = 10

[node name="LocalSimulator" type="Node" parent="."]
unique_name_in_owner = true
script = ExtResource("2_simulator")
```

- [ ] **步骤 2：验证必需唯一节点存在**

运行：

```bash
rg -n 'unique_name_in_owner = true|name="(LiveFrame|BarrageOverlay|LocalSimulator|SubtitleArea|LineEdit|SendButton|GiftButton)"' scene/LiveStream.tscn
```

预期：输出包含 `LiveFrame`、`BarrageOverlay`、`LocalSimulator`、`SubtitleArea`、`LineEdit`、`SendButton` 和 `GiftButton`。

- [ ] **步骤 3：运行场景解析验证**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --scene res://scene/LiveStream.tscn
```

预期：命令退出码为 `0`，没有场景解析错误。

- [ ] **步骤 4：提交**

```bash
git add scene/LiveStream.tscn
git commit -m "feat: add livestream main scene"
```

---

### 任务 6：切换主场景并执行验收验证

**文件：**
- 修改：`project.godot`

- [ ] **步骤 1：查找 `scene/LiveStream.tscn` 生成的 UID**

运行：

```bash
rg -n 'LiveStream.tscn' .godot/uid_cache.bin scene/LiveStream.tscn project.godot
```

预期：如果 Godot 已生成 uid 缓存条目，则记录该 UID；如果没有缓存条目，则在 `project.godot` 中使用显式路径形式。

- [ ] **步骤 2：更新 `project.godot` 主场景**

替换：

```text
run/main_scene="uid://cpl6u0vtyp5hq"
```

为：

```text
run/main_scene="res://scene/LiveStream.tscn"
```

- [ ] **步骤 3：运行完整项目解析验证**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --quit-after 3
```

预期：命令退出码为 `0`。可接受的运行时警告仅限 provider/API 配置警告；解析错误、节点缺失错误、脚本缺失错误都判定该步骤不通过。

- [ ] **步骤 4：验证直播间队列不会取消活跃请求**

运行：

```bash
rg -n '_llm_busy|_message_queue|presentation_completed|submit_chat_message' script/livestream/LiveStream.gd script/vtuber/VtuberCharacter.gd
```

预期：输出包含 `_llm_busy`、`_message_queue`、`presentation_completed` 和 `submit_chat_message`。

- [ ] **步骤 5：验证资产路径在主项目内可解析**

运行：

```bash
rg -n 'assets/livestream/(heart|star|gift|rocket)\\.svg' script/livestream/LiveStream.gd
```

预期：输出包含 `heart.svg`、`star.svg`、`gift.svg` 和 `rocket.svg` 四个路径（指向 `assets/livestream/`）。

- [ ] **步骤 6：提交**

```bash
git add project.godot
git commit -m "chore: launch livestream scene by default"
```

---

## 手动验收清单

- [ ] 启动项目后打开 `LiveStreamUI`，而不是 `Entry`。
- [ ] VTuber 模型出现在 `LiveFrame` 内。
- [ ] 模拟普通弹幕出现在右侧弹幕列表中，并以飘屏文本形式出现。
- [ ] 模拟 SC 出现在 SC 面板、弹幕列表和飘屏文本中。
- [ ] 模拟礼物会增加好感度并渲染礼物特效，但不会触发 LLM。
- [ ] 玩家按 Enter 提交的文本会显示为玩家弹幕，并触发 LLM。
- [ ] 当一个 VTuber 回复仍在进行时，后续会触发 LLM 的弹幕进入队列，而不是取消当前回复。
- [ ] `SubtitleArea` 由 `presentation_completed` 更新，更新时间点在 Live2D 控制分析完成之后。
- [ ] `scene/Entry.tscn` 保留，用于开发和调试。

## 自检

规格覆盖：
- 弹幕事件源架构由任务 1 覆盖。
- VTuber 预制体整合由任务 2 和任务 5 覆盖。
- 资产迁移由任务 3 覆盖。
- 直播间 UI 整合由任务 4 和任务 5 覆盖。
- SC、礼物、玩家输入、好感度和飘屏弹幕行为由任务 4 覆盖。
- 主场景切换由任务 6 覆盖。

占位内容扫描：
- 不保留占位标记或未定义的实现步骤。

类型一致性：
- `LocalSimulator` 继承 `BarrageSource`。
- `LiveStream.gd` 将 `%LocalSimulator` 视为 `LocalSimulator`。
- `VtuberCharacter.gd` 暴露 `submit_chat_message(content, priority)` 和 `presentation_completed(full_text)`，两者均由 `LiveStream.gd` 使用。
