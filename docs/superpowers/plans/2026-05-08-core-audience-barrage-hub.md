# 核心观众 BarrageHub 实施计划

> **给执行代理的要求：** 必须使用 `superpowers:subagent-driven-development`（推荐）或 `superpowers:executing-plans` 按任务执行。本计划使用复选框（`- [ ]`）追踪进度。

**目标：** 新增 `BarrageHub` 弹幕域节点，统一管理本地模拟弹幕源和一个 LLM 驱动的核心观众角色，使主播只回复核心观众与玩家输入。

**架构：** `BarrageHub` 是 `LiveStream.tscn` 下的轻量编排节点，负责汇聚子级弹幕生产者。`LocalSimulator` 仍是非 AI 的 `BarrageSource`，`CoreAudienceCharacter` 继承 `BaseAICharacter`，复用现有 LLM、Provider、history 与上下文压缩能力。`LiveStream` 只连接 `BarrageHub`，渲染所有弹幕，但只把 `core_viewer` 和 `player` 入队给主播 LLM。

**技术栈：** Godot 4.6 GDScript、现有 `BaseCharacterLLM.gd`、现有 `LLMConnect` Autoload、Godot 文本场景文件、Godot headless 解析校验。按学长要求，本计划不添加 GUT 测试。

---

## 文件结构

- 新建：`config/audience.cfg`
  - 单个核心观众的运行配置。
- 新建：`script/livestream/BarrageHub.gd`
  - 连接子级弹幕生产者并转发事件。
  - 启动/停止暴露 `start()` / `stop()` 的子级。
  - 将主播回复广播给暴露 `receive_anchor_reply()` 的子级。
- 新建：`script/audience/CoreAudienceCharacter.gd`
  - 继承 `res://script/vtuber/BaseCharacterLLM.gd`。
  - 加载 `config/audience.cfg`。
  - LLM 完成后生成一条核心观众弹幕。
  - 使用运行期状态机避免高频递归。
- 修改：`script/livestream/LiveStream.gd`
  - 用 `BarrageHub` 替代对 `LocalSimulator` 的直接依赖。
  - 主播回复完成后回传给 `BarrageHub`。
  - 只有 `core_viewer` 和 `player` 触发主播 LLM。
  - 好感度逻辑不参与本功能；若不做场景清理，可保留 UI 字段。
- 修改：`scene/LiveStream.tscn`
  - 新增 `%Barrage` 节点并挂载 `BarrageHub.gd`。
  - 将 `LocalSimulator` 放到 `%Barrage` 下。
  - 将 `CoreAudienceCharacter` 放到 `%Barrage` 下。
  - 增加新脚本的 `ext_resource`。

## 约束

- 不添加 GUT 测试。
- 不重构 `BaseCharacterLLM.gd`。
- 不修改 `LLMConnect`、`LLMRequest` 或 Provider 加载逻辑。
- 不回滚或清理现有未提交改动，除非学长明确要求。
- 新增文档注释使用 Godot `##` 形式，注释内容使用中文。
- `CoreAudienceCharacter` 必须继承 `BaseAICharacter`，不能继承 `BarrageSource`。

## Skill 使用指引

执行代理在以下任务中**必须**调用对应 Skill：

| 任务 | Skill | 用途 |
|------|-------|------|
| 任务 2、3、4 | `godot-gdscript-guide` | 编写 GDScript 前读取命名、类型、信号、反模式规范 |
| 任务 5 | `godot-interactive` | 场景操作通过 MCP 完成，避免手动编辑 .tscn |
| 任务 6 | `godot-interactive` | 运行项目、获取调试输出 |

---

### 任务 1：新增核心观众配置

**文件：**
- 新建：`config/audience.cfg`

- [ ] **步骤 1：创建 `config/audience.cfg`**

写入完整内容：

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

- [ ] **步骤 2：确认配置可读且不含密钥**

运行：

```bash
sed -n '1,120p' config/audience.cfg
```

预期：

- 输出包含 `[core_viewer]`、`[prompt]`、`[seed]`。
- 文件中没有 API key、token 或其他密钥。

- [ ] **步骤 3：提交**

```bash
git add config/audience.cfg
git commit -m "feat: add core audience config"
```

---

### 任务 2：新增 BarrageHub

**文件：**
- 新建：`script/livestream/BarrageHub.gd`

- [ ] **步骤 1：创建 `script/livestream/BarrageHub.gd`**

写入完整内容：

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

- [ ] **步骤 2：执行脚本解析校验**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/livestream/BarrageHub.gd
```

预期：

- 退出码为 `0`。
- `BarrageHub.gd` 没有解析错误。

- [ ] **步骤 3：提交**

```bash
git add script/livestream/BarrageHub.gd
git commit -m "feat: add barrage hub"
```

---

### 任务 3：新增 CoreAudienceCharacter

**文件：**
- 新建：`script/audience/CoreAudienceCharacter.gd`

- [ ] **步骤 1：创建目录**

运行：

```bash
mkdir -p script/audience
```

- [ ] **步骤 2：创建 `script/audience/CoreAudienceCharacter.gd`**

写入完整内容：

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
	# 保存配置值，因为 super._ready() 会用全局默认值覆盖 _provider/_model
	var cfg_provider := _provider
	var cfg_model := _model
	super._ready()
	if cfg_provider != "" and cfg_model != "":
		switch_provider(cfg_provider, cfg_model)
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
	match _state:
		AudienceState.COOLDOWN:
			_state = AudienceState.IDLE
			_generate_from_prompt("请根据刚才主播的回复，继续发一条自然、简短的弹幕。")
		AudienceState.ERROR_BACKOFF:
			_state = AudienceState.IDLE
			_generate_from_prompt(_initial_message)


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

- [ ] **步骤 3：执行脚本解析校验**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/audience/CoreAudienceCharacter.gd
```

预期：

- 退出码为 `0`。
- `CoreAudienceCharacter.gd` 没有解析错误。

- [ ] **步骤 4：提交**

```bash
git add script/audience/CoreAudienceCharacter.gd
git commit -m "feat: add core audience character"
```

---

### 任务 4：让 LiveStream 通过 BarrageHub 接收弹幕

**文件：**
- 修改：`script/livestream/LiveStream.gd`

- [ ] **步骤 1：替换本地模拟器引用**

在 `script/livestream/LiveStream.gd` 中，将：

```gdscript
@onready var simulator: LocalSimulator = %本地模拟器
```

替换为：

```gdscript
@onready var barrage: BarrageHub = %Barrage
```

- [ ] **步骤 2：更新 `_ready()`，启动 BarrageHub**

将：

```gdscript
	simulator.start()
```

替换为：

```gdscript
	barrage.start()
```

- [ ] **步骤 3：更新 `_notification()`，停止 BarrageHub**

将：

```gdscript
	if what == NOTIFICATION_PREDELETE and simulator != null:
		simulator.stop()
```

替换为：

```gdscript
	if what == NOTIFICATION_PREDELETE and barrage != null:
		barrage.stop()
```

- [ ] **步骤 4：更新信号连接**

将：

```gdscript
	simulator.barrage_received.connect(_on_barrage_received)
```

替换为：

```gdscript
	barrage.barrage_received.connect(_on_barrage_received)
```

- [ ] **步骤 5：限制触发主播 LLM 的事件类型**

将整个 `_on_barrage_received()` 方法替换为：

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
			_add_affection(int(metadata.get("amount", 0)) / 10)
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

- [ ] **步骤 6：主播表现完成后通知 BarrageHub**

将：

```gdscript
func _on_vtuber_presentation_completed(full_text: String) -> void:
	_llm_busy = false
	_show_anchor_text(full_text)
	_try_send_next_llm_message()
```

替换为：

```gdscript
func _on_vtuber_presentation_completed(full_text: String) -> void:
	_llm_busy = false
	_show_anchor_text(full_text)
	if barrage != null:
		barrage.notify_anchor_reply(full_text)
	_try_send_next_llm_message()
```

- [ ] **步骤 7：执行脚本解析校验**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --check-only --script res://script/livestream/LiveStream.gd
```

预期：

- 退出码为 `0`。
- `LiveStream.gd` 没有解析错误。

- [ ] **步骤 8：提交**

```bash
git add script/livestream/LiveStream.gd
git commit -m "feat: route livestream through barrage hub"
```

---

### 任务 5：接线 LiveStream 场景（MCP 操作）

> **Skill：** 执行前调用 `godot-interactive` 获取 MCP 工具使用指引。
> **前提：** Godot 编辑器已打开项目，MCP 插件已启用，WebSocket 端口 6550 可连。

**文件：**
- 修改：`scene/LiveStream.tscn`

- [ ] **步骤 1：通过 MCP 添加 Barrage 容器节点**

使用 MCP 工具在 `scene/LiveStream.tscn` 的根节点下添加 BarrageHub 节点：

```
mcp__godot__add_node(
  projectPath = "<project_path>",
  scenePath = "scene/LiveStream.tscn",
  parentNodePath = "root",
  nodeType = "Node",
  nodeName = "Barrage",
  properties = { "unique_name_in_owner": true }
)
```

- [ ] **步骤 2：通过 MCP 挂载 BarrageHub 脚本**

在 Godot 编辑器中为 `Barrage` 节点设置脚本 `res://script/livestream/BarrageHub.gd`。

- [ ] **步骤 3：通过 MCP 将本地模拟器移入 Barrage**

将场景中已有的 `本地模拟器` 节点移动为 `Barrage` 的子节点。如果 MCP 不支持移动节点，则：
1. 删除原 `本地模拟器` 节点
2. 在 `Barrage` 下重新添加同名节点并挂载 `res://script/livestream/LocalSimulator.gd`

```
mcp__godot__add_node(
  projectPath = "<project_path>",
  scenePath = "scene/LiveStream.tscn",
  parentNodePath = "root/Barrage",
  nodeType = "Node",
  nodeName = "本地模拟器",
  properties = { "script": "res://script/livestream/LocalSimulator.gd" }
)
```

- [ ] **步骤 4：通过 MCP 添加核心观众节点**

```
mcp__godot__add_node(
  projectPath = "<project_path>",
  scenePath = "scene/LiveStream.tscn",
  parentNodePath = "root/Barrage",
  nodeType = "Control",
  nodeName = "核心观众",
  properties = {
    "script": "res://script/audience/CoreAudienceCharacter.gd",
    "config_path": "res://config/audience.cfg"
  }
)
```

注意：`CoreAudienceCharacter` 继承 `BaseAICharacter` → `Control`，所以节点类型必须是 `Control`。

- [ ] **步骤 5：通过 MCP 保存场景**

```
mcp__godot__save_scene(
  projectPath = "<project_path>",
  scenePath = "scene/LiveStream.tscn"
)
```

- [ ] **步骤 6：检查场景引用**

运行：

```bash
rg -n 'Barrage|本地模拟器|核心观众|BarrageHub|CoreAudienceCharacter' scene/LiveStream.tscn
```

预期：

- 输出包含 `name="Barrage"`。
- 输出包含 `name="本地模拟器"` 且 parent 为 `Barrage`。
- 输出包含 `name="核心观众"` 且 parent 为 `Barrage`。

- [ ] **步骤 7：用 headless Godot 打开工程检查解析**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --quit
```

预期：

- 退出码为 `0`。
- 没有指向 `scene/LiveStream.tscn`、`BarrageHub.gd`、`CoreAudienceCharacter.gd` 的解析错误。

- [ ] **步骤 8：提交**

```bash
git add scene/LiveStream.tscn
git commit -m "feat: wire core audience into livestream scene"
```

---

### 任务 6：手动运行验收

**文件：**
- 本任务预期不修改文件。

- [ ] **步骤 1：确认分支与工作区**

运行：

```bash
git status --short --branch
```

预期：

- 当前分支是 `dev-lagsli`。
- 只剩预期内的既有无关本地改动。
- 任务 1 到任务 5 的实现改动都已提交。

- [ ] **步骤 2：手动运行主场景**

运行：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path .
```

预期人工观测：

- 直播场景能打开。
- 本地背景弹幕仍会出现。
- 启动后会出现一条核心观众弹幕。
- 主播会回复核心观众弹幕。
- 主播表现完成后，核心观众等待冷却并生成下一条弹幕。
- 普通背景弹幕不再触发主播回复。
- 玩家输入仍会触发主播回复。

- [ ] **步骤 3：检查控制台输出**

预期：

- 没有解析错误。
- 没有 `%Barrage` 节点缺失错误。
- 没有 `notify_anchor_reply` 方法缺失错误。
- 如果 `config/model_secrets.local.cfg` 缺少 API key，LLM 请求可以失败，但场景不能崩溃，应只显示或记录请求失败。

- [ ] **步骤 4：推送实现分支**

```bash
git push origin dev-lagsli
```

预期：

- 推送成功。
- `origin/dev-lagsli` 包含设计提交、计划提交和实现提交。

---

## 最终验收清单

- [ ] `config/audience.cfg` 存在，且不包含密钥。
- [ ] `BarrageHub.gd` 会转发子级 `barrage_received` 信号。
- [ ] `CoreAudienceCharacter.gd` 继承 `BaseAICharacter`。
- [ ] `CoreAudienceCharacter.gd` 发出的 metadata 中 `type == "core_viewer"`。
- [ ] `LiveStream.gd` 连接 `%Barrage`，不再直接连接 `%本地模拟器`。
- [ ] `LiveStream.gd` 只为 `core_viewer` 和 `player` 入队主播 LLM。
- [ ] `LiveStream.gd` 在主播表现完成后调用 `barrage.notify_anchor_reply(full_text)`。
- [ ] `LiveStream.tscn` 中存在 `Barrage`，其子级包含 `本地模拟器` 和 `核心观众`。
- [ ] 背景 `normal` 弹幕只做视觉展示。
- [ ] 未添加 GUT 测试。
