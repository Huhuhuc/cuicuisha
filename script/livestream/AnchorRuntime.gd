class_name AnchorRuntime
extends Node

## 主播运行时调度器。
## 持续自驱循环输出直播内容，弹幕作为上下文注入，礼物/SC 走独立谢礼物请求。
## 删除条件：当主播调度架构重构为独立的状态机或事件总线时。

signal subtitle_requested(text: String)
signal subtitle_error(msg: String)
signal anchor_reply_completed(full_text: String)

@export var anchor_character_path: NodePath
@export var audience_events_path: NodePath
@export var max_consecutive_errors: int = 3
@export var error_retry_delay_seconds: float = 5.0

var anchor_character: Node
var audience_events: AudienceEventHub

var _anchor_busy: bool = false

## 弹幕缓冲区，累积普通弹幕和榜上观众消息。
## 每轮自驱循环开始时快照，回应轮结束后清空快照中的消息。
## FIFO 上限 50 条，超出时丢弃最老的消息。
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
var _audience_buffer: Array[Dictionary] = []
var _audience_buffer_weight: float = 0.0

## 弹幕缓冲区最大容量。
const MAX_AUDIENCE_BUFFER_SIZE: int = 50
const DEFAULT_AUDIENCE_BUFFER_WEIGHT_THRESHOLD: float = 5.0

## 礼物/SC/关注队列，触发独立谢礼物 LLM 请求。
## 在自驱批次之间串行处理。
## 删除条件：当谢礼物逻辑改为独立节点时。
var _gift_sc_queue: Array[Dictionary] = []

## 连续谢礼物的计数器，防止自驱循环饿死。
## 达到 MAX_CONSECUTIVE_GIFT_SC 后强制恢复自驱。
## 删除条件：当谢礼物调度改为独立模块时。
var _consecutive_gift_sc_count: int = 0

## 连续谢礼物的最大次数，超过后强制恢复自驱。
const MAX_CONSECUTIVE_GIFT_SC: int = 3

## 本轮循环的弹幕快照。
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
var _buffer_snapshot: Array[Dictionary] = []

## 本轮是否为回应轮（要求主播回应弹幕）。
## 删除条件：当回应判定逻辑移入独立模块时。
var _is_response_round: bool = false

## 会话配置引用。
## 删除条件：当 AnchorRuntime 直接持有 session_config 引用时。
var _session_config: AudienceSessionConfigResource

## 系统级直接消息队列，保留 enqueue_anchor_message 的排队语义。
## 删除条件：当系统级消息统一转为事件总线事件时。
var _system_message_queue: Array[Dictionary] = []

## 当前主播轮次类型：self_driven / audience_response / gift_sc_response / system_direct。
## 删除条件：当调度器改为显式状态机时。
var _current_turn_mode: String = ""

## 当前轮次绑定的观众上下文，仅能提取 fan_id / audience_group 时才可用于回流。
## 删除条件：当主播回复回流改为显式事件对象时。
var _current_turn_context: Dictionary = {}

## 连续请求错误次数，用于退避和暂停自驱。
## 删除条件：当错误恢复迁移到统一重试服务时。
var _consecutive_error_count: int = 0


func _ready() -> void:
	_resolve_nodes()
	_connect_anchor_character_signals()
	_init_session_config()
	call_deferred("_kickstart_self_driven")


## 解析场景中的节点引用。
## 删除条件：当节点引用改为依赖注入时。
func _resolve_nodes() -> void:
	if not anchor_character_path.is_empty():
		anchor_character = get_node_or_null(anchor_character_path)
	if not audience_events_path.is_empty():
		audience_events = get_node_or_null(audience_events_path) as AudienceEventHub


## 连接主播角色的 presentation_completed 和 response_error 信号。
## 删除条件：当信号连接移至场景编辑器静态配置时。
func _connect_anchor_character_signals() -> void:
	if anchor_character == null:
		push_warning("AnchorRuntime 缺少主播角色逻辑节点")
		return
	if anchor_character.has_signal("presentation_completed") and not anchor_character.presentation_completed.is_connected(_on_anchor_presentation_completed):
		anchor_character.presentation_completed.connect(_on_anchor_presentation_completed)
	if anchor_character.has_signal("response_error") and not anchor_character.response_error.is_connected(_on_anchor_response_error):
		anchor_character.response_error.connect(_on_anchor_response_error)


## 从 AudienceDirector 加载会话配置。
## 删除条件：当 AnchorRuntime 直接持有 session_config 引用时。
func _init_session_config() -> void:
	if audience_events == null:
		return
	var director = audience_events.get_node_or_null("观众调度器")
	if director != null and director.session_config != null:
		_session_config = director.session_config


## 将一条需要主播回复的系统级消息加入队列。
## 不经过普通弹幕阈值；忙碌时排队，空闲时优先于自驱轮发送。
## [param user] 发送者名称。
## [param text] 消息文本。
## [param priority] 请求优先级（保留接口兼容，用于系统队列排序）。
## 删除条件：当系统级消息改为事件注入到弹幕缓冲区时。
func enqueue_anchor_message(user: String, text: String, priority: int) -> void:
	_system_message_queue.append({
		"user": user,
		"text": text,
		"priority": priority,
	})
	_system_message_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.priority) > int(b.priority)
	)
	_try_send_system_message()


## 尝试发送系统级直接消息。系统消息优先于礼物队列和自驱轮。
## 删除条件：当系统级消息改为事件注入到弹幕缓冲区时。
func _try_send_system_message() -> bool:
	if _anchor_busy or _system_message_queue.is_empty():
		return false
	if anchor_character == null:
		push_warning("AnchorRuntime 无法提交主播消息：缺少主播角色逻辑节点")
		return false
	var item: Dictionary = _system_message_queue.pop_front()
	var content := "%s: %s" % [str(item.user), str(item.text)]
	_anchor_busy = true
	_current_turn_mode = "system_direct"
	_current_turn_context = item.duplicate(true)
	subtitle_requested.emit("响应中....")
	if anchor_character.has_method("submit_chat_message"):
		anchor_character.submit_chat_message(content, int(item.priority))
	elif anchor_character.has_method("send_message"):
		anchor_character.send_message(content, int(item.priority))
	else:
		_on_anchor_response_error("主播角色缺少可用的消息提交接口")
	return true


## 将观众事件分流：礼物/SC/关注入礼物队列，其余入弹幕缓冲区。
## 弹幕缓冲区 FIFO 上限 50 条，超出时丢弃最老的消息。
## [param user] 观众昵称。
## [param text] 消息文本。
## [param metadata] 事件元数据（类型等）。
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
func buffer_audience_event(user: String, text: String, metadata: Dictionary) -> void:
	var event_type := str(metadata.get("type", ""))
	match event_type:
		"sc", "gift", "follow":
			_gift_sc_queue.append({
				"user": user,
				"text": text,
				"metadata": metadata.duplicate(true),
			})
		_:
			if _audience_buffer.size() >= MAX_AUDIENCE_BUFFER_SIZE:
				var removed: Dictionary = _audience_buffer.pop_front()
				_audience_buffer_weight = maxf(_audience_buffer_weight - float(removed.get("weight", 1.0)), 0.0)
			var weight := _calculate_audience_event_weight(metadata)
			_audience_buffer.append({
				"user": user,
				"text": text,
				"metadata": metadata.duplicate(true),
				"weight": weight,
			})
			_audience_buffer_weight += weight


## 启动初始自驱消息。
## 删除条件：当启动时机改为由外部事件触发时。
func _kickstart_self_driven() -> void:
	if anchor_character == null:
		return
	if _try_send_system_message():
		return
	_send_self_driven_cycle()


## 表现完成回调：处理系统消息、礼物/SC 队列（有门限），然后启动下一轮自驱。
## [param full_text] 主播完整回复文本。
## 删除条件：当自驱循环改为外部调度时。
func _on_anchor_presentation_completed(full_text: String) -> void:
	_anchor_busy = false
	_consecutive_error_count = 0
	anchor_reply_completed.emit(full_text)
	if audience_events != null and _prepare_anchor_reply_context():
		audience_events.notify_anchor_reply(full_text)
	_flush_snapshot_from_buffer()
	_is_response_round = false
	_current_turn_mode = ""
	_current_turn_context.clear()
	if _try_send_system_message():
		return
	if not _gift_sc_queue.is_empty() and _consecutive_gift_sc_count < MAX_CONSECUTIVE_GIFT_SC:
		_consecutive_gift_sc_count += 1
		_send_gift_sc_response()
	else:
		_consecutive_gift_sc_count = 0
		_send_self_driven_cycle()


## SIMPLE 日志模式下输出主播完整文字稿。
## [param full_text] 主播完整发言。
## 删除条件：当日志系统迁移到统一结构化 logger 时。
func _log_anchor_transcript(full_text: String) -> void:
	if LLM.log_level < LLM.LogLevel.SIMPLE:
		return
	var line := _format_anchor_transcript_line(full_text)
	if line != "":
		print(line)


## 将主播完整发言格式化为文字稿行。
## 返回格式为 [code]主播: 内容[/code]，多行内容会逐行补齐主播前缀。
## [param full_text] 主播完整发言。
## 删除条件：当日志系统迁移到统一结构化 logger 时。
func _format_anchor_transcript_line(full_text: String) -> String:
	var result: Array[String] = []
	for raw_line: String in full_text.split("\n"):
		var line := raw_line.strip_edges()
		if line != "":
			result.append("主播: %s" % line)
	return "\n".join(result)


## 准备主播回复回流上下文，防止 AudienceDirector 使用旧 active_anchor_context。
## 返回 true 表示可以安全调用 notify_anchor_reply。
## 删除条件：当主播回复回流改为显式事件对象时。
func _prepare_anchor_reply_context() -> bool:
	if _current_turn_mode == "self_driven" or _current_turn_context.is_empty():
		return false
	var context := _extract_anchor_context(_current_turn_context)
	if context.is_empty():
		return false
	var director = audience_events.get_node_or_null("观众调度器") if audience_events != null else null
	if director != null:
		director.active_anchor_context = context
	return true


## 从当前轮次上下文中提取 AudienceDirector 可识别的观众上下文。
## 删除条件：当主播回复回流改为显式事件对象时。
func _extract_anchor_context(context: Dictionary) -> Dictionary:
	var metadata: Dictionary = context.get("metadata", {})
	if metadata.has("fan_id") or metadata.has("audience_group"):
		return _normalize_anchor_context(metadata)
	var events: Array = context.get("events", [])
	for item: Dictionary in events:
		var event_metadata: Dictionary = item.get("metadata", {})
		if event_metadata.has("fan_id") or event_metadata.has("audience_group"):
			return _normalize_anchor_context(event_metadata)
	return {}


## 标准化观众回流上下文字段，空上下文返回空字典。
## 删除条件：当主播回复回流改为显式事件对象时。
func _normalize_anchor_context(metadata: Dictionary) -> Dictionary:
	var fan_id := str(metadata.get("fan_id", ""))
	var audience_group := str(metadata.get("audience_group", ""))
	if fan_id == "" and audience_group == "":
		return {}
	return {
		"fan_id": fan_id,
		"audience_group": audience_group,
	}


## 构建并发送一轮自驱消息。
## 删除条件：当自驱循环改为外部调度时。
func _send_self_driven_cycle() -> void:
	if _anchor_busy:
		return
	if anchor_character == null:
		return
	_buffer_snapshot = _audience_buffer.duplicate(true)
	_is_response_round = _should_require_response(_buffer_snapshot)
	var content := _build_self_driven_message(_buffer_snapshot, _is_response_round)
	_anchor_busy = true
	_current_turn_mode = "audience_response" if _is_response_round else "self_driven"
	_current_turn_context = {"events": _buffer_snapshot.duplicate(true)} if _is_response_round else {}
	subtitle_requested.emit("响应中....")
	if anchor_character.has_method("submit_chat_message"):
		anchor_character.submit_chat_message(content)
	elif anchor_character.has_method("send_message"):
		anchor_character.send_message(content)
	else:
		_on_anchor_response_error("主播角色缺少可用的消息提交接口")


## 发送谢礼物/SC 独立请求。使用专用短 prompt。
## 删除条件：当谢礼物逻辑改为独立节点时。
func _send_gift_sc_response() -> void:
	if _gift_sc_queue.is_empty() or _anchor_busy:
		return
	if anchor_character == null:
		return
	var event: Dictionary = _gift_sc_queue.pop_front()
	_anchor_busy = true
	_current_turn_mode = "gift_sc_response"
	_current_turn_context = event.duplicate(true)
	subtitle_requested.emit("响应中....")
	if anchor_character.has_method("submit_gift_sc_response"):
		anchor_character.submit_gift_sc_response(event)
	else:
		_anchor_busy = false
		_current_turn_mode = ""
		_current_turn_context.clear()
		_send_self_driven_cycle()


## 根据弹幕快照和回应标记构建自驱 user message。
## [param snapshot] 本轮弹幕快照。
## [param require_response] 是否强制回应。
## 返回完整的 user message 字符串。
## 删除条件：当 prompt 构建迁移到独立 PromptBuilder 时。
func _build_self_driven_message(snapshot: Array[Dictionary], require_response: bool) -> String:
	if snapshot.is_empty():
		return "[系统：没有新的弹幕，继续你的直播内容]"
	var msg := "[系统：继续你的直播内容\n\n最近的观众消息："
	var used_chars := msg.length()
	var max_buffer_prompt_chars := 1200
	for event: Dictionary in snapshot:
		var line := "- %s: %s" % [str(event.user), str(event.text)]
		if used_chars + line.length() > max_buffer_prompt_chars:
			break
		msg += "\n" + line
		used_chars += line.length()
	if require_response:
		msg += "\n\n请回应上述观众消息，同时继续你的直播内容。"
	else:
		msg += "\n\n你可以自然地回应其中感兴趣的消息，也可以继续自己的话题。"
	return msg


## 判断本轮是否需要强制回应弹幕。
## [param snapshot] 本轮弹幕快照。
## 返回是否需要强制回应。
## 删除条件：当回应判定逻辑移入独立模块时。
func _should_require_response(snapshot: Array[Dictionary]) -> bool:
	if snapshot.is_empty():
		return false
	var weighted_threshold := DEFAULT_AUDIENCE_BUFFER_WEIGHT_THRESHOLD
	if _session_config != null:
		weighted_threshold = _session_config.audience_buffer_weight_threshold
	var snapshot_weight := 0.0
	for event: Dictionary in snapshot:
		snapshot_weight += float(event.get("weight", 1.0))
	return snapshot_weight >= weighted_threshold


## 将本轮快照中的消息从缓冲区移除。
## 删除条件：当弹幕缓冲改为独立 Buffer 类时。
func _flush_snapshot_from_buffer() -> void:
	for snapshot_event: Dictionary in _buffer_snapshot:
		var idx := _audience_buffer.find(snapshot_event)
		if idx >= 0:
			_audience_buffer_weight = maxf(_audience_buffer_weight - float(snapshot_event.get("weight", 1.0)), 0.0)
			_audience_buffer.remove_at(idx)
	_buffer_snapshot.clear()


func _calculate_audience_event_weight(metadata: Dictionary) -> float:
	var event_type := str(metadata.get("type", "normal"))
	if event_type == "normal" or bool(metadata.get("atmosphere", false)):
		return 0.0
	match event_type:
		"fan_profile_intent":
			var action_type := str(metadata.get("action_type", "message"))
			if bool(metadata.get("is_core_fan", false)):
				return 3.0 if action_type == "sc" or action_type == "gift" else 2.0
			return 1.0
		"player":
			return 3.0
		_:
			return 1.0


## 主播请求错误回调：恢复忙碌状态，并带退避地恢复调度。
## [param msg] 错误信息。
## 删除条件：当错误处理改为统一重试机制时。
func _on_anchor_response_error(msg: String) -> void:
	_anchor_busy = false
	_is_response_round = false
	_current_turn_mode = ""
	_current_turn_context.clear()
	_consecutive_error_count += 1
	subtitle_error.emit(msg)
	if _consecutive_error_count >= max_consecutive_errors:
		push_warning("AnchorRuntime: 连续错误达到阈值，暂停自驱循环：%s" % msg)
		return
	_schedule_retry_after_error()


## 错误后退避恢复，避免 API 配置错误时无限快速重试。
## 删除条件：当错误处理改为统一重试机制时。
func _schedule_retry_after_error() -> void:
	var tree := get_tree()
	if tree == null:
		return
	await tree.create_timer(error_retry_delay_seconds).timeout
	if _anchor_busy:
		return
	if _try_send_system_message():
		return
	if not _gift_sc_queue.is_empty():
		_send_gift_sc_response()
	else:
		_send_self_driven_cycle()
