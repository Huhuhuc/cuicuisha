## 虚拟主播类，挂载到 vtuber 场景下。
##
## 管理两阶段 LLM 管线：对话完成后触发控制 LLM，
## 两阶段均完成后同步呈现文本和 Live2D 表情/动作。
@tool
extends "res://script/vtuber/BaseCharacterLLM.gd"

@export_file_path("*.cfg")
var config_path: String = "res://config/vtuber_config.cfg"

@export var label: Label

## Live2D 控制器实例，无模型节点时为 null。
var _live2d_controller: Live2DController = null

## 第一阶段流式文本缓冲，两阶段完成后统一输出到 UI。
var _response_buffer: String = ""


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


func _on_line_edit_text_submitted(new_text: String) -> void:
	print("玩家输入: %s" % new_text)
	_response_buffer = ""
	label.text = "响应中...."
	send_message(new_text)


func _on_chunk_received(delta: String) -> void:
	# 流式缓冲，两阶段完成后统一呈现
	_response_buffer += delta


func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
	# 调用父类完成逻辑（追加历史、记录 token）
	super._on_complete(full_text, _finish_reason, usage)

	# 触发 Live2D 控制分析
	if _live2d_controller != null:
		var recent: Array = []
		var rounds: int = _live2d_controller._context_rounds
		var start_idx: int = maxi(1, history.size() - rounds * 2)
		for i: int in range(start_idx, history.size()):
			recent.append(history[i])
		_live2d_controller.analyze_and_apply(full_text, system_prompt, recent, _on_control_complete)
	else:
		# 无控制器时直接输出文本
		label.text = _response_buffer
		_response_buffer = ""


## 控制阶段完成回调。两阶段均完成，文本和表情同步呈现。
## [param error_msg] 错误信息，空字符串表示成功。
func _on_control_complete(error_msg: String = "") -> void:
	if error_msg != "":
		push_warning("Live2D控制失败: %s，仅输出文本" % error_msg)
	label.text = _response_buffer
	_response_buffer = ""
