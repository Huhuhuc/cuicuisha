## 虚拟主播逻辑节点。
##
## 管理对话 LLM、Live2D 控制 LLM 和字幕呈现。
## 自驱内容通过 speak() 工具收集多语段，谢礼物/SC 使用独立短请求。
##
## 删除条件：当 VTuber 角色系统重构为独立的角色管理器时。
@tool
extends "res://script/vtuber/BaseCharacterLLM.gd"

const SpeakToolScript := preload("res://script/vtuber/tools/SpeakTool.gd")

@export var character_config: VtuberCharacterConfigResource
@export var live2d_controller_path: NodePath

@export var fake_stream_enabled: bool = true
@export_range(1.0, 80.0, 1.0)
var fake_stream_chars_per_second: float = 10.0
@export_range(0.0, 1.0, 0.01)
var fake_stream_punctuation_pause: float = 0.18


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

## 当前是否为谢礼物模式（区分自驱和谢礼物的完成行为）。
## 删除条件：当两种模式拆分为独立方法时。
var _is_gift_sc_mode: bool = false


## 初始化角色配置、加载提示词并查找 Live2D 控制器。
## 编辑器模式下跳过运行时逻辑。
## 删除条件：当角色初始化流程不再依赖 _ready 生命周期时。
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_apply_character_config()
	_connect_chunk_signal()
	super._ready()
	_resolve_live2d_controller()
	if _live2d_controller != null:
		_live2d_controller.configure_from_character_config(character_config)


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
	return "## 直播内容\n\n%s\n\n围绕这些内容自然展开直播，不要机械地复述。" % character_config.stream_content


## 从外部 UI 提交自驱消息。
## 注册 SpeakTool 并设置 complete_after_tool_calls=true。
## [param new_text] 系统构建的 user message。
## [param priority] 请求优先级，默认 0。
## 删除条件：当输入提交接口重构为统一的事件总线时。
func submit_chat_message(new_text: String, priority: int = 0) -> void:
	if not _presentation_finished:
		response_error.emit("角色表现仍在进行中，拒绝覆盖当前字幕")
		return
	if LLM.log_level >= LLM.LogLevel.VERBOSE:
		print("输入: %s" % new_text)
	_displayed_text = ""
	_speech_queue.clear()
	_speech_segments.clear()
	_is_gift_sc_mode = false
	_presentation_finished = false
	_update_subtitle("响应中....")
	_ensure_speak_tool_registered()
	# DeepSeek reasoner 兼容模型不支持 tool_choice 字段；通过提示词要求模型仍输出 tool_call。
	# 传 false 仅省略 tool_choice，不禁用 tools；LLMRequest 仍会携带 speak 工具定义。
	send_message(_build_speak_prompt_message(new_text), priority, false, true)


## 构建提示词级 speak 工具使用说明。
## 兼容不支持 tool_choice 的模型：仍要求通过 Function Calling 调用 speak 工具，不要求纯文本伪工具格式。
## [param content] 原始自驱 user message。
## 返回追加工具使用说明后的 user message。
## 删除条件：当 Provider 能可靠支持 tool_choice=required 时。
func _build_speak_prompt_message(content: String) -> String:
	return "%s\n\n[系统工具使用要求]\n你必须且只能调用 speak 工具输出 2-4 段直播语段，每段 1-2 句话，每段调用一次。\n不要输出普通文本、解释、编号、markdown 或括号动作描写。\n如果需要继续话题或回应观众，也必须放在 speak 工具的 text 参数中。" % content


## 提交谢礼物/SC 独立请求。
## 使用专用 prompt 生成简短感谢语，不使用 speak() 工具。
## 临时替换 history[0] 的 system message content 为谢礼物 prompt。
## [param event] 礼物/SC 事件（user, text, metadata）。
## 删除条件：当谢礼物逻辑改为独立节点时。
func submit_gift_sc_response(event: Dictionary) -> void:
	if not _presentation_finished:
		response_error.emit("角色表现仍在进行中，拒绝覆盖当前字幕")
		return
	_displayed_text = ""
	_speech_queue.clear()
	_speech_segments.clear()
	_is_gift_sc_mode = true
	_presentation_finished = false
	var metadata: Dictionary = event.get("metadata", {})
	var event_type := str(metadata.get("type", ""))
	var user_msg := ""
	match event_type:
		"sc":
			user_msg = "%s 发了一条醒目留言：%s" % [str(event.get("user", "")), str(event.get("text", ""))]
		"gift":
			user_msg = "%s 送了 %s x%d" % [str(event.get("user", "")), str(metadata.get("gift_id", "礼物")), int(metadata.get("amount", 1))]
		"follow":
			user_msg = "%s 关注了你" % str(event.get("user", ""))
		_:
			user_msg = "%s 支持了你：%s" % [str(event.get("user", "")), str(event.get("text", ""))]
	_update_subtitle("响应中....")
	_ensure_speak_tool_removed()
	var saved_system_content := ""
	if not history.is_empty() and character_config != null and character_config.gift_response_prompt != "":
		saved_system_content = history[0].content
		history[0].content = character_config.gift_response_prompt
	send_message(user_msg, 0, false, false)
	if saved_system_content != "":
		history[0].content = saved_system_content


## 输入框回车提交回调，转发到 submit_chat_message。
## [param new_text] 输入框文本。
## 删除条件：当输入框交互改为直接绑定 submit_chat_message 时。
func _on_line_edit_text_submitted(new_text: String) -> void:
	submit_chat_message(new_text)


## 连接基类流式信号到本逻辑节点的字幕缓冲。
## 删除条件：当流式回调由独立 presenter 管理时。
func _connect_chunk_signal() -> void:
	if not chunk_received.is_connected(_on_chunk_received):
		chunk_received.connect(_on_chunk_received)


## 解析外部视觉场景中的 Live2D 控制器。
## 删除条件：当 Live2D 控制器通过依赖注入统一传入时。
func _resolve_live2d_controller() -> void:
	if live2d_controller_path.is_empty():
		push_warning("VtuberCharacter 缺少 live2d_controller_path，文本将不等待 Live2D 控制")
		return
	_live2d_controller = get_node_or_null(live2d_controller_path) as Live2DController
	if _live2d_controller == null:
		push_warning("VtuberCharacter 无法找到 Live2DController: %s" % live2d_controller_path)


## 确保 SpeakTool 已注册到工具列表中。
## 删除条件：当工具注册改为静态配置时。
func _ensure_speak_tool_registered() -> void:
	for tool: LLMTool in _tools:
		if tool.name == "speak":
			return
	register_tool(SpeakToolScript.new(Callable(self, "_on_speak_callback")))


## 确保谢礼物请求不使用 SpeakTool。
## 删除条件：当两种模式拆分为独立方法时。
func _ensure_speak_tool_removed() -> void:
	for i: int in range(_tools.size() - 1, -1, -1):
		if _tools[i].name == "speak":
			_tools.remove_at(i)


## speak() 工具回调，将语段文本加入显示队列和完整语段列表。
## [param text] 语段文本。
## 删除条件：当输出改为纯文本流式时。
func _on_speak_callback(text: String) -> void:
	_speech_queue.append(text)
	_speech_segments.append(text)


## 流式 delta 回调。
## 自驱模式：不处理（文本通过 speak() 工具收集）。
## 谢礼物模式：直接更新字幕（真实 SSE 流式）。
## [param delta] 增量文本。
## 删除条件：当流式呈现逻辑移至独立的 UI 控制器时。
func _on_chunk_received(delta: String) -> void:
	if _is_gift_sc_mode:
		_displayed_text += delta
		_update_subtitle(_displayed_text)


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
		_log_anchor_transcript(full_text)
		_finish_presentation(full_text)
		return
	if _speech_segments.is_empty() and full_text != "":
		_speech_queue.append(full_text)
		_speech_segments.append(full_text)
	var all_text := _build_full_speech_text()
	super._on_complete(all_text, _finish_reason, usage)
	_log_anchor_transcript(all_text)
	if LLM.log_level >= LLM.LogLevel.VERBOSE:
		print("[对话LLM] 完成，收集到 %d 段语段" % _speech_segments.size())
	if _live2d_controller != null and all_text != "":
		var recent: Array = []
		var rounds: int = _live2d_controller._context_rounds
		var end_idx: int = maxi(1, history.size() - 1)
		var start_idx: int = maxi(1, end_idx - rounds * 2)
		for i: int in range(start_idx, end_idx):
			recent.append(history[i])
		_live2d_controller.analyze_and_apply(all_text, system_prompt, recent, _on_control_complete)
	_expand_queue_to_sentences()
	_display_next_speech()


## 控制阶段完成回调，异步应用表情/动作。不再门控表现完成。
## [param error_msg] 错误信息，空字符串表示成功。
## 删除条件：当控制逻辑移至独立控制器时。
func _on_control_complete(error_msg: String = "") -> void:
	if error_msg != "":
		push_warning("Live2D控制失败: %s" % error_msg)
	elif LLM.log_level >= LLM.LogLevel.SIMPLE:
		print("[Live2D控制] 表情/动作已应用（异步）")


## SIMPLE 日志模式下输出主播完整文字稿。
## 在 LLM 完成并拿到完整文本时输出，不等待假流式字幕播放完成。
## [param full_text] 主播完整发言。
## 删除条件：当日志系统迁移到统一结构化 logger 时。
func _log_anchor_transcript(full_text: String) -> void:
	if LLM.log_level < LLM.LogLevel.SIMPLE:
		return
	var line := _format_anchor_transcript_line(full_text)
	if line != "":
		print(line)


## 将主播完整发言格式化为文字稿行。
## 返回格式为 [code]主播: 内容[/code]，多行内容会逐行补齐主播前缀。
## [param full_text] 主播完整发言。
## 删除条件：当日志系统迁移到统一结构化 logger 时。
func _format_anchor_transcript_line(full_text: String) -> String:
	var result: Array[String] = []
	for raw_line: String in full_text.split("\n"):
		var line := raw_line.strip_edges()
		if line != "":
			result.append("主播: %s" % line)
	return "\n".join(result)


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
	await get_tree().create_timer(0.3).timeout
	_display_next_speech()


## 将 _speech_queue 中的每段文本展开为句子级别。
## 拆分后 _speech_queue 中每个元素为单句，假流式逐句显示。
## 删除条件：当字幕节奏由配置表或语音时间轴驱动时。
func _expand_queue_to_sentences() -> void:
	var expanded: Array[String] = []
	for segment: String in _speech_queue:
		var sentences := _split_into_sentences(segment)
		if sentences.is_empty():
			continue
		expanded.append_array(sentences)
	_speech_queue = expanded


## 将文本按句末标点拆分为单句数组，保留标点。
## 连续标点不产生空段，无句末标点的末尾文本作为最后一段。
## [param text] 待拆分的语段文本。
## 返回句子数组。
## 删除条件：当字幕节奏由配置表或语音时间轴驱动时。
func _split_into_sentences(text: String) -> Array[String]:
	var sentences: Array[String] = []
	var current: String = ""
	for ch in text:
		current += ch
		if _is_sentence_end(ch):
			var trimmed := current.strip_edges()
			if trimmed != "":
				sentences.append(trimmed)
			current = ""
	var remaining := current.strip_edges()
	if remaining != "":
		sentences.append(remaining)
	return sentences


## 判断字符是否为句末标点。
## [param ch] 单个字符。
## 返回 true 表示该字符结束一个句子。
## 删除条件：当拆分逻辑由配置表驱动时。
func _is_sentence_end(ch: String) -> bool:
	return ["。", "！", "？", "!", "?"].has(ch)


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
	_is_gift_sc_mode = false
	presentation_completed.emit(final_text)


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


## 判断字符是否需要额外停顿。
## [param ch] 当前显示字符。
## 返回 true 表示标点停顿。
## 删除条件：当字幕节奏由配置表或语音时间轴驱动时。
func _is_pause_character(ch: String) -> bool:
	return ["，", "。", "！", "？", ",", ".", "!", "?", "\n"].has(ch)


## 发出字幕更新信号，供外部 UI 显示假流式字幕。
func _update_subtitle(text: String) -> void:
	subtitle_changed.emit(text)
