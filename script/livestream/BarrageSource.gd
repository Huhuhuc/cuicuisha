class_name BarrageSource
extends Node

## 弹幕事件源基类。
## metadata.type 取值为 normal、sc、gift、player。
signal barrage_received(user: String, text: String, metadata: Dictionary)


## 启动事件源。
func start() -> void:
	pass


## 停止事件源。
func stop() -> void:
	pass
