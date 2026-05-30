# 她的房间 / 记忆空间 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将项目默认入口从直播间改为“她的房间”，实现房间到直播、直播返回房间的最小闭环，并为记忆、养成、换装、商店保留清晰的功能入口。

**Architecture:** 新增 `scene/Room.tscn` 作为主场景，使用轻量 `Control` UI 展示房间背景、主播站位、状态文案和右侧竖排功能按钮。`script/room/Room.gd` 只负责按钮连接、直播场景跳转和未接入模块提示；`LiveStream` 从一次性主场景变成可反复进入的直播会话，所以必须先补齐 LLM 请求取消、主播自驱 teardown、观众系统下播收尾和异步回调失效机制，再添加返回房间入口。

**Tech Stack:** Godot 4.6, GDScript, Control UI, Godot MCP Native via `godot-interactive`, headless Godot only as fallback verification

**Spec:** `docs/superpowers/specs/2026-05-20-memory-space-room-design.md`

---

## Execution Rules

- 执行本计划前先检查工作区状态，确认没有覆盖学长已有改动。当前仓库可能已经存在 docs 子仓库指针更新、achieve 文档搬迁、spec 重命名等文档改动；实现时只碰本计划列出的文件。
- 场景架构、节点层级和布局容器决策使用 `godot-scene-design` skill；实际 `.tscn` 创建、节点编辑、场景保存、运行项目、读取日志和调试输出使用 `godot-interactive` skill 与 Godot MCP Native。
- 编写或修改 GDScript 时使用 `godot-gdscript-guide` skill。保持现有项目风格：`class_name`、类型标注、Tab 缩进、中文说明注释。
- 不新增 GUT 测试。学长已确认本轮只做功能和 headless 场景加载验证。
- 不引入真实记忆系统、商店商品、养成能力卡、换装库存、开播配置、结算页或候选记忆生成。
- 不实例化 `scene/Vtuber.tscn` 到房间。首版房间只显示主播站位文本和轻量视觉容器，避免把直播表现层提前搬到配置层。
- 不改变主播自驱、观众调度、LLM Function Calling、礼物/SC 的业务策略；但允许为多次进入/退出直播间新增最小生命周期 guard、teardown 调用、请求取消、计时器清理和旧异步回调失效机制。
- 本计划中的提交步骤是可选交付点；只有学长明确要求提交时才执行 `git add` / `git commit`。

## Skill and MCP Execution Protocol

任何执行 agent 在开始本计划前必须按下列顺序校准工具面：

1. 使用 `superpowers:subagent-driven-development` 或 `superpowers:executing-plans` 执行本计划。
2. 涉及 `.gd` 代码修改前使用 `godot-gdscript-guide`。
3. 涉及 `scene/Room.tscn`、`scene/LiveStream.tscn` 或任何节点/Inspector 属性前使用 `godot-scene-design` 确认结构，再使用 `godot-interactive` 执行。
4. 在任何 Godot 编辑器或运行时步骤前，先按 `godot-interactive` 检查当前会话实际暴露的 `mcp__godot__*` 工具；不要凭文档假设工具名。
5. 如果当前会话没有暴露 wrapper 工具，不要直接判定 Godot MCP 不可用。先按项目规则确认 Godot 编辑器已打开本项目、`Godot MCP Native` 插件启用、`http://localhost:9080/mcp` 可达，并读取 Native `tools/list` 能力。
6. 场景创建、节点添加、节点属性设置、信号连接、场景保存优先使用 MCP 能力，例如 `create_scene`、`open_scene`、`create_node`、`update_node_property`、`connect_signal`、`save_scene` 或当前工具面暴露的等价命名。
7. 运行验证优先使用 MCP 能力，例如 `run_project`、`stop_project`、`get_editor_logs`、`get_debug_output` 或当前工具面暴露的等价命名。
8. 只有在 MCP 工具缺失、Native HTTP 不可达、或 MCP 无法表达某个窄范围编辑时，才使用手工 `.tscn` 编辑或 headless Godot fallback。使用 fallback 时必须在执行记录中写明：缺少哪个 MCP 能力、尝试过什么、为什么 fallback 是最窄可行路径。
9. 没有拿到 MCP 输出、headless 输出或日志证据时，不得声称运行验证通过。

## Feature Boundaries

本轮实现的是“房间壳子 + 直播闭环”。

实现内容：

- 新建 `Room` 主场景。
- 新建 `Room` 控制脚本。
- `Room` 显示完整入口：`直播 / 记忆 / 养成 / 换装 / 商店`。
- 只有 `直播` 按钮真正跳转到现有直播间。
- `记忆 / 养成 / 换装 / 商店` 点击后只更新右侧提示文案。
- `LiveStream` 增加返回房间按钮。
- `LiveStream` 返回房间前显式结束当前直播会话。
- 主播自驱循环、观众 tick、氛围弹幕、动态粉丝生成和角色 LLM 请求在下播时停止或失效。
- `project.godot` 将主场景改为 `res://scene/Room.tscn`。
- 优先使用 Godot MCP Native 验证 `Room.tscn`、`LiveStream.tscn` 和 `Room → LiveStream → Room → LiveStream → Room` 循环；headless Godot 只作为 MCP 缺能力时的场景加载 fallback。

不实现内容：

- 旧直播前整备页 `PreStreamPreparation.tscn`。
- 身体点位、连接线、局部放大、伪相机层。
- 开播前主题、策略、模型、Skill、插件配置。
- 记忆卡、候选记忆、核心记忆、记忆回注。
- 商店购买、Token 扣费、商品稀有度、Tag 权重。
- 养成能力卡、路线、插槽。
- 换装库存、穿戴、Live2D 替换。
- 下播结算或直播报告。

## File Structure

### New Files

| 文件 | 职责 |
| --- | --- |
| `script/room/Room.gd` | 房间主界面控制器；连接右侧按钮、进入直播间、显示未接入模块提示 |
| `scene/Room.tscn` | 新主场景；展示“她的房间”、主播站位、状态提示和右侧功能入口 |

### Modified Files

| 文件 | 变更 |
| --- | --- |
| `project.godot` | 将 `run/main_scene` 从 `res://scene/LiveStream.tscn` 改为 `res://scene/Room.tscn` |
| `scene/LiveStream.tscn` | 在现有输入区增加 `返回房间按钮` |
| `script/livestream/LiveStream.gd` | 增加 `ROOM_SCENE` 常量、返回按钮引用、下播收尾入口、返回处理函数和异步 UI guard |
| `script/livestream/AnchorRuntime.gd` | 增加主播自驱 teardown guard，停止队列、重试和旧完成回调 |
| `script/audience/AudienceDirector.gd` | 补齐下播收尾：停止 timer、清队列、清上下文、重置会话运行时字段 |
| `script/audience/fans/FanProfileManager.gd` | 增加粉丝本场状态 reset，避免在线状态、观看时长和钱包疲劳泄漏到下一场 |
| `script/audience/fans/FanWallet.gd` | 增加钱包本场状态 reset 接口 |
| `script/audience/fans/DynamicFanGenerator.gd` | 增加动态粉丝生成 teardown，取消仍在进行的生成请求 |
| `script/vtuber/BaseCharacterLLM.gd` | 节点退出时取消当前 LLM 请求 |
| `script/vtuber/VtuberCharacter.gd` | 增加表现 token / exiting guard，阻止假流式字幕跨场景继续完成 |
| `script/vtuber/Live2DController.gd` | 节点退出或 Cubism term 时取消控制 LLM 并清理 pending callback |
| `script/LLM/llm_connect.gd` | 修正 `cancel_all()` 取消期间触发 dequeue 的问题 |

## Verification Gates

本轮不跑 GUT。每个阶段完成后优先通过 `godot-interactive` 和 Godot MCP Native 做运行/日志验证；headless Godot 仅在 MCP 缺少对应运行、日志或导入能力时作为 fallback。

基础导入 fallback：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected:

```text
Godot Engine
```

并且命令退出码为 `0`，输出中没有新脚本解析错误。

房间场景加载 fallback：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/Room.tscn --quit-after 3
```

Expected: 命令退出码为 `0`，没有 `Parse Error`、`Invalid get index`、`Node not found`、`Cannot get path`。

直播场景加载 fallback：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/LiveStream.tscn --quit-after 3
```

Expected: 命令退出码为 `0`。如果本地没有配置 LLM 密钥，允许出现现有 Provider/密钥相关 warning，但不能出现本次新增按钮或返回逻辑导致的脚本错误。

文本结构验证：

```bash
rg -n 'run/main_scene="res://scene/Room.tscn"|class_name Room|LIVE_STREAM_SCENE|返回房间按钮|ROOM_SCENE|begin_teardown|_exit_tree|_is_tearing_down|_stream_is_ending|_is_entering_live|记忆系统尚未接入|养成系统尚未接入|换装系统尚未接入|商店系统尚未接入' project.godot scene/Room.tscn script/room/Room.gd scene/LiveStream.tscn script/livestream/LiveStream.gd script/livestream/AnchorRuntime.gd script/audience/AudienceDirector.gd
```

Expected: 每个关键词至少有一处匹配，且匹配文件与本计划的文件结构一致。

---

## Task 1: Create Room Controller Script

**Files:**
- Create: `script/room/Room.gd`

- [ ] **Step 1: Create the script directory**

Run:

```bash
mkdir -p script/room
```

Expected: 命令退出码为 `0`，目录 `script/room` 存在。

- [ ] **Step 2: Write `Room.gd`**

Create `script/room/Room.gd`:

```gdscript
class_name Room
extends Control

## 她的房间主界面控制器。
## 负责主入口按钮、直播场景跳转和未接入模块提示。

const LIVE_STREAM_SCENE: String = "res://scene/LiveStream.tscn"
const PLACEHOLDER_MESSAGES: Dictionary = {
	"memory": "记忆系统尚未接入",
	"growth": "养成系统尚未接入",
	"outfit": "换装系统尚未接入",
	"shop": "商店系统尚未接入",
}

@onready var live_button: Button = %直播按钮
@onready var memory_button: Button = %记忆按钮
@onready var growth_button: Button = %养成按钮
@onready var outfit_button: Button = %换装按钮
@onready var shop_button: Button = %商店按钮
@onready var module_hint: Label = %模块提示
@onready var status_label: Label = %状态提示

var _is_entering_live: bool = false


## 初始化房间入口按钮和默认提示。
func _ready() -> void:
	_connect_signals()
	module_hint.text = "选择右侧功能。当前仅直播可用。"
	status_label.text = "房间状态：安静。记忆、养成、换装和商店系统尚未接入。"


## 连接右侧功能按钮。
func _connect_signals() -> void:
	live_button.pressed.connect(_on_live_button_pressed)
	memory_button.pressed.connect(_show_placeholder.bind("memory"))
	growth_button.pressed.connect(_show_placeholder.bind("growth"))
	outfit_button.pressed.connect(_show_placeholder.bind("outfit"))
	shop_button.pressed.connect(_show_placeholder.bind("shop"))


## 进入现有直播间，不创建开播配置。
func _on_live_button_pressed() -> void:
	if _is_entering_live:
		return
	_is_entering_live = true
	live_button.disabled = true
	var err := get_tree().change_scene_to_file(LIVE_STREAM_SCENE)
	if err != OK:
		_is_entering_live = false
		live_button.disabled = false
		module_hint.text = "无法进入直播间"
		push_error("Room 无法进入直播间: %s" % LIVE_STREAM_SCENE)


## 显示未接入模块的明确提示。
func _show_placeholder(module_id: String) -> void:
	module_hint.text = str(PLACEHOLDER_MESSAGES.get(module_id, "该系统尚未接入"))
```

- [ ] **Step 3: Import once to catch script syntax errors**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: 命令退出码为 `0`，没有指向 `script/room/Room.gd` 的 parse error。

- [ ] **Step 4: Optional commit checkpoint**

Only run this step when 学长 explicitly requests commits.

```bash
git add script/room/Room.gd
git commit -m "feat: add room controller"
```

Expected: 只提交 `script/room/Room.gd`。

---

## Task 2: Create Room Scene

**Files:**
- Create: `scene/Room.tscn`
- Use script: `script/room/Room.gd`

- [ ] **Step 1: Calibrate Godot MCP through `godot-interactive`**

Before creating the scene, use `godot-interactive` and record the available MCP path.

Required checks:

```text
Godot editor is open with this project.
Godot MCP Native plugin is enabled.
Current session tool surface has scene/node tools, or Native HTTP tools/list at http://localhost:9080/mcp confirms scene/node tools.
```

Expected MCP capabilities for this task:

```text
create_scene or open_scene
create_node
update_node_property
set_anchor_preset or equivalent anchor property updates
save_scene
```

If these capabilities are not available, write the fallback reason before using Step 3. Do not skip directly to manual `.tscn` editing just because wrapper tools are not exposed.

- [ ] **Step 2: Create `Room.tscn` with Godot MCP Native**

Use `godot-interactive` and Godot MCP Native if available. Create a new scene at `scene/Room.tscn` with this exact node tree:

```text
她的房间 (Control) [script: res://script/room/Room.gd]
├── 背景 (ColorRect)
├── 主布局 (HBoxContainer)
│   ├── 房间展示区 (PanelContainer)
│   │   └── 房间展示布局 (VBoxContainer)
│   │       ├── 标题 (Label) [%标题]
│   │       ├── 主播站位 (PanelContainer) [%主播站位]
│   │       │   └── 主播占位文字 (Label)
│   │       └── 状态提示 (Label) [%状态提示]
│   └── 功能按钮区 (PanelContainer)
│       └── 功能按钮布局 (VBoxContainer)
│           ├── 直播按钮 (Button) [%直播按钮]
│           ├── 记忆按钮 (Button) [%记忆按钮]
│           ├── 养成按钮 (Button) [%养成按钮]
│           ├── 换装按钮 (Button) [%换装按钮]
│           ├── 商店按钮 (Button) [%商店按钮]
│           └── 模块提示 (Label) [%模块提示]
```

Required root properties:

```text
Control.layout_mode = 3
Control.anchors_preset = 15
Control.anchor_right = 1.0
Control.anchor_bottom = 1.0
Control.script = ExtResource("res://script/room/Room.gd")
```

Required `背景` properties:

```text
ColorRect.layout_mode = 1
ColorRect.anchors_preset = 15
ColorRect.anchor_right = 1.0
ColorRect.anchor_bottom = 1.0
ColorRect.color = Color(0.12, 0.11, 0.13, 1.0)
```

Required `主布局` properties:

```text
HBoxContainer.layout_mode = 1
HBoxContainer.anchors_preset = 15
HBoxContainer.anchor_right = 1.0
HBoxContainer.anchor_bottom = 1.0
HBoxContainer.offset_left = 48.0
HBoxContainer.offset_top = 48.0
HBoxContainer.offset_right = -48.0
HBoxContainer.offset_bottom = -48.0
HBoxContainer.theme_override_constants/separation = 32
```

Required left panel properties:

```text
房间展示区.layout_mode = 2
房间展示区.size_flags_horizontal = 3
房间展示区.size_flags_vertical = 3
房间展示布局.layout_mode = 2
房间展示布局.theme_override_constants/separation = 24
标题.text = "她的房间"
标题.horizontal_alignment = 1
标题.theme_override_font_sizes/font_size = 42
主播站位.custom_minimum_size = Vector2(0, 520)
主播占位文字.text = "主播站位"
主播占位文字.horizontal_alignment = 1
主播占位文字.vertical_alignment = 1
状态提示.text = "房间状态：安静。记忆、养成、换装和商店系统尚未接入。"
状态提示.autowrap_mode = 3
```

Required right panel properties:

```text
功能按钮区.layout_mode = 2
功能按钮区.custom_minimum_size = Vector2(320, 0)
功能按钮区.size_flags_vertical = 3
功能按钮布局.layout_mode = 2
功能按钮布局.theme_override_constants/separation = 12
直播按钮.text = "直播"
记忆按钮.text = "记忆"
养成按钮.text = "养成"
换装按钮.text = "换装"
商店按钮.text = "商店"
模块提示.text = "选择右侧功能。当前仅直播可用。"
模块提示.autowrap_mode = 3
```

- [ ] **Step 3: Save and inspect the Room scene through MCP**

After node creation, use MCP to save `scene/Room.tscn`, then inspect it with `get_scene_structure`, `get_scene_tree`, `open_scene` plus `get_current_scene`, or the current tool surface's equivalent scene inspection tool.

Expected structure:

```text
Root node is 她的房间.
Root script is res://script/room/Room.gd.
直播按钮, 记忆按钮, 养成按钮, 换装按钮, 商店按钮, 模块提示, 状态提示 all have unique_name_in_owner = true.
```

- [ ] **Step 4: Manual `.tscn` fallback if MCP is unavailable**

If Godot MCP tools are not exposed in the current session, create `scene/Room.tscn` with this complete content. Preserve tabs and resource ids exactly:

```gdscene
[gd_scene load_steps=2 format=3 uid="uid://c6cw2tyf3xqpi"]

[ext_resource type="Script" path="res://script/room/Room.gd" id="1_room"]

[node name="她的房间" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
script = ExtResource("1_room")

[node name="背景" type="ColorRect" parent="."]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
color = Color(0.12, 0.11, 0.13, 1)

[node name="主布局" type="HBoxContainer" parent="."]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
offset_left = 48.0
offset_top = 48.0
offset_right = -48.0
offset_bottom = -48.0
grow_horizontal = 2
grow_vertical = 2
theme_override_constants/separation = 32

[node name="房间展示区" type="PanelContainer" parent="主布局"]
layout_mode = 2
size_flags_horizontal = 3
size_flags_vertical = 3

[node name="房间展示布局" type="VBoxContainer" parent="主布局/房间展示区"]
layout_mode = 2
theme_override_constants/separation = 24

[node name="标题" type="Label" parent="主布局/房间展示区/房间展示布局"]
unique_name_in_owner = true
layout_mode = 2
theme_override_font_sizes/font_size = 42
text = "她的房间"
horizontal_alignment = 1

[node name="主播站位" type="PanelContainer" parent="主布局/房间展示区/房间展示布局"]
unique_name_in_owner = true
custom_minimum_size = Vector2(0, 520)
layout_mode = 2
size_flags_vertical = 3

[node name="主播占位文字" type="Label" parent="主布局/房间展示区/房间展示布局/主播站位"]
layout_mode = 2
text = "主播站位"
horizontal_alignment = 1
vertical_alignment = 1

[node name="状态提示" type="Label" parent="主布局/房间展示区/房间展示布局"]
unique_name_in_owner = true
layout_mode = 2
text = "房间状态：安静。记忆、养成、换装和商店系统尚未接入。"
autowrap_mode = 3

[node name="功能按钮区" type="PanelContainer" parent="主布局"]
custom_minimum_size = Vector2(320, 0)
layout_mode = 2
size_flags_vertical = 3

[node name="功能按钮布局" type="VBoxContainer" parent="主布局/功能按钮区"]
layout_mode = 2
theme_override_constants/separation = 12

[node name="直播按钮" type="Button" parent="主布局/功能按钮区/功能按钮布局"]
unique_name_in_owner = true
layout_mode = 2
text = "直播"

[node name="记忆按钮" type="Button" parent="主布局/功能按钮区/功能按钮布局"]
unique_name_in_owner = true
layout_mode = 2
text = "记忆"

[node name="养成按钮" type="Button" parent="主布局/功能按钮区/功能按钮布局"]
unique_name_in_owner = true
layout_mode = 2
text = "养成"

[node name="换装按钮" type="Button" parent="主布局/功能按钮区/功能按钮布局"]
unique_name_in_owner = true
layout_mode = 2
text = "换装"

[node name="商店按钮" type="Button" parent="主布局/功能按钮区/功能按钮布局"]
unique_name_in_owner = true
layout_mode = 2
text = "商店"

[node name="模块提示" type="Label" parent="主布局/功能按钮区/功能按钮布局"]
unique_name_in_owner = true
layout_mode = 2
size_flags_vertical = 3
text = "选择右侧功能。当前仅直播可用。"
autowrap_mode = 3
```

- [ ] **Step 5: Load the Room scene**

Prefer MCP runtime/log validation:

```text
Open scene/Room.tscn through MCP.
Run the scene or project through MCP.
Read editor logs/debug output through MCP.
Stop the project through MCP.
```

Expected: MCP logs contain no `Node not found`, `Parse Error`, `Invalid get index`, or `Cannot get path`.

Headless fallback command, only when MCP runtime/log tools are unavailable:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/Room.tscn --quit-after 3
```

Expected: 命令退出码为 `0`，没有 `Node not found`。`Room.gd` 的所有 `%直播按钮`、`%记忆按钮`、`%养成按钮`、`%换装按钮`、`%商店按钮`、`%模块提示`、`%状态提示` 都能解析。

- [ ] **Step 6: Optional commit checkpoint**

Only run this step when 学长 explicitly requests commits.

```bash
git add scene/Room.tscn script/room/Room.gd
git commit -m "feat: add room main scene"
```

Expected: 只提交 `scene/Room.tscn` 与 `script/room/Room.gd`。

---

## Task 3: Add LLM Request and Presentation Cancellation Guards

**Files:**
- Modify: `script/LLM/llm_connect.gd`
- Modify: `script/vtuber/BaseCharacterLLM.gd`
- Modify: `script/vtuber/VtuberCharacter.gd`
- Modify: `script/vtuber/Live2DController.gd`
- Modify: `script/audience/fans/DynamicFanGenerator.gd`

- [ ] **Step 1: Make `LLMConnect.cancel_all()` cancellation-safe**

In `script/LLM/llm_connect.gd`, add this member near `_pending_queue`:

```gdscript
## 批量取消期间禁止从 pending 队列继续启动请求。
var _is_cancelling_all: bool = false
```

Replace `cancel_all()` and update `_dequeue_next()`:

```gdscript
## 取消所有活跃请求并清空等待队列。
## 删除条件：当请求生命周期管理方式变更时。
func cancel_all() -> void:
	_is_cancelling_all = true
	var active_snapshot := _active_requests.duplicate()
	var pending_snapshot := _pending_queue.duplicate()
	for req: LLMRequest in active_snapshot:
		req.cancel()
	for req: LLMRequest in pending_snapshot:
		req.cancel()
	_active_requests.clear()
	_pending_queue.clear()
	_is_cancelling_all = false
```

```gdscript
## 从等待队列取出最高优先级请求并启动。
## 仅在活跃数未达上限且有排队请求时执行。
## 删除条件：当优先队列实现被替换为其他数据结构时。
func _dequeue_next() -> void:
	if _is_cancelling_all:
		return
	if _pending_queue.is_empty():
		return
	if _active_requests.size() >= max_concurrent:
		return
	var req: LLMRequest = _pending_queue.pop_front()
	_active_requests.append(req)
	req.start()
```

This prevents `LLMRequest.cancel()` from calling `_on_request_finished()` and starting another pending request during a global cancellation.

- [ ] **Step 2: Add owner-side request cancellation to `BaseAICharacter`**

In `script/vtuber/BaseCharacterLLM.gd`, add this member near `_current_request`:

```gdscript
var _is_exiting_tree: bool = false
```

Add these methods before `send_message()`:

```gdscript
## 节点退出场景树时取消当前 LLM 请求，避免 Autoload LLM 回调已释放节点。
## 编辑器模式下跳过，因为 @tool 类在编辑器节点操作时也会触发 _exit_tree。
func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	_is_exiting_tree = true
	cancel_current_request()


## 取消当前角色持有的 LLM 请求。
func cancel_current_request() -> void:
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null
	_pending_user_message_index = -1
```

At the top of `send_message()`, before checking `_current_request`, add:

```gdscript
	if _is_exiting_tree:
		response_error.emit("角色已退出场景树，拒绝发送新请求")
		return
```

At the top of `_on_chunk()`、`_on_complete()`、`_on_error()` add this guard:

```gdscript
	if _is_exiting_tree:
		return
```

- [ ] **Step 3: Add presentation cancellation token to `VtuberCharacter`**

In `script/vtuber/VtuberCharacter.gd`, add these members near `_presentation_finished`:

```gdscript
var _presentation_token: int = 0
var _is_exiting_presentation: bool = false
```

Add these methods after `_ready()`:

```gdscript
## 退出场景时让假流式字幕和表现完成回调失效。
func _exit_tree() -> void:
	_is_exiting_presentation = true
	_cancel_presentation()
	super._exit_tree()


## 取消当前表现阶段，不再发射 presentation_completed。
func _cancel_presentation() -> void:
	_presentation_token += 1
	_presentation_finished = true
	_is_gift_sc_mode = false
	_speech_queue.clear()
	_speech_segments.clear()
	_displayed_text = ""
```

In both `submit_chat_message()` and `submit_gift_sc_response()`, after setting `_presentation_finished = false`, add:

```gdscript
	_presentation_token += 1
```

In `_on_complete()`, replace the final `_display_next_speech()` call with:

```gdscript
	_display_next_speech(_presentation_token)
```

Replace `_display_next_speech()` and `_fake_stream_text()` signatures and guards:

```gdscript
## 显示下一条语段。队列为空时触发 presentation_completed。
## 删除条件：当显示逻辑迁移到独立字幕组件时。
func _display_next_speech(token: int) -> void:
	if _is_exiting_presentation or token != _presentation_token:
		return
	if _speech_queue.is_empty():
		_finish_presentation(_build_full_speech_text())
		return
	var text: String = _speech_queue.pop_front()
	_displayed_text = ""
	_fake_stream_text(text, token)


## 对单个语段执行假流式显示。
## [param text] 语段完整文本。
## 删除条件：当使用真实语音/字幕时间轴驱动时。
func _fake_stream_text(text: String, token: int) -> void:
	if _is_exiting_presentation or token != _presentation_token:
		return
	if not fake_stream_enabled:
		_displayed_text = text
		_update_subtitle(_displayed_text)
		_display_next_speech(token)
		return
	for i: int in range(text.length()):
		if _is_exiting_presentation or token != _presentation_token or not is_inside_tree():
			return
		var ch: String = text.substr(i, 1)
		_displayed_text += ch
		_update_subtitle(_displayed_text)
		var delay: float = 1.0 / maxf(fake_stream_chars_per_second, 1.0)
		if _is_pause_character(ch):
			delay += fake_stream_punctuation_pause
		await get_tree().create_timer(delay).timeout
	if _is_exiting_presentation or token != _presentation_token or not is_inside_tree():
		return
	await get_tree().create_timer(0.3).timeout
	if _is_exiting_presentation or token != _presentation_token:
		return
	_display_next_speech(token)
```

In `_finish_presentation()`, add this guard at the top:

```gdscript
	if _is_exiting_presentation:
		return
```

- [ ] **Step 4: Add explicit teardown to `Live2DController`**

In `script/vtuber/Live2DController.gd`, add this method:

```gdscript
## 节点退出时取消控制 LLM 请求，避免控制回调进入已释放模型。
func _exit_tree() -> void:
	_cancel_control_request()
```

Replace the request cleanup in `_on_cubism_term()` with `_cancel_control_request()` and add the helper:

```gdscript
func _on_cubism_term(_m: GDCubismUserModel) -> void:
	_cancel_control_request()
	_tools.clear()
	_initialized = false


func _cancel_control_request() -> void:
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null
	_pending_on_complete = Callable()
	_pending_messages.clear()
```

- [ ] **Step 5: Add teardown to dynamic fan generation**

In `script/audience/fans/DynamicFanGenerator.gd`, add:

```gdscript
## 下播时取消动态粉丝生成请求，防止旧会话生成结果回流。
## 使用 _exit_tree() 而非 cancel_current_request() 以获得完整的 _is_exiting_tree 保护，
## 确保生成回调在 cancel 和 teardown 之间的微小窗口内也不会回流。
func begin_teardown() -> void:
	if generation_character != null:
		generation_character._exit_tree()
```

- [ ] **Step 6: Import after request lifecycle changes**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: 命令退出码为 `0`，没有指向 `llm_connect.gd`、`BaseCharacterLLM.gd`、`VtuberCharacter.gd`、`Live2DController.gd` 或 `DynamicFanGenerator.gd` 的 parse error。

- [ ] **Step 7: Optional commit checkpoint**

Only run this step when 学长 explicitly requests commits.

```bash
git add script/LLM/llm_connect.gd script/vtuber/BaseCharacterLLM.gd script/vtuber/VtuberCharacter.gd script/vtuber/Live2DController.gd script/audience/fans/DynamicFanGenerator.gd
git commit -m "fix: cancel livestream llm requests on teardown"
```

Expected: 只提交 LLM 请求取消和表现取消相关文件。

---

## Task 4: Add Stream Teardown Guards

**Files:**
- Modify: `script/livestream/AnchorRuntime.gd`
- Modify: `script/audience/AudienceDirector.gd`
- Modify: `script/audience/fans/FanProfileManager.gd`
- Modify: `script/audience/fans/FanWallet.gd`

- [ ] **Step 1: Add teardown state to `AnchorRuntime`**

In `script/livestream/AnchorRuntime.gd`, add these members near `_consecutive_error_count`:

```gdscript
var _is_tearing_down: bool = false
var _runtime_token: int = 0
```

Add this method after `_init_session_config()`:

```gdscript
## 结束直播会话，停止主播自驱循环并让旧异步回调失效。
func begin_teardown() -> void:
	if _is_tearing_down:
		return
	_is_tearing_down = true
	_runtime_token += 1
	_anchor_busy = false
	_audience_buffer.clear()
	_audience_buffer_weight = 0.0
	_gift_sc_queue.clear()
	_consecutive_gift_sc_count = 0
	_buffer_snapshot.clear()
	_is_response_round = false
	_system_message_queue.clear()
	_current_turn_mode = ""
	_current_turn_context.clear()
	if anchor_character != null:
		if anchor_character.has_signal("presentation_completed") and anchor_character.presentation_completed.is_connected(_on_anchor_presentation_completed):
			anchor_character.presentation_completed.disconnect(_on_anchor_presentation_completed)
		if anchor_character.has_signal("response_error") and anchor_character.response_error.is_connected(_on_anchor_response_error):
			anchor_character.response_error.disconnect(_on_anchor_response_error)
		if anchor_character.has_method("cancel_current_request"):
			anchor_character.cancel_current_request()
```

- [ ] **Step 2: Guard all AnchorRuntime entry points**

Add this early return at the beginning of these methods:

```gdscript
	if _is_tearing_down:
		return
```

Methods:

```text
enqueue_anchor_message()
buffer_audience_event()
_kickstart_self_driven()
_on_anchor_presentation_completed()
_on_anchor_response_error()
_send_self_driven_cycle()
_send_gift_sc_response()
```

For methods returning `bool`, use:

```gdscript
	if _is_tearing_down:
		return false
```

Required bool-returning methods:

```text
_try_send_system_message()
```

- [ ] **Step 3: Make AnchorRuntime retry await cancellable**

Replace `_schedule_retry_after_error()` with:

```gdscript
## 错误后退避恢复，避免 API 配置错误时无限快速重试。
## 删除条件：当错误处理改为统一重试机制时。
func _schedule_retry_after_error() -> void:
	if _is_tearing_down:
		return
	var token := _runtime_token
	var tree := get_tree()
	if tree == null:
		return
	await tree.create_timer(error_retry_delay_seconds).timeout
	if _is_tearing_down or token != _runtime_token or not is_inside_tree():
		return
	if _anchor_busy:
		return
	if _try_send_system_message():
		return
	if not _gift_sc_queue.is_empty():
		_send_gift_sc_response()
	else:
		_send_self_driven_cycle()
```

- [ ] **Step 4: Add wallet session reset**

In `script/audience/fans/FanWallet.gd`, add this public method after `apply_spending()`:

```gdscript
## 重置单场直播消费状态，保留月度和 lifetime 累计。
func reset_session_state() -> void:
	spent_this_session = 0
	fatigue = 0.0
	cooldown_until = 0.0
```

- [ ] **Step 5: Add fan session reset**

In `script/audience/fans/FanProfileManager.gd`, add this method after `clear_session_only_fans()`:

```gdscript
## 下播时重置保留粉丝的本场在线、观看和钱包状态。
func reset_session_state() -> void:
	for character: FanProfileCharacter in characters.values():
		character.leave_stream()
		character.entered_at = 0.0
		character.session_watch_duration = 0.0
		character.last_active_at = 0.0
		if character.wallet != null:
			character.wallet.reset_session_state()
	recalculate_group_counts()
```

- [ ] **Step 6: Complete AudienceDirector teardown**

In `script/audience/AudienceDirector.gd`, replace `begin_teardown()` with:

```gdscript
## 开始下播收尾流程。
func begin_teardown() -> void:
	if _lifecycle_phase == LifecyclePhase.TEARDOWN:
		return
	_lifecycle_phase = LifecyclePhase.TEARDOWN
	if _tick_timer != null:
		_tick_timer.stop()
	if _atmosphere_timer != null:
		_atmosphere_timer.stop()
	_atmosphere_queue.clear()
	active_anchor_context.clear()
	_entry_exit_summary = ""
	_warmup_tick_count = 0
	_last_group_tick = 0.0
	_last_fan_tick = 0.0
	_reset_tick_budget()
	if _dynamic_fan_generator != null and _dynamic_fan_generator.has_method("begin_teardown"):
		_dynamic_fan_generator.begin_teardown()
	_evaluate_persistence()
	if fan_profile_manager != null and session_config != null and session_config.lifecycle != null:
		fan_profile_manager.archive_persistent_fans(session_config.lifecycle.dynamic_fan_archive_path)
		fan_profile_manager.clear_session_only_fans()
		fan_profile_manager.reset_session_state()
	_reset_group_runtime_state()
	_announced_online_groups.clear()
```

Replace `_reset_group_runtime_state()` with:

```gdscript
## 下播时重置群体运行时状态，避免上一场 topic/mood/satisfaction 泄漏到下一场。
func _reset_group_runtime_state() -> void:
	if group_manager == null:
		return
	for profile: AudienceGroupProfileResource in group_manager.profiles.values():
		profile.topic_momentum = 0.0
		profile.mood = "neutral"
		profile.satisfaction = 0.0
```

`satisfaction` 重置为 `0.0` 与 `AudienceGroupProfileResource` 的默认值一致。下一场开播时 `load_profiles()` 会重新加载 `.tres` 资源，因此此处重置值主要防止内存中的旧值泄漏。

- [ ] **Step 7: Import after teardown changes**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: 命令退出码为 `0`，没有指向 `AnchorRuntime.gd`、`AudienceDirector.gd`、`FanProfileManager.gd` 或 `FanWallet.gd` 的 parse error。

- [ ] **Step 8: Optional commit checkpoint**

Only run this step when 学长 explicitly requests commits.

```bash
git add script/livestream/AnchorRuntime.gd script/audience/AudienceDirector.gd script/audience/fans/FanProfileManager.gd script/audience/fans/FanWallet.gd
git commit -m "fix: teardown livestream runtime state"
```

Expected: 只提交直播运行时和观众本场状态收尾相关文件。

---

## Task 5: Add Return-to-Room Flow in LiveStream

**Files:**
- Modify: `script/livestream/LiveStream.gd`
- Modify: `scene/LiveStream.tscn`

- [ ] **Step 1: Add constants, refs, guards and tween storage**

In `script/livestream/LiveStream.gd`, directly after the header comments and before the first `@onready`, add:

```gdscript
const ROOM_SCENE: String = "res://scene/Room.tscn"
```

Add this onready reference next to the existing input buttons:

```gdscript
@onready var return_room_button: Button = %返回房间按钮
```

Add these members near `gift_types`:

```gdscript
var _stream_is_ending: bool = false
```

Only add `var _subtitle_tween: Tween = null` if the existing `_show_anchor_text()` creates untracked tweens that need cleanup during teardown.

- [ ] **Step 2: Connect UI signals defensively**

Replace `_connect_signals()` with:

```gdscript
## 连接 UI 按钮的信号。
## 删除条件：当信号连接移至场景编辑器完成时。
func _connect_signals() -> void:
	if not send_button.pressed.is_connected(_on_send_button_pressed):
		send_button.pressed.connect(_on_send_button_pressed)
	if not gift_button.pressed.is_connected(_on_gift_button_pressed):
		gift_button.pressed.connect(_on_gift_button_pressed)
	if not return_room_button.pressed.is_connected(_on_return_room_button_pressed):
		return_room_button.pressed.connect(_on_return_room_button_pressed)
	if not line_edit.text_submitted.is_connected(_on_line_edit_text_submitted):
		line_edit.text_submitted.connect(_on_line_edit_text_submitted)
```

- [ ] **Step 3: Add teardown and return handlers**

Add these methods near the existing UI button handlers:

```gdscript
## 场景退出时确保直播会话只收尾一次。
func _exit_tree() -> void:
	_begin_livestream_teardown()


## 执行下播收尾，停止主播运行时和观众系统。
func _begin_livestream_teardown() -> void:
	if _stream_is_ending:
		return
	_stream_is_ending = true
	if return_room_button != null:
		return_room_button.disabled = true
	if _subtitle_tween != null and is_instance_valid(_subtitle_tween):
		_subtitle_tween.kill()
		_subtitle_tween = null
	if anchor_runtime != null and anchor_runtime.has_method("begin_teardown"):
		anchor_runtime.begin_teardown()
	var director := _get_audience_director()
	if director != null:
		director.begin_teardown()


## 结束当前直播并返回她的房间。
func _on_return_room_button_pressed() -> void:
	_begin_livestream_teardown()
	var err := get_tree().change_scene_to_file(ROOM_SCENE)
	if err != OK:
		push_error("LiveStream 无法返回她的房间: %s" % ROOM_SCENE)
```

- [ ] **Step 4: Guard event/render paths during teardown**

At the top of `_on_audience_event_received()` add:

```gdscript
	if _stream_is_ending:
		return
```

At the top of `_submit_player_message()` and `_on_gift_button_pressed()` add:

```gdscript
	if _stream_is_ending:
		return
```

Replace the await tail in `_render_chat_line()`:

```gdscript
	await get_tree().process_frame
	if _stream_is_ending or not is_inside_tree() or not is_instance_valid(chat_display):
		return
	chat_display.scroll_vertical = int(chat_display.get_v_scroll_bar().max_value)
```

In `_show_anchor_text()`, add this guard at the top:

```gdscript
	if _stream_is_ending:
		return
```

If the existing `_show_anchor_text()` creates a tween without holding a reference, also add `_subtitle_tween` tracking so teardown can kill it. Otherwise, only the `_stream_is_ending` guard is needed.

- [ ] **Step 5: Calibrate MCP before editing `LiveStream.tscn`**

Use `godot-interactive` before modifying the scene. Confirm one of these paths is available:

```text
Current session exposes Godot MCP scene/node tools.
Native HTTP tools/list confirms open_scene, create_node, update_node_property, save_scene.
```

Expected MCP capabilities for this edit:

```text
open_scene for res://scene/LiveStream.tscn
get_scene_structure or equivalent inspection
create_node under 主布局/右侧面板/输入区
update_node_property for unique_name_in_owner, layout_mode, text
save_scene
```

If MCP cannot be used, record the exact missing capability and use the manual `.tscn` fallback in Step 6.

- [ ] **Step 6: Add the button to `LiveStream.tscn` through MCP**

Use Godot MCP Native if available. Add a `Button` node under `主布局/右侧面板/输入区` after `送礼按钮`:

```text
返回房间按钮 (Button)
```

Required properties:

```text
unique_name_in_owner = true
layout_mode = 2
text = "返回房间"
```

- [ ] **Step 7: Manual `.tscn` fallback for the return button**

Manual `.tscn` fallback is allowed only when Step 5 shows MCP scene/node editing is unavailable. Insert this block immediately after the existing `送礼按钮` block in `scene/LiveStream.tscn`:

```gdscene
[node name="返回房间按钮" type="Button" parent="主布局/右侧面板/输入区"]
unique_name_in_owner = true
layout_mode = 2
text = "返回房间"
```

Do not move `输入框`、`发送按钮`、`送礼按钮` or any audience/runtime nodes.

- [ ] **Step 8: Inspect and load the LiveStream scene through MCP**

Prefer MCP:

```text
Open res://scene/LiveStream.tscn through MCP.
Inspect 主布局/右侧面板/输入区 and confirm 返回房间按钮 exists.
Run the scene or project through MCP.
Read editor logs/debug output through MCP.
Stop the project through MCP.
```

Expected:

```text
返回房间按钮 exists under 主布局/右侧面板/输入区.
LiveStream.gd resolves %返回房间按钮.
Logs do not contain Node not found: "%返回房间按钮".
```

Headless fallback command, only when MCP runtime/log tools are unavailable:

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/LiveStream.tscn --quit-after 3
```

Expected: 命令退出码为 `0`。There is no error like:

```text
Node not found: "%返回房间按钮"
```

- [ ] **Step 9: Optional commit checkpoint**

Only run this step when 学长 explicitly requests commits.

```bash
git add scene/LiveStream.tscn script/livestream/LiveStream.gd
git commit -m "feat: add livestream teardown return"
```

Expected: 只提交 `scene/LiveStream.tscn` 与 `script/livestream/LiveStream.gd`。

---

## Task 6: Set Room as Main Scene

**Files:**
- Modify: `project.godot`

- [ ] **Step 1: Update the main scene**

Modify `project.godot` in the `[application]` section.

Replace:

```ini
run/main_scene="res://scene/LiveStream.tscn"
```

With:

```ini
run/main_scene="res://scene/Room.tscn"
```

- [ ] **Step 2: Verify the setting**

Run:

```bash
rg -n 'run/main_scene="res://scene/Room.tscn"' project.godot
```

Expected:

```text
project.godot:14:run/main_scene="res://scene/Room.tscn"
```

The line number may differ if earlier project settings changed; the matched value must be exactly `res://scene/Room.tscn`.

- [ ] **Step 3: Import after main scene change**

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: 命令退出码为 `0`，没有 `Failed loading resource: res://scene/Room.tscn`。

- [ ] **Step 4: Optional commit checkpoint**

Only run this step when 学长 explicitly requests commits.

```bash
git add project.godot
git commit -m "feat: set room as main scene"
```

Expected: 只提交 `project.godot`。

---

## Task 7: Final Verification

**Files:**
- Verify: `project.godot`
- Verify: `scene/Room.tscn`
- Verify: `script/room/Room.gd`
- Verify: `scene/LiveStream.tscn`
- Verify: `script/livestream/LiveStream.gd`
- Verify: `script/livestream/AnchorRuntime.gd`
- Verify: `script/audience/AudienceDirector.gd`
- Verify: `script/audience/fans/DynamicFanGenerator.gd`
- Verify: `script/audience/fans/FanProfileManager.gd`
- Verify: `script/audience/fans/FanWallet.gd`
- Verify: `script/vtuber/BaseCharacterLLM.gd`
- Verify: `script/vtuber/VtuberCharacter.gd`
- Verify: `script/vtuber/Live2DController.gd`

- [ ] **Step 1: Calibrate MCP verification tools**

Use `godot-interactive` before final verification. Record which runtime and log tools are available.

Expected MCP verification capabilities:

```text
run_project or equivalent project/scene run tool
stop_project or equivalent stop tool
get_editor_logs or get_debug_output
get_scene_tree or get_current_scene for confirming active scene
```

If these MCP capabilities are available, use them before headless commands. If a capability is missing, record the missing tool and the fallback command used.

- [ ] **Step 2: Run full import**

Prefer MCP project import/reload or editor resource refresh if available. If MCP does not provide an import/reload capability in the current tool surface, use headless:

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
```

Expected: 命令退出码为 `0`，没有新增脚本解析错误。

- [ ] **Step 3: Load Room scene**

Prefer MCP:

```text
Open res://scene/Room.tscn.
Run the scene/project.
Read editor logs/debug output.
Stop the scene/project.
```

Expected: MCP logs show no `%节点名` resolution errors in `Room.gd`.

Headless fallback:

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/Room.tscn --quit-after 3
```

Expected: 命令退出码为 `0`，`Room.gd` 不报 `%节点名` 解析错误。

- [ ] **Step 4: Load LiveStream scene**

Prefer MCP:

```text
Open res://scene/LiveStream.tscn.
Run the scene/project.
Read editor logs/debug output.
Stop the scene/project.
```

Expected: MCP logs show no `%返回房间按钮` resolution error.

Headless fallback:

Run:

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/LiveStream.tscn --quit-after 3
```

Expected: 命令退出码为 `0`，`LiveStream.gd` 不报 `%返回房间按钮` 解析错误。

- [ ] **Step 5: Verify all required text and paths**

Run:

```bash
rg -n 'run/main_scene="res://scene/Room.tscn"|class_name Room|LIVE_STREAM_SCENE|PLACEHOLDER_MESSAGES|_is_entering_live|记忆系统尚未接入|养成系统尚未接入|换装系统尚未接入|商店系统尚未接入|返回房间按钮|ROOM_SCENE|_stream_is_ending|_begin_livestream_teardown|begin_teardown|_is_tearing_down|cancel_current_request|reset_session_state|_presentation_token|_is_cancelling_all' project.godot scene/Room.tscn script/room/Room.gd scene/LiveStream.tscn script/livestream/LiveStream.gd script/livestream/AnchorRuntime.gd script/audience/AudienceDirector.gd script/audience/fans/FanProfileManager.gd script/audience/fans/FanWallet.gd script/vtuber/BaseCharacterLLM.gd script/vtuber/VtuberCharacter.gd script/LLM/llm_connect.gd
```

Expected: 匹配覆盖以下事实：

```text
project.godot contains run/main_scene="res://scene/Room.tscn"
script/room/Room.gd contains class_name Room
script/room/Room.gd contains LIVE_STREAM_SCENE
script/room/Room.gd contains PLACEHOLDER_MESSAGES
script/room/Room.gd contains four 尚未接入 messages
scene/LiveStream.tscn contains 返回房间按钮
script/livestream/LiveStream.gd contains ROOM_SCENE
script/livestream/LiveStream.gd contains _begin_livestream_teardown
script/livestream/AnchorRuntime.gd contains begin_teardown and _is_tearing_down
script/audience/AudienceDirector.gd contains begin_teardown
script/vtuber/BaseCharacterLLM.gd contains cancel_current_request
script/vtuber/VtuberCharacter.gd contains _presentation_token
script/LLM/llm_connect.gd contains _is_cancelling_all
```

- [ ] **Step 6: Verify teardown does not change business strategy**

Verify that teardown guards only add "stop and clean up" behavior without changing existing business logic:

```bash
rg -n 'Engine\.is_editor_hint|_is_tearing_down|_is_exiting_tree|_is_exiting_presentation|_presentation_token|_is_cancelling_all|_stream_is_ending' script/livestream/AnchorRuntime.gd script/audience/AudienceDirector.gd script/vtuber/BaseCharacterLLM.gd script/vtuber/VtuberCharacter.gd script/LLM/llm_connect.gd
```

Expected: These keywords only appear in:
- Guard checks at the top of methods (early return)
- `_exit_tree()` / `begin_teardown()` / `cancel_*()` teardown methods
- Token variable declarations and increments

They must NOT appear in self-driven priority logic, audience tick scheduling, gift/SC trigger conditions, or LLM Function Calling tool definitions.

- [ ] **Step 7: Inspect git status**

Run:

```bash
git status --short
```

Expected: 本轮实现相关改动只包括:

```text
 M project.godot
 M scene/LiveStream.tscn
 M script/LLM/llm_connect.gd
 M script/audience/AudienceDirector.gd
 M script/audience/fans/DynamicFanGenerator.gd
 M script/audience/fans/FanProfileManager.gd
 M script/audience/fans/FanWallet.gd
 M script/livestream/LiveStream.gd
 M script/livestream/AnchorRuntime.gd
 M script/vtuber/BaseCharacterLLM.gd
 M script/vtuber/Live2DController.gd
 M script/vtuber/VtuberCharacter.gd
?? scene/Room.tscn
?? script/room/Room.gd
```

The repository may also show earlier documentation changes from the planning workflow, asset submodule pointer updates, and `docs/superpowers/acheve/`. Do not include unrelated files in implementation commits unless 学长 explicitly requests that broader docs state be committed.

- [ ] **Step 8: MCP runtime loop verification**

Use `godot-interactive` and Godot MCP Native for the real lifecycle loop. This verification is the primary acceptance check for the multi-run issue found during review.

Run through MCP:

```text
Run project from main scene.
Confirm current scene is 她的房间.
Click or trigger 直播.
Confirm current scene is LiveStream.
Wait until first self-driven subtitle or log output indicates主播自驱开始.
Click or trigger 返回房间.
Confirm current scene returns to 她的房间.
Click or trigger 直播 again.
Confirm current scene is a fresh LiveStream instance.
Click or trigger 返回房间 again.
Read editor logs/debug output.
Stop project.
```

Expected behavior:

```text
The first scene is 她的房间.
The right side shows 直播 / 记忆 / 养成 / 换装 / 商店.
Clicking 记忆 updates 模块提示 to 记忆系统尚未接入.
Clicking 养成 updates 模块提示 to 养成系统尚未接入.
Clicking 换装 updates 模块提示 to 换装系统尚未接入.
Clicking 商店 updates 模块提示 to 商店系统尚未接入.
Clicking 直播 enters LiveStream.
Waiting for the first self-driven subtitle starts one livestream session.
Clicking 返回房间 returns to 她的房间.
Clicking 直播 again enters a second LiveStream instance.
Clicking 返回房间 again returns to 她的房间.
No old livestream continues sending subtitles, danmaku, atmosphere messages, gift/SC replies, or anchor self-driven messages after returning to Room.
The Godot output has no Invalid call, previously freed, Node not found, duplicate signal connection, or old timer callback errors.
```

If current MCP tools cannot click UI, use the closest MCP-supported path: run project, inspect scene tree/logs, and manually trigger callable methods only if the tool surface provides safe editor/runtime script execution. If no MCP runtime interaction is available, record the gap and perform only the headless load checks; do not claim the loop interaction was verified.

- [ ] **Step 9: Record verification evidence**

In the implementation final response, list evidence by source:

```text
MCP scene/node edit evidence: tool names used and scene paths saved.
MCP runtime/log evidence: run/stop/log tool names and absence of lifecycle errors.
Headless fallback evidence: commands and exit codes, only for checks that could not be done through MCP.
Unverified visual gaps: any click/screenshot behavior not covered by available tools.
```

This step is required because this plan intentionally prioritizes `godot-interactive` and Godot MCP Native over direct `.tscn` editing or headless-only proof.

- [ ] **Step 10: Optional final commit**

Only run this step when 学长 explicitly requests commits.

```bash
git add project.godot scene/Room.tscn script/room/Room.gd scene/LiveStream.tscn script/livestream/LiveStream.gd script/livestream/AnchorRuntime.gd script/audience/AudienceDirector.gd script/audience/fans/DynamicFanGenerator.gd script/audience/fans/FanProfileManager.gd script/audience/fans/FanWallet.gd script/vtuber/BaseCharacterLLM.gd script/vtuber/VtuberCharacter.gd script/vtuber/Live2DController.gd script/LLM/llm_connect.gd
git commit -m "feat: add memory space room entry"
```

Expected: Commit includes only the implementation files for the room entry, livestream teardown, and live return loop.

---

## Lifecycle Notes

- `LiveStream` used to be the project main scene and effectively behaved as a one-shot runtime. After this plan, the player can repeatedly enter and leave it from `Room`, so stream initialization and stream teardown are first-class boundaries.
- `change_scene_to_file()` releases scene nodes, but it does not express business-level down-stream behavior. The return path must explicitly call `AnchorRuntime.begin_teardown()` and `AudienceDirector.begin_teardown()` before switching to `Room`.
- In-flight LLM requests live in the Autoload `LLM` node. Any character node that starts a request must cancel its current request when leaving the tree, otherwise old requests can keep occupying global concurrency or attempt callbacks into stale objects.
- `AnchorRuntime` has self-driven loops, gift/SC queues and retry timers. Teardown must stop all entry points and make old `await create_timer()` continuations no-op.
- `VtuberCharacter` fake streaming uses `await create_timer()` per character and can outlive the user's click if it is not token-guarded. A presentation token is required so an old subtitle coroutine cannot emit `presentation_completed` after the stream has ended.
- `AudienceDirector` owns timers and session state. Down-stream must stop tick and atmosphere timers, clear atmosphere queue and active anchor context, reset fan session state, and reset group runtime fields that are mutated during a stream.
- This plan does not add a settlement page, memory extraction or persistence UI. It still performs down-stream cleanup so later memory/settlement work can hook into a reliable lifecycle instead of inheriting stale state.

## Implementation Notes

- The room scene is intentionally not a replacement for the future memory system. It is a stable shell for future modules.
- The room scene is the configuration layer, while `LiveStream` remains the runtime layer.
- The store remains an acquisition layer that can later feed room modules, outfits, room decorations, prompt resources or memory-related unlocks.
- The current plan keeps every future module as an explicit visible button so later work can attach real scenes without changing the player's mental model.
- Keeping disabled modules clickable is intentional: it gives immediate feedback through `模块提示` and avoids dead UI.
- The return button text in `LiveStream` is `返回房间` to stay compact in the existing input row. If a later UI pass wants stronger narrative language, the same behavior can be relabeled to `结束直播`.
