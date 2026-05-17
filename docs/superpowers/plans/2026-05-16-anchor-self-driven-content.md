# 主播自驱内容实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 将主播从被动等待观众触发改为持续自驱循环输出，弹幕作为上下文注入，礼物/SC 走独立谢礼物请求。

**Architecture:** AnchorRuntime 从优先级队列处理器重构为自驱循环 + 弹幕缓冲区 + 礼物/SC 独立请求 + 系统消息保底队列 + 错误退避。VtuberCharacter 新增 speak() 工具收集多语段，并维护完整语段文本用于历史记录、Live2D 分析和 `presentation_completed` 回流；谢礼物模式保持独立短请求；Live2D 控制完全异步。LiveStream 改为调用 `buffer_audience_event()` 而非依赖信号触发主播。

**Tech Stack:** Godot 4.6 GDScript，LLM Function Calling（speak 工具），现有 LLMConnect/LLMTool 基础设施。

**Safety Invariants:**
- `speak()` 工具输出必须汇总为完整回复文本，写入 `history` 并传给 `presentation_completed`，不能只保留最后一段。
- `AnchorRuntime` 必须记录当前轮次类型，纯自驱轮不调用 `AudienceEventHub.notify_anchor_reply()`，避免用旧 `active_anchor_context` 误触发观众反馈循环。
- 系统级消息忙碌时不得丢弃，必须排队或转为强制回应轮。
- 错误恢复必须带退避和暂停阈值，不能在 API 错误时无限快速自驱重试。

---

## File Structure

| 文件 | 操作 | 职责 |
|------|------|------|
| `script/vtuber/tools/SpeakTool.gd` | 新增 | speak() Function Calling 工具，Callable 回调模式收集语段 |
| `script/vtuber/resources/VtuberCharacterConfigResource.gd` | 修改 | 新增 `stream_content`、`gift_response_prompt` 字段 |
| `script/audience/resources/AudienceSessionConfigResource.gd` | 修改 | 新增 `audience_response_threshold` 字段 |
| `script/vtuber/VtuberCharacter.gd` | 重构 | speak 工具集成、多语段假流式、完整语段文本汇总、谢礼物模式、Live2D 异步 |
| `script/livestream/AnchorRuntime.gd` | 重构 | 自驱循环 + 弹幕缓冲区 + 礼物/SC 独立请求 + 系统队列 + 轮次上下文 + 错误退避 |
| `script/livestream/LiveStream.gd` | 修改 | 新增 anchor_runtime 引用，事件路由改用 buffer_audience_event |
| `resources/vtuber/default_vtuber_config.tres` | 修改 | 新增默认值、重构系统提示词 |
| `resources/audience/session/default_session.tres` | 修改 | 新增 audience_response_threshold 默认值 |
| `scene/LiveStream.tscn` | 修改 | 断开 handle_audience_event 信号连接 |
| `test/unit/vtuber/test_vtuber_fake_stream.gd` | 修改 | 更新多语段、完整文本、fake_stream_enabled=false、错误重置测试 |
| `test/integration/livestream/test_livestream_llm_pipeline.gd` | 修改 | 更新 AnchorRuntime 自驱、缓冲、系统队列、轮次回流、错误退避测试 |

---

### Task 1: Config Resources — 新增字段

**Files:**
- Modify: `script/vtuber/resources/VtuberCharacterConfigResource.gd`
- Modify: `script/audience/resources/AudienceSessionConfigResource.gd`

- [ ] **Step 1: VtuberCharacterConfigResource 新增字段**

在 `context_rounds` 和 `control_system_prompt` 之后，新增两个 export group：

```gdscript
@export_group("Stream Content")
## 直播内容描述，定义主播本次直播的话题、活动、状态。
## 开播前由场景或 UI 注入。当前为纯文本，后续扩展为独立 StreamContentResource。
## 删除条件：当迁移到独立 StreamContentResource 时。
@export_multiline var stream_content: String = ""

@export_group("Gift Response")
## 谢礼物/SC 的系统提示词。生成简短感谢语，1-2 句话。
## 删除条件：当谢礼物 prompt 改为动态构建时。
@export_multiline var gift_response_prompt: String = "你是一个 VTuber 主播，正在感谢观众的支持。用简短自然的语气表达感谢，1-2 句话即可。不要使用括号包裹动作描写。"
```

- [ ] **Step 2: AudienceSessionConfigResource 新增字段**

在 `Anchor Trigger Policy` 组末尾（`follow_anchor_priority` 之后）新增 export group：

```gdscript
@export_group("Self-Driven Rhythm")
## 触发强制回应的普通弹幕累积数量阈值。
## 默认 5：累积 5 条普通弹幕后，下一轮自驱要求主播回应。
## 删除条件：当回应阈值改为动态计算时。
@export_range(1, 20, 1) var audience_response_threshold: int = 5
```

- [ ] **Step 3: 可选提交点（仅用户明确要求提交时执行）**

```bash
git add script/vtuber/resources/VtuberCharacterConfigResource.gd script/audience/resources/AudienceSessionConfigResource.gd
git commit -m "feat: add self-driven config fields to VtuberCharacterConfig and SessionConfig"
```

---

### Task 2: SpeakTool — 创建 speak() 工具

**Files:**
- Create: `script/vtuber/tools/SpeakTool.gd`

- [ ] **Step 1: 创建 SpeakTool.gd**

```gdscript
## 主播自驱语段输出工具。
## LLM 在一次响应中调用 2-4 次，每次生成一条独立语段。
## VtuberCharacter 收集所有 speak() 调用后按顺序假流式显示。
## 删除条件：当主播输出改为纯文本流式时。
class_name SpeakTool
extends "res://script/LLM/llm_tool.gd"

## 语段收集回调，由 VtuberCharacter 注册。
## 删除条件：当主播输出改为纯文本流式时。
var _on_speak: Callable = Callable()


## 构造工具实例。
## [param on_speak] 语段收集回调，签名为 (text: String) -> void。
## 删除条件：当主播输出改为纯文本流式时。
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
## [param args] 工具参数（包含 text）。
## 返回执行结果字符串。
## 删除条件：当主播输出改为纯文本流式时。
func execute(args: Dictionary) -> String:
	var text := str(args.get("text", ""))
	if not text.is_empty() and _on_speak.is_valid():
		_on_speak.call(text)
	return "语段已记录"
```

- [ ] **Step 2: 可选提交点（仅用户明确要求提交时执行）**

```bash
git add script/vtuber/tools/SpeakTool.gd
git commit -m "feat: add SpeakTool for self-driven multi-segment output"
```

---

### Task 3: VtuberCharacter — 自驱内容重构

**Files:**
- Modify: `script/vtuber/VtuberCharacter.gd`

这是改动量最大的 Task。核心变更：
1. 新增状态变量（`_speech_queue`、`_speech_segments`、`_is_gift_sc_mode`）
2. SpeakTool 注册与移除
3. `submit_chat_message()` 改用 SpeakTool + `complete_after_tool_calls=true`，并建议 `tool_choice="required"` 强制模型使用工具
4. 新增 `submit_gift_sc_response()` 谢礼物方法
5. `_on_complete()` 按模式分支处理；自驱路径必须先汇总语段，再用汇总文本调用 `super._on_complete()`，避免空历史
6. `_on_chunk_received()` 按模式分支处理
7. 新增 `_display_next_speech()` + `_fake_stream_text()` 多语段假流式，并保留 `fake_stream_enabled=false` 的直接显示语义
8. Live2D 控制完全异步（不再门控表现完成）
9. 新增 `_build_stream_content_prompt()` + `_apply_character_config()` 扩展
10. 重写 `_on_error()` 重置所有状态

- [ ] **Step 1: 替换状态变量**

删除旧变量（`_response_buffer`、`_final_response_text`、`_fake_stream_started`、`_fake_stream_finished`、`_control_finished`），替换为新的：

```gdscript
## Live2D 表现阶段完成后触发，供父级 UI 更新最终字幕。
signal presentation_completed(full_text: String)

## 字幕文本更新信号，供外部 UI 显示假流式字幕。
signal subtitle_changed(text: String)

## Live2D 控制器实例，无模型节点时为 null。
var _live2d_controller: Live2DController = null

## speak() 工具待显示的语段队列；显示时会 pop_front。
## 删除条件：当输出改为纯文本流式时。
var _speech_queue: Array[String] = []

## 本轮 speak() 工具收集到的完整语段列表；不随显示队列消费而清空。
## 用于写入 history、Live2D 分析和 presentation_completed 回流。
## 删除条件：当输出改为纯文本流式时。
var _speech_segments: Array[String] = []

## 当前正在假流式显示的文本。
var _displayed_text: String = ""

## 表现是否已完成。
var _presentation_finished: bool = true

## 当前是否为谢礼物模式（区分自驱和谢礼物的 _on_complete 行为）。
## 删除条件：当两种模式拆分为独立方法时。
var _is_gift_sc_mode: bool = false
```

- [ ] **Step 2: 修改 `_ready()` — 移除 expression_started 连接**

Live2D 控制不再门控表现完成，移除 expression_started 信号连接：

```gdscript
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_apply_character_config()
	_connect_chunk_signal()
	super._ready()
	_resolve_live2d_controller()
	if _live2d_controller != null:
		_live2d_controller.configure_from_character_config(character_config)
```

- [ ] **Step 3: 修改 `_apply_character_config()` — 加入直播内容**

在现有 `_apply_character_config()` 中追加 `stream_content` 拼入系统提示词的逻辑：

```gdscript
## 应用角色配置 Resource 到对话参数（提示词、Provider、模型）。
## 当配置缺失时使用空提示词和继承的默认模型。
## 删除条件：当角色配置应用逻辑统一迁移到 BaseAICharacter 时。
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


## 构建直播内容提示词章节。
## 从 character_config.stream_content 读取纯文本。
## 删除条件：当提示词构建迁移到独立 PromptBuilder 时。
func _build_stream_content_prompt() -> String:
	if character_config == null or character_config.stream_content == "":
		return ""
	return "\n## 直播内容\n\n%s\n\n围绕这些内容自然展开直播，不要机械地复述。" % character_config.stream_content
```

- [ ] **Step 4: 重写 `submit_chat_message()` — 使用 SpeakTool**

```gdscript
## 从外部 UI 提交自驱消息。
## 注册 SpeakTool 并设置 complete_after_tool_calls=true。
## [param new_text] 系统构建的 user message。
## [param priority] 请求优先级，默认 0。
## 删除条件：当输入提交接口重构为统一的事件总线时。
func submit_chat_message(new_text: String, priority: int = 0) -> void:
	if not _presentation_finished:
		response_error.emit("角色表现仍在进行中，拒绝覆盖当前字幕")
		return
	if LLM.log_level >= LLM.LogLevel.SIMPLE:
		print("输入: %s" % new_text)
	_displayed_text = ""
	_speech_queue.clear()
	_speech_segments.clear()
	_is_gift_sc_mode = false
	_presentation_finished = false
	_update_subtitle("响应中....")
	_ensure_speak_tool_registered()
	# 使用 required 提高 speak() 调用稳定性；fallback 仍处理模型直接输出文本的情况。
	send_message(new_text, priority, "required", true)
```

- [ ] **Step 5: 新增 `submit_gift_sc_response()` — 谢礼物方法**

在 `submit_chat_message()` 之后新增：

```gdscript
## 提交谢礼物/SC 独立请求。
## 使用专用 prompt 生成简短感谢语，不使用 speak() 工具。
## 临时替换 history[0] 的 system message content 为谢礼物 prompt。
## [param event] 礼物/SC 事件（user, text, metadata）。
## 删除条件：当谢礼物逻辑改为独立节点时。
func submit_gift_sc_response(event: Dictionary) -> void:
	_displayed_text = ""
	_speech_queue.clear()
	_speech_segments.clear()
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
	_ensure_speak_tool_removed()
	# 临时替换 history[0] 的 system message content
	var saved_system_content := ""
	if not history.is_empty() and character_config != null and character_config.gift_response_prompt != "":
		saved_system_content = history[0].content
		history[0].content = character_config.gift_response_prompt
	send_message(user_msg, 0, false, false)
	# send_message 同步构建请求后立即恢复
	if saved_system_content != "":
		history[0].content = saved_system_content
```

- [ ] **Step 6: 新增 SpeakTool 注册/移除辅助方法**

```gdscript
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


## speak() 工具回调，将语段文本加入队列。
## [param text] 语段文本。
## 删除条件：当输出改为纯文本流式时。
func _on_speak_callback(text: String) -> void:
	_speech_queue.append(text)
	_speech_segments.append(text)
```

- [ ] **Step 7: 重写 `_on_chunk_received()` — 按模式分支**

替换现有的 `_on_chunk_received()`：

```gdscript
## 流式 delta 回调。
## 自驱模式：不处理（文本通过 speak() 工具收集）。
## 谢礼物模式：直接更新字幕（真实 SSE 流式）。
## [param delta] 增量文本。
## 删除条件：当流式呈现逻辑移至独立的 UI 控制器时。
func _on_chunk_received(delta: String) -> void:
	if _is_gift_sc_mode:
		_displayed_text += delta
		_update_subtitle(_displayed_text)
```

- [ ] **Step 8: 重写 `_on_complete()` — 按模式分支 + 异步 Live2D**

替换现有的 `_on_complete()`：

```gdscript
## 对话完成回调，按模式分支处理。
## 自驱路径：收集 speak() 语段 + 异步 Live2D + 多语段假流式。
## 谢礼物路径：直接完成（SSE 流式已在 _on_chunk_received 中实时显示）。
## [param full_text] LLM 完整回复文本。
## [param _finish_reason] 停止原因。
## [param usage] token 用量字典。
## 删除条件：当两阶段管线的编排逻辑移至独立的管线管理器时。
func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
	if _is_gift_sc_mode:
		super._on_complete(full_text, _finish_reason, usage)
		_finish_presentation(full_text)
		return
	# 自驱路径：speak() 工具模式。
	# fallback：如果 LLM 没调用 speak() 而是直接生成了文本，将完整文本作为单语段。
	if _speech_segments.is_empty() and full_text != "":
		_speech_queue.append(full_text)
		_speech_segments.append(full_text)
	var all_text := _build_full_speech_text()
	# 关键：complete_after_tool_calls=true 时 full_text 可能为空，必须用 speak 汇总文本写入历史。
	super._on_complete(all_text, _finish_reason, usage)
	if LLM.log_level >= LLM.LogLevel.SIMPLE:
		print("[对话LLM] 完成，收集到 %d 段语段" % _speech_segments.size())
	# 异步发起 Live2D 控制分析（不等待完成）。
	if _live2d_controller != null and all_text != "":
		var recent: Array = []
		var rounds: int = _live2d_controller._context_rounds
		var end_idx: int = maxi(1, history.size() - 1)
		var start_idx: int = maxi(1, end_idx - rounds * 2)
		for i: int in range(start_idx, end_idx):
			recent.append(history[i])
		_live2d_controller.analyze_and_apply(all_text, system_prompt, recent, _on_control_complete)
	_display_next_speech()
```

- [ ] **Step 9: 重写 `_on_control_complete()` — 纯异步日志**

替换现有的 `_on_control_complete()`：

```gdscript
## 控制阶段完成回调，异步应用表情/动作。不再门控表现完成。
## [param error_msg] 错误信息，空字符串表示成功。
## 删除条件：当控制逻辑移至独立控制器时。
func _on_control_complete(error_msg: String = "") -> void:
	if error_msg != "":
		push_warning("Live2D控制失败: %s" % error_msg)
	elif LLM.log_level >= LLM.LogLevel.SIMPLE:
		print("[Live2D控制] 表情/动作已应用（异步）")
```

- [ ] **Step 10: 新增多语段假流式方法**

替换旧的 `_finish_presentation()`、`_on_expression_started()`、`_start_fake_stream_if_needed()`、`_run_fake_stream()`、`_try_finish_presentation()` 为以下方法：

```gdscript
## 显示下一条语段。队列为空时触发 presentation_completed。
## 删除条件：当显示逻辑迁移到独立字幕组件时。
func _display_next_speech() -> void:
	if _speech_queue.is_empty():
		_finish_presentation(_build_full_speech_text())
		return
	var text: String = _speech_queue.pop_front()
	_displayed_text = ""
	_fake_stream_text(text)


## 对单个语段执行假流式显示。
## [param text] 语段完整文本。
## 删除条件：当使用真实语音/字幕时间轴驱动时。
func _fake_stream_text(text: String) -> void:
	if not fake_stream_enabled:
		_displayed_text = text
		_update_subtitle(_displayed_text)
		_display_next_speech()
		return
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


## 汇总本轮所有 speak() 语段。
## 返回完整主播回复文本，用于 history、Live2D 和完成信号。
## 删除条件：当输出改为纯文本流式时。
func _build_full_speech_text() -> String:
	return "\n".join(_speech_segments)


## 两阶段完成后发射最终完成信号并清理状态。
## [param final_text] 本轮完整主播回复文本；为空时回退到当前字幕文本。
## 删除条件：当呈现完成逻辑与 UI 控制器合并时。
func _finish_presentation(final_text: String = "") -> void:
	if _presentation_finished:
		return
	_presentation_finished = true
	if final_text == "":
		final_text = _displayed_text
	_update_subtitle(final_text)
	_displayed_text = ""
	_speech_queue.clear()
	_speech_segments.clear()
	presentation_completed.emit(final_text)
```

- [ ] **Step 11: 重写 `_on_error()` — 重置所有状态**

在 VtuberCharacter 中重写基类 `_on_error()`，确保错误路径不会死锁：

```gdscript
## 请求错误回调：重置所有表现状态，防止死锁。
## BaseAICharacter._on_error 会 emit response_error，AnchorRuntime 收到后尝试下一条消息。
## [param error_msg] 错误信息。
## 删除条件：当状态管理改为独立状态机时。
func _on_error(error_msg: String) -> void:
	_presentation_finished = true
	_is_gift_sc_mode = false
	_speech_queue.clear()
	_speech_segments.clear()
	_displayed_text = ""
	super._on_error(error_msg)
```

- [ ] **Step 12: 保留不变的方法**

以下方法保持原样，无需修改：
- `_on_line_edit_text_submitted()`
- `_connect_chunk_signal()`
- `_resolve_live2d_controller()`
- `_is_pause_character()`
- `_update_subtitle()`

- [ ] **Step 13: 可选提交点（仅用户明确要求提交时执行）**

```bash
git add script/vtuber/VtuberCharacter.gd
git commit -m "refactor: VtuberCharacter self-driven content with speak tool and gift/SC mode"
```

---

### Task 4: AnchorRuntime — 自驱循环重构

**Files:**
- Modify: `script/livestream/AnchorRuntime.gd`

核心变更：
1. 去掉被动观众触发入口 `handle_audience_event()`；不再由 `anchor_trigger` 直接驱动主播
2. 新增弹幕缓冲区 `_audience_buffer` + 礼物队列 `_gift_sc_queue` + 系统消息队列 `_system_message_queue`
3. 新增自驱循环（`_kickstart_self_driven()` → `_send_self_driven_cycle()`）
4. 新增 prompt 构建（`_build_self_driven_message()`）和阈值判定（`_should_require_response()`）
5. 新增 `buffer_audience_event()` 公共接口
6. 保留 `enqueue_anchor_message()` 用于系统级直接消息，但忙碌时必须排队，不得丢弃
7. 新增当前轮次类型 `_current_turn_mode` 与上下文字典 `_current_turn_context`，只有明确回应观众的轮次才回流 `notify_anchor_reply()`
8. 新增错误退避与暂停阈值，避免 API 错误时无限快速重试

- [ ] **Step 1: 完整重写 AnchorRuntime.gd**

```gdscript
class_name AnchorRuntime
extends Node

## 主播运行时调度器。
## 持续自驱循环输出直播内容，弹幕作为上下文注入，礼物/SC 走独立谢礼物请求。
## 删除条件：当主播调度架构重构为独立的状态机或事件总线时。

signal subtitle_requested(text: String)
signal subtitle_error(msg: String)
signal anchor_reply_completed(full_text: String)

@export var anchor_character_path: NodePath
@export var audience_events_path: NodePath

var anchor_character: Node
var audience_events: AudienceEventHub

var _anchor_busy: bool = false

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
## 达到 MAX_CONSECUTIVE_GIFT_SC 后强制恢复自驱。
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
## 删除条件：当 AnchorRuntime 直接持有 session_config 引用时。
var _session_config: AudienceSessionConfigResource

## 系统级直接消息队列，保留 enqueue_anchor_message 的排队语义。
## 删除条件：当系统级消息统一转为事件总线事件时。
var _system_message_queue: Array[Dictionary] = []

## 当前主播轮次类型：self_driven / audience_response / gift_sc_response / system_direct。
## 删除条件：当调度器改为显式状态机时。
var _current_turn_mode: String = ""

## 当前轮次绑定的观众上下文，仅能提取 viewer_id / audience_group 时才可用于回流。
## 删除条件：当主播回复回流改为显式事件对象时。
var _current_turn_context: Dictionary = {}

## 连续请求错误次数，用于退避和暂停自驱。
## 删除条件：当错误恢复迁移到统一重试服务时。
var _consecutive_error_count: int = 0

const MAX_CONSECUTIVE_ERRORS: int = 3
const ERROR_RETRY_DELAY_SECONDS: float = 5.0


func _ready() -> void:
	_resolve_nodes()
	_connect_anchor_character_signals()
	_init_session_config()
	_kickstart_self_driven()


## 解析场景中的节点引用。
## 删除条件：当节点引用改为依赖注入时。
func _resolve_nodes() -> void:
	if not anchor_character_path.is_empty():
		anchor_character = get_node_or_null(anchor_character_path)
	if not audience_events_path.is_empty():
		audience_events = get_node_or_null(audience_events_path) as AudienceEventHub


## 连接主播角色的 presentation_completed 和 response_error 信号。
## 删除条件：当信号连接移至场景编辑器静态配置时。
func _connect_anchor_character_signals() -> void:
	if anchor_character == null:
		push_warning("AnchorRuntime 缺少主播角色逻辑节点")
		return
	if anchor_character.has_signal("presentation_completed") and not anchor_character.presentation_completed.is_connected(_on_anchor_presentation_completed):
		anchor_character.presentation_completed.connect(_on_anchor_presentation_completed)
	if anchor_character.has_signal("response_error") and not anchor_character.response_error.is_connected(_on_anchor_response_error):
		anchor_character.response_error.connect(_on_anchor_response_error)


## 从 AudienceDirector 加载会话配置。
## 删除条件：当 AnchorRuntime 直接持有 session_config 引用时。
func _init_session_config() -> void:
	if audience_events == null:
		return
	var director = audience_events.get_node_or_null("观众调度器")
	if director != null and director.session_config != null:
		_session_config = director.session_config


## 将一条需要主播回复的系统级消息加入队列。
## 不经过普通弹幕阈值；忙碌时排队，空闲时优先于自驱轮发送。
## [param user] 发送者名称。
## [param text] 消息文本。
## [param priority] 请求优先级（保留接口兼容，用于系统队列排序）。
## 删除条件：当系统级消息改为事件注入到弹幕缓冲区时。
func enqueue_anchor_message(user: String, text: String, priority: int) -> void:
	_system_message_queue.append({
		"user": user,
		"text": text,
		"priority": priority,
	})
	_system_message_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.priority) > int(b.priority)
	)
	_try_send_system_message()


## 尝试发送系统级直接消息。系统消息优先于礼物队列和自驱轮。
## 删除条件：当系统级消息改为事件注入到弹幕缓冲区时。
func _try_send_system_message() -> bool:
	if _anchor_busy or _system_message_queue.is_empty():
		return false
	if anchor_character == null:
		push_warning("AnchorRuntime 无法提交主播消息：缺少主播角色逻辑节点")
		return false
	var item: Dictionary = _system_message_queue.pop_front()
	var content := "%s: %s" % [str(item.user), str(item.text)]
	_anchor_busy = true
	_current_turn_mode = "system_direct"
	_current_turn_context = item.duplicate()
	subtitle_requested.emit("响应中....")
	if anchor_character.has_method("submit_chat_message"):
		anchor_character.submit_chat_message(content, int(item.priority))
	elif anchor_character.has_method("send_message"):
		anchor_character.send_message(content, int(item.priority))
	else:
		_on_anchor_response_error("主播角色缺少可用的消息提交接口")
	return true


## 将观众事件分流：礼物/SC/关注入礼物队列，其余入弹幕缓冲区。
## 弹幕缓冲区 FIFO 上限 50 条，超出时丢弃最老的消息。
## [param user] 观众昵称。
## [param text] 消息文本。
## [param metadata] 事件元数据（类型等）。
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


## 启动初始自驱消息。
## 删除条件：当启动时机改为由外部事件触发时。
func _kickstart_self_driven() -> void:
	if anchor_character == null:
		return
	_send_self_driven_cycle()


## 表现完成回调：处理礼物/SC 队列（有门限），然后启动下一轮自驱。
## [param full_text] 主播完整回复文本。
## 删除条件：当自驱循环改为外部调度时。
func _on_anchor_presentation_completed(full_text: String) -> void:
	_anchor_busy = false
	_consecutive_error_count = 0
	anchor_reply_completed.emit(full_text)
	# 只有能写入明确观众上下文的轮次才回流观众系统；纯自驱轮不回流，避免复用旧 active_anchor_context。
	if audience_events != null and _prepare_anchor_reply_context():
		audience_events.notify_anchor_reply(full_text)
	_flush_snapshot_from_buffer()
	_is_response_round = false
	_current_turn_mode = ""
	_current_turn_context.clear()
	if _try_send_system_message():
		return
	if not _gift_sc_queue.is_empty() and _consecutive_gift_sc_count < MAX_CONSECUTIVE_GIFT_SC:
		_consecutive_gift_sc_count += 1
		_send_gift_sc_response()
	else:
		_consecutive_gift_sc_count = 0
		_send_self_driven_cycle()


## 准备主播回复回流上下文，防止 AudienceDirector 使用旧 active_anchor_context。
## 返回 true 表示可以安全调用 notify_anchor_reply。
## 删除条件：当主播回复回流改为显式事件对象时。
func _prepare_anchor_reply_context() -> bool:
	if _current_turn_mode == "self_driven" or _current_turn_context.is_empty():
		return false
	var context := _extract_anchor_context(_current_turn_context)
	if context.is_empty():
		return false
	var director = audience_events.get_node_or_null("观众调度器") if audience_events != null else null
	if director != null:
		director.active_anchor_context = context
	return true


## 从当前轮次上下文中提取 AudienceDirector 可识别的观众上下文。
## 删除条件：当主播回复回流改为显式事件对象时。
func _extract_anchor_context(context: Dictionary) -> Dictionary:
	var metadata: Dictionary = context.get("metadata", {})
	if metadata.has("viewer_id") or metadata.has("audience_group"):
		return {
			"viewer_id": str(metadata.get("viewer_id", "")),
			"audience_group": str(metadata.get("audience_group", "")),
			"viewer_role": str(metadata.get("viewer_role", "")),
		}
	var events: Array = context.get("events", [])
	for item: Dictionary in events:
		var event_metadata: Dictionary = item.get("metadata", {})
		if event_metadata.has("viewer_id") or event_metadata.has("audience_group"):
			return {
				"viewer_id": str(event_metadata.get("viewer_id", "")),
				"audience_group": str(event_metadata.get("audience_group", "")),
				"viewer_role": str(event_metadata.get("viewer_role", "")),
			}
	return {}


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
	_current_turn_mode = "audience_response" if _is_response_round else "self_driven"
	_current_turn_context = {"events": _buffer_snapshot.duplicate(true)} if _is_response_round else {}
	subtitle_requested.emit("响应中....")
	if anchor_character.has_method("submit_chat_message"):
		anchor_character.submit_chat_message(content)
	elif anchor_character.has_method("send_message"):
		anchor_character.send_message(content)
	else:
		_on_anchor_response_error("主播角色缺少可用的消息提交接口")


## 发送谢礼物/SC 独立请求。使用专用短 prompt。
## 删除条件：当谢礼物逻辑改为独立节点时。
func _send_gift_sc_response() -> void:
	if _gift_sc_queue.is_empty() or _anchor_busy:
		return
	if anchor_character == null:
		return
	var event: Dictionary = _gift_sc_queue.pop_front()
	_anchor_busy = true
	_current_turn_mode = "gift_sc_response"
	_current_turn_context = event.duplicate(true)
	subtitle_requested.emit("响应中....")
	if anchor_character.has_method("submit_gift_sc_response"):
		anchor_character.submit_gift_sc_response(event)
	else:
		_anchor_busy = false
		_send_self_driven_cycle()


## 根据弹幕快照和回应标记构建自驱 user message。
## [param snapshot] 本轮弹幕快照。
## [param require_response] 是否强制回应。
## 返回完整的 user message 字符串。
## 删除条件：当 prompt 构建迁移到独立 PromptBuilder 时。
func _build_self_driven_message(snapshot: Array[Dictionary], require_response: bool) -> String:
	if snapshot.is_empty():
		return "[系统：没有新的弹幕，继续你的直播内容]"
	var msg := "[系统：继续你的直播内容\n\n最近的观众消息："
	var used_chars := msg.length()
	var max_buffer_prompt_chars := 1200
	for event: Dictionary in snapshot:
		var line := "- %s: %s" % [str(event.user), str(event.text)]
		if used_chars + line.length() > max_buffer_prompt_chars:
			break
		msg += "\n" + line
		used_chars += line.length()
	if require_response:
		msg += "\n\n请回应上述观众消息，同时继续你的直播内容。"
	else:
		msg += "\n\n你可以自然地回应其中感兴趣的消息，也可以继续自己的话题。"
	return msg


## 判断本轮是否需要强制回应弹幕。
## [param snapshot] 本轮弹幕快照。
## 返回是否需要强制回应。
## 删除条件：当回应判定逻辑移入独立模块时。
func _should_require_response(snapshot: Array[Dictionary]) -> bool:
	if snapshot.is_empty():
		return false
	var threshold := 5
	if _session_config != null:
		threshold = _session_config.audience_response_threshold
	return snapshot.size() >= threshold


## 将本轮快照中的消息从缓冲区移除。
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
func _flush_snapshot_from_buffer() -> void:
	for snapshot_event: Dictionary in _buffer_snapshot:
		var idx := _audience_buffer.find(snapshot_event)
		if idx >= 0:
			_audience_buffer.remove_at(idx)
	_buffer_snapshot.clear()


## 主播请求错误回调：恢复忙碌状态，并带退避地恢复调度。
## [param msg] 错误信息。
## 删除条件：当错误处理改为统一重试机制时。
func _on_anchor_response_error(msg: String) -> void:
	_anchor_busy = false
	_is_response_round = false
	_current_turn_mode = ""
	_current_turn_context.clear()
	_consecutive_error_count += 1
	subtitle_error.emit(msg)
	if _consecutive_error_count >= MAX_CONSECUTIVE_ERRORS:
		push_warning("AnchorRuntime: 连续错误达到阈值，暂停自驱循环：%s" % msg)
		return
	_schedule_retry_after_error()


## 错误后退避恢复，避免 API 配置错误时无限快速重试。
## 删除条件：当错误处理改为统一重试机制时。
func _schedule_retry_after_error() -> void:
	var tree := get_tree()
	if tree == null:
		return
	await tree.create_timer(ERROR_RETRY_DELAY_SECONDS).timeout
	if _anchor_busy:
		return
	if _try_send_system_message():
		return
	if not _gift_sc_queue.is_empty():
		_send_gift_sc_response()
	else:
		_send_self_driven_cycle()
```

- [ ] **Step 2: 可选提交点（仅用户明确要求提交时执行）**

```bash
git add script/livestream/AnchorRuntime.gd
git commit -m "refactor: AnchorRuntime self-driven loop with buffer and gift/SC queue"
```

---

### Task 5: LiveStream & Scene — 事件路由重连

**Files:**
- Modify: `script/livestream/LiveStream.gd`
- Modify: `scene/LiveStream.tscn`

- [ ] **Step 1: LiveStream 新增 anchor_runtime 引用**

在 `LiveStream.gd` 的变量声明区（`@onready var audience_events` 之后）新增：

```gdscript
@onready var anchor_runtime: AnchorRuntime = %主播运行时
```

- [ ] **Step 2: LiveStream 修改 `_on_audience_event_received()`**

在 `_on_audience_event_received()` 的 match 语句之后（return 之前无，match 是最后代码），追加缓冲区逻辑：

```gdscript
func _on_audience_event_received(user: String, text: String, metadata: Dictionary) -> void:
	var event_type := str(metadata.get("type", "normal"))
	match event_type:
		"sc":
			_render_sc(user, text, int(metadata.get("amount", 0)))
			_render_chat_line(user, text, Color(1.0, 0.85, 0.25))
			_spawn_danmaku(text, Color(1.0, 0.85, 0.25))
			_add_affection(int(float(metadata.get("amount", 0)) / 10.0))
		"gift":
			_render_gift(user, str(metadata.get("gift_id", text)))
			if not text.strip_edges().is_empty():
				_render_chat_line(user, text, Color(1.0, 0.5, 0.9))
				_spawn_danmaku(text, Color(1.0, 0.5, 0.9))
		"follow":
			_render_chat_line(user, "关注了直播间", Color(0.55, 1.0, 0.75))
			_spawn_danmaku("%s 关注了直播间" % user, Color(0.55, 1.0, 0.75))
		"player":
			_render_chat_line(user, text, Color.CYAN)
			_spawn_danmaku(text, Color.CYAN)
		"core_viewer":
			_render_chat_line(user, text, Color(0.65, 0.95, 1.0))
			_spawn_danmaku(text, Color(0.65, 0.95, 1.0))
		_:
			_render_chat_line(user, text, Color.WHITE)
			_spawn_danmaku(text, Color.WHITE)
	# 非氛围弹幕入缓冲区（buffer_audience_event 内部分流礼物/SC/关注到礼物队列）
	if not metadata.get("atmosphere", false):
		if anchor_runtime != null:
			anchor_runtime.buffer_audience_event(user, text, metadata)
```

- [ ] **Step 3: 修改 LiveStream.tscn — 断开 handle_audience_event 信号**

在 `scene/LiveStream.tscn` 的连接区域，删除以下行：

```
[connection signal="audience_event_received" from="观众事件" to="主播运行时" method="handle_audience_event"]
```

保留其余连接不变：
```
[connection signal="audience_event_received" from="观众事件" to="." method="_on_audience_event_received"]
[connection signal="subtitle_error" from="主播运行时" to="." method="_on_anchor_subtitle_error"]
[connection signal="subtitle_requested" from="主播运行时" to="." method="_on_anchor_subtitle_changed"]
[connection signal="subtitle_changed" from="主播运行时/主播角色" to="." method="_on_anchor_subtitle_changed"]
```

- [ ] **Step 4: 可选提交点（仅用户明确要求提交时执行）**

```bash
git add script/livestream/LiveStream.gd scene/LiveStream.tscn
git commit -m "refactor: LiveStream routes events to AnchorRuntime buffer instead of signal trigger"
```

---

### Task 6: 资源文件更新 — 默认值与系统提示词

**Files:**
- Modify: `resources/vtuber/default_vtuber_config.tres`
- Modify: `resources/audience/session/default_session.tres`

- [ ] **Step 1: 更新 default_vtuber_config.tres**

需要修改以下字段：

1. `default_system_prompt` 替换为新的自驱系统提示词：

```
default_system_prompt = "你是一个正在直播的 VTuber 主播。你一直在直播，持续输出自己的内容是你的基本状态。\n\n## 直播节奏\n\n- 你是直播的主角，持续输出自己的内容是你的基本状态。\n- 你会看到观众消息，感兴趣时自然回应，回应完后回到自己的话题。\n- 被要求回应时，回应观众消息同时继续你的直播内容，不要只回应观众而不说自己的话。\n\n## 回复节奏\n\n- 回复长度必须有变化：短回复和长回复交替出现。\n- 不要每条回复都写成长段落。\n\n## 话题衔接\n\n- 先回应对方说的话，再自然延伸到相关话题。\n- 允许在同一个话题上多聊几个来回。\n\n## 禁止规则\n\n- 禁止在回复中使用括号包裹动作描写，只输出纯对话文本。"
```

2. 新增 `stream_content` 字段（在 `control_system_prompt` 行之后）：

```
stream_content = "今天心情不错，刚吃了个好吃的布丁，想和大家聊聊日常"
gift_response_prompt = "你是一个 VTuber 主播，正在感谢观众的支持。用简短自然的语气表达感谢，1-2 句话即可。不要使用括号包裹动作描写。"
```

由于 `.tres` 文件是 Godot 序列化格式，新增字段需要在 `[resource]` 段中按正确顺序添加。建议通过 Godot MCP Native 修改 Inspector 属性，或在 Godot 编辑器中打开后自动序列化。

如果手动编辑，在 `control_system_prompt = "..."` 行之后追加：
```
stream_content = "今天心情不错，刚吃了个好吃的布丁，想和大家聊聊日常"
gift_response_prompt = "你是一个 VTuber 主播，正在感谢观众的支持。用简短自然的语气表达感谢，1-2 句话即可。不要使用括号包裹动作描写。"
```

- [ ] **Step 2: 更新 default_session.tres**

在 `follow_anchor_priority = 12` 行之后追加：

```
audience_response_threshold = 5
```

- [ ] **Step 3: 通过 Godot MCP 验证资源加载**

使用 Godot MCP Native 工具验证：
1. `get_node_properties` 检查 `主播运行时/主播角色` 的 `character_config` 属性是否正确加载了新字段
2. `get_node_properties` 检查 `观众事件/观众调度器` 的 `session_config` 属性是否包含 `audience_response_threshold`
3. 确认 `stream_content` 和 `gift_response_prompt` 值非空

- [ ] **Step 4: 可选提交点（仅用户明确要求提交时执行）**

```bash
git add resources/vtuber/default_vtuber_config.tres resources/audience/session/default_session.tres
git commit -m "feat: update default config with self-driven system prompt and response threshold"
```

---

### Task 7: 测试更新 — 覆盖新调度语义

**Files:**
- Modify: `test/unit/vtuber/test_vtuber_fake_stream.gd`
- Modify: `test/integration/livestream/test_livestream_llm_pipeline.gd`

- [ ] **Step 1: 更新 VtuberCharacter 假流式测试**

替换旧的 `expression_started` / `_control_finished` 依赖，覆盖以下行为：
- `speak()` 回调同时写入 `_speech_queue` 和 `_speech_segments`
- `_on_complete()` 在 `complete_after_tool_calls=true` 且 `full_text == ""` 时，使用 `_speech_segments` 汇总文本写入 history
- 多语段显示完成后，`presentation_completed` 发出完整文本，不是最后一段
- `fake_stream_enabled=false` 时直接显示每段并完成
- `_on_error()` 清空 `_speech_queue` 和 `_speech_segments`

- [ ] **Step 2: 更新 AnchorRuntime 集成测试**

替换旧的 `_message_queue` / `handle_audience_event()` 断言，覆盖以下行为：
- `_ready()` 或 `_kickstart_self_driven()` 能启动纯自驱轮
- `buffer_audience_event()` 将普通弹幕进入 `_audience_buffer`，礼物/SC/关注进入 `_gift_sc_queue`
- 达到 `audience_response_threshold` 时，当前轮次为 `audience_response`；只有能提取 `viewer_id` / `audience_group` 并写入 `active_anchor_context` 时才允许 `notify_anchor_reply()`
- 纯 `self_driven` 轮完成后不调用 `AudienceEventHub.notify_anchor_reply()`
- `enqueue_anchor_message()` 忙碌时进入 `_system_message_queue`，完成后优先处理系统消息，不丢弃
- 连续错误小于阈值时走退避恢复；达到阈值后暂停自驱，不无限快速重试

- [ ] **Step 3: 可选提交点（仅用户明确要求提交时执行）**

```bash
git add test/unit/vtuber/test_vtuber_fake_stream.gd test/integration/livestream/test_livestream_llm_pipeline.gd
git commit -m "test: update self-driven anchor runtime and vtuber coverage"
```

---

### Task 8: 集成验证

**Files:** 无新文件

- [ ] **Step 1: 通过 Godot MCP 运行项目**

使用 `run_project` 启动直播场景。

- [ ] **Step 2: 验证自驱循环启动**

观察日志输出，确认：
- 主播在无弹幕时开始自驱输出
- 每次 LLM 调用生成多段语段（通过 `[对话LLM] 完成，收集到 N 段语段` 日志确认）
- 假流式逐语段显示，语段间有短暂停顿
- 上一轮完成后立即开始下一轮（无定时器延迟）

- [ ] **Step 3: 验证弹幕缓冲区**

通过输入框发送 1-2 条弹幕，观察：
- 弹幕入缓冲区，下一轮自驱 prompt 包含弹幕内容
- 主播自然提及但不一定逐条回应
- 回应轮后缓冲区快照清空

- [ ] **Step 4: 验证阈值触发强制回应**

连续发送 5 条弹幕，确认下一轮自驱 prompt 包含 `请回应上述观众消息`。

- [ ] **Step 5: 验证礼物/SC 独立请求**

点击送礼按钮，确认：
- 礼物入礼物队列
- 当前自驱批次完成后，插入一条谢礼物请求
- 谢礼物使用 SSE 流式显示（非 speak() 工具）
- 谢礼物完成后恢复自驱循环

- [ ] **Step 6: 验证谢礼物门限**

连续快速送礼 3 次以上，确认第 4 次礼物不立即谢（门限保护），而是在下一轮自驱后再谢。

- [ ] **Step 7: 验证 Live2D 异步**

确认 Live2D 表情变化不再阻塞字幕显示——字幕开始显示时，表情可能在之后才应用。

- [ ] **Step 8: 验证错误恢复**

断开网络或 API 配置错误时，确认 AnchorRuntime 不死锁、不无限快速重试；连续错误低于阈值时按退避恢复，达到阈值后暂停自驱并输出警告。

- [ ] **Step 9: 检查 Godot 编辑器日志**

使用 `get_editor_logs` 查看运行日志，确认无异常错误。

---

## Self-Review

### 1. Spec Coverage

| Spec 章节 | 对应 Task |
|-----------|----------|
| 第一节：AnchorRuntime 重构 | Task 4 |
| 第二节：speak() 工具与多语段显示 | Task 2 + Task 3 |
| 第三节：谢礼物/SC 独立请求 | Task 3 (submit_gift_sc_response) + Task 4 (_send_gift_sc_response) |
| 第四节：Prompt 构建与阈值判定 | Task 4 (_build_self_driven_message, _should_require_response) |
| 第五节：LiveStream 集成改动 | Task 5 |
| 第六节：直播内容与提示词 | Task 3 (_build_stream_content_prompt) + Task 6 |
| 第七节：Live2D 控制异步化 | Task 3 (_on_control_complete 改为纯异步) |
| 第八节：配置汇总 | Task 1 + Task 6 |
| 审查修订：完整语段历史、轮次回流、系统队列、错误退避 | Task 3 + Task 4 + Task 7 |
| 测试与集成验证 | Task 7 + Task 8 |

### 2. Placeholder Scan

无 TBD / TODO / "fill in details" / "add validation" 等占位符。所有步骤包含实际代码。

### 3. Type Consistency

- `buffer_audience_event(user: String, text: String, metadata: Dictionary)` — Task 4 定义，Task 5 调用，签名一致
- `submit_gift_sc_response(event: Dictionary)` — Task 3 定义，Task 4 调用，签名一致
- `submit_chat_message(new_text: String, priority: int = 0)` — Task 3 修改签名，Task 4 调用时传参一致
- `_session_config.audience_response_threshold` — Task 1 定义，Task 4 引用，字段名一致
- `character_config.stream_content` / `character_config.gift_response_prompt` — Task 1 定义，Task 3 引用，字段名一致
- `SpeakTool` — Task 2 定义 class_name，Task 3 通过 `SpeakTool.new()` 实例化，类名一致
- `_speech_segments: Array[String]` — Task 3 定义，`_on_speak_callback()`、`_build_full_speech_text()`、`_on_complete()`、`_finish_presentation()` 引用一致
- `_current_turn_mode: String` / `_current_turn_context: Dictionary` — Task 4 定义，`_prepare_anchor_reply_context()`、`_extract_anchor_context()` 和各发送路径引用一致
- `_system_message_queue: Array[Dictionary]` — Task 4 定义，`enqueue_anchor_message()` 与 `_try_send_system_message()` 引用一致
- `_consecutive_error_count` / `MAX_CONSECUTIVE_ERRORS` / `ERROR_RETRY_DELAY_SECONDS` — Task 4 定义，错误退避路径引用一致
