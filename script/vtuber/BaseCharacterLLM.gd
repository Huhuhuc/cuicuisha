## AI 角色基类，管理对话历史、工具注册、上下文压缩。
## 子类通过赋值 system_prompt 和重写 compress_history() 定制行为。
##
## 子类包括：
## 1. 玩家养成的 vtuber 角色（情感模块、可升级记忆系统）
## 2. 观众 NPC（给 vtuber 打分）
##
## 删除条件：当对话系统不再需要统一的角色基类（例如重构为 ECS 架构）时。

@tool
@abstract class_name BaseAICharacter
extends Node



@export_category("LLM Settings")

## 系统提示词，子类在 _ready 前赋值。
var system_prompt: String;

## 软限制：触发上下文压缩的阈值（token 数）。玩家可调。
@export var max_context_length: int = 128000


## 对话历史，角色全权持有。
var history: Array[LLMMessage] = []

## 对话历史，储存String，供编辑器导出使用
@export var history_str: Array[String] = []

## 上一次 API 返回的 prompt_tokens，用于判断是否需要压缩。
var last_prompt_tokens: int = 0
## 本轮已追加但尚未收到回复的 user 消息索引，用于错误回滚。
var _pending_user_message_index: int = -1

## 角色专属工具列表。
var _tools: Array[LLMTool] = []

## 当前活跃的请求引用，同一角色同时只有一个。
var _current_request: LLMRequest = null

## LLMConnect autoload 单例引用，在 _ready 中从场景树获取。
var _llm: LLMConnect = null

## provider/model 的实际存储，通过 _get/_set 暴露为下拉框属性。
var _provider: String = ""
var _model: String = ""

## 流式 delta 到达时触发，供 UI 刷新显示。[param delta] 为增量文本。
signal chunk_received(delta: String)

## 请求完成时触发。[param full_text] 为完整回复文本。
signal response_completed(full_text: String)

## 请求出错时触发。[param msg] 为错误信息。
signal response_error(msg: String)


## 获取 autoload 单例并初始化对话历史，设置默认 provider/model。
## 删除条件：当角色初始化流程不再依赖 _ready 生命周期时。
func _ready() -> void:
	# 编辑器模式不执行运行时逻辑
	if Engine.is_editor_hint():
		return
	_llm = get_node("/root/LLM")
	if history.is_empty():
		_append_history_message(LLMMessage.new("system", system_prompt))
	# 使用场景导出的 provider/model；为空时回退到全局默认配置
	if _provider == "":
		_provider = _llm.providers.get_default_provider()
	if _provider != "":
		if _model == "":
			_model = _llm.providers.get_default_model(_provider)


## 切换当前角色使用的 provider 和模型。
## [param provider_name] 目标 provider 名称，必须已注册。
## [param model_name] 目标模型名称，空则使用该 provider 的默认模型。
## 返回是否切换成功。
## 删除条件：当 provider/model 切换逻辑移至统一的配置管理层时。
func switch_provider(provider_name: String, model_name: String = "") -> bool:
	var provider: ProviderManager.ProviderConfig = _llm.providers.get_provider(provider_name)
	if provider == null:
		push_error("Provider '%s' 未注册，切换失败" % provider_name)
		return false

	_provider = provider_name
	if model_name != "":
		var mconfig: ProviderManager.ModelConfig = _llm.providers.get_model_config(provider_name, model_name)
		if mconfig == null:
			push_error("模型 '%s' 在 Provider '%s' 中未找到" % [model_name, provider_name])
			return false
		_model = model_name
		max_context_length = mconfig.max_context
	else:
		_model = provider.default_model
		var mconfig: ProviderManager.ModelConfig = _llm.providers.get_model_config(provider_name, _model)
		if mconfig != null:
			max_context_length = mconfig.max_context

	return true


## 注册一个工具，后续请求自动携带。
## [param tool] 要注册的工具对象。
## 删除条件：当工具注册改为声明式（如通过配置文件）时。
func register_tool(tool: LLMTool) -> void:
	_tools.append(tool )


## 按名称移除已注册的工具。
## [param func_name] 工具的 function name。
## 删除条件：当工具注册改为声明式（如通过配置文件）时。
func remove_tool(func_name: String) -> void:
	for i: int in range(_tools.size() - 1, -1, -1):
		if _tools[i].name == func_name:
			_tools.remove_at(i)
			break


## 发送一条消息给 LLM 并等待回复。
## [param content] 用户输入文本。
## [param priority] 请求优先级，数值越大越优先。
## [param tool_choice_override] 工具选择覆盖，可为 auto/required/none 或具体 function name。
## [param complete_after_tool_calls] 为 true 时工具执行后直接完成请求。
## [param response_format_mode] text/json_object/json_schema，默认 text。
## [param json_schema] json_schema 模式下透传的 schema payload。
## 删除条件：当消息发送逻辑重构为独立的请求管理器时。
func send_message(
	content: String,
	priority: int = 0,
	tool_choice_override: Variant = null,
	complete_after_tool_calls: bool = false,
	response_format_mode: String = "text",
	json_schema: Dictionary = {},
) -> void:
	if _current_request != null and not _current_request.is_done():
		response_error.emit("角色请求仍在进行中，拒绝覆盖当前回复")
		return

	# 追加用户消息
	_pending_user_message_index = history.size()
	_append_history_message(LLMMessage.new("user", content))

	# 基于实际 token 数据压缩历史
	compress_history()
	_pending_user_message_index = _find_last_pending_user_index(content)

	# 转换为 OpenAI 格式并发送
	var dicts: Array = []
	for msg: LLMMessage in history:
		dicts.append(msg.to_openai_dict())
	# 打印发送给 LLM 的上下文（仅一次）
	if LLM.log_level >= LLM.LogLevel.VERBOSE:
		print("[对话LLM] 发送上下文:")
		for d: Dictionary in dicts:
			var msg_role: String = str(d.get("role", "?"))
			var msg_text: String = str(d.get("content", ""))
			print("  [%s] %s" % [msg_role, msg_text])
	_current_request = _llm.start_chat(
		dicts,
		_on_chunk,
		_on_complete,
		_on_error,
		priority,
		_tools,
		_provider,
		_model,
		tool_choice_override,
		complete_after_tool_calls,
		response_format_mode,
		json_schema
	)


## 默认的流式 delta 回调，提取 content 并 emit 信号。
## [param delta] LLM 流式返回的增量数据，包含 content 字段。
## 删除条件：当流式回调不再由角色类直接处理时。
func _on_chunk(delta: Dictionary) -> void:
	if delta.has("content") and delta["content"] != null:
		chunk_received.emit(str(delta["content"]))


## 默认的完成回调，追加 assistant 消息到历史并记录实际 token 用量。
## [param full_text] LLM 完整回复文本。
## [param _finish_reason] 停止原因（如 "stop"），基类未使用。
## [param usage] token 用量字典，包含 prompt_tokens、completion_tokens。
## 删除条件：当完成回调逻辑重构为独立的响应处理器时。
func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
	# 获取当次对话的 token 用量，加入历史
	var completion_tokens := int(usage.get("completion_tokens", 0))
	var msg := LLMMessage.new("assistant", full_text, completion_tokens)
	if _current_request != null and _current_request._full_reasoning != "":
		msg.reasoning_content = _current_request._full_reasoning
	_append_history_message(msg)
	_pending_user_message_index = -1

	# 获取上次对话完的 prompt_tokens 用量，供下次对话压缩历史时参考
	last_prompt_tokens = int(usage.get("prompt_tokens", 0))

	# 清空当前请求引用并 emit 完成信号
	_current_request = null
	response_completed.emit(full_text)


## 默认的错误回调。
## [param msg] 错误信息。
## 删除条件：当错误处理改为统一的错误管理器时。
func _on_error(msg: String) -> void:
	_rollback_pending_user_message()
	_current_request = null
	response_error.emit(msg)


## 默认上下文压缩机制：FIFO 删除最早的消息（保留 system_prompt）。
## 以当前 model 的 max_context 和角色软限制中较小值为准。当硬限制比软限制更严格时输出警告。
## 子类可重写实现高级压缩策略（如摘要压缩）。
## 删除条件：当上下文压缩策略统一到 LLMConnect 层或改为摘要压缩时。
func compress_history() -> void:
	var effective_limit: int = max_context_length

	# 如果 provider/model 已选且有效，取模型硬限制和角色软限制中较小值
	if _provider and _model:
		var modelconfig: ProviderManager.ModelConfig = _llm.providers.get_model_config(_provider, _model)
		if modelconfig != null:
			effective_limit = mini(max_context_length, modelconfig.max_context)
			if modelconfig.max_context < max_context_length:
				push_warning("角色 %s 软限制 (%d) 超出模型硬限制 (%d)，以模型硬限制为准" % [name, max_context_length, modelconfig.max_context])
		else:
			push_warning("当前 provider '%s' 和模型 '%s' 无法获取配置，使用角色软限制作为硬限制" % [_provider, _model])

	while history.size() > 1 and _estimate_history_tokens() > effective_limit:
		_remove_history_at(1)
		if history.size() > 1 and history[1].role == "assistant":
			_remove_history_at(1)


## 追加历史消息并同步调试字符串缓存。
## [param message] 要追加的历史消息。
## 删除条件：当历史存储迁移到专用 memory store 时。
func _append_history_message(message: LLMMessage) -> void:
	history.append(message)
	history_str.append(message._to_string())


## 删除指定历史项并同步调试字符串缓存。
## [param index] 要删除的历史索引。
## 删除条件：当历史存储迁移到专用 memory store 时。
func _remove_history_at(index: int) -> void:
	if index < 0 or index >= history.size():
		return
	history.remove_at(index)
	_rebuild_history_str()


## 重建导出用历史字符串，避免增删历史时错位。
## 删除条件：当 history_str 不再导出或改由 Inspector 自定义渲染时。
func _rebuild_history_str() -> void:
	history_str.clear()
	for msg: LLMMessage in history:
		history_str.append(msg._to_string())


## 估算当前历史消息 token 数。
## 返回粗略 token 数。
## 删除条件：当项目接入真实 tokenizer 时。
func _estimate_history_tokens() -> int:
	var dicts: Array = []
	for msg: LLMMessage in history:
		dicts.append(msg.to_openai_dict())
	return LLMConnect.estimate_messages_tokens(dicts)


## 查找本轮等待回复的 user 消息索引。
## [param content] 本轮用户输入文本。
## 返回找到的索引，未找到返回 -1。
## 删除条件：当请求上下文对象显式记录待回复消息时。
func _find_last_pending_user_index(content: String) -> int:
	for i: int in range(history.size() - 1, 0, -1):
		if history[i].role == "user" and history[i].content == content:
			return i
	return -1


## 请求失败时回滚本轮未完成 user 消息，避免污染后续上下文。
## 删除条件：当请求生命周期与消息历史拆成事务对象时。
func _rollback_pending_user_message() -> void:
	if _pending_user_message_index > 0 and _pending_user_message_index < history.size():
		if history[_pending_user_message_index].role == "user":
			_remove_history_at(_pending_user_message_index)
	_pending_user_message_index = -1


# ============================================================
#  编辑器动态下拉框（编辑器工具函数，游戏运行中不使用）
#
#  设计说明：
#  不使用 @export_enum（编译期常量）或 _validate_property()（@abstract 类不生效），
#  而采用 _get_property_list() + _set() / _get() 方案。
#
#  原理：
#  1. _get_property_list() 向 Inspector 注册虚拟属性，类型 TYPE_STRING + PROPERTY_HINT_ENUM，
#     hint_string 为逗号分隔的选项列表，Inspector 会渲染为下拉框。
#  2. _set() / _get() 负责读写，实际存储在 _provider / _model 中。
#     不能用同名成员变量（如 var current_provider），否则成员变量会屏蔽虚拟属性。
#  3. 切换 provider 时调用 notify_property_list_changed() 触发属性列表刷新，
#     _get_property_list() 重新执行，model 下拉框的选项随之更新。
#  4. 选项来源为 model_setting.cfg，编辑器每次刷新实时读取，改配置无需改代码。
#
#  前提：基类和子类均需 @tool，否则编辑器不会执行这些虚拟方法。
# ============================================================

## 向 Inspector 注册 current_provider / current_model 为下拉框虚拟属性。
## 选项列表从 model_setting.cfg 动态读取。
## 返回属性描述数组。
## 删除条件：当编辑器 UI 改用插件或不再需要 Inspector 下拉框时。
func _get_property_list() -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	var providers: PackedStringArray = _get_config_providers()
	props.append({
		"name": "current_provider",
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": ",".join(providers),
		"usage": PROPERTY_USAGE_DEFAULT
	})
	var models: PackedStringArray = _get_config_models(_provider)
	props.append({
		"name": "current_model",
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": ",".join(models),
		"usage": PROPERTY_USAGE_DEFAULT
	})
	return props


## 虚拟属性写入回调。provider 变更时自动重置 model 并刷新属性列表。
## [param property] 属性名称。
## [param value] 属性值。
## 返回 true 表示已处理该属性，false 表示未处理。
## 删除条件：当编辑器 UI 改用插件或不再需要 Inspector 下拉框时。
func _set(property: StringName, value: Variant) -> bool:
	if property == "current_provider":
		_provider = str(value)
		if Engine.is_editor_hint():
			# 切换 provider 后将 model 重置为新 provider 下的第一个可用模型
			var models := _get_config_models(_provider)
			_model = "" if models.is_empty() else models[0]
			notify_property_list_changed()
		return true
	if property == "current_model":
		_model = str(value)
		return true
	return false


## 虚拟属性读取回调。
## [param property] 属性名称。
## 返回属性值，未识别的属性返回 null。
## 删除条件：当编辑器 UI 改用插件或不再需要 Inspector 下拉框时。
func _get(property: StringName) -> Variant:
	if property == "current_provider":
		return _provider
	if property == "current_model":
		return _model
	return null


## 通过静态解析获取所有 provider 名称列表。
## 返回 provider 名称的字符串数组。
## 删除条件：当编辑器 UI 改用插件或不再需要 Inspector 下拉框时。
func _get_config_providers() -> PackedStringArray:
	var parsed := ProviderManager.parse_config()
	var result: PackedStringArray = []
	for pname in parsed.get("providers", {}):
		result.append(pname)
	return result


## 通过静态解析获取指定 provider 下所有模型名称。
## [param provider_name] provider 名称。
## 返回模型名称的字符串数组。
## 删除条件：当编辑器 UI 改用插件或不再需要 Inspector 下拉框时。
func _get_config_models(provider_name: String) -> PackedStringArray:
	if provider_name == "":
		return []
	var parsed := ProviderManager.parse_config()
	var result: PackedStringArray = []
	for mname in parsed.get("models", {}).get(provider_name, {}):
		result.append(mname)
	return result
