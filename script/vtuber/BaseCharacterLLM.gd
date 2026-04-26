## AI 角色基类，管理对话历史、工具注册、上下文压缩。
## 子类通过赋值 system_prompt 和重写 compress_history() 定制行为。
##
## 子类包括：
## 1. 玩家养成的 vtuber 角色（情感模块、可升级记忆系统）
## 2. 观众 NPC（给 vtuber 打分）
class_name BaseAICharacter
extends Node

## 一次对话的消息，包含角色、内容和 token 用量。
class Message:
	## 消息角色（system / user / assistant / tool）。
	var role: String
	## 消息内容。
	var content: String
	## 该条消息的 token 数，由 API usage 填充。
	var token_count: int


	func _init(p_role: String, p_content: String, p_token: int = 0) -> void:
		role = p_role
		content = p_content
		token_count = p_token


	## 转换为 OpenAI 格式字典，用于发送请求。
	func to_openai_dict() -> Dictionary:
		return { "role": role, "content": content }

## 系统提示词，子类在 _ready 前赋值。
var system_prompt: String = ""

## 软限制：触发上下文压缩的阈值（token 数）。玩家可调。
var max_context_length: int = 128000

## 对话历史，角色全权持有。
var history: Array[Message] = []

## 上一次 API 返回的 prompt_tokens，用于判断是否需要压缩。
var last_prompt_tokens: int = 0

## 角色专属工具列表。
var _tools: Array[LLMTool] = []

## 当前活跃的请求引用，同一角色同时只有一个。
var _current_request: LLMConnect.LLMRequest = null

## LLMConnect autoload 单例引用，在 _ready 中从场景树获取。
var _llm: LLMConnect = null

## 流式 delta 到达时触发，供 UI 刷新显示。[param delta] 为增量文本。
signal chunk_received(delta: String)

## 请求完成时触发。[param full_text] 为完整回复文本。
signal response_completed(full_text: String)

## 请求出错时触发。[param msg] 为错误信息。
signal response_error(msg: String)


## 获取 autoload 单例并初始化对话历史。
func _ready() -> void:
	_llm = get_node("/root/LLM")
	history.append(Message.new("system", system_prompt))


## 注册一个工具，后续请求自动携带。
## [param tool] 要注册的工具对象。
func register_tool(tool: LLMTool) -> void:
	_tools.append(tool)


## 按名称移除已注册的工具。
## [param func_name] 工具的 function name。
func remove_tool(func_name: String) -> void:
	for i: int in range(_tools.size() - 1, -1, -1):
		if _tools[i].name == func_name:
			_tools.remove_at(i)
			break


## 发送一条消息给 LLM 并等待回复。
## [param content] 用户输入文本。
## [param priority] 请求优先级，数值越大越优先。
func send_message(content: String, priority: int = 0) -> void:
	# 取消当前进行中的请求
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null

	# 追加用户消息
	history.append(Message.new("user", content))

	# 基于实际 token 数据压缩历史
	compress_history()

	# 转换为 OpenAI 格式并发送
	var dicts: Array = []
	for msg: Message in history:
		dicts.append(msg.to_openai_dict())
	_current_request = _llm.start_chat(dicts, _on_chunk, _on_complete, _on_error, priority, _tools)


## 默认的流式 delta 回调，提取 content 并 emit 信号。
func _on_chunk(delta: Dictionary) -> void:
	if delta.has("content") and delta["content"] != null:
		chunk_received.emit(str(delta["content"]))


## 默认的完成回调，追加 assistant 消息到历史并记录实际 token 用量。
func _on_complete(full_text: String, _finish_reason: String, usage: Dictionary) -> void:
	var comp_tokens: int = int(usage.get("completion_tokens", 0))
	history.append(Message.new("assistant", full_text, comp_tokens))
	last_prompt_tokens = int(usage.get("prompt_tokens", 0))
	_current_request = null
	response_completed.emit(full_text)


## 默认的错误回调。
func _on_error(msg: String) -> void:
	_current_request = null
	response_error.emit(msg)


## 默认上下文压缩机制：FIFO 删除最早的消息（保留 system_prompt）。
## 以模型硬限制和角色软限制中较小值为准。当硬限制比软限制更严格时输出警告。
## 子类可重写实现高级压缩策略（如摘要压缩）。
func compress_history() -> void:
	var effective_limit: int = mini(max_context_length, LLMConnect.max_model_context)
	# 模型硬限制比角色软限制更严格时警告
	if LLMConnect.max_model_context < max_context_length:
		push_warning("角色 %s 软限制 (%d) 超出模型硬限制 (%d)，以模型硬限制为准" % [name, max_context_length, LLMConnect.max_model_context])
	if last_prompt_tokens <= effective_limit:
		return
	# FIFO：从 index 1 开始删除（保留 index 0 的 system_prompt）
	while history.size() > 1 and last_prompt_tokens > effective_limit:
		history.remove_at(1)
		last_prompt_tokens = max(0, last_prompt_tokens - 100)
