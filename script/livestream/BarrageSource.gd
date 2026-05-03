class_name BarrageSource
extends Node

## 弹幕事件源基类。
## 所有弹幕来源（本地模拟、B站直播间等）继承此类并发射 barrage_received 信号。
##
## metadata 字典约定：
##   type: "normal" | "sc" | "gift" | "player" — 事件类型
##   priority: int — LLM 请求优先级（越大越优先）
##   amount: int — 仅 sc 类型，SC 金额
##   gift_id: String — 仅 gift 类型，礼物 ID

signal barrage_received(user: String, text: String, metadata: Dictionary)


## 启动事件源，开始接收弹幕。
func start() -> void:
	pass


## 停止事件源，停止接收弹幕。
func stop() -> void:
	pass
