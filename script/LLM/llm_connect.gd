class_name LLMConnect
extends Node

## LLM 连接封装（全局单例），暂支持 OpenAI API 兼容接口。
##
## 作为 autoload 全局节点，自动驱动请求状态机。支持流式/非流式双模式、
## Function Calling、有限并发与优先队列。
## 工具由角色侧注册，每次请求由角色传入自己的工具列表。
## 支持多 Provider 注册与多模型配置，请求时按需选用。


## Provider 管理器实例，负责所有 provider 的注册、查询与配置。
var providers: ProviderManager = ProviderManager.new()

## 最大并发请求数。超出时按优先级排队，游戏开始时从配置文件加载。
var max_concurrent: int = 3

## 是否使用流式传输，默认 [true]。可随时切换，影响后续请求。
var stream: bool = true

## 当前正在进行的请求列表。
var _active_requests: Array[LLMRequest] = []

## 按优先级降序排列的等待队列。
var _pending_queue: Array[LLMRequest] = []

## 请求完成时触发。[param req] 为完成的请求对象。
signal request_completed(req: LLMRequest)

## 请求出错时触发。[param req] 为出错的请求对象，[param msg] 为错误信息。
signal request_error(req: LLMRequest, msg: String)

## 配置加载完成标志，为 true 时表示 providers 已注册、可安全使用。
var config_loaded: bool = false


func _ready() -> void:
	var ok: bool = providers.load_from_config(func(max_concurrent: int) -> void:
		self.max_concurrent = max_concurrent
	)
	if ok:
		config_loaded = true
		print("[LLMConnect] 配置加载成功，max_concurrent: %d" % max_concurrent)
	else:
		push_error("[LLMConnect] 配置加载失败，LLM 功能不可用")


# ============================================================
#  请求管理
# ============================================================

## 每帧驱动所有活跃请求的状态机。
func _process(_delta: float) -> void:
	tick_all()


## 发起一次对话请求。并发未满时直接执行，否则按优先级入队。
## [param messages] OpenAI 格式的消息数组。
## [param on_chunk] 流式 delta 回调，签名为 [(delta: Dictionary) -> void]。
## [param on_complete] 完成回调，签名为 [(full_content: String, finish_reason: String, usage: Dictionary) -> void]。
## [param on_error] 错误回调，签名为 [(error_message: String) -> void]。
## [param priority] 请求优先级，数值越大越优先，默认 0。
## [param tools] 本次请求携带的工具列表，由角色传入。
## [param provider_name] 指定 provider 名称，空则使用全局默认。
## [param model_name] 指定模型名称，空则使用该 provider 的默认模型。
## 返回可用于取消/查询的请求对象。
func start_chat(
	messages: Array,
	on_chunk: Callable,
	on_complete: Callable,
	on_error: Callable,
	priority: int = 0,
	tools: Array[LLMTool] = [],
	provider_name: String = "",
	model_name: String = "",
) -> LLMRequest:
	# 解析 provider：空则使用默认
	var pname: String = provider_name
	if pname == "":
		pname = providers.get_default_provider()
	var provider: ProviderManager.ProviderConfig = providers.get_provider(pname)
	if provider == null:
		on_error.call("Provider '%s' 未注册" % pname)
		return null

	# 解析 model：空则使用 provider 默认
	var mname: String = model_name
	if mname == "":
		mname = provider.default_model
	var mconfig: ProviderManager.ModelConfig = providers.get_model_config(pname, mname)
	if mconfig == null:
		on_error.call("模型 '%s' 在 Provider '%s' 中未找到" % [mname, pname])
		return null

	# 硬限制校验：粗略估算 token 总量（每条消息按字数 × 系数）
	var estimated_tokens: int = 0
	for msg: Dictionary in messages:
		var content_len: int = str(msg.get("content", "")).length()
		estimated_tokens += int(content_len * 1.5) + 4
	if estimated_tokens > mconfig.max_context:
		on_error.call("上下文超出模型硬限制 (%d > %d)，请压缩历史" % [estimated_tokens, mconfig.max_context])
		return null

	var req: LLMRequest = LLMRequest.new()
	req._init_request(self, messages, tools, stream, on_chunk, on_complete, on_error, priority, provider, mname)

	if _active_requests.size() < max_concurrent:
		_active_requests.append(req)
	else:
		_enqueue(req)
	return req


## 驱动所有活跃请求前进一步。
func tick_all() -> void:
	var to_remove: Array[LLMRequest] = []
	for req: LLMRequest in _active_requests:
		req.tick()
		if req.is_done():
			to_remove.append(req)
	for req: LLMRequest in to_remove:
		_active_requests.erase(req)
		_dequeue_next()


## 取消所有活跃请求并清空等待队列。
func cancel_all() -> void:
	for req: LLMRequest in _active_requests:
		req.cancel()
	_active_requests.clear()
	for req: LLMRequest in _pending_queue:
		req.cancel()
	_pending_queue.clear()


## 返回当前活跃请求数量。
func get_active_count() -> int:
	return _active_requests.size()


## 返回当前排队请求数量。
func get_pending_count() -> int:
	return _pending_queue.size()


## 按优先级降序插入等待队列。
func _enqueue(req: LLMRequest) -> void:
	var inserted: bool = false
	for i: int in range(_pending_queue.size()):
		if req._priority > _pending_queue[i]._priority:
			_pending_queue.insert(i, req)
			inserted = true
			break
	if not inserted:
		_pending_queue.append(req)


## 从等待队列取出最高优先级请求并启动。
func _dequeue_next() -> void:
	if _pending_queue.is_empty():
		return
	if _active_requests.size() >= max_concurrent:
		return
	var req: LLMRequest = _pending_queue.pop_front()
	_active_requests.append(req)


## 请求完成后从活跃列表移除并尝试出队。
func _on_request_finished(req: LLMRequest) -> void:
	_active_requests.erase(req)
	_dequeue_next()


# ============================================================
#  内部类：LLMToolCall
# ============================================================

## LLM 返回的单个工具调用，由响应解析生成。
##
## 包含调用 ID、函数名和解析后的参数字典。
## 执行完成后通过 [method to_result_message] 生成 OpenAI 格式的工具结果消息。
class LLMToolCall:
	extends RefCounted

	## 调用唯一标识，用于关联工具结果。
	var id: String = ""

	## 工具类型，当前固定为 [function]。
	var type: String = "function"

	## 被调用的函数名称。
	var function_name: String = ""

	## 解析后的函数参数。
	var function_arguments: Dictionary = {}

	## 从 OpenAI 响应中的 [tool_calls] 项构造实例。
	## [param d] 原始字典，包含 [id]、[type]、[function] 字段。
	static func from_dict(d: Dictionary) -> LLMToolCall:
		var tc: LLMToolCall = LLMToolCall.new()
		tc.id = str(d.get("id", ""))
		tc.type = str(d.get("type", "function"))
		var fn: Dictionary = d.get("function", {})
		tc.function_name = str(fn.get("name", ""))
		var args_str: String = str(fn.get("arguments", "{}"))
		var json: JSON = JSON.new()
		if json.parse(args_str) == OK:
			tc.function_arguments = json.data
		return tc

	## 生成 assistant 角色带 [tool_calls] 的消息，用于追加到历史。
	func to_assistant_message() -> Dictionary:
		return {
			"role": "assistant",
			"tool_calls": [{
				"id": id,
				"type": type,
				"function": {
					"name": function_name,
					"arguments": JSON.stringify(function_arguments),
				}
			}]
		}

	## 生成 [tool] 角色的结果消息。
	## [param content] 工具执行结果文本。
	func to_result_message(content: String) -> Dictionary:
		return {
			"role": "tool",
			"tool_call_id": id,
			"content": content,
		}


# ============================================================
#  内部类：LLMMessage（静态消息构造工具）
# ============================================================

## 静态消息构造工具，用于生成符合 OpenAI 格式的消息字典。
##
## 所有方法均为静态，无需实例化。
## [codeblock]
## var msgs: Array = [
##     LLMConnect.LLMMessage.system("你是一个助手"),
##     LLMConnect.LLMMessage.user("你好"),
## ]
## [/codeblock]
class LLMMessage:
	extends RefCounted

	## system 消息。
	## [param content] 系统指令文本。
	static func system(content: String) -> Dictionary:
		return {"role": "system", "content": content}

	## user 消息。
	## [param content] 用户输入文本。
	static func user(content: String) -> Dictionary:
		return {"role": "user", "content": content}

	## assistant 消息。
	## [param content] 助手回复文本。
	static func assistant(content: String) -> Dictionary:
		return {"role": "assistant", "content": content}

	## 构造 tool 角色的结果消息。
	## [param tool_call_id] 对应的工具调用 ID。
	## [param content] 工具执行结果。
	static func tool_result(tool_call_id: String, content: String) -> Dictionary:
		return {"role": "tool", "tool_call_id": tool_call_id, "content": content}


# ============================================================
#  内部类：LLMRequest（单次请求生命周期）
# ============================================================

## 单次对话请求的生命周期管理。
##
## 内部持有独立的 [HTTPClient]，通过有限状态机管理连接、发送、解析全过程。
## 支持 SSE 流式解析与非流式 JSON 解析。
## 当 LLM 返回 [tool_calls] 时自动重入，直到获得最终文本响应。
##
## 不应直接构造，通过 [method LLMConnect.start_chat] 获取实例。
class LLMRequest:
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
	## 结束原因，如 [stop]、[tool_calls]。
	var _finish_reason: String = ""
	## 本次响应中累积的工具调用列表。
	var _tool_calls: Array[LLMToolCall] = []
	## 待发送的消息列表（会随工具调用重入而增长）。
	var _pending_messages: Array = []
	## 本次请求携带的工具列表。
	var _pending_tools: Array[LLMTool] = []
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

	## 缓存的请求路径。
	var _req_path: String = ""
	## 缓存的请求头。
	var _req_headers: PackedStringArray = []
	## 缓存的请求体 JSON 字符串。
	var _req_body: String = ""


	## 初始化并发起 HTTP 连接。由 [LLMConnect.start_chat] 内部调用。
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
		_start_request()


	## 构建请求体并开始连接。
	func _start_request() -> void:
		_http = HTTPClient.new()
		_response_body.clear()
		_stream_buffer = ""
		_full_content = ""
		_finish_reason = ""
		_tool_calls.clear()
		_usage.clear()
		state = State.CONNECTING

		# 构建请求体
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
			body_dict["tool_choice"] = "auto"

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

		# 发起连接
		var err: int = _http.connect_to_host(parsed["host"], parsed["port"], parsed["tls"])
		if err != OK:
			_set_error("连接失败: " + error_string(err))


	## 推进请求状态机一步。应在每帧调用一次。
	func tick() -> void:
		if state == State.COMPLETED or state == State.ERROR or state == State.TOOL_CALLING:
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
	func _tick_requesting() -> void:
		var status: int = _http.get_status()
		match status:
			HTTPClient.STATUS_REQUESTING:
				pass
			HTTPClient.STATUS_BODY:
				state = State.READING
			HTTPClient.STATUS_CONNECTED:
				state = State.READING
			HTTPClient.STATUS_CONNECTION_ERROR:
				_set_error("请求阶段连接错误")


	## 处理响应读取阶段，按 chunk 接收数据。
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
	func _process_chunk(data: PackedByteArray) -> void:
		if _is_stream:
			_stream_buffer += data.get_string_from_utf8()
			_parse_sse_buffer()
		else:
			_response_body.append_array(data)


	## 从 SSE 缓冲区逐行提取并解析 [data:] 事件。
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
			var reason: String = choices[0].get("finish_reason", "")
			if reason != "" and reason != "null":
				_finish_reason = reason

			# 内容 delta
			if delta.has("content") and delta["content"] != null:
				_full_content += str(delta["content"])
				if _on_chunk.is_valid():
					_on_chunk.call(delta)

			# tool_calls delta
			if delta.has("tool_calls"):
				_accumulate_tool_calls(delta["tool_calls"])


	## 累积流式 tool_calls 的增量片段，按 index 合并。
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
	func _finish_reading() -> void:
		if _is_stream:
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
	func _check_tool_calls() -> void:
		if _tool_calls.is_empty():
			_complete()
			return

		state = State.TOOL_CALLING
		_execute_tool_calls()


	## 按 function_name 查找对应工具并执行，将结果追加到消息后重新发起请求。
	func _execute_tool_calls() -> void:
		var assistant_msg: Dictionary = {
			"role": "assistant",
			"tool_calls": [],
		}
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
			_pending_messages.append(tc.to_result_message(result))

		_tool_calls.clear()
		_start_request()


	## 按 function name 在已注册工具中查找。
	## [param func_name] 工具函数名。
	## 返回匹配的 [LLMTool] 实例，未找到则返回 [null]。
	func _find_tool(func_name: String) -> LLMTool:
		for t: LLMTool in _pending_tools:
			if t.name == func_name:
				return t
		return null


	## 标记请求成功完成，触发回调与信号。
	func _complete() -> void:
		state = State.COMPLETED
		if _on_complete.is_valid():
			_on_complete.call(_full_content, _finish_reason, _usage)
		_connect._on_request_finished(self)
		_connect.request_completed.emit(self)


	## 设置错误状态，触发错误回调与信号。
	func _set_error(msg: String) -> void:
		_error_msg = msg
		state = State.ERROR
		if _on_error.is_valid():
			_on_error.call(msg)
		_connect._on_request_finished(self)
		_connect.request_error.emit(self, msg)


	## 取消当前请求，关闭底层连接。
	func cancel() -> void:
		if _http != null:
			_http.close()
		state = State.COMPLETED
		_connect._on_request_finished(self)


	## 请求是否已终止（完成、错误或取消）。
	func is_done() -> bool:
		return state == State.COMPLETED or state == State.ERROR


	## 获取已累积的完整响应内容。
	func get_content() -> String:
		return _full_content


	## 获取错误信息，无错误时返回空字符串。
	func get_error() -> String:
		return _error_msg


	## 获取 API 返回的 token 用量字典。
	func get_usage() -> Dictionary:
		return _usage


	## 将 URL 解析为 host/port/tls/path 字典。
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
