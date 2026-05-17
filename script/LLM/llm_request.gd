## 单次对话请求的生命周期管理。
##
## 内部持有独立的 [HTTPClient]，通过有限状态机管理连接、发送、解析全过程。
## 支持 SSE 流式解析与非流式 JSON 解析。
## 当 LLM 返回 [tool_calls] 时自动重入，直到获得最终文本响应。
##
## 不应直接构造，通过 [method LLMConnect.start_chat] 获取实例。
##
## 删除条件：当请求生命周期管理被重构为异步/协程方案或迁移到第三方 HTTP 库时。
class_name LLMRequest
extends RefCounted


## 请求状态枚举。
enum State {
	IDLE,
	CONNECTING,
	REQUESTING,
	READING,
	TOOL_CALLING,
	COMPLETED,
	ERROR,
}

## 当前状态。
var state: State = State.IDLE

## 请求优先级，数值越大越优先。
var _priority: int = 0

## 底层 HTTP 客户端实例。
var _http: HTTPClient = null
## 所属的 LLMConnect 实例引用。
var _connect: LLMConnect = null
## 本次请求使用的 Provider 配置。
var _provider: ProviderManager.ProviderConfig = null
## 本次请求使用的模型名称。
var _model: String = ""
## 非流式模式下累积的原始响应体。
var _response_body: PackedByteArray = []
## 流式模式下未处理完的 SSE 缓冲文本。
var _stream_buffer: String = ""
## 已累积的完整响应文本内容。
var _full_content: String = ""
## 已累积的完整推理内容（DeepSeek reasoner 模型特有，重入时必须传回）。
var _full_reasoning: String = ""
## 结束原因，如 [stop]、[tool_calls]。
var _finish_reason: String = ""
## 本次响应中累积的工具调用列表。
var _tool_calls: Array[LLMToolCall] = []
## 待发送的消息列表（会随工具调用重入而增长）。
var _pending_messages: Array = []
## 本次请求携带的工具列表。
var _pending_tools: Array[LLMTool] = []
## 工具选择覆盖，可为 auto/required/none、具体 function name 或 OpenAI-compatible Dictionary。
var _tool_choice_override: Variant = null
## 工具执行后是否直接完成请求，不再追加 tool result 后重入。
var _complete_after_tool_calls: bool = false
## response_format 模式：text/json_object/json_schema。
var _response_format_mode: String = "text"
## json_schema 模式下透传的 schema payload。
var _json_schema: Dictionary = {}
## 是否使用流式传输。
var _is_stream: bool = false
## 流式 delta 回调。
var _on_chunk: Callable = Callable()
## 请求完成回调。
var _on_complete: Callable = Callable()
## 请求错误回调。
var _on_error: Callable = Callable()
## 错误信息。
var _error_msg: String = ""
## API 返回的 token 用量。
var _usage: Dictionary = {}
## 工具调用重入次数，防止模型持续返回 tool_calls 导致无限循环。
var _tool_call_rounds: int = 0
## 单次请求允许的最大工具调用重入次数。
var _max_tool_call_rounds: int = 4
## 请求是否已经真正启动 HTTP 连接。
var _started: bool = false
## 非 200 HTTP 响应码，0 表示正常。
var _non_200_code: int = 0
## 请求开始时间（毫秒），用于超时检测。
var _start_msec: int = 0
## 请求超时时间（秒）。
const REQUEST_TIMEOUT_SECONDS: float = 30.0

## 缓存的请求路径。
var _req_path: String = ""
## 缓存的请求头。
var _req_headers: PackedStringArray = []
## 缓存的请求体 JSON 字符串。
var _req_body: String = ""


## 初始化请求数据。由 [LLMConnect.start_chat] 内部调用，进入活跃队列后再启动连接。
## [param llm_connect] 所属的 LLMConnect 单例。
## [param messages] OpenAI 格式消息数组。
## [param tools] 本次请求的工具列表。
## [param use_stream] 是否流式传输。
## [param on_chunk] 流式 delta 回调。
## [param on_complete] 完成回调。
## [param on_error] 错误回调。
## [param priority] 请求优先级。
## [param provider] 本次请求使用的 Provider 配置。
## [param model_name] 本次请求使用的模型名称。
## [param tool_choice_override] 工具选择覆盖。
## [param complete_after_tool_calls] 工具执行后是否直接完成。
## [param response_format_mode] response_format 模式。
## [param json_schema] json_schema 模式 payload。
## 删除条件：当请求初始化参数结构变更时。
func _init_request(
	llm_connect: LLMConnect,
	messages: Array,
	tools: Array[LLMTool],
	use_stream: bool,
	on_chunk: Callable,
	on_complete: Callable,
	on_error: Callable,
	priority: int,
	provider: ProviderManager.ProviderConfig,
	model_name: String,
	tool_choice_override: Variant = null,
	complete_after_tool_calls: bool = false,
	response_format_mode: String = "text",
	json_schema: Dictionary = {},
) -> void:
	_connect = llm_connect
	_provider = provider
	_model = model_name
	_on_chunk = on_chunk
	_on_complete = on_complete
	_on_error = on_error
	_is_stream = use_stream
	_priority = priority
	_pending_messages = messages.duplicate(true)
	_pending_tools = tools
	_tool_choice_override = tool_choice_override
	_complete_after_tool_calls = complete_after_tool_calls
	_response_format_mode = response_format_mode
	_json_schema = json_schema.duplicate(true)
	state = State.IDLE


## 启动 HTTP 连接。排队请求只有被调度为活跃请求后才会调用。
## 删除条件：当请求生命周期统一迁移到异步任务管理器时。
func start() -> void:
	if _started or is_done():
		return
	_started = true
	_start_msec = Time.get_ticks_msec()
	_start_request()


## 构建请求体并开始连接。
## 删除条件：当 HTTP 请求构建方式变更（如改用 Godot HTTPRequest 节点）时。
func _start_request() -> void:
	_http = HTTPClient.new()
	_response_body.clear()
	_stream_buffer = ""
	_full_content = ""
	_full_reasoning = ""
	_finish_reason = ""
	_tool_calls.clear()
	_usage.clear()
	_non_200_code = 0
	state = State.CONNECTING

	# 构建请求体
	var body_dict: Dictionary = _build_request_body()
	var body_json: String = JSON.stringify(body_dict)

	# 解析目标地址（从 provider 配置获取）
	var url: String = _provider.base_url
	if url.ends_with("/"):
		url = url.substr(0, url.length() - 1)
	if not url.ends_with("/chat/completions"):
		url += "/chat/completions"

	var parsed: Dictionary = _parse_url(url)
	_req_path = parsed["path"]
	_req_headers = PackedStringArray([
		"Content-Type: application/json",
		"Authorization: Bearer " + _provider.api_key,
	])
	_req_body = body_json

	# 发起连接（Godot 4.6+ 第三个参数为 TLSOptions）
	var tls_opts: TLSOptions = null
	if parsed["tls"]:
		tls_opts = TLSOptions.client()
	var err: int = _http.connect_to_host(parsed["host"], parsed["port"], tls_opts)
	if err != OK:
		_set_error("连接失败: " + error_string(err))


## 构建 OpenAI-compatible chat/completions 请求体。
## 返回可序列化为 JSON 的请求体字典。
## 删除条件：当请求体构造迁移到独立客户端或 SDK 时。
func _build_request_body() -> Dictionary:
	var body_dict: Dictionary = {
		"model": _model,
		"messages": _pending_messages,
		"stream": _is_stream,
	}
	# 流式模式下请求 usage 数据
	if _is_stream:
		body_dict["stream_options"] = {"include_usage": true}
	# 有工具时加入请求体
	if _pending_tools.size() > 0:
		var tools_arr: Array = []
		for t: LLMTool in _pending_tools:
			tools_arr.append(t.to_dict())
		body_dict["tools"] = tools_arr
		var choice: Variant = _build_tool_choice()
		if choice != null:
			body_dict["tool_choice"] = choice

	if _response_format_mode == "json_object":
		body_dict["response_format"] = {"type": "json_object"}
	elif _response_format_mode == "json_schema" and not _json_schema.is_empty():
		body_dict["response_format"] = {
			"type": "json_schema",
			"json_schema": _json_schema,
		}
	return body_dict


## 构建 tool_choice 字段，支持 auto/required/none 或指定 function name。
## [param _tool_choice_override] 为 false 时不发送 tool_choice（兼容不支持该参数的模型）。
## 返回 OpenAI-compatible tool_choice 值，或 null 表示不包含。
## 删除条件：当工具选择策略改由 Provider Adapter 处理时。
func _build_tool_choice() -> Variant:
	if typeof(_tool_choice_override) == TYPE_BOOL and _tool_choice_override == false:
		return null
	if _tool_choice_override == null:
		return "auto"
	if typeof(_tool_choice_override) == TYPE_DICTIONARY:
		return _tool_choice_override
	var choice := str(_tool_choice_override)
	if choice == "" or choice == "auto" or choice == "required" or choice == "none":
		return "auto" if choice == "" else choice
	return {
		"type": "function",
		"function": {
			"name": choice,
		}
	}


## 推进请求状态机一步。应在每帧调用一次。
## 超时检测：超过 REQUEST_TIMEOUT_SECONDS 未完成则报错。
## 删除条件：当请求驱动方式从帧轮询改为异步回调时。
func tick() -> void:
	if not _started or state == State.IDLE or state == State.COMPLETED or state == State.ERROR or state == State.TOOL_CALLING:
		return

	if Time.get_ticks_msec() - _start_msec > REQUEST_TIMEOUT_SECONDS * 1000.0:
		_set_error("请求超时 (%.0fs) | state=%d | model=%s" % [REQUEST_TIMEOUT_SECONDS, state, _model])
		return

	_http.poll()

	match state:
		State.CONNECTING:
			_tick_connecting()
		State.REQUESTING:
			_tick_requesting()
		State.READING:
			_tick_reading()


## 处理连接建立阶段的状态转换。
## 连接成功后转入 REQUESTING 状态并发送请求。
## 删除条件：当 HTTP 连接状态机实现变更时。
func _tick_connecting() -> void:
	var status: int = _http.get_status()
	match status:
		HTTPClient.STATUS_CONNECTED:
			state = State.REQUESTING
			var err: int = _http.request(HTTPClient.METHOD_POST, _req_path, _req_headers, _req_body)
			if err != OK:
				_set_error("请求发送失败: " + error_string(err))
		HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING:
			pass
		HTTPClient.STATUS_CONNECTION_ERROR:
			_set_error("连接错误")


## 处理请求发送阶段的状态转换。
## 请求发送完毕后转入 READING 状态；非 200 响应收集错误体后直接报错。
## 删除条件：当 HTTP 请求状态机实现变更时。
func _tick_requesting() -> void:
	var status: int = _http.get_status()
	match status:
		HTTPClient.STATUS_REQUESTING:
			pass
		HTTPClient.STATUS_BODY:
			var resp_code: int = _http.get_response_code()
			if resp_code != 200:
				# 非 200 响应：读取完整错误体后报错，不进入 SSE 解析
				state = State.READING
				_non_200_code = resp_code
			else:
				state = State.READING
		HTTPClient.STATUS_CONNECTED:
			state = State.READING
		HTTPClient.STATUS_CONNECTION_ERROR:
			_set_error("请求阶段连接错误")


## 处理响应读取阶段，按 chunk 接收数据。
## 响应完毕后调用 [method _finish_reading] 完成解析。
## 删除条件：当 HTTP 响应读取方式变更时。
func _tick_reading() -> void:
	match _http.get_status():
		HTTPClient.STATUS_BODY:
			var chunk: PackedByteArray = _http.read_response_body_chunk()
			if chunk.size() > 0:
				_process_chunk(chunk)
		HTTPClient.STATUS_CONNECTED:
			_finish_reading()
		HTTPClient.STATUS_CONNECTION_ERROR:
			_set_error("读取响应时连接错误")


## 处理收到的原始字节块，分流式与非流式。
## 非 200 响应统一累积到 _response_body 用于错误报告。
## [param data] 从 HTTP 响应中读取的原始字节数组。
## 删除条件：当数据分派逻辑变更时。
func _process_chunk(data: PackedByteArray) -> void:
	if _non_200_code != 0:
		_response_body.append_array(data)
		return
	if _is_stream:
		_stream_buffer += data.get_string_from_utf8()
		_parse_sse_buffer()
	else:
		_response_body.append_array(data)


## 从 SSE 缓冲区逐行提取并解析 [data:] 事件。
## 解析出 content delta 和 tool_calls delta，分别触发回调和累积。
## 删除条件：当 SSE 解析方式变更或不再使用流式传输时。
func _parse_sse_buffer() -> void:
	while true:
		var idx: int = _stream_buffer.find("\n")
		if idx == -1:
			break

		var line: String = _stream_buffer.substr(0, idx).strip_edges()
		_stream_buffer = _stream_buffer.substr(idx + 1)

		if line == "" or not line.begins_with("data:"):
			continue

		var data_str: String = line.substr(5).strip_edges()
		if data_str == "[DONE]":
			if _finish_reason == "":
				_finish_reason = "stop"
			return

		var json: JSON = JSON.new()
		if json.parse(data_str) != OK:
			continue

		var parsed: Dictionary = json.data
		# 提取 usage（流式模式下在最后一个 chunk 中返回）
		if parsed.has("usage") and parsed["usage"] != null:
			_usage = parsed["usage"]

		var choices: Array = parsed.get("choices", [])
		if choices.is_empty():
			continue

		var delta: Dictionary = choices[0].get("delta", {})
		var reason: String = str(choices[0].get("finish_reason", ""))
		if reason != "" and reason != "null":
			_finish_reason = reason

		# 内容 delta
		if delta.has("content") and delta["content"] != null:
			_full_content += str(delta["content"])
			if _on_chunk.is_valid():
				_on_chunk.call(delta)

		# reasoning_content delta（DeepSeek reasoner 模型的思维链）
		if delta.has("reasoning_content") and delta["reasoning_content"] != null:
			_full_reasoning += str(delta["reasoning_content"])

		# tool_calls delta
		if delta.has("tool_calls"):
			_accumulate_tool_calls(delta["tool_calls"])


## 累积流式 tool_calls 的增量片段，按 index 合并。
## [param delta_tool_calls] SSE 事件中的 tool_calls 增量数组。
## 删除条件：当流式 tool_calls 解析方式变更时。
func _accumulate_tool_calls(delta_tool_calls: Array) -> void:
	for tc: Dictionary in delta_tool_calls:
		var i: int = int(tc.get("index", 0))
		while _tool_calls.size() <= i:
			var new_tc: LLMToolCall = LLMToolCall.new()
			_tool_calls.append(new_tc)

		var current: LLMToolCall = _tool_calls[i]
		if tc.has("id"):
			current.id = str(tc["id"])
		if tc.has("type"):
			current.type = str(tc["type"])
		if tc.has("function"):
			var fn: Dictionary = tc["function"]
			if fn.has("name") and fn["name"] != "":
				current.function_name += str(fn["name"])
			if fn.has("arguments"):
				var args_str: String = str(fn["arguments"])
				var merged: Dictionary = {}
				var combined: String = str(current.function_arguments.get("_raw", "")) + args_str
				merged["_raw"] = combined
				current.function_arguments = merged


## 响应读取完毕后，解析最终结果并检查是否需要执行工具。
## 非 200 响应直接报错并输出错误体；正常响应分流式与非流式解析。
## 删除条件：当响应完成处理逻辑变更时。
func _finish_reading() -> void:
	if _non_200_code != 0:
		var error_body: String = _response_body.get_string_from_utf8()
		_set_error("HTTP %d | model=%s | body=%s" % [_non_200_code, _model, error_body.left(500)])
		return
	if _is_stream:
		# 处理 SSE 缓冲区中可能残留的数据
		if not _stream_buffer.strip_edges().is_empty():
			_parse_sse_buffer()
		if _full_content.is_empty() and _tool_calls.is_empty():
			push_warning("[LLMRequest] 流式响应为空 | model=%s | finish_reason=%s | buffer残余=%d字节" % [_model, _finish_reason, _stream_buffer.length()])
			if not _stream_buffer.strip_edges().is_empty():
				push_warning("[LLMRequest] buffer 内容(前300字): %s" % _stream_buffer.left(300))
		for tc: LLMToolCall in _tool_calls:
			var raw: String = str(tc.function_arguments.get("_raw", ""))
			if raw != "":
				var json: JSON = JSON.new()
				if json.parse(raw) == OK:
					tc.function_arguments = json.data
				else:
					tc.function_arguments = {}
		_check_tool_calls()
	else:
		var body_str: String = _response_body.get_string_from_utf8()
		var json: JSON = JSON.new()
		if json.parse(body_str) != OK:
			_set_error("JSON 解析失败: " + json.get_error_message())
			return

		var parsed: Dictionary = json.data
		# 非流式模式下提取 usage
		if parsed.has("usage") and parsed["usage"] != null:
			_usage = parsed["usage"]

		var choices: Array = parsed.get("choices", [])
		if choices.is_empty():
			_set_error("响应中无 choices")
			return

		var choice: Dictionary = choices[0]
		_finish_reason = str(choice.get("finish_reason", "stop"))
		var message: Dictionary = choice.get("message", {})

		if message.has("content") and message["content"] != null:
			_full_content = str(message["content"])

		if message.has("tool_calls"):
			for tc_dict: Dictionary in message["tool_calls"]:
				_tool_calls.append(LLMToolCall.from_dict(tc_dict))

		_check_tool_calls()


## 检查是否有待执行的 tool_calls，有则进入 TOOL_CALLING 状态并重入请求。
## 无工具调用时直接完成请求。
## 删除条件：当工具调用检查逻辑与请求流程合并重构时。
func _check_tool_calls() -> void:
	if _tool_calls.is_empty():
		_complete()
		return
	if _tool_call_rounds >= _max_tool_call_rounds:
		_set_error("工具调用超过最大重入次数: %d" % _max_tool_call_rounds)
		return

	state = State.TOOL_CALLING
	_execute_tool_calls()


## 按 function_name 查找对应工具并执行，将结果追加到消息后重新发起请求。
## 删除条件：当工具执行流程变更（如改为异步执行）时。
func _execute_tool_calls() -> void:
	_tool_call_rounds += 1
	var assistant_msg: Dictionary = {
		"role": "assistant",
		"tool_calls": [],
	}
	# DeepSeek reasoner 模型要求重入时传回 reasoning_content
	if _full_reasoning != "":
		assistant_msg["reasoning_content"] = _full_reasoning
	for tc: LLMToolCall in _tool_calls:
		assistant_msg["tool_calls"].append({
			"id": tc.id,
			"type": tc.type,
			"function": {
				"name": tc.function_name,
				"arguments": JSON.stringify(tc.function_arguments),
			}
		})
	_pending_messages.append(assistant_msg)

	for tc: LLMToolCall in _tool_calls:
		var result: String = ""
		var tool: LLMTool = _find_tool(tc.function_name)
		if tool != null:
			result = tool.execute(tc.function_arguments)
		else:
			result = "错误：未找到工具 '%s'" % tc.function_name
			push_warning("[LLMRequest] 未找到工具: %s" % tc.function_name)
		_pending_messages.append(tc.to_result_message(result))

	_tool_calls.clear()
	if _complete_after_tool_calls:
		_complete()
		return
	if _connect == null or _provider == null:
		state = State.COMPLETED
		return
	_start_request()


## 按 function name 在已注册工具中查找。
## [param func_name] 工具函数名。
## 返回匹配的 [LLMTool] 实例，未找到则返回 [null]。
## 删除条件：当工具查找机制变更（如改用字典映射）时。
func _find_tool(func_name: String) -> LLMTool:
	for t: LLMTool in _pending_tools:
		if t.name == func_name:
			return t
	return null


## 标记请求成功完成，触发回调与信号。
## 清理由 LLMConnect.tick_all() 在下一帧统一处理。
## 删除条件：当请求完成通知机制变更时。
func _complete() -> void:
	state = State.COMPLETED
	if _on_complete.is_valid():
		_on_complete.call(_full_content, _finish_reason, _usage)
	if _connect != null:
		_connect._on_request_finished(self)
		_connect.request_completed.emit(self)


## 设置错误状态，触发错误回调与信号。
## [param msg] 错误描述信息。
## 清理由 LLMConnect.tick_all() 在下一帧统一处理。
## 删除条件：当错误处理机制变更时。
func _set_error(msg: String) -> void:
	_error_msg = msg
	state = State.ERROR
	if _connect != null and _connect.log_level >= LLMConnect.LogLevel.SIMPLE:
		print("[LLMRequest] 错误 | model=%s | %s" % [_model, msg])
	if _on_error.is_valid():
		_on_error.call(msg)
	if _connect != null:
		_connect._on_request_finished(self)
		_connect.request_error.emit(self, msg)


## 取消当前请求，关闭底层连接。
## 状态设为 COMPLETED，由 tick_all() 统一从活跃列表移除。
## 删除条件：当请求取消机制变更时。
func cancel() -> void:
	if _http != null:
		_http.close()
	state = State.COMPLETED
	if _connect != null:
		_connect._on_request_finished(self)


## 请求是否已终止（完成、错误或取消）。
## 返回 [true] 表示请求已结束。
## 删除条件：当请求状态查询机制变更时。
func is_done() -> bool:
	return state == State.COMPLETED or state == State.ERROR


## 获取已累积的完整响应内容。
## 返回 LLM 生成的完整文本内容。
## 删除条件：当响应内容获取方式变更时。
func get_content() -> String:
	return _full_content


## 获取错误信息，无错误时返回空字符串。
## 返回错误描述文本。
## 删除条件：当错误信息获取方式变更时。
func get_error() -> String:
	return _error_msg


## 获取 API 返回的 token 用量字典。
## 返回包含 prompt_tokens、completion_tokens 等键的字典。
## 删除条件：当 token 用量获取方式变更时。
func get_usage() -> Dictionary:
	return _usage


## 将 URL 解析为 host/port/tls/path 字典。
## [param url] 完整 URL 字符串，支持 http:// 和 https:// 协议。
## 返回包含 host、port、tls、path 四个键的字典。
## 删除条件：当 URL 解析改用 Godot 内置 URI 解析方法时。
static func _parse_url(url: String) -> Dictionary:
	var result: Dictionary = {"host": "", "port": 443, "tls": false, "path": "/chat/completions"}
	var remaining: String = url

	if remaining.begins_with("https://"):
		result["tls"] = true
		result["port"] = 443
		remaining = remaining.substr(8)
	elif remaining.begins_with("http://"):
		result["tls"] = false
		result["port"] = 80
		remaining = remaining.substr(7)

	var slash_idx: int = remaining.find("/")
	if slash_idx >= 0:
		result["path"] = remaining.substr(slash_idx)
		remaining = remaining.substr(0, slash_idx)

	var colon_idx: int = remaining.rfind(":")
	if colon_idx >= 0:
		result["host"] = remaining.substr(0, colon_idx)
		result["port"] = int(remaining.substr(colon_idx + 1))
	else:
		result["host"] = remaining

	return result
