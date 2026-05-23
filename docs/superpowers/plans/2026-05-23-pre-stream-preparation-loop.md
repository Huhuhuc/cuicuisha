# 直播前整备与直播闭环 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 按 spec 实现直播前整备页、一级身体区域菜单、右侧二级菜单、平滑放大交互，以及“整备 → 直播 → 结束直播 → 返回整备”的最小闭环。

**Architecture:** 新增 `scene/PreStreamPreparation.tscn` 作为应用入口，整备页通过独立状态模型维护一级区域、二级菜单和本场配置。主界面使用 Control UI；镜头感不使用 `Camera2D`，而是在左侧固定 `Control` 裁剪视口内放置一个不受 Container 直接管理的自由 `Control` 作为伪相机层，由 Tween 调整该层的 `position` / `scale`。现有 `scene/LiveStream.tscn` 保持直播运行职责，只新增最小结束入口返回整备页。场景 `.tscn` 创建和 Inspector 属性优先使用 Godot MCP Native，无法使用 MCP 时再记录 fallback 并手工编辑。

**Tech Stack:** Godot 4.6, GDScript, Control UI, Tween, GUT, Godot MCP Native

**Spec:** `docs/superpowers/specs/2026-05-20-pre-stream-preparation-interface-design.md`

---

## Execution Rules

- 执行前先确认工作区状态，不要覆盖用户已有改动。当前已知可能存在无关改动：`.github/workflows/update-cuicuisha-asset.yml` 删除状态；本计划不触碰该文件。
- 场景节点创建、节点属性调整、信号绑定优先使用 `godot-interactive` 和 Godot MCP Native。若当前会话未暴露 `mcp__godot__*` 工具，记录 fallback 原因后再编辑 `.tscn`。
- GDScript 文件按现有项目风格：`class_name`、类型标注、中文说明注释、Tab 缩进。
- 不要把需要 Tween 的 `Control` 作为 `Container` 的直接子节点。`PanelContainer` / `HBoxContainer` / `VBoxContainer` 只负责固定布局；被缩放的伪相机层必须是普通 `Control` 的子节点。
- 不要为整备页主界面引入 `Node2D` + `Camera2D` 作为默认方案。`Camera2D` 适合 2D 世界视口；本界面主体是 GUI，右侧二级菜单和底部按钮必须保持屏幕空间稳定。
- 不要为了这版整备页使用 `SubViewportContainer`。它适合隔离独立 2D/3D 世界或特殊渲染，但会增加输入转发、尺寸同步和文字清晰度问题；v1 的身体示意和连线用 `Control._draw()` 足够。
- 不实现完整记忆编辑、完整换装库存、模型购买、插件商店、直播结算报告、复杂 Token 成本模拟。
- 所有提交步骤只提交本任务相关文件，不提交 `.superpowers/` 草稿目录或无关工作流改动。

## Godot UI / 2D 节点选择

本计划采用 **Control-only 伪相机**：

```text
左侧整备区 (PanelContainer)       # Container 负责响应式布局
└── 身体镜头视口 (Control)        # 固定尺寸、clip_contents = true，不做 Tween
    └── 身体镜头内容 (Control)    # 自由 Transform 层，Tween position / scale
        └── 身体区域画布 (Control) [PreparationBodyCanvas.gd]
```

选择理由：

- `Control` 是 Godot GUI 基类，适合按钮、Label、Panel、右侧二级菜单和 `_gui_input()` 命中。
- `Control` 和 `Node2D` 都继承 `CanvasItem`，都能参与 2D 变换；这里没有物理、TileMap、Sprite 世界坐标需求，所以不需要 `Node2D`。
- `Container` 会控制直接子 `Control` 的位置和尺寸，所以缩放层不能直接挂在 `PanelContainer`、`HBoxContainer`、`VBoxContainer` 下。
- `Camera2D` 会改变 Viewport 的 canvas transform，容易影响同一 Viewport 下的 UI；若以后需要真实 Live2D/2D 世界镜头，再把身体预览单独放进 SubViewport 或 CanvasLayer，而不是让整备页 GUI 跟着 Camera2D 缩放。
- `SubViewportContainer` 暂不使用。v1 没有独立 2D 世界渲染需求，使用它会把输入和尺寸管理复杂化。

## Verification Gates

每个阶段完成后至少运行对应验证：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: 项目导入完成，没有新脚本解析错误。

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s addons/gut/gut_cmdln.gd -gdir=res://test/unit/livestream -gexit
```

Expected: livestream 单元测试通过。

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/PreStreamPreparation.tscn --quit-after 3
```

Expected: 整备页场景可加载并正常退出。

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/LiveStream.tscn --quit-after 3
```

Expected: 现有直播场景仍可加载并正常退出。

如 MCP 可用，最终还需要用编辑器侧运行/截图验证：

- 一级总览只显示 `头部区域 / 心口区域 / 装扮区域`。
- 右侧默认是二级菜单空态，不显示一级导航列表。
- 点击三个区域时相机在 0.35-0.45 秒内平滑放大，右侧展开正确二级菜单。
- 返回总览时二级菜单收起。
- 点击“开始直播”进入 `LiveStream.tscn`。
- 点击“结束直播”回到 `PreStreamPreparation.tscn`。

## File Structure

### 新建文件

| 文件 | 职责 |
| --- | --- |
| `script/livestream/preparation/PreStreamPreparationState.gd` | 纯状态模型：一级区域、二级菜单、选中状态、本场配置字典 |
| `script/livestream/preparation/PreparationBodyCanvas.gd` | 绘制上半身示意、身体点位、一级区域连接线和区域卡片；处理区域点击 |
| `script/livestream/preparation/PreStreamPreparation.gd` | 整备页控制器：渲染右侧二级菜单、伪相机层 Tween、开始直播跳转 |
| `scene/PreStreamPreparation.tscn` | 独立直播前整备页场景 |
| `test/unit/livestream/test_pre_stream_preparation_state.gd` | 状态模型 GUT 测试，保护一级不暴露二级细项 |

### 修改文件

| 文件 | 变更 |
| --- | --- |
| `project.godot` | 将 `run/main_scene` 从 `res://scene/LiveStream.tscn` 改为 `res://scene/PreStreamPreparation.tscn` |
| `scene/LiveStream.tscn` | 新增“结束直播”按钮并连接 `LiveStream.gd` |
| `script/livestream/LiveStream.gd` | 读取整备配置元数据，新增结束直播返回整备页 |
| `test/unit/livestream/test_livestream_components.gd` | 如新增 LiveStream 可测试纯函数，则扩展覆盖；否则保持现有测试不变 |

---

## Task 1: 状态模型与 RED 测试

**Files:**
- Create: `test/unit/livestream/test_pre_stream_preparation_state.gd`
- Create: `script/livestream/preparation/PreStreamPreparationState.gd`

- [ ] **Step 1: 写状态模型失败测试**

Create `test/unit/livestream/test_pre_stream_preparation_state.gd`:

```gdscript
extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/livestream/preparation/PreStreamPreparationState.gd",
]

const StateScript := preload("res://script/livestream/preparation/PreStreamPreparationState.gd")


func test_overview_regions_do_not_expose_secondary_items() -> void:
	var state = StateScript.new()
	var regions: Array = state.get_overview_regions()

	assert_eq(regions.size(), 3)
	assert_eq(regions[0].id, "head")
	assert_eq(regions[0].label, "头部区域")
	assert_eq(regions[1].id, "heart")
	assert_eq(regions[1].label, "心口区域")
	assert_eq(regions[2].id, "outfit")
	assert_eq(regions[2].label, "装扮区域")
	for region: Dictionary in regions:
		assert_false(region.has("items"))
		assert_true(region.has("status"))


func test_secondary_items_are_hidden_until_region_is_selected() -> void:
	var state = StateScript.new()

	assert_eq(state.selected_region_id, "")
	assert_eq(state.get_current_secondary_items(), [])

	assert_true(state.select_region("head"))
	assert_eq(state.selected_region_id, "head")
	assert_eq(state.get_current_secondary_items().map(func(item: Dictionary) -> String: return item.id), ["model", "skill", "plugin"])


func test_each_region_has_expected_secondary_menu() -> void:
	var state = StateScript.new()

	assert_eq(state.get_secondary_items("head").map(func(item: Dictionary) -> String: return item.label), ["模型", "Skill", "插件"])
	assert_eq(state.get_secondary_items("heart").map(func(item: Dictionary) -> String: return item.label), ["记忆", "情感"])
	assert_eq(state.get_secondary_items("outfit").map(func(item: Dictionary) -> String: return item.label), ["衣服", "发型", "配饰", "场景风格"])
	assert_eq(state.get_secondary_items("unknown"), [])


func test_clear_selection_returns_to_overview_empty_secondary_menu() -> void:
	var state = StateScript.new()

	assert_true(state.select_region("heart"))
	assert_eq(state.get_current_secondary_items().size(), 2)

	state.clear_selection()

	assert_eq(state.selected_region_id, "")
	assert_false(state.is_zoomed)
	assert_eq(state.get_current_secondary_items(), [])


func test_default_config_matches_spec_fields() -> void:
	var state = StateScript.new()
	var config: Dictionary = state.to_config_dictionary()

	assert_eq(config.theme, "chat")
	assert_eq(config.strategy, "balanced")
	assert_eq(config.memory_mode, "default")
	assert_eq(config.emotion_state, "stable")
	assert_eq(config.model_profile, "default")
	assert_eq(config.skill_profile, "default_chat")
	assert_eq(config.plugin_profile, "default")
	assert_eq(config.outfit_profile, "current")
```

- [ ] **Step 2: 运行测试确认失败**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s addons/gut/gut_cmdln.gd -gdir=res://test/unit/livestream -gtest=res://test/unit/livestream/test_pre_stream_preparation_state.gd -gexit
```

Expected: FAIL，错误包含无法加载 `res://script/livestream/preparation/PreStreamPreparationState.gd` 或缺少 `get_overview_regions`。

- [ ] **Step 3: 写最小状态模型**

Create `script/livestream/preparation/PreStreamPreparationState.gd`:

```gdscript
class_name PreStreamPreparationState
extends RefCounted

## 直播前整备页的纯状态模型。
## 负责一级区域、右侧二级菜单和本场默认配置，不直接操作 UI 节点。

signal region_changed(region_id: String)

const REGION_HEAD: String = "head"
const REGION_HEART: String = "heart"
const REGION_OUTFIT: String = "outfit"

var selected_region_id: String = ""
var is_zoomed: bool = false

var _overview_regions: Array[Dictionary] = [
	{
		"id": REGION_HEAD,
		"label": "头部区域",
		"status": "Ready",
		"color": Color(0.39, 0.78, 1.0),
	},
	{
		"id": REGION_HEART,
		"label": "心口区域",
		"status": "Default",
		"color": Color(1.0, 0.56, 0.71),
	},
	{
		"id": REGION_OUTFIT,
		"label": "装扮区域",
		"status": "Default",
		"color": Color(0.73, 0.61, 1.0),
	},
]

var _secondary_items: Dictionary = {
	REGION_HEAD: [
		{"id": "model", "label": "模型", "summary": "主播 LLM / 控制模型 / 观众模型"},
		{"id": "skill", "label": "Skill", "summary": "主题能力 / 话术 / 反应路线"},
		{"id": "plugin", "label": "插件", "summary": "互动道具 / 场景装饰 / 功能扩展"},
	],
	REGION_HEART: [
		{"id": "memory", "label": "记忆", "summary": "开场回注 / 核心记忆 / 事件卡"},
		{"id": "emotion", "label": "情感", "summary": "心情 / 压力 / 关系状态"},
	],
	REGION_OUTFIT: [
		{"id": "clothes", "label": "衣服", "summary": "当前上衣 / 套装 / 材质风格"},
		{"id": "hair", "label": "发型", "summary": "默认发型与后续分类入口"},
		{"id": "accessories", "label": "配饰", "summary": "头饰 / 领饰 / 手部小物件"},
		{"id": "scene_style", "label": "场景风格", "summary": "背景 / 装饰 / 直播氛围"},
	],
}

var _config: Dictionary = {
	"theme": "chat",
	"strategy": "balanced",
	"memory_mode": "default",
	"emotion_state": "stable",
	"model_profile": "default",
	"skill_profile": "default_chat",
	"plugin_profile": "default",
	"outfit_profile": "current",
}


func get_overview_regions() -> Array[Dictionary]:
	return _overview_regions.duplicate(true)


func get_secondary_items(region_id: String) -> Array[Dictionary]:
	if not _secondary_items.has(region_id):
		return []
	return (_secondary_items[region_id] as Array).duplicate(true)


func get_current_secondary_items() -> Array[Dictionary]:
	if selected_region_id == "":
		return []
	return get_secondary_items(selected_region_id)


func select_region(region_id: String) -> bool:
	if not _secondary_items.has(region_id):
		return false
	selected_region_id = region_id
	is_zoomed = true
	region_changed.emit(region_id)
	return true


func clear_selection() -> void:
	selected_region_id = ""
	is_zoomed = false
	region_changed.emit("")


func get_selected_region_label() -> String:
	for region: Dictionary in _overview_regions:
		if str(region.id) == selected_region_id:
			return str(region.label)
	return ""


func to_config_dictionary() -> Dictionary:
	return _config.duplicate(true)
```

- [ ] **Step 4: 运行测试确认通过**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s addons/gut/gut_cmdln.gd -gdir=res://test/unit/livestream -gtest=res://test/unit/livestream/test_pre_stream_preparation_state.gd -gexit
```

Expected: PASS，新增状态模型测试全部通过。

- [ ] **Step 5: Commit**

```bash
git add script/livestream/preparation/PreStreamPreparationState.gd test/unit/livestream/test_pre_stream_preparation_state.gd
git commit -m "test: cover pre-stream preparation state"
```

---

## Task 2: 一级身体区域画布

**Files:**
- Create: `script/livestream/preparation/PreparationBodyCanvas.gd`

- [ ] **Step 1: 创建身体画布脚本**

Create `script/livestream/preparation/PreparationBodyCanvas.gd`:

```gdscript
class_name PreparationBodyCanvas
extends Control

## 绘制直播前整备页的一级身体区域入口。
## 只显示头部区域、心口区域、装扮区域，不显示二级菜单细项。

signal region_selected(region_id: String)

@export var card_size: Vector2 = Vector2(170, 72)
@export var line_width: float = 2.0
@export var selected_scale: float = 1.12

var _regions: Array[Dictionary] = []
var _selected_region_id: String = ""
var _hit_rects: Dictionary = {}


func setup_regions(regions: Array[Dictionary]) -> void:
	_regions = regions.duplicate(true)
	queue_redraw()


func set_selected_region(region_id: String) -> void:
	_selected_region_id = region_id
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			for region_id: String in _hit_rects.keys():
				var rect: Rect2 = _hit_rects[region_id]
				if rect.has_point(mouse_event.position):
					region_selected.emit(region_id)
					accept_event()
					return


func _draw() -> void:
	_hit_rects.clear()
	var viewport := Rect2(Vector2.ZERO, size)
	_draw_background(viewport)
	_draw_body(viewport)
	for region: Dictionary in _regions:
		_draw_region(region, viewport)


func _draw_background(viewport: Rect2) -> void:
	draw_rect(viewport, Color(0.035, 0.075, 0.11), true)
	for x: int in range(0, int(viewport.size.x), 32):
		draw_line(Vector2(x, 0), Vector2(x, viewport.size.y), Color(1, 1, 1, 0.025), 1.0)
	for y: int in range(0, int(viewport.size.y), 32):
		draw_line(Vector2(0, y), Vector2(viewport.size.x, y), Color(1, 1, 1, 0.025), 1.0)


func _draw_body(viewport: Rect2) -> void:
	var center_x := viewport.size.x * 0.42
	var head_center := Vector2(center_x, viewport.size.y * 0.23)
	var torso_rect := Rect2(Vector2(center_x - 95.0, viewport.size.y * 0.32), Vector2(190.0, 260.0))
	var outfit_rect := torso_rect.grow(-16.0)
	outfit_rect.position.y += 56.0
	outfit_rect.size.y -= 34.0

	draw_circle(head_center, 54.0, Color(0.12, 0.22, 0.32))
	draw_arc(head_center, 54.0, 0.0, TAU, 96, Color(0.58, 0.82, 0.94), 2.0)
	draw_rect(torso_rect, Color(0.10, 0.18, 0.27), true)
	draw_rect(torso_rect, Color(0.52, 0.72, 0.86), false, 2.0)
	draw_rect(outfit_rect, Color(0.23, 0.17, 0.33, 0.75), true)
	draw_rect(outfit_rect, Color(0.73, 0.61, 1.0, 0.8), false, 2.0)


func _draw_region(region: Dictionary, viewport: Rect2) -> void:
	var region_id := str(region.id)
	var color: Color = region.color
	var anchor := _get_anchor_position(region_id, viewport)
	var card_rect := _get_card_rect(region_id, viewport)
	var selected := region_id == _selected_region_id
	if selected:
		card_rect = card_rect.grow(4.0)

	draw_line(anchor, Vector2(card_rect.position.x, card_rect.get_center().y), color, line_width)
	draw_circle(anchor, 7.0 if not selected else 10.0, color)
	draw_rect(card_rect, Color(0.05, 0.10, 0.15, 0.96), true)
	draw_rect(card_rect, color, false, 2.0)

	var font := get_theme_default_font()
	var font_size := 18
	draw_string(font, card_rect.position + Vector2(14.0, 28.0), str(region.label), HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, Color(0.86, 0.93, 0.98))
	draw_string(font, card_rect.position + Vector2(14.0, 52.0), str(region.status), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color(0.58, 0.70, 0.80))

	_hit_rects[region_id] = Rect2(anchor - Vector2(18.0, 18.0), Vector2(36.0, 36.0)).merge(card_rect)


func _get_anchor_position(region_id: String, viewport: Rect2) -> Vector2:
	var center_x := viewport.size.x * 0.42
	match region_id:
		PreStreamPreparationState.REGION_HEAD:
			return Vector2(center_x, viewport.size.y * 0.23)
		PreStreamPreparationState.REGION_HEART:
			return Vector2(center_x, viewport.size.y * 0.46)
		PreStreamPreparationState.REGION_OUTFIT:
			return Vector2(center_x, viewport.size.y * 0.61)
		_:
			return Vector2(center_x, viewport.size.y * 0.5)


func _get_card_rect(region_id: String, viewport: Rect2) -> Rect2:
	var x := viewport.size.x - card_size.x - 42.0
	match region_id:
		PreStreamPreparationState.REGION_HEAD:
			return Rect2(Vector2(x, viewport.size.y * 0.14), card_size)
		PreStreamPreparationState.REGION_HEART:
			return Rect2(Vector2(x, viewport.size.y * 0.40), card_size)
		PreStreamPreparationState.REGION_OUTFIT:
			return Rect2(Vector2(x, viewport.size.y * 0.62), card_size)
		_:
			return Rect2(Vector2(x, viewport.size.y * 0.5), card_size)
```

- [ ] **Step 2: 验证脚本解析**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: import exits 0，没有 `PreparationBodyCanvas.gd` 解析错误。

- [ ] **Step 3: Commit**

```bash
git add script/livestream/preparation/PreparationBodyCanvas.gd
git commit -m "feat: add preparation body canvas"
```

---

## Task 3: 整备页控制器与场景

**Files:**
- Create: `script/livestream/preparation/PreStreamPreparation.gd`
- Create: `scene/PreStreamPreparation.tscn`

- [ ] **Step 1: 创建整备页控制器脚本**

Create `script/livestream/preparation/PreStreamPreparation.gd`:

```gdscript
class_name PreStreamPreparation
extends Control

## 直播前整备页控制器。
## 负责一级区域总览、右侧二级菜单、平滑放大和开始直播跳转。

const LIVE_STREAM_SCENE: String = "res://scene/LiveStream.tscn"
const ZOOM_DURATION_SECONDS: float = 0.4

@onready var body_canvas: PreparationBodyCanvas = %身体区域画布
@onready var camera_viewport: Control = %身体镜头视口
@onready var camera_rig: Control = %身体镜头内容
@onready var secondary_title: Label = %二级菜单标题
@onready var secondary_hint: Label = %二级菜单提示
@onready var secondary_list: VBoxContainer = %二级菜单列表
@onready var back_button: Button = %返回总览按钮
@onready var start_button: Button = %开始直播按钮
@onready var error_label: Label = %错误提示

var _state := PreStreamPreparationState.new()
var _zoom_tween: Tween


func _ready() -> void:
	body_canvas.setup_regions(_state.get_overview_regions())
	body_canvas.region_selected.connect(_on_region_selected)
	back_button.pressed.connect(_on_back_button_pressed)
	start_button.pressed.connect(_on_start_button_pressed)
	call_deferred("_sync_camera_content_size")
	_render_secondary_menu()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_sync_camera_content_size()


func _sync_camera_content_size() -> void:
	camera_viewport.clip_contents = true
	camera_rig.size = camera_viewport.size
	body_canvas.size = camera_viewport.size
	camera_rig.pivot_offset = camera_rig.size * 0.5
	camera_rig.position = _get_camera_position_for_region(_state.selected_region_id)


func _on_region_selected(region_id: String) -> void:
	if _zoom_tween != null and _zoom_tween.is_running():
		return
	if not _state.select_region(region_id):
		return
	body_canvas.set_selected_region(region_id)
	_play_zoom_to_region(region_id)
	_render_secondary_menu()


func _on_back_button_pressed() -> void:
	if _zoom_tween != null and _zoom_tween.is_running():
		return
	_state.clear_selection()
	body_canvas.set_selected_region("")
	_play_zoom_to_region("")
	_render_secondary_menu()


func _render_secondary_menu() -> void:
	for child: Node in secondary_list.get_children():
		child.queue_free()

	var items := _state.get_current_secondary_items()
	back_button.visible = _state.is_zoomed
	if items.is_empty():
		secondary_title.text = "整备项"
		secondary_hint.text = "选择身体区域查看二级菜单"
		return

	secondary_title.text = "%s / 二级菜单" % _state.get_selected_region_label()
	secondary_hint.text = "当前版本使用默认配置，选择项会保留为后续系统入口。"
	for item: Dictionary in items:
		secondary_list.add_child(_create_secondary_item_button(item))


func _create_secondary_item_button(item: Dictionary) -> Button:
	var button := Button.new()
	button.text = "%s\n%s" % [str(item.label), str(item.summary)]
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size = Vector2(0, 64)
	button.focus_mode = Control.FOCUS_NONE
	button.disabled = false
	return button


func _play_zoom_to_region(region_id: String) -> void:
	if _zoom_tween != null:
		_zoom_tween.kill()
	var target_scale := _get_camera_scale_for_region(region_id)
	var target_position := _get_camera_position_for_region(region_id)
	_zoom_tween = create_tween()
	_zoom_tween.set_parallel(true)
	_zoom_tween.set_trans(Tween.TRANS_CUBIC)
	_zoom_tween.set_ease(Tween.EASE_OUT)
	_zoom_tween.tween_property(camera_rig, "scale", target_scale, ZOOM_DURATION_SECONDS)
	_zoom_tween.tween_property(camera_rig, "position", target_position, ZOOM_DURATION_SECONDS)


func _get_camera_scale_for_region(region_id: String) -> Vector2:
	match region_id:
		PreStreamPreparationState.REGION_HEAD:
			return Vector2(1.16, 1.16)
		PreStreamPreparationState.REGION_HEART:
			return Vector2(1.18, 1.18)
		PreStreamPreparationState.REGION_OUTFIT:
			return Vector2(1.14, 1.14)
		_:
			return Vector2.ONE


func _get_camera_position_for_region(region_id: String) -> Vector2:
	match region_id:
		PreStreamPreparationState.REGION_HEAD:
			return Vector2(0, 24)
		PreStreamPreparationState.REGION_HEART:
			return Vector2(0, -12)
		PreStreamPreparationState.REGION_OUTFIT:
			return Vector2(0, -34)
		_:
			return Vector2.ZERO


func _on_start_button_pressed() -> void:
	get_tree().set_meta("pre_stream_config", _state.to_config_dictionary())
	var err := get_tree().change_scene_to_file(LIVE_STREAM_SCENE)
	if err != OK:
		error_label.text = "开播失败：无法进入直播场景"
		error_label.visible = true
```

- [ ] **Step 2: 用 Godot MCP 创建 `scene/PreStreamPreparation.tscn`**

Preferred MCP sequence:

1. Create scene with root `Control` named `直播前整备`.
2. Attach `res://script/livestream/preparation/PreStreamPreparation.gd`.
3. Add the node tree below.
4. Save as `res://scene/PreStreamPreparation.tscn`.

Scene tree:

```text
直播前整备 (Control) [PreStreamPreparation.gd]
├── 背景 (ColorRect)
├── 主布局 (HBoxContainer)
│   ├── 左侧整备区 (PanelContainer)
│   │   └── 身体镜头视口 (Control) [%身体镜头视口]
│   │       └── 身体镜头内容 (Control) [%身体镜头内容]
│   │           └── 身体区域画布 (Control) [PreparationBodyCanvas.gd] [%身体区域画布]
│   └── 右侧二级菜单 (PanelContainer)
│       └── 二级菜单布局 (VBoxContainer)
│           ├── 二级菜单标题 (Label) [%二级菜单标题]
│           ├── 二级菜单提示 (Label) [%二级菜单提示]
│           ├── 二级菜单列表 (VBoxContainer) [%二级菜单列表]
│           ├── 返回总览按钮 (Button) [%返回总览按钮]
│           └── 错误提示 (Label) [%错误提示]
└── 底部操作栏 (HBoxContainer)
    └── 开始直播按钮 (Button) [%开始直播按钮]
```

Required properties:

- Root `直播前整备`: anchors preset full rect.
- `背景`: anchors preset full rect, dark color such as `Color(0.03, 0.06, 0.09, 1.0)`.
- `主布局`: full rect with 24 px margins, `theme_override_constants/separation = 18`.
- `左侧整备区`: horizontal size flag expand fill.
- `身体镜头视口`: custom minimum size `Vector2(920, 620)`, horizontal and vertical expand fill, `clip_contents = true`。
- `身体镜头内容`: anchors top-left, position `Vector2.ZERO`。这是唯一被 Tween 缩放/平移的伪相机层，不是任何 Container 的直接子节点。
- `身体区域画布`: anchors top-left，position `Vector2.ZERO`，由 `PreStreamPreparation.gd` 同步为 `身体镜头视口.size`。
- `右侧二级菜单`: custom minimum size `Vector2(420, 0)`.
- `二级菜单列表`: vertical size flag expand fill.
- `返回总览按钮`: text `"返回总览"`, initially visible is acceptable because script sets visibility in `_ready`.
- `错误提示`: text empty, `visible = false`, font color warm red.
- `开始直播按钮`: text `"开始直播"`, custom minimum size `Vector2(220, 52)`.

If MCP is unavailable, create the `.tscn` through the Godot editor or a narrow text edit and record this fallback in the implementation notes.

- [ ] **Step 3: 验证整备页场景可加载**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/PreStreamPreparation.tscn --quit-after 3
```

Expected: exit 0，没有缺失 `%身体区域画布`、`%二级菜单标题` 等 unique node 报错。

- [ ] **Step 4: Commit**

```bash
git add script/livestream/preparation/PreStreamPreparation.gd scene/PreStreamPreparation.tscn
git commit -m "feat: add pre-stream preparation scene"
```

---

## Task 4: 直播间结束入口与返回整备页

**Files:**
- Modify: `script/livestream/LiveStream.gd`
- Modify: `scene/LiveStream.tscn`

- [ ] **Step 1: 修改 `LiveStream.gd` 读取整备配置并返回整备页**

Modify `script/livestream/LiveStream.gd`:

```gdscript
const PRE_STREAM_PREPARATION_SCENE: String = "res://scene/PreStreamPreparation.tscn"

@onready var end_stream_button: Button = %结束直播按钮

var pre_stream_config: Dictionary = {}
```

Update `_ready()`:

```gdscript
func _ready() -> void:
	_load_pre_stream_config()
	_load_gift_catalog()
	_connect_signals()
	_update_ui()
```

Update `_connect_signals()`:

```gdscript
func _connect_signals() -> void:
	send_button.pressed.connect(_on_send_button_pressed)
	gift_button.pressed.connect(_on_gift_button_pressed)
	end_stream_button.pressed.connect(_on_end_stream_button_pressed)
	line_edit.text_submitted.connect(_on_line_edit_text_submitted)
```

Add methods:

```gdscript
func _load_pre_stream_config() -> void:
	if get_tree().has_meta("pre_stream_config"):
		var raw_config: Variant = get_tree().get_meta("pre_stream_config")
		if raw_config is Dictionary:
			pre_stream_config = (raw_config as Dictionary).duplicate(true)


func _on_end_stream_button_pressed() -> void:
	get_tree().set_meta("last_stream_finished", true)
	var err := get_tree().change_scene_to_file(PRE_STREAM_PREPARATION_SCENE)
	if err != OK:
		push_error("LiveStream 无法返回直播前整备页")
```

Update `_update_ui()` so the visible info bar reflects the current preparation default:

```gdscript
func _update_ui() -> void:
	var theme := str(pre_stream_config.get("theme", "chat"))
	info_bar.text = "主播: 虚拟女孩 | 主题: %s | 在线人数: %d | Token: 500 | 时长: 00:12:34" % [theme, _get_online_viewer_count()]
```

- [ ] **Step 2: 用 Godot MCP 修改 `scene/LiveStream.tscn`**

Preferred MCP change:

1. Open `res://scene/LiveStream.tscn`.
2. Under `主布局/右侧面板/输入区`, add `Button` named `结束直播按钮`.
3. Set `unique_name_in_owner = true`.
4. Set text to `"结束直播"`.
5. Save scene.

Target subtree:

```text
输入区 (HBoxContainer)
├── 输入框
├── 发送按钮
├── 送礼按钮
└── 结束直播按钮
```

If MCP is unavailable, use the Godot editor or a narrow `.tscn` text edit and record the fallback reason.

- [ ] **Step 3: 验证直播场景仍可加载**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/LiveStream.tscn --quit-after 3
```

Expected: exit 0，没有 `%结束直播按钮` 解析失败或 `LiveStream.gd` parse error。

- [ ] **Step 4: Commit**

```bash
git add script/livestream/LiveStream.gd scene/LiveStream.tscn
git commit -m "feat: return to preparation from livestream"
```

---

## Task 5: 应用入口切换到整备页

**Files:**
- Modify: `project.godot`

- [ ] **Step 1: 修改主场景**

Change:

```ini
run/main_scene="res://scene/LiveStream.tscn"
```

To:

```ini
run/main_scene="res://scene/PreStreamPreparation.tscn"
```

- [ ] **Step 2: 验证主入口导入**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: exit 0，`project.godot` 主场景路径有效。

- [ ] **Step 3: 验证两个场景都能单独加载**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/PreStreamPreparation.tscn --quit-after 3
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/LiveStream.tscn --quit-after 3
```

Expected: 两条命令 exit 0。

- [ ] **Step 4: Commit**

```bash
git add project.godot
git commit -m "feat: start app at preparation scene"
```

---

## Task 6: 最终验证与视觉 QA

**Files:**
- Modify: `docs/superpowers/plans/2026-05-23-pre-stream-preparation-loop.md` only if execution notes need exact fallback evidence.

- [ ] **Step 1: 运行 focused GUT**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" -s addons/gut/gut_cmdln.gd -gdir=res://test/unit/livestream -gexit
```

Expected: livestream unit suite passes. If unrelated pre-existing failure appears, record exact failing test and rerun the new state test separately.

- [ ] **Step 2: 运行 headless import**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: exit 0。

- [ ] **Step 3: 运行场景 smoke**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/PreStreamPreparation.tscn --quit-after 3
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/LiveStream.tscn --quit-after 3
```

Expected: 两个场景都 exit 0。

- [ ] **Step 4: 用 Godot MCP 或编辑器视觉验证**

Check:

- 一级界面只显示 `头部区域 / 心口区域 / 装扮区域` 三个区域名称。
- 一级界面不显示 `模型 / Skill / 插件 / 记忆 / 情感 / 衣服 / 发型 / 配饰 / 场景风格`。
- 右侧默认显示“选择身体区域查看二级菜单”空态，不显示一级列表。
- 点击头部后平滑放大，右侧显示 `模型 / Skill / 插件`。
- 点击心口后平滑放大，右侧显示 `记忆 / 情感`。
- 点击装扮后平滑放大，右侧显示 `衣服 / 发型 / 配饰 / 场景风格`。
- 点击返回总览后缩回，右侧恢复空态。
- 点击开始直播进入现有直播间。
- 点击结束直播返回整备页。

- [ ] **Step 5: 最终提交**

```bash
git status --short
git add script/livestream/preparation/PreStreamPreparationState.gd \
	script/livestream/preparation/PreparationBodyCanvas.gd \
	script/livestream/preparation/PreStreamPreparation.gd \
	scene/PreStreamPreparation.tscn \
	scene/LiveStream.tscn \
	script/livestream/LiveStream.gd \
	project.godot \
	test/unit/livestream/test_pre_stream_preparation_state.gd
git commit -m "feat: add pre-stream preparation loop"
```

Expected: commit includes only this feature and its tests. Do not add `.superpowers/` or unrelated `.github/workflows/update-cuicuisha-asset.yml` deletion.

---

## Spec Coverage Checklist

- 独立整备页场景：Task 3, Task 5。
- 一级身体区域入口：Task 1, Task 2, Task 3。
- 右侧只作为二级菜单容器：Task 1, Task 3, Task 6。
- 总览不显示二级细项：Task 1, Task 6。
- 头部、心口、装扮三个视角：Task 1, Task 2, Task 3, Task 6。
- 0.35-0.45 秒平滑放大和返回：Task 3, Task 6。
- 开始直播进入 `LiveStream.tscn`：Task 3, Task 6。
- 结束直播返回整备页：Task 4, Task 6。
- 未接入模块使用默认状态且不阻塞开播：Task 1, Task 3。
- Godot MCP 优先、fallback 说明：Execution Rules, Task 3, Task 4, Task 6。
