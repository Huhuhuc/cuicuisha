# 主播自驱内容设计

日期：2026-05-16

## 问题描述

主播当前完全被动——只有收到观众事件且 `anchor_trigger=true` 时才会说话：

```
观众事件 → AudienceDirector → anchor_trigger=true → AnchorRuntime → 主播说话
```

这和真实直播的节奏是反的。真实直播中，**主播一直在输出自己的内容（主线）**——聊自己的事、分享想法、延伸话题，是持续不断的。弹幕进来时，主播短暂回应（支线插入），然后自然回到自己的话题。

本 spec 确立的主次关系：

```
主线：主播自驱内容（持续输出，始终运行，不可关闭）
支线：观众弹幕/SC/礼物等事件（注入自驱 prompt 或触发独立请求）
```

核心原则：
1. **自驱是持续的** — 不是"每隔 N 秒说一次"，而是主播一直在输出。LLM 生成延迟 + 假流式字幕时间就是自然的说话节奏，不需要定时器。
2. **自驱始终开启** — 这是主播的基线状态。回应弹幕才是可选的。
3. **弹幕作为上下文注入** — 普通弹幕累积在缓冲区中，作为上下文注入自驱 prompt，主播选择性回应。
4. **分层回应策略** — SC/礼物/关注触发独立的谢礼物 LLM 请求（短 prompt，简短感谢），与自驱内容解耦；普通弹幕累积达阈值后在自驱 prompt 中要求回应。
5. **多语段批次** — 一次自驱 LLM 调用通过 `speak()` Function Calling 工具生成 2-4 段语段，减少 LLM 调用次数。
6. **假流式按语段粒度** — 每个 `speak()` 语段用假流式逐字显示，提供自然说话感。

与 `2026-05-16-livestream-pacing-rhythm-design.md` 是配套关系：节奏 spec 解决"怎么聊"（回复长度、话题衔接），本 spec 解决"什么时候聊"和"聊什么"。

## 设计方案

### 核心思路

将 `AnchorRuntime` 从"优先级队列 + 被动等待触发"改为"持续自驱循环 + 弹幕缓冲区 + 礼物/SC 独立请求"。自驱 LLM 通过 `speak()` Function Calling 工具一次生成多段语段，每段用假流式显示。普通弹幕作为上下文注入自驱 prompt。SC/礼物/关注触发独立的短 LLM 请求（谢礼物专用 prompt），插在自驱批次之间。Live2D 控制 LLM 完全异步，不阻塞任何路径。

### 改动范围

| 文件 | 改动类型 | 说明 |
|------|---------|------|
| `script/livestream/AnchorRuntime.gd` | 重构 | 自驱循环 + 弹幕缓冲区 + 礼物/SC 独立请求 + prompt 构建 |
| `script/livestream/LiveStream.gd` | 修改 | `_on_audience_event_received()` 改用 `buffer_audience_event()` |
| `script/audience/resources/AudienceSessionConfigResource.gd` | 修改 | 新增 `audience_response_threshold` |
| `resources/audience/session/default_session.tres` | 修改 | 新增默认阈值 |
| `script/vtuber/resources/VtuberCharacterConfigResource.gd` | 修改 | 新增 `stream_content` 字段 + 谢礼物 prompt |
| `resources/vtuber/default_vtuber_config.tres` | 修改 | 新增默认 stream_content + 重构系统提示词 |
| `script/vtuber/VtuberCharacter.gd` | 重构 | speak() 工具处理 + 假流式按语段显示 + Live2D 异步 + 谢礼物请求 |
| `script/vtuber/tools/SpeakTool.gd` | 新增 | speak() Function Calling 工具 |

不在本次范围：
- 直播开始前的主题选择 UI（后续迭代）
- StreamContentResource 独立资源化（话题队列、活动状态等）
- 自驱节奏的动态调节

### 第一节：AnchorRuntime 重构

从"优先级队列处理器"改为"自驱循环 + 弹幕缓冲区 + 礼物/SC 独立请求"。

**去掉的结构**：

- `_message_queue: Array[Dictionary]` — 优先级队列
- `handle_audience_event()` — 观众事件触发入口

**新增结构**：

```gdscript
## 弹幕缓冲区，累积普通弹幕和榜上观众消息。
## 每轮自驱循环开始时快照，回应轮结束后清空快照中的消息。
## FIFO 上限 50 条，超出时丢弃最老的消息。
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
var _audience_buffer: Array[Dictionary] = []

## 弹幕缓冲区最大容量。
const MAX_AUDIENCE_BUFFER_SIZE: int = 50

## 礼物/SC/关注队列，触发独立谢礼物 LLM 请求。
## 在自驱批次之间串行处理。
## 删除条件：当谢礼物逻辑改为独立节点时。
var _gift_sc_queue: Array[Dictionary] = []

## 连续谢礼物的计数器，防止自驱循环饿死。
## 达到 _max_consecutive_gift_sc 后强制恢复自驱。
## 删除条件：当谢礼物调度改为独立模块时。
var _consecutive_gift_sc_count: int = 0

## 连续谢礼物的最大次数，超过后强制恢复自驱。
const MAX_CONSECUTIVE_GIFT_SC: int = 3

## 本轮循环的弹幕快照。
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
var _buffer_snapshot: Array[Dictionary] = []

## 本轮是否为回应轮（要求主播回应弹幕）。
## 删除条件：当回应判定逻辑移入独立模块时。
var _is_response_round: bool = false

## 会话配置引用。
var _session_config: AudienceSessionConfigResource
```

**初始化**（`_ready` 中补充）：

```gdscript
func _ready() -> void:
    _resolve_nodes()
    _connect_anchor_character_signals()
    _init_session_config()
    _kickstart_self_driven()
```

**配置加载**：

```gdscript
## 从 AudienceDirector 加载会话配置。
## 删除条件：当 AnchorRuntime 直接持有 session_config 引用时。
func _init_session_config() -> void:
    if audience_events == null:
        return
    var director = audience_events.get_node_or_null("观众调度器")
    if director != null and director.session_config != null:
        _session_config = director.session_config
```

**自驱循环**：

```gdscript
## 启动初始自驱消息。
## 删除条件：当启动时机改为由外部事件触发时。
func _kickstart_self_driven() -> void:
    if anchor_character == null:
        return
    _send_self_driven_cycle()

## 表现完成回调：处理礼物/SC 队列（有门限），然后启动下一轮自驱。
func _on_anchor_presentation_completed(full_text: String) -> void:
    _anchor_busy = false
    anchor_reply_completed.emit(full_text)
    if audience_events != null:
        audience_events.notify_anchor_reply(full_text)
    # 每轮都清空快照中的消息，防止重复回应
    _flush_snapshot_from_buffer()
    _is_response_round = false
    # 谢礼物有门限：连续谢 N 条后强制恢复自驱
    if not _gift_sc_queue.is_empty() and _consecutive_gift_sc_count < MAX_CONSECUTIVE_GIFT_SC:
        _consecutive_gift_sc_count += 1
        _send_gift_sc_response()
    else:
        _consecutive_gift_sc_count = 0
        _send_self_driven_cycle()

## 构建并发送一轮自驱消息。
## 删除条件：当自驱循环改为外部调度时。
func _send_self_driven_cycle() -> void:
    if _anchor_busy:
        return
    if anchor_character == null:
        return
    _buffer_snapshot = _audience_buffer.duplicate()
    _is_response_round = _should_require_response(_buffer_snapshot)
    var content := _build_self_driven_message(_buffer_snapshot, _is_response_round)
    _anchor_busy = true
    subtitle_requested.emit("响应中....")
    if anchor_character.has_method("submit_chat_message"):
        anchor_character.submit_chat_message(content)
    elif anchor_character.has_method("send_message"):
        anchor_character.send_message(content)
    else:
        _on_anchor_response_error("主播角色缺少可用的消息提交接口")

## 发送谢礼物/SC 独立请求。
## 使用专用短 prompt，生成简短感谢语。
## 删除条件：当谢礼物逻辑改为独立节点时。
func _send_gift_sc_response() -> void:
    if _gift_sc_queue.is_empty() or _anchor_busy:
        return
    if anchor_character == null:
        return
    var event: Dictionary = _gift_sc_queue.pop_front()
    _anchor_busy = true
    subtitle_requested.emit("响应中....")
    if anchor_character.has_method("submit_gift_sc_response"):
        anchor_character.submit_gift_sc_response(event)
    else:
        _anchor_busy = false
        _send_self_driven_cycle()
```

**弹幕入缓冲区**：

```gdscript
## 将观众事件分流：礼物/SC/关注入礼物队列，其余入弹幕缓冲区。
## 弹幕缓冲区 FIFO 上限 50 条，超出时丢弃最老的消息。
## [param user] 观众昵称
## [param text] 消息文本
## [param metadata] 事件元数据（类型等）
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
func buffer_audience_event(user: String, text: String, metadata: Dictionary) -> void:
    var event_type := str(metadata.get("type", ""))
    match event_type:
        "sc", "gift", "follow":
            _gift_sc_queue.append({
                "user": user,
                "text": text,
                "metadata": metadata,
            })
        _:
            if _audience_buffer.size() >= MAX_AUDIENCE_BUFFER_SIZE:
                _audience_buffer.pop_front()
            _audience_buffer.append({
                "user": user,
                "text": text,
                "metadata": metadata,
            })
```

**错误回调**：

```gdscript
func _on_anchor_response_error(msg: String) -> void:
    _anchor_busy = false
    _is_response_round = false
    subtitle_error.emit(msg)
    # 礼物/SC 优先，否则继续自驱
    if not _gift_sc_queue.is_empty():
        _send_gift_sc_response()
    else:
        _send_self_driven_cycle()
```

### 第二节：speak() 工具与多语段显示

#### 2.1 SpeakTool

新增 `script/vtuber/tools/SpeakTool.gd`：

```gdscript
## 主播自驱语段输出工具。
## LLM 在一次响应中调用 2-4 次，每次生成一条独立语段。
## VtuberCharacter 收集所有 speak() 调用后按顺序假流式显示。
## 删除条件：当主播输出改为纯文本流式时。
class_name SpeakTool
extends "res://script/LLM/llm_tool.gd"

## 语段收集回调，由 VtuberCharacter 注册。
var _on_speak: Callable = Callable()

func _init(on_speak: Callable = Callable()) -> void:
    _on_speak = on_speak
    name = "speak"
    description = "输出一段直播语段。每次调用代表一段独立的发言，可以在一次响应中多次调用。"
    parameters = {
        "type": "object",
        "properties": {
            "text": {
                "type": "string",
                "description": "这段语段的完整文本内容。"
            },
        },
        "required": ["text"],
    }

## 工具执行：将语段文本通过回调传递给 VtuberCharacter。
## [param args] 工具参数（包含 text）
## 返回执行结果字符串。
## 删除条件：当主播输出改为纯文本流式时。
func execute(args: Dictionary) -> String:
    var text := str(args.get("text", ""))
    if not text.is_empty() and _on_speak.is_valid():
        _on_speak.call(text)
    return "语段已记录"
```

#### 2.2 VtuberCharacter 多语段处理

VtuberCharacter 的对话 LLM 注册 `SpeakTool`（Callable 回调模式），设置 `complete_after_tool_calls = true`。LLM 生成完所有 `speak()` 调用后，VtuberCharacter 按顺序对每段语段执行假流式显示。

**状态变量**：

```gdscript
## speak() 工具收集的语段队列。
var _speech_queue: Array[String] = []

## 当前正在假流式显示的文本。
var _displayed_text: String = ""

## 表现是否已完成。
var _presentation_finished: bool = true

## 当前是否为谢礼物模式（区分自驱和谢礼物的 _on_complete 行为）。
## 删除条件：当两种模式拆分为独立方法时。
var _is_gift_sc_mode: bool = false
```

**工具注册**：在 `_ready()` 或 `_apply_character_config()` 中注册 SpeakTool，传入回调。

```gdscript
# 注册 speak() 工具，回调收集语段
register_tool(SpeakTool.new(_on_speak_callback))

## speak() 工具回调，将语段文本加入队列。
## [param text] 语段文本
## 删除条件：当输出改为纯文本流式时。
func _on_speak_callback(text: String) -> void:
    _speech_queue.append(text)
```

**submit_chat_message() 改造**：注册 SpeakTool，设置 `complete_after_tool_calls = true`。

```gdscript
func submit_chat_message(new_text: String, priority: int = 0) -> void:
    if not _presentation_finished:
        response_error.emit("角色表现仍在进行中，拒绝覆盖当前字幕")
        return
    if LLM.log_level >= LLM.LogLevel.SIMPLE:
        print("输入: %s" % new_text)
    _displayed_text = ""
    _speech_queue.clear()
    _is_gift_sc_mode = false
    _presentation_finished = false
    _update_subtitle("响应中....")
    # 确保 SpeakTool 已注册
    _ensure_speak_tool_registered()
    send_message(new_text, priority, false, true)
```

**LLM 完成回调（模式分支）**：根据 `_is_gift_sc_mode` 走不同路径。自驱路径处理 speak() 语段队列 + Live2D 异步；谢礼物路径直接完成。

```gdscript
func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
    super._on_complete(full_text, _finish_reason, usage)
    if _is_gift_sc_mode:
        # 谢礼物路径：SSE 流式已在 _on_chunk_received 中实时显示字幕
        # 直接完成，不等待 Live2D，不处理 speak 队列
        _finish_presentation()
        return
    # 自驱路径：speak() 工具模式
    # fallback：如果 LLM 没调用 speak() 而是直接生成了文本，将完整文本作为单语段
    if _speech_queue.is_empty() and full_text != "":
        _speech_queue.append(full_text)
    if LLM.log_level >= LLM.LogLevel.SIMPLE:
        print("[对话LLM] 完成，收集到 %d 段语段" % _speech_queue.size())
    # 异步发起 Live2D 控制分析
    if _live2d_controller != null:
        var all_text := " ".join(_speech_queue)
        var recent: Array = []
        var rounds: int = _live2d_controller._context_rounds
        var end_idx: int = maxi(1, history.size() - 1)
        var start_idx: int = maxi(1, end_idx - rounds * 2)
        for i: int in range(start_idx, end_idx):
            recent.append(history[i])
        _live2d_controller.analyze_and_apply(all_text, system_prompt, recent, _on_control_complete)
    _display_next_speech()

## 确保 SpeakTool 已注册到工具列表中。
## 删除条件：当工具注册改为静态配置时。
func _ensure_speak_tool_registered() -> void:
    for tool: LLMTool in _tools:
        if tool.name == "speak":
            return
    register_tool(SpeakTool.new(_on_speak_callback))

## 确保谢礼物请求不使用 SpeakTool。
## 临时移除 speak 工具，请求完成后恢复。
## 删除条件：当两种模式拆分为独立方法时。
func _ensure_speak_tool_removed() -> void:
    for i: int in range(_tools.size() - 1, -1, -1):
        if _tools[i].name == "speak":
            _tools.remove_at(i)
            return
```

**SSE chunk 处理（双模式）**：

```gdscript
## 流式 delta 回调。
## 自驱模式：不处理（文本通过 speak() 工具收集）。
## 谢礼物模式：直接更新字幕（真实 SSE 流式）。
func _on_chunk_received(delta: String) -> void:
    if _is_gift_sc_mode:
        _displayed_text += delta
        _update_subtitle(_displayed_text)
```

**显示下一条语段**：

```gdscript
## 显示下一条语段。队列为空时触发 presentation_completed。
## 删除条件：当显示逻辑迁移到独立字幕组件时。
func _display_next_speech() -> void:
    if _speech_queue.is_empty():
        _finish_presentation()
        return
    var text: String = _speech_queue.pop_front()
    _displayed_text = ""
    _fake_stream_text(text)
```

**假流式按语段粒度**：每段语段独立假流式显示，保留自然的逐字效果。

```gdscript
## 对单个语段执行假流式显示。
## [param text] 语段完整文本
## 删除条件：当使用真实语音/字幕时间轴驱动时。
func _fake_stream_text(text: String) -> void:
    for i: int in range(text.length()):
        var ch: String = text.substr(i, 1)
        _displayed_text += ch
        _update_subtitle(_displayed_text)
        var delay: float = 1.0 / maxf(fake_stream_chars_per_second, 1.0)
        if _is_pause_character(ch):
            delay += fake_stream_punctuation_pause
        await get_tree().create_timer(delay).timeout
    # 语段间短暂停顿
    await get_tree().create_timer(0.3).timeout
    _display_next_speech()
```

### 第三节：谢礼物/SC 独立请求

VtuberCharacter 新增 `submit_gift_sc_response()` 方法，使用专用短 prompt 生成简短感谢语。

**谢礼物 prompt**（`VtuberCharacterConfigResource` 新增）：

```gdscript
@export_group("Gift Response")
## 谢礼物/SC 的系统提示词。
## 生成简短的感谢语，不需要长篇大论。
## 删除条件：当谢礼物 prompt 改为动态构建时。
@export_multiline var gift_response_prompt: String = "你是一个 VTuber 主播，正在感谢观众的支持。用简短自然的语气表达感谢，1-2 句话即可。不要使用括号包裹动作描写。"
```

**VtuberCharacter 谢礼物请求**：

```gdscript
## 提交谢礼物/SC 独立请求。
## 使用专用 prompt 生成简短感谢语，不使用 speak() 工具。
## 临时替换 history[0] 的 system message content 为谢礼物 prompt。
## [param event] 礼物/SC 事件（user, text, metadata）
## 删除条件：当谢礼物逻辑改为独立节点时。
func submit_gift_sc_response(event: Dictionary) -> void:
    _displayed_text = ""
    _speech_queue.clear()
    _is_gift_sc_mode = true
    _presentation_finished = false
    var event_type := str(event.metadata.get("type", ""))
    var user_msg := ""
    match event_type:
        "sc":
            user_msg = "%s 发了一条醒目留言：%s" % [str(event.user), str(event.text)]
        "gift":
            user_msg = "%s 送了 %s x%d" % [str(event.user), str(event.metadata.get("gift_id", "礼物")), int(event.metadata.get("amount", 1))]
        "follow":
            user_msg = "%s 关注了你" % str(event.user)
    _update_subtitle("响应中....")
    # 谢礼物模式：移除 speak 工具
    _ensure_speak_tool_removed()
    # 临时替换 history[0] 的 system message（直接修改 content，不是 system_prompt 变量）
    # send_message() 从 history 构建 messages，所以必须改 history 本身
    var saved_system_content := ""
    if not history.is_empty() and character_config != null and character_config.gift_response_prompt != "":
        saved_system_content = history[0].content
        history[0].content = character_config.gift_response_prompt
    send_message(user_msg, 0, false, false)
    # send_message 同步构建请求后立即恢复
    if saved_system_content != "":
        history[0].content = saved_system_content
```

**错误处理**：VtuberCharacter 必须重写 `_on_error` 回调，确保所有状态在错误路径中正确重置，防止死循环。

```gdscript
## 请求错误回调：重置所有表现状态，防止死锁。
## BaseAICharacter._on_error 会 emit response_error，
## AnchorRuntime 收到后尝试下一条消息。
## 删除条件：当状态管理改为独立状态机时。
func _on_error(error_msg: String) -> void:
    # 重置表现状态，允许下一次请求
    _presentation_finished = true
    _is_gift_sc_mode = false
    _speech_queue.clear()
    _displayed_text = ""
    super._on_error(error_msg)
```

谢礼物请求不注册 `speak()` 工具（`complete_after_tool_calls = false`），LLM 直接生成文本。`_on_chunk_received()` 直接更新字幕（真实 SSE 流式），`_on_complete()` 后直接 `_finish_presentation()`。

### 第四节：Prompt 构建与阈值判定

每轮自驱循环构建三种模式的 prompt（与第二节的设计一致）：

```gdscript
## 根据弹幕快照和回应标记构建自驱 user message。
## [param snapshot] 本轮弹幕快照
## [param require_response] 是否强制回应
## 返回完整的 user message 字符串。
## 删除条件：当 prompt 构建迁移到独立 PromptBuilder 时。
func _build_self_driven_message(snapshot: Array[Dictionary], require_response: bool) -> String:
    if snapshot.is_empty():
        return "[系统：没有新的弹幕，继续你的直播内容]"
    var msg := "[系统：继续你的直播内容\n\n最近的观众消息："
    for event: Dictionary in snapshot:
        var event_type := str(event.metadata.get("type", ""))
        var line := "- %s: %s" % [str(event.user), str(event.text)]
        msg += "\n" + line
    if require_response:
        msg += "\n\n请回应上述观众消息，同时继续你的直播内容。"
    else:
        msg += "\n\n你可以自然地回应其中感兴趣的消息，也可以继续自己的话题。"
    return msg
```

**阈值判定**：

```gdscript
## 判断本轮是否需要强制回应弹幕。
## 普通弹幕累积达阈值时强制回应。
## SC/礼物/关注不在此判断——它们走独立的谢礼物请求。
## [param snapshot] 本轮弹幕快照
## 返回是否需要强制回应。
## 删除条件：当回应判定逻辑移入独立模块时。
func _should_require_response(snapshot: Array[Dictionary]) -> bool:
    if snapshot.is_empty():
        return false
    var threshold := 5
    if _session_config != null:
        threshold = _session_config.audience_response_threshold
    return snapshot.size() >= threshold
```

**快照清空**：

```gdscript
## 将本轮快照中的消息从缓冲区移除。
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
func _flush_snapshot_from_buffer() -> void:
    for snapshot_event: Dictionary in _buffer_snapshot:
        var idx := _audience_buffer.find(snapshot_event)
        if idx >= 0:
            _audience_buffer.remove_at(idx)
    _buffer_snapshot.clear()
```

### 第五节：LiveStream 集成改动

`LiveStream._on_audience_event_received()` 中，去掉 `anchor_trigger` 判断，所有非氛围弹幕事件统一进入缓冲区。

```gdscript
# 渲染 UI（不变）
_render_audience_event(user, text, metadata)

# 非氛围弹幕入缓冲区（buffer_audience_event 内部分流）
if not metadata.get("atmosphere", false):
    if anchor_runtime != null:
        anchor_runtime.buffer_audience_event(user, text, metadata)
```

`enqueue_anchor_message()` 保留用于系统级直接消息，不再被观众事件管线调用。

### 第六节：直播内容与提示词

**VtuberCharacterConfigResource 新增字段**：

```gdscript
@export_group("Stream Content")
## 直播内容描述，定义主播本次直播的话题、活动、状态。
## 开播前由场景或 UI 注入。
## 当前为纯文本，后续扩展为独立的 StreamContentResource，
## 支持话题队列、活动状态、动态内容注入等。
## 删除条件：当迁移到独立 StreamContentResource 时。
@export_multiline var stream_content: String = ""
```

**默认值**（`default_vtuber_config.tres`）：

```
stream_content = "今天心情不错，刚吃了个好吃的布丁，想和大家聊聊日常"
```

**系统提示词重构**（`default_system_prompt`）：

```
你是一个正在直播的 VTuber 主播。你一直在直播，持续输出自己的内容是你的基本状态。

## 直播节奏

- 你是直播的主角，持续输出自己的内容是你的基本状态。
- 你会看到观众消息，感兴趣时自然回应，回应完后回到自己的话题。
- 被要求回应时，回应观众消息同时继续你的直播内容，不要只回应观众而不说自己的话。

## 回复节奏

- 回复长度必须有变化：短回复和长回复交替出现。
- 不要每条回复都写成长段落。

## 话题衔接

- 先回应对方说的话，再自然延伸到相关话题。
- 允许在同一个话题上多聊几个来回。

## 禁止规则

- 禁止在回复中使用括号包裹动作描写，只输出纯对话文本。
```

**VtuberCharacter 扩展接口**：

```gdscript
## 构建直播内容提示词章节。
## 当前从 character_config.stream_content 读取纯文本。
## 后续可替换为从 StreamContentResource 构建多章节内容。
## 删除条件：当提示词构建迁移到独立 PromptBuilder 时。
func _build_stream_content_prompt() -> String:
    if character_config == null or character_config.stream_content == "":
        return ""
    return "\n## 直播内容\n\n%s\n\n围绕这些内容自然展开直播，不要机械地复述。" % character_config.stream_content

## 应用角色配置。
func _apply_character_config() -> void:
    if character_config == null:
        push_warning("VTuber 缺少角色配置 Resource，使用空提示词和默认模型")
        return
    var prompt := character_config.default_system_prompt
    var content_section := _build_stream_content_prompt()
    if content_section != "":
        prompt += "\n\n" + content_section
    system_prompt = prompt
    if character_config.dialogue_provider != "":
        set("current_provider", character_config.dialogue_provider)
    if character_config.dialogue_model != "":
        set("current_model", character_config.dialogue_model)
```

**扩展路径**（不在本次范围，但接口预留）：
- `stream_content: String` → `StreamContentResource`
- `_build_stream_content_prompt()` 内部从 Resource 构建多子章节
- 直播过程中动态更新 Resource 内容

### 第七节：Live2D 控制异步化

Live2D 控制 LLM 完全异步运行，不阻塞任何路径（自驱批次和谢礼物请求均不等待）。

```gdscript
## 控制阶段完成回调，异步应用表情/动作。
## 删除条件：当控制逻辑移至独立控制器时。
func _on_control_complete(error_msg: String = "") -> void:
    if error_msg != "":
        push_warning("Live2D控制失败: %s" % error_msg)
    elif LLM.log_level >= LLM.LogLevel.SIMPLE:
        print("[Live2D控制] 表情/动作已应用（异步）")
```

Live2D 控制在 `_on_complete()` 中异步发起，不等待完成，不影响表现完成判定。上一轮的表情状态自然延续到下一轮的开始。

### 第八节：配置汇总

**AudienceSessionConfigResource 新增**：

```gdscript
@export_group("Self-Driven Rhythm")
## 触发强制回应的普通弹幕累积数量阈值。
## 默认 5：累积 5 条普通弹幕后，下一轮自驱要求主播回应。
## 删除条件：当回应阈值改为动态计算时。
@export_range(1, 20, 1) var audience_response_threshold: int = 5
```

**VtuberCharacterConfigResource 新增**：

```gdscript
@export_group("Stream Content")
@export_multiline var stream_content: String = ""

@export_group("Gift Response")
@export_multiline var gift_response_prompt: String = "你是一个 VTuber 主播，正在感谢观众的支持。用简短自然的语气表达感谢，1-2 句话即可。不要使用括号包裹动作描写。"
```

### 关键设计决策

- **自驱是持续循环，不是定时触发**：表现完成后立即入队下一条自驱。LLM 请求延迟 + 假流式字幕时间构成自然的说话节奏。
- **自驱始终开启**：这是主播的基线状态，不需要开关。回应弹幕才是可选行为。
- **弹幕作为上下文注入，不是独立触发**：普通弹幕累积在缓冲区中，注入每轮自驱 prompt。SC/礼物/关注走独立的谢礼物请求。
- **speak() 多语段批次**：一次 LLM 调用生成 2-4 段语段，减少 LLM 调用开销。语段之间只有 token 生成间隔（毫秒级），比完整 LLM 请求快得多。
- **假流式按语段粒度**：每个 speak() 语段独立假流式显示（逐字 + 标点停顿）。语段间有短暂停顿。保留自然说话感。
- **谢礼物/SC 独立请求**：礼物/SC/关注走独立 LLM 请求，专用短 prompt，临时移除 SpeakTool，LLM 直接生成文本并通过 SSE 流式显示。
- **模式分支**：通过 `_is_gift_sc_mode` 标记区分自驱和谢礼物的 `_on_complete()` 行为、`_on_chunk_received()` 行为。
- **谢礼物门限**：连续谢礼物最多 3 条（`MAX_CONSECUTIVE_GIFT_SC`），之后强制恢复自驱循环，防止礼物涌入饿死自驱。
- **每轮清空快照**：不管是否为回应轮，每轮结束时都清空快照中的消息，防止主播重复回应同一条弹幕。
- **弹幕缓冲区 FIFO 上限**：最多 50 条（`MAX_AUDIENCE_BUFFER_SIZE`），超出时丢弃最老的消息。
- **LLM 不调用 speak() 的 fallback**：如果 LLM 直接生成文本而不调用 speak()，将完整文本作为单语段加入队列，避免主播沉默。
- **Live2D 控制完全异步**：不阻塞自驱批次或谢礼物请求。
- **直播内容可扩展**：`stream_content` + `_build_stream_content_prompt()` 预留扩展到 StreamContentResource。
- **SpeakTool 用 Callable 回调模式**：与 `SubmitAudienceGroupReactionTool` 一致，通过构造函数传入回调函数。
- **谢礼物 prompt 直接修改 history[0].content**：`send_message()` 从 `history` 构建 messages，修改 `system_prompt` 变量不影响已存入 history 的 system message。必须直接修改 `history[0].content` 并在 `send_message()` 同步完成后立即恢复。
- **错误路径状态重置**：VtuberCharacter 重写 `_on_error()`，重置 `_presentation_finished = true`、`_is_gift_sc_mode = false`、清空 `_speech_queue`，防止错误路径导致死锁。

### 数据流

```
[自驱批次（主线 — 持续运行）]
AnchorRuntime._send_self_driven_cycle()
  → 快照弹幕缓冲区 → 判定模式 → 构建 prompt
  → VtuberCharacter.submit_chat_message(prompt)
  → 对话 LLM + speak() 工具 → 收集 2-4 段语段
  → _on_complete() → 异步发起 Live2D 控制
  → _display_next_speech() → 逐段假流式显示
  → 全部语段完成 → presentation_completed
  → 清空回应轮快照

[谢礼物/SC（独立请求 — 插在批次之间）]
AnchorRuntime._on_anchor_presentation_completed()
  → _gift_sc_queue 非空 → _send_gift_sc_response()
  → VtuberCharacter.submit_gift_sc_response(event)
  → 谢礼物 LLM（专用 prompt，直接生成文本，SSE 流式显示）
  → _on_complete() → presentation_completed
  → _gift_sc_queue 仍非空 → 继续下一条
  → 全部处理完 → _send_self_driven_cycle()（恢复自驱）

[弹幕入缓冲（异步，不打断循环）]
观众事件 → LiveStream._on_audience_event_received()
  → 渲染 UI
  → AnchorRuntime.buffer_audience_event()
    → SC/礼物/关注 → _gift_sc_queue
    → 其他 → _audience_buffer

[直播内容注入]
VtuberCharacter._apply_character_config()
  → _build_stream_content_prompt()
  → stream_content 拼入系统提示词
```

### 时序示例

```
T=0s   _ready() → _kickstart_self_driven()
T=0s   缓冲区空 → 纯自驱 prompt → LLM 请求开始
T=3s   LLM 完成，收集到 3 段 speak():
         speak("对了对了，说到甜点，我之前去过一家超棒的甜品店")
         speak("他们家的布丁真的是入口即化那种")
         speak("大家有机会一定要试试")
T=3s   Live2D 控制 LLM 异步发起
T=3s   假流式显示语段 1 → 逐字显示
T=5s   语段 1 完成 → 停顿 0.3s → 假流式显示语段 2
T=5.5s Live2D 控制完成 → 表情/动作应用（异步）
T=7s   语段 2 完成 → 停顿 0.3s → 假流式显示语段 3
T=8.5s 语段 3 完成 → presentation_completed
T=8.5s 弹幕缓冲区空，礼物队列空 → 下一轮自驱
T=8.5s 自驱 prompt → LLM 请求

T=9s   观众小明发弹幕 "主播试试提拉米苏" → 入弹幕缓冲区
T=10s  观众阿花送了火箭 → 入礼物队列

T=11s  LLM 完成，3 段 speak() → 假流式显示
T=14s  全部语段完成 → presentation_completed
T=14s  快照缓冲区 [小明] → 1 条，未达阈值
T=14s  礼物队列非空 [阿花(火箭)] → _send_gift_sc_response()
T=14s  谢礼物 prompt → "阿花 送了 rocket x1" → LLM 请求
T=15s  观众路人丙 SC "读一下我的消息" → 入礼物队列
T=16s  谢礼物 LLM 完成 → SSE 流式："谢谢阿花的火箭！太开心了～"
T=17s  presentation_completed
T=17s  礼物队列非空 [路人丙(SC)] → _send_gift_sc_response()
T=17s  谢礼物 prompt → "路人丙 发了一条醒目留言：读一下我的消息"
T=19s  谢礼物 LLM 完成 → SSE 流式："路人丙谢谢你的 SC！"
T=20s  presentation_completed
T=20s  礼物队列空 → 弹幕缓冲区 [小明] → 下一轮自驱
```

## 验证方式

1. 启动直播，不发送弹幕，观察主播持续输出自驱内容（每次 LLM 调用生成多段语段）
2. 发送普通弹幕，验证主播在自驱中自然提及但未必逐条回应
3. 连续发送 5 条普通弹幕，验证阈值触发强制回应
4. 发送礼物/SC，验证独立谢礼物请求生成简短感谢，不混入自驱内容
5. 验证谢礼物请求插在自驱批次之间，谢完后恢复自驱
6. 验证假流式按语段粒度逐字显示，语段间有短暂停顿
7. 验证 Live2D 控制不再阻塞任何路径
8. 验证回应轮后弹幕缓冲区清空，不会重复回应旧弹幕
9. 修改 `stream_content`，验证主播自驱内容围绕新话题展开
10. 通过 Godot MCP Native 运行项目并检查日志输出
