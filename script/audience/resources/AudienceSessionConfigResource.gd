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
## 无量纲热度值，通常范围 [code]0-100[/code]，默认 [code]30.0[/code] 为中等热度。
@export var heat: float = 30.0
## 初始平均满意度，范围 0.0-1.0。
## 影响群体情绪标签生成和触发评分。
@export_range(0.0, 1.0, 0.01) var average_satisfaction: float = 0.0
## 初始平均活跃度，范围 0.0-1.0。
## 影响群体互动状态判定和触发评分。
@export_range(0.0, 1.0, 0.01) var average_activity: float = 0.0

@export_group("Trigger Windows")
## 群体 LLM 触发的最小间隔时间（秒）。
## 速率限制，防止同一群体频繁调用 LLM；设为 [code]0[/code] 取消间隔（可能导致频繁调用）。
@export var group_llm_window_seconds: float = 30.
## FanProfile LLM 触发的最小间隔时间（秒）。
@export var fan_profile_llm_window_seconds: float = 30.0
## 主播回复群体事件所需的最低触发分数，范围 0.0-1.0。
## 触发分数由 AudienceGroupProfileResource.calculate_trigger_score 生成，[code]0.65[/code] 偏保守（仅高分事件触发主播回复）。
@export_range(0.0, 1.0, 0.01) var anchor_reply_group_trigger_score: float = 0.65
## 主播回复 FanProfile 事件所需的最低事件强度，范围 0.0-1.0。
@export_range(0.0, 1.0, 0.01) var anchor_reply_fan_event_intensity: float = 0.65

@export_group("Anchor Trigger Policy")
## FanProfile 普通消息是否触发主播回复。
@export var fan_message_triggers_anchor: bool = true
## Super Chat 是否触发主播回复。
@export var sc_triggers_anchor: bool = true
## 礼物是否触发主播回复。
@export var gift_triggers_anchor: bool = true
## 关注事件是否触发主播回复。
@export var follow_triggers_anchor: bool = true
## 默认主播消息优先级，范围 0-100。
## AnchorRuntime 按优先级降序处理，玩家消息固定 [code]30[/code]，数值越大越先处理。
@export_range(0, 100, 1) var default_anchor_priority: int = 10
## Super Chat 触发主播回复时的优先级，范围 0-100。
## 默认 [code]20[/code]，仅次于玩家消息，确保付费内容优先被主播回应。
@export_range(0, 100, 1) var sc_anchor_priority: int = 20
## 礼物触发主播回复时的优先级，范围 0-100。
## 默认 [code]12[/code]，高于普通消息但低于 SC。
@export_range(0, 100, 1) var gift_anchor_priority: int = 12
## 关注触发主播回复时的优先级，范围 0-100。
## 默认 [code]12[/code]，与礼物同级。
@export_range(0, 100, 1) var follow_anchor_priority: int = 12

## 触发强制回应的观众缓冲权重阈值。普通弹幕权重低，核心粉和 SC 权重高。
@export_range(1.0, 30.0, 0.5) var audience_buffer_weight_threshold: float = 5.0

@export_group("FanProfile Scheduling")
## 单场 LLM 调用预算配置。限制 Group、FanProfile 和动态生成在单 tick 内的调用数量。
@export var llm_budget: LLMBudgetConfig = LLMBudgetConfig.new()
## 直播生命周期配置。控制预热、运行、收尾阶段的粉丝进退场和归档。
@export var lifecycle: StreamLifecycleConfig = StreamLifecycleConfig.new()
## 每个窗口 FanProfile 行动触发的基础次数。
@export_range(0, 20, 1) var base_fan_actions: int = 1
## 在线观众换算单位。在线人数每达到该单位，会增加 fan_actions_per_unit 次触发。
@export_range(1, 10000, 1) var fan_actions_viewer_unit: int = 100
## 每个在线观众换算单位增加的 FanProfile 行动触发次数。
@export_range(0.0, 10.0, 0.1) var fan_actions_per_unit: float = 1.0
## 热度奖励的最大额外触发次数。
@export_range(0, 20, 1) var heat_bonus_max: int = 2
## 活跃度奖励的最大额外触发次数。
@export_range(0, 20, 1) var activity_bonus_max: int = 2
## 单窗口最多触发的 FanProfile 行动次数。
@export_range(1, 20, 1) var max_fan_actions_per_window: int = 8
## 单窗口最多允许的付费行动次数。
@export_range(0, 5, 1) var max_paid_actions_per_window: int = 2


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


## 根据在线人数、热度和活跃度计算本窗口 FanProfile 行动触发数。
func calculate_fan_profile_trigger_count(online_viewers_count: int, heat_score: float, activity_score: float) -> int:
	var viewer_units := float(maxi(online_viewers_count, 0)) / float(maxi(fan_actions_viewer_unit, 1))
	var count := base_fan_actions
	count += int(floor(viewer_units * fan_actions_per_unit))
	count += int(round(clampf(heat_score, 0.0, 1.0) * heat_bonus_max))
	count += int(round(clampf(activity_score, 0.0, 1.0) * activity_bonus_max))
	return clampi(count, 0, max_fan_actions_per_window)
