class_name StreamSessionStats
extends RefCounted

## 本场直播账本。
## 只记录已经通过 AudienceDirector 校验的收入、关注和热度变化。
## 删除条件：当直播会话统计被合并到其他数据结构或会话系统重构时。

var stream_id: String = ""
var elapsed_seconds: float = 0.0
var online_viewers: int = 0
var heat: float = 0.0
var followers_gained: int = 0
var revenue: int = 0
var total_gifts: int = 0
var total_sc: int = 0
var average_satisfaction: float = 0.0
var average_activity: float = 0.0


## 应用关注增量，负数会被忽略。
## [param delta] 关注增量，负数会被忽略。
## 删除条件：当关注统计逻辑迁移到其他模块或会话系统重构时。
func apply_follow_delta(delta: int) -> void:
	followers_gained += maxi(delta, 0)


## 记录一次合法礼物消费。
## [param _gift_id] 礼物 ID，预留用于未来按礼物类型统计。
## [param price] 礼物价格（虚拟币）。
## 删除条件：当礼物统计逻辑迁移到独立模块或会话系统重构时。
func apply_gift(_gift_id: String, price: int) -> void:
	revenue += maxi(price, 0)
	total_gifts += 1


## 记录一次合法 SC 消费。
## [param amount] Super Chat 金额（虚拟币）。
## 删除条件：当 SC 统计逻辑迁移到独立模块或会话系统重构时。
func apply_sc(amount: int) -> void:
	revenue += maxi(amount, 0)
	total_sc += 1


## 应用热度变化，热度最低为 0。
## [param delta] 热度变化量，可正可负。
## 删除条件：当热度管理逻辑迁移到独立模块或会话系统重构时。
func apply_heat_delta(delta: float) -> void:
	heat = maxf(0.0, heat + delta)


## 生成只读语义快照。
## 返回包含当前所有统计字段的 StreamStatsSnapshot 实例。
## 删除条件：当快照机制被移除或替换为其他序列化方案时。
func to_snapshot() -> StreamStatsSnapshot:
	var snapshot := StreamStatsSnapshot.new()
	snapshot.stream_id = stream_id
	snapshot.elapsed_seconds = elapsed_seconds
	snapshot.online_viewers = online_viewers
	snapshot.heat = heat
	snapshot.followers_gained = followers_gained
	snapshot.revenue = revenue
	snapshot.total_gifts = total_gifts
	snapshot.total_sc = total_sc
	snapshot.average_satisfaction = average_satisfaction
	snapshot.average_activity = average_activity
	return snapshot
