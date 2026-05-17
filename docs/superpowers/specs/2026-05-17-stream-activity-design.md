# 直播活动系统设计

日期：2026-05-17

## 问题描述

主播的直播内容（"聊日常" / "玩游戏" / "歌回"等）当前写死在 `VtuberCharacterConfigResource.stream_content` 中，是一个纯文本字符串，无法：

1. 按活动类型动态加载不同的 prompt、工具和观众交互策略
2. 在活动中挂载专属 LLM 工具（如游戏操作工具、点歌工具）
3. 按活动类型调节观众互动频率（游戏时减少打断，歌回时降低弹幕触发）
4. 在运行中切换活动（预留接口）

本 spec 将 `stream_content: String` 提升为一级的 `StreamActivityResource`，通过 `StreamActivityManager` 管理活动的应用和工具生命周期。

## 设计方案

### 核心思路

新建 `StreamActivityResource`（extends Resource），每个活动一个 .tres 文件，配置活动上下文 prompt、自驱模板、工具脚本列表、观众交互模式。新建 `StreamActivityManager`（Node），挂为 AnchorRuntime 子节点，负责活动应用时的工具注册/移除和 prompt 更新。

`VtuberCharacterConfigResource` 中的 `stream_content: String` 字段删除，活动上下文改由 Manager 通过 `update_activity_context()` 注入。

MVP 范围：开播前强制选择一个活动（Inspector 配置或后续 UI）。运行中切换接口预留。

### 改动范围

| 文件 | 改动类型 | 说明 |
|------|---------|------|
| `script/livestream/resources/StreamActivityResource.gd` | 新增 | 活动资源类 |
| `script/livestream/StreamActivityManager.gd` | 新增 | 活动管理器 |
| `script/vtuber/resources/VtuberCharacterConfigResource.gd` | 修改 | 删除 stream_content 字段 |
| `script/vtuber/VtuberCharacter.gd` | 修改 | 新增 update_activity_context / _rebuild_system_message，删除 _build_stream_content_prompt，简化 _apply_character_config |
| `script/livestream/AnchorRuntime.gd` | 修改 | 持有 StreamActivityManager 引用，自驱模板从活动读取，_should_require_response 加入活动模式判断 |
| `resources/vtuber/default_vtuber_config.tres` | 修改 | 移除 stream_content 字段值 |
| `resources/livestream/activities/chat_general.tres` | 新增 | 默认杂谈活动资源 |
| `scene/LiveStream.tscn` | 修改 | AnchorRuntime 下新增 StreamActivityManager 子节点 |

### 不在本次范围

- **活动选择 UI**：开播前的活动选择界面，独立 spec
- **运行中活动切换**：`transition_to()` 接口预留但不暴露 UI
- **活动专属工具实现**：GameActionTool、SingSongTool 等具体工具，每个独立设计和开发
- **self_driven_template 占位符替换**：`{game_state}` 等占位符机制，随具体活动工具一起设计
- **观众投票 / LLM 自主切换活动**：后续迭代

## 第一节：StreamActivityResource

位置：`script/livestream/resources/StreamActivityResource.gd`

```gdscript
class_name StreamActivityResource
extends Resource

## 活动唯一标识，如 "chat_general"、"gaming_osu"。
## 删除条件：当活动管理改为注册表模式时。
@export var activity_id: String = ""

## 活动显示名，如 "自由杂谈"。
## 删除条件：当活动名改为由 LLM 动态生成时。
@export var title: String = ""

## 注入主播 system prompt 的活动上下文描述。
## 定义主播当前环节应围绕什么内容展开直播。
## 删除条件：当 prompt 构建迁移到独立 PromptBuilder 时。
@export_multiline var context_prompt: String = ""

## 自驱 user message 模板。
## 空字符串时使用 AnchorRuntime 默认模板。
## 非空时替换默认模板，支持 {game_state} 等占位符（随具体活动工具实现）。
## 删除条件：当模板机制改为 PromptBuilder 时。
@export_multiline var self_driven_template: String = ""

## 活动专属工具脚本列表。
## 运行时由 StreamActivityManager 实例化并注册到 VtuberCharacter._tools。
## 每个 Script 必须继承 LLMTool。
## 删除条件：当工具挂载改为声明式配置时。
@export var activity_tools: Array[Script] = []

## 观众交互模式，影响 AnchorRuntime 对弹幕缓冲区的消费策略。
## 0 = FREE（正常触发），1 = REDUCED（阈值翻倍），2 = MUTED（不强制回应）。
## 删除条件：当交互模式改为由 session config 控制时。
@export_enum("FREE:0", "REDUCED:1", "MUTED:2") var audience_interaction_mode: int = 0

## 活动扩展数据，供具体活动工具读取。
## 删除条件：当扩展数据改为独立 Resource 时。
@export var metadata: Dictionary = {}
```

**context_prompt 示例**（杂谈）：

```
当前环节：自由杂谈。聊日常、回应弹幕、随性发挥。围绕你自己感兴趣的话题自然展开直播。
```

**context_prompt 示例**（游戏）：

```
当前环节：正在玩游戏。一边打一边和观众聊天，注意力主要在游戏上。
```

**self_driven_template**：空字符串表示使用 AnchorRuntime 默认模板（`[系统：继续你的直播内容...]`）。非空时替换，支持占位符供活动工具回填。

**activity_tools**：Script 引用列表，运行时由 StreamActivityManager 实例化。工具构造函数参数通过 Manager 传入回调。

## 第二节：StreamActivityManager

位置：`script/livestream/StreamActivityManager.gd`，挂为 AnchorRuntime 的子节点。

```gdscript
class_name StreamActivityManager
extends Node

## Inspector 中选择当前活动。
## 删除条件：当活动选择改为 UI 驱动时。
@export var activity: StreamActivityResource

## VtuberCharacter 节点路径。
## 删除条件：当节点引用改为依赖注入时。
@export_node_path("Node") var anchor_character_path: NodePath

## 运行时解析的 VtuberCharacter 引用。
var _anchor_character: Node

## 当前已注册的活动工具实例。
## 删除条件：当工具生命周期改为独立管理器时。
var _active_tools: Array[LLMTool] = []
```

### 核心方法

**`_ready()`**：解析节点引用，延迟应用活动配置。

```gdscript
func _ready() -> void:
    if not anchor_character_path.is_empty():
        _anchor_character = get_node_or_null(anchor_character_path)
    call_deferred("apply_activity", activity)
```

使用 `call_deferred` 确保 VtuberCharacter 的 `_ready()` 已完成 history 初始化。

**`apply_activity(activity: StreamActivityResource)`**：

1. 通知 VtuberCharacter 更新 system prompt（调用 `update_activity_context(activity.context_prompt)`）
2. 清除旧活动工具（`_unregister_activity_tools()`）
3. 实例化新活动工具并注册（`_register_activity_tools(activity)`）

```gdscript
## 应用活动配置：更新 prompt、注册工具。
## [param new_activity] 要应用的活动，null 时不执行任何操作。
## 删除条件：当活动应用逻辑改为状态机驱动时。
func apply_activity(new_activity: StreamActivityResource) -> void:
    if new_activity == null or _anchor_character == null:
        return
    # 更新主播 prompt
    if _anchor_character.has_method("update_activity_context"):
        _anchor_character.update_activity_context(new_activity.context_prompt)
    # 切换工具
    _unregister_activity_tools()
    _register_activity_tools(new_activity)
```

**`_register_activity_tools(activity)`**：

```gdscript
## 实例化活动工具并注册到 VtuberCharacter。
## 跳过 speak 工具（常驻工具由 VtuberCharacter 管理）。
## 实例化失败时 push_warning 并跳过。
## 删除条件：当工具注册改为声明式配置时。
func _register_activity_tools(activity: StreamActivityResource) -> void:
    for tool_script: Script in activity.activity_tools:
        if tool_script == null:
            continue
        var tool: LLMTool = null
        # 尝试无参构造
        if tool_script.can_instantiate():
            tool = tool_script.new()
        if tool == null:
            push_warning("StreamActivityManager: 无法实例化工具脚本 %s" % tool_script.resource_path)
            continue
        if tool.name == "speak":
            # speak 是常驻工具，由 VtuberCharacter 管理
            continue
        if _anchor_character.has_method("register_tool"):
            _anchor_character.register_tool(tool)
            _active_tools.append(tool)
```

**`_unregister_activity_tools()`**：

```gdscript
## 移除所有已注册的活动工具。
## 删除条件：当工具生命周期改为独立管理器时。
func _unregister_activity_tools() -> void:
    if _anchor_character == null:
        _active_tools.clear()
        return
    for tool: LLMTool in _active_tools:
        if _anchor_character.has_method("remove_tool"):
            _anchor_character.remove_tool(tool.name)
    _active_tools.clear()
```

**`transition_to(new_activity: StreamActivityResource)`**（预留）：

```gdscript
## 切换到指定活动。
## MVP 阶段不暴露，接口预留。
## [param new_activity] 目标活动资源。
## 删除条件：当切换逻辑改为事件总线驱动时。
func transition_to(new_activity: StreamActivityResource) -> void:
    apply_activity(new_activity)
```

### 场景结构

```
主播运行时 (AnchorRuntime)
└── 活动管理器 (Node) [StreamActivityManager]  ← 新增
```

`AnchorRuntime` 持有对 StreamActivityManager 的引用，每轮自驱从 `activity_manager.activity.self_driven_template` 读取模板。

## 第三节：VtuberCharacterConfigResource 变更与 prompt 组合

### VtuberCharacterConfigResource 改动

删除 `Stream Content` export group 整体：

```gdscript
# 删除以下字段：
@export_group("Stream Content")
@export_multiline var stream_content: String = ""
```

保留字段不变：default_system_prompt、dialogue_provider、dialogue_model、control_provider、control_model、context_rounds、control_system_prompt、gift_response_prompt。

### Prompt 组合分层

```
最终 history[0].content =
    character_config.default_system_prompt    # 角色人格（固定）
  + "\n\n" + _activity_context_prompt        # 活动上下文（由 Manager 控制，可切换）
```

### VtuberCharacter 改动

删除 `_build_stream_content_prompt()` 方法。

简化 `_apply_character_config()`：

```gdscript
func _apply_character_config() -> void:
    if character_config == null:
        push_warning("VTuber 缺少角色配置 Resource，使用空提示词和默认模型")
        return
    system_prompt = character_config.default_system_prompt
    if character_config.dialogue_provider != "":
        set("current_provider", character_config.dialogue_provider)
    if character_config.dialogue_model != "":
        set("current_model", character_config.dialogue_model)
```

不再处理 stream_content 拼接。

新增状态和方法：

```gdscript
## 当前活动上下文，由 StreamActivityManager 更新。
## 删除条件：当活动上下文改为由独立 PromptBuilder 管理时。
var _activity_context_prompt: String = ""

## 更新活动上下文并重建 system message。
## 由 StreamActivityManager 在活动应用/切换时调用。
## [param context_prompt] 活动上下文描述，空字符串表示无活动。
## 删除条件：当 prompt 管理改为独立 PromptBuilder 时。
func update_activity_context(context_prompt: String) -> void:
    _activity_context_prompt = context_prompt
    _rebuild_system_message()

## 重建 history[0] 的 system message。
## 将角色人格和活动上下文组合写入。
## 删除条件：当 prompt 管理改为独立 PromptBuilder 时。
func _rebuild_system_message() -> void:
    if history.is_empty():
        return
    var prompt := system_prompt
    if _activity_context_prompt != "":
        prompt += "\n\n" + _activity_context_prompt
    history[0].content = prompt
```

### AnchorRuntime 改动

新增 StreamActivityManager 引用：

```gdscript
## 活动管理器引用。
## 删除条件：当活动管理器改为全局单例时。
var _activity_manager: StreamActivityManager = null
```

`_resolve_nodes()` 中补充解析：

```gdscript
_activity_manager = get_node_or_null("活动管理器") as StreamActivityManager
```

`_send_self_driven_cycle()` 中读取活动模板：

```gdscript
## 构建并发送一轮自驱消息。
func _send_self_driven_cycle() -> void:
    # ...（前置校验不变）
    _buffer_snapshot = _audience_buffer.duplicate(true)
    _is_response_round = _should_require_response(_buffer_snapshot)
    var content := ""
    # 优先使用活动自定义模板
    if _activity_manager != null and _activity_manager.activity != null:
        var template := _activity_manager.activity.self_driven_template
        if template != "":
            content = _build_from_template(template, _buffer_snapshot)
    if content == "":
        content = _build_self_driven_message(_buffer_snapshot, _is_response_round)
    # ...（后续不变）
```

新增模板构建方法：

```gdscript
## 从活动模板构建自驱消息。
## 注意：使用自定义模板时，弹幕缓冲区内容不会自动注入。
## 如果活动需要在模板中包含观众消息，应在模板中使用占位符，
## 由具体活动工具在 _build_from_template 的扩展实现中填充。
## [param template] 活动自定义模板。
## [param snapshot] 本轮弹幕快照（MVP 阶段未使用，预留给后续扩展）。
## 返回构建后的 user message。
## 删除条件：当模板机制改为 PromptBuilder 时。
func _build_from_template(template: String, snapshot: Array[Dictionary]) -> String:
    # MVP 阶段：模板作为完整 user message 使用
    # 后续可扩展 {game_state}、{audience_messages} 等占位符替换
    return template
```

### 初始化时序

```
1. VtuberCharacter._ready()
   → _apply_character_config()  # 读角色人格、provider/model
   → super._ready()             # 初始化 history[0] = system_prompt

2. StreamActivityManager._ready()
   → 解析 anchor_character_path
   → call_deferred("apply_activity", activity)
   → (下一帧) apply_activity()
     → anchor_character.update_activity_context()  # 重建 history[0].content
     → _register_activity_tools()                   # 注册活动工具

3. AnchorRuntime._ready()
   → _resolve_nodes()            # 解析 _activity_manager
   → call_deferred("_kickstart_self_driven")
   → (下一帧) _kickstart_self_driven()  # 开始自驱循环
```

`StreamActivityManager` 用 `call_deferred` 延迟应用，确保 VtuberCharacter 已初始化 history。

## 第四节：audience_interaction_mode 与观众系统集成

### 活动对观众系统的影响

`StreamActivityResource.audience_interaction_mode` 控制当前活动下 AnchorRuntime 对弹幕缓冲区的消费策略：

| 模式 | 弹幕缓冲 | Gift/SC 队列 | 主播回应 |
|------|---------|-------------|---------|
| `FREE (0)` | 正常入缓冲 | 正常入队列 | 正常阈值判定 |
| `REDUCED (1)` | 正常入缓冲 | 正常入队列 | 阈值翻倍（减少强制回应频率） |
| `MUTED (2)` | 正常入缓冲 | 正常入队列 | 不触发强制回应，纯自驱 |

### AnchorRuntime 改动

`_should_require_response()` 加入活动模式判断：

```gdscript
## 判断本轮是否需要强制回应弹幕。
## 加入活动 audience_interaction_mode 判断：
## MUTED 模式下永远不强制回应，REDUCED 模式下阈值翻倍。
## [param snapshot] 本轮弹幕快照。
## 返回是否需要强制回应。
## 删除条件：当回应判定逻辑移入独立模块时。
func _should_require_response(snapshot: Array[Dictionary]) -> bool:
    if snapshot.is_empty():
        return false
    var threshold := _get_response_threshold()
    if _activity_manager != null and _activity_manager.activity != null:
        match _activity_manager.activity.audience_interaction_mode:
            2:  # MUTED
                return false
            1:  # REDUCED
                threshold *= 2
    return snapshot.size() >= threshold


## 获取当前回应阈值，从 session config 或使用默认值 5。
## 删除条件：当阈值计算改为动态策略时。
func _get_response_threshold() -> int:
    if _session_config != null:
        return _session_config.audience_response_threshold
    return 5
```

### 不改动部分

- `AudienceDirector`、`AudienceGroupManager`、`RankedViewerManager` 不感知活动，观众侧生成逻辑不变
- `AudienceEventHub` 不感知活动，事件分发不变
- 活动模式只影响 `AnchorRuntime` 对弹幕缓冲区的消费策略
- Gift/SC 谢礼物通道不受活动模式影响（始终正常处理）

## 第五节：错误处理与边界情况

### 活动缺失

`StreamActivityManager.activity` 为 null 时（Inspector 未配置）：
- `apply_activity(null)` 不执行任何操作
- `_register_activity_tools()` 跳过
- `update_activity_context("")` 传入空字符串，VtuberCharacter 不拼活动上下文
- AnchorRuntime 回退到默认自驱模板
- 不 crash，不 push_error（活动缺失是合法状态，由场景/UI 层保证约束）

### 工具实例化失败

`activity_tools` 中的 Script 无法实例化（构造函数签名不匹配）时：
- `push_warning` 跳过该工具
- 其余工具正常注册
- 不阻断活动应用流程

### 活动工具与 speak 冲突

活动工具列表中不应包含 SpeakTool（它是常驻工具，由 VtuberCharacter 管理）。`StreamActivityManager._register_activity_tools()` 跳过 `name == "speak"` 的工具实例，避免重复注册。

### 活动工具与谢礼物模式

谢礼物模式下 `VtuberCharacter._ensure_speak_tool_removed()` 只移除 speak。活动工具在谢礼物请求期间保留在 `_tools` 中。谢礼物使用专用 prompt，不提及活动工具，LLM 通常不会在谢礼物时调用游戏工具。

### 历史压缩不受影响

`compress_history()` 始终保留 `history[0]`（system message）。`_rebuild_system_message()` 只修改 `history[0].content`，不增删历史条目，压缩逻辑不受影响。

## 第六节：配置文件与资源

### 新增资源文件

`resources/livestream/activities/chat_general.tres` — 默认杂谈活动：

```
activity_id = "chat_general"
title = "自由杂谈"
context_prompt = "当前环节：自由杂谈。聊日常、回应弹幕、随性发挥。围绕你自己感兴趣的话题自然展开直播。"
self_driven_template = ""
activity_tools = []
audience_interaction_mode = 0
metadata = {}
```

### default_vtuber_config.tres 改动

移除 `stream_content` 字段值，其余保持不变。

## 验证方式

1. Inspector 中选择 `chat_general.tres` 作为活动，启动直播，验证 system prompt 包含活动上下文
2. 不选活动（activity = null），验证主播行为退化到纯角色人格（无活动上下文）
3. 自驱循环验证：自驱消息使用默认模板，主播围绕活动上下文自然展开
4. 创建一个测试活动 .tres（带 mock 工具 Script），验证工具实例化并注册到 `_tools`
5. `audience_interaction_mode = MUTED` 时，验证弹幕缓冲正常但主播不强制回应
6. 通过 Godot MCP Native 运行项目并检查日志输出

## 数据流

```
[开播初始化]
StreamActivityManager._ready()
  → call_deferred → apply_activity(activity)
  → VtuberCharacter.update_activity_context(context_prompt)
  → _rebuild_system_message() → history[0] = 角色人格 + 活动上下文
  → _register_activity_tools() → 工具实例化 → register_tool()

[自驱循环]
AnchorRuntime._send_self_driven_cycle()
  → 读取 _activity_manager.activity.self_driven_template
  → 有模板 → _build_from_template()
  → 无模板 → _build_self_driven_message()（默认）
  → VtuberCharacter.submit_chat_message()
  → 对话 LLM（携带活动工具 + speak）
  → 假流式显示 → presentation_completed

[活动切换（预留）]
StreamActivityManager.transition_to(new_activity)
  → _unregister_activity_tools()  → 逐个 remove_tool
  → apply_activity(new_activity)
  → update_activity_context()     → 重建 system message
  → _register_activity_tools()    → 注册新工具
```
