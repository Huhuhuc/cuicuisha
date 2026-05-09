## 虚拟主播类，挂载到 vtuber 场景下。
##
## 管理两阶段 LLM 管线：对话完成后触发控制 LLM，
## 两阶段均完成后同步呈现文本和 Live2D 表情/动作。
##
## 删除条件：当 VTuber 角色系统重构为独立的角色管理器时。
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


## 初始化角色配置、加载提示词并查找 Live2D 控制器。
## 编辑器模式下跳过运行时逻辑。
## 删除条件：当角色初始化流程不再依赖 _ready 生命周期时。
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	# 从配置文件加载对话提示词
	var config: ConfigFile = ConfigFile.new()
	config.load(config_path)
	self.system_prompt = config.get_value("prompt", "default_system_prompt")
	super._ready()

	# 查找场景中的 Live2D 控制器节点
	_live2d_controller = get_node_or_null("GDCubismUserModel/Live2dController")


## 从外部 UI 提交用户或弹幕文本。
## [param new_text] 用户输入文本。
## [param priority] 请求优先级，默认 0。
## 删除条件：当输入提交接口重构为统一的事件总线时。
func submit_chat_message(new_text: String, priority: int = 0) -> void:
	if debug_log:
		print("输入: %s" % new_text)
	_response_buffer = ""
	if label != null:
		label.text = "响应中...."
	send_message(new_text, priority)


## 输入框回车提交回调，转发到 submit_chat_message。
## [param new_text] 输入框文本。
## 删除条件：当输入框交互改为直接绑定 submit_chat_message 时。
func _on_line_edit_text_submitted(new_text: String) -> void:
	submit_chat_message(new_text)


## 流式 delta 回调，累积文本并实时更新字幕。
## [param delta] 增量文本。
## 删除条件：当流式呈现逻辑移至独立的 UI 控制器时。
func _on_chunk_received(delta: String) -> void:
	_response_buffer += delta
	# 流式输出期间实时更新字幕
	if label != null:
		label.text = _response_buffer


## 对话完成回调，记录日志并触发 Live2D 控制分析。
## [param full_text] LLM 完整回复文本。
## [param _finish_reason] 停止原因，当前未使用。
## [param usage] token 用量字典。
## 删除条件：当两阶段管线的编排逻辑移至独立的管线管理器时。
func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
	if debug_log:
		print("[对话LLM] 完成: %s" % full_text)
	super._on_complete(full_text, _finish_reason, usage)

	# 触发 Live2D 控制分析
	if _live2d_controller != null:
		var recent: Array = []
		var rounds: int = _live2d_controller._context_rounds
		var start_idx: int = maxi(1, history.size() - rounds * 2)
		for i: int in range(start_idx, history.size()):
			recent.append(history[i])
		_live2d_controller.debug_log = debug_log
		_live2d_controller.analyze_and_apply(full_text, system_prompt, recent, _on_control_complete)
	else:
		_finish_presentation()


## 控制阶段完成回调。两阶段均完成，文本和表情同步呈现。
## [param error_msg] 错误信息，空字符串表示成功。
## 删除条件：当两阶段管线的编排逻辑移至独立的管线管理器时。
func _on_control_complete(error_msg: String = "") -> void:
	if error_msg != "":
		push_warning("Live2D控制失败: %s，仅输出文本" % error_msg)
	elif debug_log:
		print("[Live2D控制] 表情/动作已应用")
	_finish_presentation()


## 两阶段完成后统一呈现文本并发射信号。
## 删除条件：当呈现完成逻辑与 UI 控制器合并时。
func _finish_presentation() -> void:
	var final_text := _response_buffer
	if label != null:
		label.text = final_text
	_response_buffer = ""
	presentation_completed.emit(final_text)
