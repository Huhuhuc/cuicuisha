## LLM 连接封装（全局单例），暂支持 OpenAI API 兼容接口。
##
## 作为 autoload 全局节点，自动驱动请求状态机。支持流式/非流式双模式、
## Function Calling、有限并发与优先队列。
## 工具由角色侧注册，每次请求由角色传入自己的工具列表。
## 支持多 Provider 注册与多模型配置，请求时按需选用。
##
## 删除条件：当项目迁移到非 Godot 引擎或替换为第三方 LLM SDK 且不再需要自定义 HTTP 状态机时。
class_name LLMConnect
extends Node


## LogLevel 别名，保持外部 LLMConnect.LogLevel 引用兼容。
## 删除条件：当所有外部引用迁移到 LLMConnectConfigResource.LogLevel 时。
enum LogLevel { SILENT, SIMPLE, VERBOSE }

## 运行时配置，从 .tres 文件加载。
var config: LLMConnectConfigResource = null

## Provider 管理器实例，负责所有 provider 的注册、查询与配置。
var providers: ProviderManager = ProviderManager.new()

## 最大并发请求数。超出时按优先级排队，游戏开始时从配置文件加载。
var max_concurrent: int = 3

## 日志级别便捷访问，透传到 config。
## 删除条件：当所有内部引用改为 config.log_level 时。
var log_level: int:
	get:
		return config.log_level if config else LogLevel.SILENT

## 流式传输便捷访问，透传到 config。
## 删除条件：当所有内部引用改为 config.stream 时。
var stream: bool:
	get:
		return config.stream if config else true

## 当前正在进行的请求列表。
var _active_requests: Array[LLMRequest] = []

## 按优先级降序排列的等待队列。
var _pending_queue: Array[LLMRequest] = []

## 请求完成时触发。[param req] 为完成的请求对象。
## 删除条件：当请求完成通知机制变更时。
signal request_completed(req: LLMRequest)

## 请求出错时触发。[param req] 为出错的请求对象，[param msg] 为错误信息。
## 删除条件：当错误通知机制变更时。
signal request_error(req: LLMRequest, msg: String)

## 配置加载完成标志，为 true 时表示 providers 已注册、可安全使用。
var config_loaded: bool = false


## 粗略估算 OpenAI 格式消息数组的 token 数，用于请求前硬限制校验。
## 删除条件：当项目接入真实 tokenizer 或统一 token 预算服务时。
static func estimate_messages_tokens(messages: Array) -> int:
	var estimated_tokens: int = 0
	for msg: Dictionary in messages:
		var content_len: int = str(msg.get("content", "")).length()
		estimated_tokens += int(content_len * 1.5) + 4
	return estimated_tokens


## 节点就绪回调：从配置文件加载 Provider 注册信息与全局设置。
## 加载成功后标记 [member config_loaded] 为 true。
## 删除条件：当 LLMConnect 不再作为 autoload 节点或配置加载方式变更时。
func _ready() -> void:
	# 加载运行时配置 Resource
	config = load("res://resources/LLM/default_llm_config.tres") as LLMConnectConfigResource
	if config == null:
		config = LLMConnectConfigResource.new()
		push_warning("[LLMConnect] 未找到配置 Resource，使用默认值")

	var ok: bool = providers.load_from_config(func(concurrent_limit: int) -> void:
		self.max_concurrent = concurrent_limit
	)
	if ok:
		config_loaded = true
		if log_level >= LogLevel.VERBOSE:
			print("[LLMConnect] 配置加载成功，max_concurrent: %d" % max_concurrent)
	else:
		push_error("[LLMConnect] 配置加载失败，LLM 功能不可用")


# ============================================================
#  请求管理
# ============================================================

## 每帧驱动所有活跃请求的状态机。
## [param _delta] 帧间隔时间（未使用）。
## 删除条件：当请求驱动方式从帧轮询改为异步回调时。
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
## [param tool_choice_override] 指定工具选择策略，可为 auto/required/none 或具体 function name。
## [param complete_after_tool_calls] 为 true 时工具执行后直接完成，不再重入请求。
## [param response_format_mode] text/json_object/json_schema，默认 text。
## [param json_schema] json_schema 模式下透传的 schema payload。
## 返回可用于取消/查询的请求对象；Provider 或模型未找到时返回 [null]。
## 删除条件：当对话请求接口被重构或替换为更高级的抽象层时。
func start_chat(
	messages: Array,
	on_chunk: Callable,
	on_complete: Callable,
	on_error: Callable,
	priority: int = 0,
	tools: Array[LLMTool] = [],
	provider_name: String = "",
	model_name: String = "",
	tool_choice_override: Variant = null,
	complete_after_tool_calls: bool = false,
	response_format_mode: String = "text",
	json_schema: Dictionary = {},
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
	var estimated_tokens: int = estimate_messages_tokens(messages)
	if estimated_tokens > mconfig.max_context:
		on_error.call("上下文超出模型硬限制 (%d > %d)，请压缩历史" % [estimated_tokens, mconfig.max_context])
		return null

	var req: LLMRequest = LLMRequest.new()
	req._init_request(
		self,
		messages,
		tools,
		stream,
		on_chunk,
		on_complete,
		on_error,
		priority,
		provider,
		mname,
		tool_choice_override,
		complete_after_tool_calls,
		response_format_mode,
		json_schema
	)

	if _active_requests.size() < max_concurrent:
		_active_requests.append(req)
		req.start()
	else:
		_enqueue(req)
	return req


## 驱动所有活跃请求前进一步。
## 完成的请求会被移出活跃列表，并尝试出队下一个等待请求。
## 删除条件：当请求驱动方式从帧轮询改为异步回调时。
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
## 删除条件：当请求生命周期管理方式变更时。
func cancel_all() -> void:
	for req: LLMRequest in _active_requests:
		req.cancel()
	_active_requests.clear()
	for req: LLMRequest in _pending_queue:
		req.cancel()
	_pending_queue.clear()


## 返回当前活跃请求数量。
## 删除条件：当并发监控不再需要或由外部调试工具替代时。
func get_active_count() -> int:
	return _active_requests.size()


## 返回当前排队请求数量。
## 删除条件：当队列监控不再需要或由外部调试工具替代时。
func get_pending_count() -> int:
	return _pending_queue.size()


## 按优先级降序插入等待队列。
## [param req] 待入队的请求对象。
## 删除条件：当优先队列实现被替换为其他数据结构时。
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
## 仅在活跃数未达上限且有排队请求时执行。
## 删除条件：当优先队列实现被替换为其他数据结构时。
func _dequeue_next() -> void:
	if _pending_queue.is_empty():
		return
	if _active_requests.size() >= max_concurrent:
		return
	var req: LLMRequest = _pending_queue.pop_front()
	_active_requests.append(req)
	req.start()


## 请求完成后从活跃列表移除并尝试出队。
## [param req] 已完成的请求对象。
## 删除条件：当请求完成通知机制变更时。
func _on_request_finished(req: LLMRequest) -> void:
	_active_requests.erase(req)
	_dequeue_next()
