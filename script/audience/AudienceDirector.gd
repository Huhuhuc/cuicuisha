class_name AudienceDirector
extends Node

## 观众经营系统调度入口。
## 只有本节点可以把观众结果发布为直播间观众事件，并记录主播回复上下文。
## 删除条件：当观众系统整体架构重构为事件总线模式，不再需要集中调度入口时。

## 观众事件就绪信号，由 publish_result 发射。
## [param user] 观众昵称
## [param text] 事件文本内容
## [param metadata] 事件元数据（类型、优先级、主播触发标记等）
## 删除条件：当观众事件发布机制改为事件总线或消息队列时。
signal audience_event_ready(user: String, text: String, metadata: Dictionary)

@export var audience_economy_enabled: bool = true
@export var auto_tick_enabled: bool = false
@export var initial_tick_delay_seconds: float = 2.0
@export var tick_interval_min_seconds: float = 5.0
@export var tick_interval_max_seconds: float = 8.0
@export var atmosphere_message_interval_seconds: float = 0.8
@export_range(0.0, 1.0, 0.01) var ranked_tick_probability: float = 1.0
@export var session_config: AudienceSessionConfigResource

var group_manager: AudienceGroupManager
var ranked_viewer_manager: RankedViewerManager
var active_anchor_context: Dictionary = {}
var session_stats: StreamSessionStats
var _tick_timer: Timer
var _atmosphere_timer: Timer
var _atmosphere_queue: Array[Dictionary] = []
var _last_group_tick: float = 0.0
var _last_ranked_tick: float = 0.0


## 初始化会话统计、加载群体与榜上观众数据，并连接管理器信号。
## 删除条件：当节点生命周期改为手动初始化或由场景实例化器统一管理时。
func _ready() -> void:
	session_stats = _create_session_stats()
	group_manager = get_node_or_null("观众群体管理器") as AudienceGroupManager
	ranked_viewer_manager = get_node_or_null("榜上观众管理器") as RankedViewerManager
	if group_manager != null and group_manager.groups.is_empty():
		group_manager.load_profiles()
	if ranked_viewer_manager != null and ranked_viewer_manager.viewers.is_empty():
		ranked_viewer_manager.load_profiles()
	_connect_manager_signals()
	if auto_tick_enabled:
		_start_tick_timer()
	set_process(false)


## 校验、构建元数据并发布一条观众事件结果，同时更新会话统计和主播上下文。
## [param event_result] 待发布的观众事件结果
## 删除条件：当事件发布流程被合并到事件总线或由 AudienceEventHub 统一接管时。
func publish_result(event_result: AudienceEventResult) -> void:
	if event_result == null:
		push_warning("[观众调度器] publish_result 收到 null")
		return
	var validated_result := _validate_result_for_publish(event_result)
	if validated_result == null:
		push_warning("[观众调度器] 校验未通过，结果已丢弃 | type=%s | viewer=%s" % [event_result.result_type, event_result.viewer_name])
		return
	if _queue_atmosphere_messages(validated_result):
		return
	var publish_metadata := _build_publish_metadata(validated_result)
	_apply_result_to_stats(validated_result)
	if bool(publish_metadata.get("anchor_trigger", false)):
		active_anchor_context = {
			"viewer_id": validated_result.viewer_id,
			"audience_group": validated_result.audience_group,
			"viewer_role": str(publish_metadata.get("viewer_role", "")),
		}
	audience_event_ready.emit(validated_result.viewer_name, validated_result.text, publish_metadata)


## 接收主播完整回复文本，生成 anchor_reply_completed 事件并分发给对应观众。
## [param full_text] 主播回复的完整文本
## 返回生成的 AudienceEvent 实例。
## 删除条件：当主播回复反馈机制改为由独立模块或信号链处理时。
func receive_anchor_reply(full_text: String) -> AudienceEvent:
	var event := AudienceEvent.new()
	event.event_type = "anchor_reply_completed"
	event.source = "anchor"
	event.content_text = full_text
	event.intensity_label = "normal"
	event.anchor_reply_quality_label = "normal"
	event.metadata = active_anchor_context.duplicate()
	_dispatch_anchor_reply_event(event)
	return event


## 向指定观众群体分发事件，先校验触发分数再提交给群体管理器。
## [param group_id] 目标群体标识
## [param event] 观众输入事件
## [param profile] 群体配置资源，包含触发阈值
## [param trigger_score] 本次事件的触发分数
## [param priority] 事件优先级，默认 -1 表示使用管理器默认值
## 删除条件：当群体事件分发改为由 AudienceGroupManager 自行订阅事件源时。
func dispatch_group_event(group_id: String, event: AudienceEvent, profile: AudienceGroupProfileResource, trigger_score: float, priority: int = -1) -> void:
	if group_manager == null or profile == null:
		return
	if not profile.should_trigger_llm(trigger_score):
		return
	var character := group_manager.get_group(group_id)
	if character == null:
		return
	event.livestream_context = _build_livestream_context()
	group_manager.submit_to_group(group_id, event, priority)


## 向指定榜上观众分发事件，先校验钱包触发条件再提交给榜上观众管理器。
## [param viewer_id] 观众唯一标识
## [param event] 观众输入事件
## [param event_intensity] 事件强度
## [param parasocial_affinity] 准社会亲密度
## [param affection] 好感度
## [param loyalty] 忠诚度
## [param now_seconds] 当前时间戳（秒）
## [param priority] 事件优先级，默认 -1 表示使用管理器默认值
## 删除条件：当榜上观众事件分发改为由 RankedViewerManager 自行订阅事件源时。
func dispatch_ranked_viewer_event(
	viewer_id: String,
	event: AudienceEvent,
	event_intensity: float,
	parasocial_affinity: float,
	affection: float,
	loyalty: float,
	now_seconds: float,
	priority: int = -1
) -> void:
	var viewer := _get_ranked_viewer(viewer_id)
	if viewer == null:
		return
	if not viewer.wallet.should_trigger_llm(event_intensity, parasocial_affinity, affection, loyalty, now_seconds):
		return
	event.livestream_context = _build_livestream_context()
	ranked_viewer_manager.submit_to_viewer(viewer_id, event, viewer.wallet.to_llm_budget_labels(), priority)


## 根据主播上下文构建直播间状态摘要。
## 返回简短的中文描述（1-2 句话），供群体和榜上观众感知。
## 删除条件：当直播间状态感知改为独立事件源时。
func _build_livestream_context() -> String:
	if active_anchor_context.is_empty():
		return "直播间安静，主播在待机中"
	var viewer_id := str(active_anchor_context.get("viewer_id", ""))
	if viewer_id != "":
		return "主播正在和%s互动中" % viewer_id
	return "主播正在直播中"


## 将已发布结果应用到会话统计（关注、礼物、SC）。
## [param result] 已发布的观众事件结果
## 删除条件：当会话统计改为由独立统计模块直接订阅 publish_result 时。
func _apply_result_to_stats(result: AudienceEventResult) -> void:
	if session_stats == null:
		session_stats = _create_session_stats()
	match result.result_type:
		"follow":
			session_stats.apply_follow_delta(1)
		"gift":
			session_stats.apply_gift(result.gift_id, result.amount)
		"sc":
			session_stats.apply_sc(result.amount)


## 连接群体管理器和榜上观众管理器的 audience_result_ready 信号到 publish_result。
## 删除条件：当信号连接改为在场景编辑器中静态配置时。
func _connect_manager_signals() -> void:
	if group_manager != null and not group_manager.audience_result_ready.is_connected(publish_result):
		group_manager.audience_result_ready.connect(publish_result)
	if ranked_viewer_manager != null and not ranked_viewer_manager.audience_result_ready.is_connected(publish_result):
		ranked_viewer_manager.audience_result_ready.connect(publish_result)


## 校验消费类（SC、礼物）结果的钱包余额和额度限制，返回修正后的结果或 null。
## [param result] 待校验的观众事件结果
## 返回通过校验的结果，不通过返回 null。
## 删除条件：当消费校验逻辑移入 ViewerWallet 或独立校验服务时。
func _validate_result_for_publish(result: AudienceEventResult) -> AudienceEventResult:
	if result.result_type != "sc" and result.result_type != "gift":
		return result
	var viewer := _get_ranked_viewer(result.viewer_id)
	if viewer == null:
		push_warning("消费结果缺少可校验的钱包: %s" % result.viewer_id)
		return null
	var amount_intent := int(result.metadata.get("amount_intent", result.amount))
	var action_type := result.result_type
	var clamp_result := viewer.wallet.clamp_action_amount(action_type, amount_intent, {"gift_id": result.gift_id})
	if not bool(clamp_result.get("valid", false)):
		return null
	var final_action_type := str(clamp_result.get("final_action_type", "message"))
	result.result_type = final_action_type
	result.amount = int(clamp_result.get("final_amount", 0))
	if final_action_type == "sc" or final_action_type == "gift":
		viewer.wallet.apply_spending(result.amount, Time.get_ticks_msec() / 1000.0)
	return result


## 根据结果类型构建发布元数据字典，包含类型、优先级、主播触发标记等。
## [param result] 已通过校验的观众事件结果
## 返回用于信号发射的元数据字典。
## 删除条件：当元数据构建逻辑合并到 AudienceEventResult 自身的序列化方法时。
func _build_publish_metadata(result: AudienceEventResult) -> Dictionary:
	match result.result_type:
		"ranked_viewer_message":
			return {
				"type": "core_viewer",
				"viewer_id": result.viewer_id,
				"viewer_role": "ranked_viewer",
				"anchor_trigger": _should_trigger_anchor("message"),
				"anchor_priority": _get_anchor_priority("message", result.priority),
				"anchor_reason": "ranked_viewer_message",
			}
		"sc":
			return {
				"type": "sc",
				"viewer_id": result.viewer_id,
				"viewer_role": "ranked_viewer",
				"amount": result.amount,
				"anchor_trigger": _should_trigger_anchor("sc"),
				"anchor_priority": _get_anchor_priority("sc", result.priority),
				"anchor_reason": "ranked_viewer_sc",
			}
		"gift":
			return {
				"type": "gift",
				"viewer_id": result.viewer_id,
				"viewer_role": "ranked_viewer",
				"gift_id": result.gift_id,
				"amount": result.amount,
				"anchor_trigger": _should_trigger_anchor("gift"),
				"anchor_priority": _get_anchor_priority("gift", result.priority),
				"anchor_reason": "ranked_viewer_gift",
			}
		"follow":
			return {
				"type": "follow",
				"viewer_id": result.viewer_id,
				"viewer_role": "ranked_viewer",
				"anchor_trigger": _should_trigger_anchor("follow"),
				"anchor_priority": _get_anchor_priority("follow", result.priority),
				"anchor_reason": "ranked_viewer_follow",
			}
		"message":
			return {
				"type": "core_viewer",
				"viewer_id": result.viewer_id,
				"viewer_role": "ranked_viewer",
				"anchor_trigger": _should_trigger_anchor("message"),
				"anchor_priority": _get_anchor_priority("message", result.priority),
				"anchor_reason": "ranked_viewer_message",
			}
		_:
			var metadata := result.metadata.duplicate()
			metadata["type"] = result.metadata.get("type", result.result_type)
			return metadata


## 将群体 LLM 的多条样本弹幕排入轻量发布队列。
## 第一条立即发布，其余按 atmosphere_message_interval_seconds 逐条发布。
## 返回 true 表示本次 result 已由氛围队列接管。
## 删除条件：当直播氛围弹幕改为独立节点或外部平台事件流时。
func _queue_atmosphere_messages(result: AudienceEventResult) -> bool:
	if result.result_type != "normal":
		return false
	var sample_messages: Array = result.metadata.get("sample_messages", [])
	if sample_messages.is_empty():
		push_warning("[观众调度器] 氛围结果缺少 sample_messages | group=%s" % result.audience_group)
		return false
	var cleaned_messages: Array[String] = []
	for item: Variant in sample_messages:
		var message := str(item).strip_edges()
		if not message.is_empty():
			cleaned_messages.append(message)
	if cleaned_messages.is_empty():
		return false
	for i: int in range(cleaned_messages.size()):
		var metadata := result.metadata.duplicate()
		metadata.erase("sample_messages")
		metadata["type"] = "normal"
		metadata["audience_group"] = result.audience_group
		metadata["atmosphere"] = true
		metadata["sample_index"] = i
		metadata["sample_count"] = cleaned_messages.size()
		metadata["anchor_trigger"] = false
		_atmosphere_queue.append({
			"user": _get_atmosphere_speaker_name(result),
			"text": cleaned_messages[i],
			"metadata": metadata,
		})
	_publish_next_atmosphere_message()
	return true


## 获取氛围弹幕的发布用户名，优先使用 LLM 自生成的名字。
## [param result] 观众事件结果。
## 删除条件：当观众名字改为由外部配置或统一名字服务管理时。
func _get_atmosphere_speaker_name(result: AudienceEventResult) -> String:
	var group_id := str(result.metadata.get("audience_group", ""))
	if group_id != "" and group_manager != null:
		var character := group_manager.get_group(group_id)
		if character != null and character.llm_speaker_name != "":
			return character.llm_speaker_name
	return result.viewer_name


## 发布下一条氛围弹幕，并在队列未空时启动短间隔 timer。
## 删除条件：当氛围弹幕播放节奏由独立节点负责时。
func _publish_next_atmosphere_message() -> void:
	if _atmosphere_queue.is_empty():
		return
	var item: Dictionary = _atmosphere_queue.pop_front()
	audience_event_ready.emit(
		str(item.get("user", "")),
		str(item.get("text", "")),
		item.get("metadata", {})
	)
	if not _atmosphere_queue.is_empty():
		_start_atmosphere_timer()


## 启动氛围弹幕 timer，避免一次 LLM 批量输出瞬间刷屏。
## 删除条件：当氛围弹幕播放节奏由独立节点负责时。
func _start_atmosphere_timer() -> void:
	if _atmosphere_timer == null:
		_atmosphere_timer = Timer.new()
		_atmosphere_timer.one_shot = true
		_atmosphere_timer.timeout.connect(_publish_next_atmosphere_message)
		add_child(_atmosphere_timer)
	if _atmosphere_timer.is_stopped():
		_atmosphere_timer.start(atmosphere_message_interval_seconds)


## 从榜上观众管理器中获取指定观众，管理器为空时返回 null。
## [param viewer_id] 观众唯一标识
## 返回 RankedViewerCharacter 实例或 null。
## 删除条件：当查询逻辑改为直接调用 RankedViewerManager 的公开方法时。
func _get_ranked_viewer(viewer_id: String) -> RankedViewerCharacter:
	if ranked_viewer_manager == null:
		return null
	return ranked_viewer_manager.get_viewer(viewer_id)


## 创建会话统计实例，优先使用 session_config 中的配置，否则使用默认构造。
## 返回新建的 StreamSessionStats 实例。
## 删除条件：当会话统计由外部注入或改为 autoload 单例时。
func _create_session_stats() -> StreamSessionStats:
	if session_config != null:
		return session_config.create_session_stats()
	return StreamSessionStats.new()


## 将主播回复事件分发到对应的榜上观众或群体，优先匹配榜上观众。
## [param event] 包含 viewer_id 或 audience_group 元数据的主播回复事件
## 删除条件：当主播回复分发改为由事件总线路由时。
func _dispatch_anchor_reply_event(event: AudienceEvent) -> void:
	var viewer_id := str(event.metadata.get("viewer_id", ""))
	if viewer_id != "" and ranked_viewer_manager != null:
		var viewer := _get_ranked_viewer(viewer_id)
		if viewer != null:
			ranked_viewer_manager.submit_to_viewer(viewer_id, event, viewer.wallet.to_llm_budget_labels())
			return
	var group_id := str(event.metadata.get("audience_group", ""))
	if group_id != "" and group_manager != null:
		var profile := group_manager.get_profile(group_id)
		if profile != null:
			dispatch_group_event(group_id, event, profile, session_config.anchor_reply_group_trigger_score if session_config != null else 1.0)


## 判断指定结果类型是否应触发主播回复。
## [param result_type] 结果类型（sc / gift / follow / message）
## 返回是否应触发主播回复。
## 删除条件：当触发判断逻辑移入 SessionConfigResource 或改为数据驱动配置时。
func _should_trigger_anchor(result_type: String) -> bool:
	if session_config == null:
		return true
	match result_type:
		"sc":
			return session_config.sc_triggers_anchor
		"gift":
			return session_config.gift_triggers_anchor
		"follow":
			return session_config.follow_triggers_anchor
		_:
			return session_config.ranked_message_triggers_anchor


## 获取指定结果类型对应的主播回复优先级，无配置时使用 fallback。
## [param result_type] 结果类型（sc / gift / follow / message）
## [param fallback] 无配置时的默认优先级
## 返回主播回复优先级数值。
## 删除条件：当优先级查询逻辑移入 SessionConfigResource 或改为数据驱动配置时。
func _get_anchor_priority(result_type: String, fallback: int) -> int:
	if session_config == null:
		return fallback
	match result_type:
		"sc":
			return session_config.sc_anchor_priority
		"gift":
			return session_config.gift_anchor_priority
		"follow":
			return session_config.follow_anchor_priority
		_:
			return fallback if fallback > 0 else session_config.default_anchor_priority


## 启动周期性 tick 定时器，驱动观众事件生成。
## 首轮短延迟启动，之后使用可配置随机间隔；LLM 触发仍受窗口预算约束。
## 删除条件：当事件源改为外部直播平台推送时。
func _start_tick_timer() -> void:
	if not auto_tick_enabled:
		return
	if _tick_timer == null:
		_tick_timer = Timer.new()
		_tick_timer.one_shot = true
		_tick_timer.timeout.connect(_on_tick)
		add_child(_tick_timer)
	if _tick_timer.is_stopped():
		_tick_timer.start(maxf(initial_tick_delay_seconds, 0.1))


## tick 超时回调：生成定时心跳事件，按窗口预算触发随机观众反应。
## 删除条件：当事件源改为外部直播平台推送时。
func _on_tick() -> void:
	if not auto_tick_enabled:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var event := _create_tick_event()
	_try_dispatch_group_tick(event, now)
	_try_dispatch_ranked_tick(event, now)
	if _tick_timer != null:
		_tick_timer.start(_next_tick_interval())


## 创建 tick 心跳事件，强度随机低-中档。
## 删除条件：当 tick 事件结构变更时。
func _create_tick_event() -> AudienceEvent:
	var event := AudienceEvent.new()
	event.event_type = "tick_30s"
	event.timestamp = Time.get_ticks_msec() / 1000.0
	event.source = "system"
	event.content_text = ""
	var intensities := ["low", "normal", "normal", "normal", "high"]
	event.intensity_label = intensities[randi() % intensities.size()]
	return event


## 尝试向随机群体分发 tick 事件，遵守 LLM 调用预算窗口。
## [param event] tick 事件
## [param now] 当前时间（秒）
## 删除条件：当群体触发逻辑改为独立调度器时。
func _try_dispatch_group_tick(event: AudienceEvent, now: float) -> void:
	if group_manager == null or group_manager.groups.is_empty():
		return
	var window := 30.0
	if session_config != null:
		window = session_config.group_llm_window_seconds
	if _last_group_tick > 0.0 and now - _last_group_tick < window:
		return
	var keys := group_manager.groups.keys()
	var group_id: String = keys[randi() % keys.size()]
	var profile := group_manager.get_profile(group_id)
	if profile == null:
		return
	var trigger_score := randf_range(0.3, 0.8)
	dispatch_group_event(group_id, event, profile, trigger_score)
	_last_group_tick = now


## 尝试向随机榜上观众分发 tick 事件，遵守 LLM 调用预算窗口。
## 概率门只控制榜上观众稀有度，不作为主要冷场来源。
## [param event] tick 事件
## [param now] 当前时间（秒）
## 删除条件：当榜上观众触发逻辑改为独立调度器时。
func _try_dispatch_ranked_tick(event: AudienceEvent, now: float) -> void:
	if ranked_viewer_manager == null or ranked_viewer_manager.viewers.is_empty():
		return
	if randf() > ranked_tick_probability:
		return
	var window := 30.0
	if session_config != null:
		window = session_config.ranked_viewer_llm_window_seconds
	if _last_ranked_tick > 0.0 and now - _last_ranked_tick < window:
		return
	var keys := ranked_viewer_manager.viewers.keys()
	var viewer_id: String = keys[randi() % keys.size()]
	var viewer := _get_ranked_viewer(viewer_id)
	if viewer == null:
		return
	var intensity := randf_range(0.3, 0.7)
	dispatch_ranked_viewer_event(
		viewer_id, event, intensity,
		viewer.wallet.support_motivation,
		viewer.wallet.perceived_control,
		viewer.wallet.visibility_reward,
		now
	)
	_last_ranked_tick = now


## 生成下一次 tick 间隔，保证配置反转时仍有有效范围。
## 删除条件：当 tick 调度迁移到独立 scheduler 时。
func _next_tick_interval() -> float:
	var min_seconds := maxf(tick_interval_min_seconds, 0.1)
	var max_seconds := maxf(tick_interval_max_seconds, min_seconds)
	return randf_range(min_seconds, max_seconds)
