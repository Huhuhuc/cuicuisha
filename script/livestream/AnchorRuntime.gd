class_name AnchorRuntime
extends Node

## 主播运行时调度器。
## 负责串行化主播 LLM 请求、转发字幕状态，并把主播回复回流给观众系统。

signal subtitle_requested(text: String)
signal subtitle_error(msg: String)
signal anchor_reply_completed(full_text: String)

@export var anchor_character_path: NodePath
@export var audience_events_path: NodePath

var anchor_character: Node
var audience_events: AudienceEventHub

var _anchor_busy: bool = false
var _message_queue: Array[Dictionary] = []


func _ready() -> void:
	_resolve_nodes()
	_connect_anchor_character_signals()


## 从直播间事件总线接收事件，并按元数据决定是否触发主播。
func handle_audience_event(user: String, text: String, metadata: Dictionary) -> void:
	var event_type := str(metadata.get("type", "normal"))
	if event_type == "player":
		enqueue_anchor_message(user, text, int(metadata.get("priority", 30)))
		return
	if bool(metadata.get("anchor_trigger", false)):
		enqueue_anchor_message(user, text, int(metadata.get("anchor_priority", metadata.get("priority", 10))))


## 将一条需要主播回复的事件放入优先级队列。
func enqueue_anchor_message(user: String, text: String, priority: int) -> void:
	_message_queue.append({
		"user": user,
		"text": text,
		"priority": priority,
	})
	_message_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.priority) > int(b.priority)
	)
	_try_send_next_anchor_message()


func _resolve_nodes() -> void:
	if not anchor_character_path.is_empty():
		anchor_character = get_node_or_null(anchor_character_path)
	if not audience_events_path.is_empty():
		audience_events = get_node_or_null(audience_events_path) as AudienceEventHub


func _connect_anchor_character_signals() -> void:
	if anchor_character == null:
		push_warning("AnchorRuntime 缺少主播角色逻辑节点")
		return
	if anchor_character.has_signal("presentation_completed") and not anchor_character.presentation_completed.is_connected(_on_anchor_presentation_completed):
		anchor_character.presentation_completed.connect(_on_anchor_presentation_completed)
	if anchor_character.has_signal("response_error") and not anchor_character.response_error.is_connected(_on_anchor_response_error):
		anchor_character.response_error.connect(_on_anchor_response_error)


func _try_send_next_anchor_message() -> void:
	if _anchor_busy or _message_queue.is_empty():
		return
	if anchor_character == null:
		push_warning("AnchorRuntime 无法提交主播消息：缺少主播角色逻辑节点")
		return
	var item: Dictionary = _message_queue.pop_front()
	_anchor_busy = true
	subtitle_requested.emit("响应中....")
	var content := "%s: %s" % [str(item.user), str(item.text)]
	if anchor_character.has_method("submit_chat_message"):
		anchor_character.submit_chat_message(content, int(item.priority))
	elif anchor_character.has_method("send_message"):
		anchor_character.send_message(content, int(item.priority))
	else:
		_on_anchor_response_error("主播角色缺少可用的消息提交接口")


func _on_anchor_presentation_completed(full_text: String) -> void:
	_anchor_busy = false
	anchor_reply_completed.emit(full_text)
	if audience_events != null:
		audience_events.notify_anchor_reply(full_text)
	_try_send_next_anchor_message()


func _on_anchor_response_error(msg: String) -> void:
	_anchor_busy = false
	subtitle_error.emit(msg)
	_try_send_next_anchor_message()
