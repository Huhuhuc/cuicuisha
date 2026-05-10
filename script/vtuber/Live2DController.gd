## Live2D 控制器，挂载在 GDCubismUserModel 下的 GDCubismEffectCustom 节点上。
##
## 通过 cubism_init 信号获取模型引用并初始化控制 LLM 管线。
## 对话完成后由 VtuberCharacter 调用 analyze_and_apply()，发起独立的 Function Calling 请求，
## 解析工具调用结果并驱动 GDCubismUserModel。失败时最多重试 2 次。
##
## 删除条件：当 Live2D 控制不再使用独立的 LLM+Function Calling 管线时。
class_name Live2DController
extends GDCubismEffectCustom

## 配置文件路径，可在 Inspector 中设置。
@export_file_path("*.cfg")
var config_path: String = "res://config/vtuber.cfg"

var _model: GDCubismUserModel
var _llm: LLMConnect
var _provider: String
var _model_name: String
var _context_rounds: int
var _system_prompt: String
var _tools: Array[LLMTool] = []
var _current_request = null
var _retry_count: int = 0
var _max_retries: int = 2
var _pending_on_complete: Callable
var _pending_messages: Array = []
var _initialized: bool = false

## 由 VtuberCharacter 传入，控制是否输出调试日志。
var debug_log: bool = false


## 模型初始化时触发，获取模型引用并加载控制配置。
## [param model] 初始化完成的 Live2D 模型实例。
## 删除条件：当 Live2D 控制器不再使用 GDCubismEffectCustom 生命周期时。
func _on_cubism_init(model: GDCubismUserModel) -> void:
	_model = model
	_llm = Engine.get_main_loop().root.get_node("/root/LLM")

	# 读取控制模型配置
	var config := ConfigFile.new()
	config.load(config_path)
	_provider = config.get_value("control_model", "provider", "")
	_model_name = config.get_value("control_model", "model", "")
	_context_rounds = int(config.get_value("control_model", "context_rounds", 2))
	_system_prompt = config.get_value("control_prompt", "system_prompt", "")

	# 注册工具
	_tools.clear()
	_tools.append(SetExpressionTool.new(model))
	_tools.append(SetMotionTool.new(model))
	_tools.append(SetParametersTool.new(model))

	_initialized = true


## 模型卸载时触发，清理请求和工具。
## [param _m] 即将卸载的 Live2D 模型实例，当前未使用。
## 删除条件：当 Live2D 控制器不再使用 GDCubismEffectCustom 生命周期时。
func _on_cubism_term(_m: GDCubismUserModel) -> void:
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null
	_tools.clear()
	_initialized = false


## Cubism 效果帧前回调，当前未使用。
## [param _m] Live2D 模型实例。
## [param _delta] 帧间隔时间（秒）。
## 删除条件：当 GDCubismEffectCustom 不再要求实现此虚方法时。
func _on_cubism_prologue(_m: GDCubismUserModel, _delta: float) -> void:
	pass


## Cubism 效果帧处理回调，当前未使用。
## [param _m] Live2D 模型实例。
## [param _delta] 帧间隔时间（秒）。
## 删除条件：当 GDCubismEffectCustom 不再要求实现此虚方法时。
func _on_cubism_process(_m: GDCubismUserModel, _delta: float) -> void:
	pass


## Cubism 效果帧后回调，当前未使用。
## [param _m] Live2D 模型实例。
## [param _delta] 帧间隔时间（秒）。
## 删除条件：当 GDCubismEffectCustom 不再要求实现此虚方法时。
func _on_cubism_epilogue(_m: GDCubismUserModel, _delta: float) -> void:
	pass


## 分析对话文本并应用控制。
## [param full_text] 第一阶段对话 LLM 的完整回复。
## [param character_prompt] 角色的 system_prompt，注入上下文。
## [param recent_history] 最近的对话历史（由 VtuberCharacter 筛选传入）。
## [param on_complete] 两阶段完成回调，签名为 (error_msg: String) -> void。
## 删除条件：当 Live2D 控制不再使用 Function Calling 时。
func analyze_and_apply(full_text: String, character_prompt: String, recent_history: Array, on_complete: Callable) -> void:
	if not _initialized:
		push_warning("[Live2DController] 模型未初始化，跳过控制分析")
		on_complete.call("模型未初始化")
		return

	# 组装上下文消息
	var context_text: String = "## 角色设定\n%s\n\n" % character_prompt

	if not recent_history.is_empty():
		context_text += "## 近期对话\n"
		for msg in recent_history:
			if msg is LLMMessage:
				var role_label: String = "用户" if msg.role == "user" else "角色"
				context_text += "%s: %s\n" % [role_label, msg.content]
		context_text += "\n"

	context_text += "## 当前发言\n角色说: \"%s\"\n\n请根据以上内容，选择最合适的表情和动作。" % full_text

	var messages: Array = [
		{"role": "system", "content": _system_prompt},
		{"role": "user", "content": context_text}
	]

	# 保存状态以供重试
	_pending_on_complete = on_complete
	_pending_messages = messages
	_retry_count = 0

	# 打印发送给控制 LLM 的上下文
	if debug_log:
		print("[控制LLM] 发送上下文:")
		for d: Dictionary in messages:
			var role: String = str(d.get("role", "?"))
			var content: String = str(d.get("content", ""))
			print("  [%s] %s" % [role, content])

	_send_control_request()


## 发送控制请求。首次调用和重试均使用此方法。
## 删除条件：当控制请求发送逻辑与 analyze_and_apply 合并时。
func _send_control_request() -> void:
	# 取消当前进行中的请求
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null

	_current_request = _llm.start_chat(
		_pending_messages,
		_on_control_chunk,
		_on_control_complete,
		_on_control_error,
		0,
		_tools,
		_provider,
		_model_name
	)


## 控制请求的流式回调（控制阶段不需要流式文本，忽略）。
## [param _delta] LLM 流式返回的增量数据，当前未使用。
## 删除条件：当控制 LLM 改为非流式请求时。
func _on_control_chunk(_delta: Dictionary) -> void:
	pass


## 控制请求完成回调。
## 解析并执行 tool_calls（由 LLMConnect 自动处理 Function Calling 重入），
## 最终完成后通知 VtuberCharacter。
## [param _full_text] LLM 完整回复文本，当前未使用。
## [param _finish_reason] 停止原因，当前未使用。
## [param _usage] token 用量字典，当前未使用。
## 删除条件：当控制阶段完成回调逻辑简化或合并到统一完成处理器时。
func _on_control_complete(_full_text: String, _finish_reason: String, _usage: Dictionary) -> void:
	_current_request = null
	_pending_on_complete.call("")


## 控制请求错误回调。失败时重试，最多 _max_retries 次。
## [param msg] 错误信息。
## 删除条件：当错误重试策略移至 LLMConnect 统一处理时。
func _on_control_error(msg: String) -> void:
	_current_request = null
	_retry_count += 1
	if _retry_count <= _max_retries:
		if debug_log:
			print("[Live2DController] 控制请求失败(第%d次)，正在重试: %s" % [_retry_count, msg])
		_send_control_request()
	else:
		push_warning("[Live2DController] 控制请求重试 %d 次后仍失败: %s" % [_max_retries, msg])
		_pending_on_complete.call("控制请求失败(重试%d次): %s" % [_max_retries, msg])
