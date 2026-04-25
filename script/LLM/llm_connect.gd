class_name LLMConnect
extends RefCounted

## LLM 连接封装，暂时支持OpenAI api 兼容接口。
##
## 支持流式/非流式双模式、Function Calling 与并发请求管理。
## 工具通过继承 [LLMTool] 注册，每次请求自动携带，对话历史由外部管理。
##
## 使用示例：
## [codeblock]
## var llm := LLMConnect.new(true)
##
## var tool := WeatherTool.new()
## llm.register_tool(tool)
##
## var req := llm.start_chat(messages, _on_chunk, _on_complete, _on_error)
## # 在 _process 中: llm.tick_all()
## [/codeblock]


## API 基础地址，如 ["https://api.openai.com/v1"]。全局共享，所有实例共用同一配置。游戏开始时从配置文件加载。
static var base_url: String = ""

## API 密钥。全局共享，所有实例共用同一配置。游戏开始时从配置文件加载。
static var api_key: String = ""

## 模型名称，如 ["glm-5"]。全局共享，所有实例共用同一配置，游戏开始时从配置文件加载。
static var model: String = ""

## 是否使用流式传输，默认 [true]。可随时切换，影响后续请求。
var stream: bool = true

## 历史消息处理函数，签名为 [(messages: Array) -> Array]。
## 外部传入，用于截断、压缩或整理对话历史。
## 若未设置，消息将原样发送。
var history_processor: Callable

## 已注册的工具列表，每次请求自动携带。
var _tools: Array[LLMTool] = []

## 当前正在进行的请求列表。
var _active_requests: Array[LLMRequest] = []

## 请求完成时触发。[param req] 为完成的请求对象。
signal request_completed(req: LLMRequest)

## 请求出错时触发。[param req] 为出错的请求对象，[param msg] 为错误信息。
signal request_error(req: LLMRequest, msg: String)


## 新建一个 LLMConnect 实例。参数指定是否使用流式模式。

func _init(_stream:bool = true) -> void:
	self.stream = _stream


## 注册一个工具定义，后续所有请求自动携带。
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


## 清除所有已注册的工具。
func clear_tools() -> void:
	_tools.clear()


## 发起一次对话请求，返回 [LLMRequest] 对象供外部 [method tick_all] 驱动。
## [param messages] OpenAI 格式的消息数组，由外部管理历史。
## [param on_chunk] 流式模式下每个 delta 的回调，签名为 [(delta: Dictionary) -> void]。
## [param on_complete] 最终完成回调，签名为 [(full_content: String, finish_reason: String) -> void]。
## [param on_error] 错误回调，签名为 [(error_message: String) -> void]。
## 返回可用于 [method tick_all] 的请求对象。
func start_chat(
	messages: Array,
	on_chunk: Callable,
	on_complete: Callable,
	on_error: Callable,
) -> LLMRequest:

	# 使用 history_processor 处理消息历史（如有设置），得到最终发送的消息数组。
	var processed: Array = messages
	if history_processor.is_valid():
		processed = history_processor.call(messages)

	var req: LLMRequest = LLMRequest.new()
	req._init_request(self, processed, _tools.duplicate(), stream, on_chunk, on_complete, on_error)
	_active_requests.append(req)
	return req


## 驱动所有活跃请求前进一步。应在 [method Node._process] 中每帧调用。
func tick_all() -> void:
	var to_remove: Array[LLMRequest] = []
	for req: LLMRequest in _active_requests:
		req.tick()
		if req.is_done():
			to_remove.append(req)
	for req: LLMRequest in to_remove:
		_active_requests.erase(req)


## 取消所有活跃请求并清空列表。
func cancel_all() -> void:
	for req: LLMRequest in _active_requests:
		req.cancel()
	_active_requests.clear()


## 返回当前活跃请求数量。
func get_active_count() -> int:
	return _active_requests.size()


## 请求完成后从活跃列表移除。
func _on_request_finished(req: LLMRequest) -> void:
	_active_requests.erase(req)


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
		## 初始空闲状态。
		IDLE,
		## 正在建立 TCP/TLS 连接。
		CONNECTING,
		## 连接已建立，正在发送 HTTP 请求。
		REQUESTING,
		## 请求已发送，正在读取响应。
		READING,
		## LLM 返回了 tool_calls，正在执行外部工具。
		TOOL_CALLING,
		## 请求成功完成。
		COMPLETED,
		## 请求发生错误。
		ERROR,
	}

	## 当前状态。
	var state: State = State.IDLE

	## 底层 HTTP 客户端实例。
	var _http: HTTPClient = null
	## 所属的 LLMConnect 实例引用。
	var _connect: LLMConnect = null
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

	## 缓存的请求路径。
	var _req_path: String = ""
	## 缓存的请求头。
	var _req_headers: PackedStringArray = []
	## 缓存的请求体 JSON 字符串。
	var _req_body: String = ""


	## 初始化并发起 HTTP 连接。由 [LLMConnect.start_chat] 内部调用。
	func _init_request(
		llm_connect: LLMConnect,
		messages: Array,
		tools: Array[LLMTool],
		use_stream: bool,
		on_chunk: Callable,
		on_complete: Callable,
		on_error: Callable,
	) -> void:
		_connect = llm_connect
		_on_chunk = on_chunk
		_on_complete = on_complete
		_on_error = on_error
		_is_stream = use_stream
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
		state = State.CONNECTING

		# 构建请求体
		var body_dict: Dictionary = {
			"model": _connect.model,
			"messages": _pending_messages,
			"stream": _is_stream,
		}
		# 有工具时加入请求体
		if _pending_tools.size() > 0:
			var tools_arr: Array = []
			for t: LLMTool in _pending_tools:
				tools_arr.append(t.to_dict())
			body_dict["tools"] = tools_arr
			body_dict["tool_choice"] = "auto"

		var body_json: String = JSON.stringify(body_dict)

		# 解析目标地址
		var url: String = _connect.base_url
		if url.ends_with("/"):
			url = url.substr(0, url.length() - 1)
		if not url.ends_with("/chat/completions"):
			url += "/chat/completions"

		var parsed: Dictionary = _parse_url(url)
		_req_path = parsed["path"]
		_req_headers = PackedStringArray([
			"Content-Type: application/json",
			"Authorization: Bearer " + _connect.api_key,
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
					# arguments 是增量拼接的字符串，先累积
					var args_str: String = str(fn["arguments"])
					var merged: Dictionary = {}
					var combined: String = current.function_arguments.get("_raw", "") + args_str
					# 暂存原始字符串，最终在 _finish_reading 中一次性解析
					merged["_raw"] = combined
					current.function_arguments = merged


	## 响应读取完毕后，解析最终结果并检查是否需要执行工具。
	func _finish_reading() -> void:
		if _is_stream:
			# 流式模式下解析累积的 tool_call arguments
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
		# 追加 assistant 的 tool_calls 消息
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

		# 按 function_name 查找对应工具并执行
		for tc: LLMToolCall in _tool_calls:
			var result: String = ""
			var tool: LLMTool = _find_tool(tc.function_name)
			if tool != null:
				result = tool.execute(tc.function_arguments)
			_pending_messages.append(tc.to_result_message(result))

		# 清空后重入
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
			_on_complete.call(_full_content, _finish_reason)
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
	func is_done() -> bool :
		return state == State.COMPLETED or state == State.ERROR


	## 获取已累积的完整响应内容。
	func get_content() -> String:
		return _full_content


	## 获取错误信息，无错误时返回空字符串。
	func get_error() -> String:
		return _error_msg


	## 将 URL 解析为 [{host, port, tls, path}] 字典。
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

		# 分离 path
		var slash_idx: int = remaining.find("/")
		if slash_idx >= 0:
			result["path"] = remaining.substr(slash_idx)
			remaining = remaining.substr(0, slash_idx)

		# 分离 port
		var colon_idx: int = remaining.rfind(":")
		if colon_idx >= 0:
			result["host"] = remaining.substr(0, colon_idx)
			result["port"] = int(remaining.substr(colon_idx + 1))
		else:
			result["host"] = remaining

		return result
