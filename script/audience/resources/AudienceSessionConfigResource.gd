## 直播会话配置资源，定义初始会话状态、触发窗口和主播触发策略。
## 由 AudienceDirector 在直播开始时加载，用于初始化会话统计和触发判定参数。
## 删除条件：当会话配置被合并到其他资源或会话系统重构时。
class_name AudienceSessionConfigResource
extends Resource

@export_group("Initial Session")
## 本场直播的唯一标识，用于关联会话统计。
@export var stream_id: String = "local_session"
## 初始在线观众人数，范围 >= 0。
@export var online_viewers: int = 120
## 初始直播间热度值，范围 >= 0.0。
@export var heat: float = 30.0
## 初始平均满意度，范围 0.0-1.0。
@export_range(0.0, 1.0, 0.01) var average_satisfaction: float = 0.0
## 初始平均活跃度，范围 0.0-1.0。
@export_range(0.0, 1.0, 0.01) var average_activity: float = 0.0

@export_group("Trigger Windows")
## 群体 LLM 触发的最小间隔时间（秒）。
@export var group_llm_window_seconds: float = 30.0
## 排名观众 LLM 触发的最小间隔时间（秒）。
@export var ranked_viewer_llm_window_seconds: float = 30.0
## 主播回复群体事件所需的最低触发分数，范围 0.0-1.0。
@export_range(0.0, 1.0, 0.01) var anchor_reply_group_trigger_score: float = 0.65
## 主播回复排名观众事件所需的最低事件强度，范围 0.0-1.0。
@export_range(0.0, 1.0, 0.01) var anchor_reply_ranked_event_intensity: float = 0.65

@export_group("Anchor Trigger Policy")
## 排名观众消息是否触发主播回复。
@export var ranked_message_triggers_anchor: bool = true
## Super Chat 是否触发主播回复。
@export var sc_triggers_anchor: bool = true
## 礼物是否触发主播回复。
@export var gift_triggers_anchor: bool = true
## 关注事件是否触发主播回复。
@export var follow_triggers_anchor: bool = true
## 默认主播消息优先级，范围 0-100。
@export_range(0, 100, 1) var default_anchor_priority: int = 10
## Super Chat 触发主播回复时的优先级，范围 0-100。
@export_range(0, 100, 1) var sc_anchor_priority: int = 20
## 礼物触发主播回复时的优先级，范围 0-100。
@export_range(0, 100, 1) var gift_anchor_priority: int = 12
## 关注触发主播回复时的优先级，范围 0-100。
@export_range(0, 100, 1) var follow_anchor_priority: int = 12


## 根据配置中的初始会话参数创建 StreamSessionStats 实例。
## 返回初始化后的会话统计对象。
## 删除条件：当会话初始化逻辑迁移到 AudienceDirector 或会话系统重构时。
func create_session_stats() -> StreamSessionStats:
	var stats := StreamSessionStats.new()
	stats.stream_id = stream_id
	stats.online_viewers = online_viewers
	stats.heat = heat
	stats.average_satisfaction = average_satisfaction
	stats.average_activity = average_activity
	return stats
