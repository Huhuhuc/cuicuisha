class_name AudienceEventHub
extends Node

## 直播间内部观众事件入口。
## 不负责真实直播源接入；第一版只有 AudienceDirector 作为子源。
## 删除条件：当观众事件聚合改为事件总线或全局信号中心时。

## 观众事件接收信号，由子源事件转发时发射。
## [param user] 观众昵称
## [param text] 事件文本内容
## [param metadata] 事件元数据
## 删除条件：当事件转发改为事件总线或消息队列时。
signal audience_event_received(user: String, text: String, metadata: Dictionary)


## 初始化时连接所有子源的事件信号。
## 删除条件：当子源连接改为在场景编辑器中静态配置时。
func _ready() -> void:
	_connect_child_sources()


## 供外部（如 LiveStream）直接发布观众事件的公共接口。
## 优先交给 AudienceDirector.handle_external_event 统一编排；没有调度器接手时才直接发射。
## [param user] 观众昵称
## [param text] 事件文本内容
## [param metadata] 事件元数据
## 删除条件：当外部事件发布改为统一的 EventBus 时。
func publish_event(user: String, text: String, metadata: Dictionary) -> void:
	var event := _build_external_event(user, text, metadata)
	for child: Node in get_children():
		if child.has_method("handle_external_event") and bool(child.call("handle_external_event", event)):
			return
	audience_event_received.emit(user, text, metadata)


## 通知所有子节点（拥有 receive_anchor_reply 方法）主播回复已完成。
## [param full_text] 主播回复的完整文本
## 删除条件：当主播回复通知改为由独立信号或事件总线分发时。
func notify_anchor_reply(full_text: String) -> void:
	for child: Node in get_children():
		if child.has_method("receive_anchor_reply"):
			child.receive_anchor_reply(full_text)


## 遍历子节点，将拥有 audience_event_ready 信号的节点连接到内部转发回调。
## 删除条件：当子源连接改为在场景编辑器中静态配置时。
func _connect_child_sources() -> void:
	for child: Node in get_children():
		if child.has_signal("audience_event_ready"):
			if not child.audience_event_ready.is_connected(_on_child_audience_event_ready):
				child.audience_event_ready.connect(_on_child_audience_event_ready)


## 子源 audience_event_ready 信号的统一回调，转发为 audience_event_received。
## [param user] 观众昵称
## [param text] 事件文本内容
## [param metadata] 事件元数据
## 删除条件：当子源事件转发改为事件总线统一处理时。
func _on_child_audience_event_ready(user: String, text: String, metadata: Dictionary) -> void:
	audience_event_received.emit(user, text, metadata)


## 将 UI 或外部源传入的三元组转换为 AudienceEvent，供 AudienceDirector 识别目标粉丝、群体或玩家输入。
func _build_external_event(user: String, text: String, metadata: Dictionary) -> AudienceEvent:
	var event := AudienceEvent.new()
	var event_type := str(metadata.get("type", "external"))
	event.event_type = event_type
	event.source = "player" if event_type == "player" else "external"
	event.content_text = text
	event.timestamp = Time.get_ticks_msec() / 1000.0
	event.target_group = str(metadata.get("group_id", metadata.get("audience_group", "")))
	event.metadata = metadata.duplicate(true)
	event.metadata["user"] = user
	return event
