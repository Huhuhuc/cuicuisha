## 虚拟主播逻辑节点。
##
## 管理两阶段 LLM 管线：对话完成后触发控制 LLM，
## 两阶段均完成后同步呈现文本和 Live2D 表情/动作。
##
## 删除条件：当 VTuber 角色系统重构为独立的角色管理器时。
@tool
extends "res://script/vtuber/BaseCharacterLLM.gd"

@export var character_config: VtuberCharacterConfigResource
@export var live2d_controller_path: NodePath

@export var fake_stream_enabled: bool = true
@export_range(1.0, 80.0, 1.0)
var fake_stream_chars_per_second: float = 20.0
@export_range(0.0, 1.0, 0.01)
var fake_stream_punctuation_pause: float = 0.18


## Live2D 表现阶段完成后触发，供父级 UI 更新最终字幕。
signal presentation_completed(full_text: String)

## 字幕文本更新信号，供外部 UI 显示假流式字幕。
signal subtitle_changed(text: String)

## Live2D 控制器实例，无模型节点时为 null。
var _live2d_controller: Live2DController = null

## 第一阶段流式文本缓冲，两阶段完成后统一输出到 UI。
var _response_buffer: String = ""
var _final_response_text: String = ""
var _displayed_text: String = ""
var _fake_stream_started: bool = false
var _fake_stream_finished: bool = false
var _control_finished: bool = false
var _presentation_finished: bool = true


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
		if not _live2d_controller.expression_started.is_connected(_on_expression_started):
			_live2d_controller.expression_started.connect(_on_expression_started)


## 应用角色配置 Resource 到对话参数（提示词、Provider、模型）。
## 当配置缺失时使用空提示词和继承的默认模型。
## 删除条件：当角色配置应用逻辑统一迁移到 BaseAICharacter 时。
func _apply_character_config() -> void:
	if character_config == null:
		push_warning("VTuber 缺少角色配置 Resource，使用空提示词和默认模型")
		return
	system_prompt = character_config.default_system_prompt
	if character_config.dialogue_provider != "":
		set("current_provider", character_config.dialogue_provider)
	if character_config.dialogue_model != "":
		set("current_model", character_config.dialogue_model)


## 从外部 UI 提交用户或弹幕文本。
## [param new_text] 用户输入文本。
## [param priority] 请求优先级，默认 0。
## 删除条件：当输入提交接口重构为统一的事件总线时。
func submit_chat_message(new_text: String, priority: int = 0) -> void:
	if not _presentation_finished:
		response_error.emit("角色表现仍在进行中，拒绝覆盖当前字幕")
		return
	if LLM.log_level >= LLM.LogLevel.SIMPLE:
		print("输入: %s" % new_text)
	_response_buffer = ""
	_final_response_text = ""
	_displayed_text = ""
	_fake_stream_started = false
	_fake_stream_finished = false
	_control_finished = false
	_presentation_finished = false
	_update_subtitle("响应中....")
	send_message(new_text, priority)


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


## 流式 delta 回调，仅累积文本；字幕由表情启动后的假流式统一呈现。
## [param delta] 增量文本。
## 删除条件：当流式呈现逻辑移至独立的 UI 控制器时。
func _on_chunk_received(delta: String) -> void:
	_response_buffer += delta


## 对话完成回调，记录日志并触发 Live2D 控制分析。
## [param full_text] LLM 完整回复文本。
## [param _finish_reason] 停止原因，当前未使用。
## [param usage] token 用量字典。
## 删除条件：当两阶段管线的编排逻辑移至独立的管线管理器时。
func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
	if LLM.log_level >= LLM.LogLevel.SIMPLE:
		print("[对话LLM] 完成: %s" % full_text)
	super._on_complete(full_text, _finish_reason, usage)
	_final_response_text = _response_buffer if _response_buffer != "" else full_text

	# 触发 Live2D 控制分析
	if _live2d_controller != null:
		var recent: Array = []
		var rounds: int = _live2d_controller._context_rounds
		var end_idx: int = maxi(1, history.size() - 1)
		var start_idx: int = maxi(1, end_idx - rounds * 2)
		for i: int in range(start_idx, end_idx):
			recent.append(history[i])
		_live2d_controller.analyze_and_apply(full_text, system_prompt, recent, _on_control_complete)
	else:
		_control_finished = true
		_start_fake_stream_if_needed()


## 控制阶段完成回调。两阶段均完成，文本和表情同步呈现。
## [param error_msg] 错误信息，空字符串表示成功。
## 删除条件：当两阶段管线的编排逻辑移至独立的管线管理器时。
func _on_control_complete(error_msg: String = "") -> void:
	_control_finished = true
	if error_msg != "":
		push_warning("Live2D控制失败: %s，仅输出文本" % error_msg)
	elif LLM.log_level >= LLM.LogLevel.SIMPLE:
		print("[Live2D控制] 表情/动作已应用")
	_start_fake_stream_if_needed()
	_try_finish_presentation()


## 两阶段完成后统一呈现文本并发射信号。
## 删除条件：当呈现完成逻辑与 UI 控制器合并时。
func _finish_presentation() -> void:
	if _presentation_finished:
		return
	_presentation_finished = true
	var final_text := _displayed_text if _displayed_text != "" else _final_response_text
	_update_subtitle(final_text)
	_response_buffer = ""
	_final_response_text = ""
	_displayed_text = ""
	presentation_completed.emit(final_text)


## 表情启动后开始假流式字幕。
## [param _expression_id] 已启动的表情 ID。
## 删除条件：当字幕不再需要与 Live2D 表情启动同步时。
func _on_expression_started(_expression_id: String) -> void:
	_start_fake_stream_if_needed()


## 启动假流式输出；已启动时保持幂等。
## 删除条件：当字幕呈现迁移到专用字幕组件时。
func _start_fake_stream_if_needed() -> void:
	if _fake_stream_started:
		return
	_fake_stream_started = true
	if not fake_stream_enabled:
		_displayed_text = _final_response_text
		_fake_stream_finished = true
		_update_subtitle(_displayed_text)
		_try_finish_presentation()
		return
	_run_fake_stream()


## 按配置逐字显示完整回复。
## 删除条件：当使用真实语音/字幕时间轴驱动时。
func _run_fake_stream() -> void:
	_displayed_text = ""
	_update_subtitle("")
	for i: int in range(_final_response_text.length()):
		var ch: String = _final_response_text.substr(i, 1)
		_displayed_text += ch
		_update_subtitle(_displayed_text)
		var delay: float = 1.0 / maxf(fake_stream_chars_per_second, 1.0)
		if _is_pause_character(ch):
			delay += fake_stream_punctuation_pause
		await get_tree().create_timer(delay).timeout
	_fake_stream_finished = true
	_try_finish_presentation()


## 判断字符是否需要额外停顿。
## [param ch] 当前显示字符。
## 返回 true 表示标点停顿。
## 删除条件：当字幕节奏由配置表或语音时间轴驱动时。
func _is_pause_character(ch: String) -> bool:
	return ["，", "。", "！", "？", ",", ".", "!", "?", "\n"].has(ch)


## 发出字幕更新信号，供外部 UI 显示假流式字幕。
func _update_subtitle(text: String) -> void:
	subtitle_changed.emit(text)


## 当控制阶段和字幕阶段都完成时发射最终完成信号。
## 删除条件：当两阶段管线迁移到独立状态机类时。
func _try_finish_presentation() -> void:
	if _control_finished and _fake_stream_finished:
		_finish_presentation()
