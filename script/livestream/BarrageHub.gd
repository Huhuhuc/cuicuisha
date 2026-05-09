class_name BarrageHub
extends Node

## 弹幕域汇聚节点。
## 负责连接所有子级弹幕生产者，并向直播间转发统一弹幕事件。

## 子级弹幕生产者生成消息时触发。
## [param user] 发言者名称。
## [param text] 弹幕文本。
## [param metadata] 弹幕元数据，至少包含 type。
signal barrage_received(user: String, text: String, metadata: Dictionary)


func _ready() -> void:
	_connect_child_sources()


## 启动所有具备 start() 方法的子级弹幕生产者。
func start() -> void:
	for child: Node in get_children():
		if child.has_method("start"):
			child.start()


## 停止所有具备 stop() 方法的子级弹幕生产者。
func stop() -> void:
	for child: Node in get_children():
		if child.has_method("stop"):
			child.stop()


## 将主播回复广播给具备 receive_anchor_reply() 方法的子级。
## [param full_text] 主播完整回复文本。
func notify_anchor_reply(full_text: String) -> void:
	for child: Node in get_children():
		if child.has_method("receive_anchor_reply"):
			child.receive_anchor_reply(full_text)


func _connect_child_sources() -> void:
	for child: Node in get_children():
		if child.has_signal("barrage_received"):
			child.barrage_received.connect(_on_child_barrage_received)


func _on_child_barrage_received(user: String, text: String, metadata: Dictionary) -> void:
	barrage_received.emit(user, text, metadata)
