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
@export var session_config: AudienceSessionConfigResource

## 生命周期阶段。WARMUP 引导观众进场，RUNNING 正常 tick，TEARDOWN 下播收尾。
enum LifecyclePhase { WARMUP, RUNNING, TEARDOWN }

var group_manager: AudienceGroupManager
var fan_profile_manager: FanProfileManager
var active_anchor_context: Dictionary = {}
var session_stats: StreamSessionStats
var _tick_timer: Timer
var _atmosphere_timer: Timer
var _atmosphere_queue: Array[Dictionary] = []
var _last_group_tick: float = 0.0
var _last_fan_tick: float = 0.0
var _dynamic_fan_generator: DynamicFanGenerator = null
var _entry_exit_summary: String = ""
var _announced_online_groups: Dictionary = {}

## 生命周期状态
var _lifecycle_phase: LifecyclePhase = LifecyclePhase.WARMUP
var _warmup_tick_count: int = 0

## LLM 调用预算追踪（每个 tick 重置）
var _llm_calls_this_tick: int = 0
var _group_calls_this_tick: int = 0
var _fan_calls_this_tick: int = 0
var _dynamic_gen_this_tick: int = 0


## 初始化会话统计、加载群体与粉丝数据，并连接管理器信号。
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	session_stats = _create_session_stats()
	group_manager = get_node_or_null("观众群体管理器") as AudienceGroupManager
	fan_profile_manager = get_node_or_null("粉丝管理器") as FanProfileManager
	if group_manager != null and group_manager.groups.is_empty():
		group_manager.load_profiles()
	if fan_profile_manager != null:
		if fan_profile_manager.characters.is_empty():
			fan_profile_manager.load_profiles()
		if session_config != null and session_config.lifecycle != null:
			fan_profile_manager.load_archived_fans(session_config.lifecycle.dynamic_fan_archive_path)
	_ensure_dynamic_fan_generator()
	_connect_manager_signals()
	if auto_tick_enabled:
		_start_tick_timer()
	set_process(false)


## 校验、构建元数据并发布一条观众事件结果，同时更新会话统计和主播上下文。
func publish_result(event_result: AudienceEventResult) -> void:
	if event_result == null:
		push_warning("[观众调度器] publish_result 收到 null")
		return
	var validated_result := _validate_result_for_publish(event_result)
	if validated_result == null:
		push_warning("[观众调度器] 校验未通过，结果已丢弃 | type=%s | viewer=%s" % [event_result.result_type, event_result.viewer_name])
		return
	_handle_group_fan_activation(validated_result)
	if _queue_atmosphere_messages(validated_result):
		return
	var publish_metadata := _build_publish_metadata(validated_result)
	_apply_result_to_stats(validated_result)
	if bool(publish_metadata.get("anchor_trigger", false)):
		active_anchor_context = {
			"fan_id": str(publish_metadata.get("fan_id", "")),
			"audience_group": validated_result.audience_group,
		}
	audience_event_ready.emit(validated_result.viewer_name, validated_result.text, publish_metadata)


## 接收主播完整回复文本，生成 anchor_reply_completed 事件并分发给对应观众。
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


## 处理外部输入事件，绕过 tick 预算直接触发目标粉丝或群体。
func handle_external_event(event: AudienceEvent) -> bool:
	if event == null:
		return false
	event.livestream_context = _build_livestream_context()
	var fan_id := str(event.metadata.get("fan_id", ""))
	if fan_id != "" and fan_profile_manager != null:
		var fan := _get_fan_profile(fan_id)
		if fan == null:
			return false
		fan_profile_manager.submit_to_fan(fan_id, event, fan.wallet.to_llm_budget_labels())
		return true
	var group_id := str(event.metadata.get("group_id", event.target_group))
	if group_id != "" and group_manager != null:
		var profile := group_manager.get_profile(group_id)
		return dispatch_group_event(group_id, event, profile, 1.0)
	if event.source == "player" or event.event_type == "player":
		var metadata := event.metadata.duplicate(true)
		metadata["type"] = "player"
		metadata["priority"] = int(metadata.get("priority", 30))
		audience_event_ready.emit(str(metadata.get("user", "我")), event.content_text, metadata)
		return true
	return false


## 向指定观众群体分发事件，先校验触发分数再提交给群体管理器。
func dispatch_group_event(group_id: String, event: AudienceEvent, profile: AudienceGroupProfileResource, trigger_score: float, priority: int = -1) -> bool:
	if group_manager == null or profile == null:
		return false
	if not profile.should_trigger_llm(trigger_score):
		return false
	var character := group_manager.get_group(group_id)
	if character == null:
		return false
	event.livestream_context = _build_livestream_context()
	group_manager.submit_to_group(group_id, event, priority)
	return true


## 向指定 FanProfile 分发事件，先校验钱包触发条件再提交给粉丝管理器。
func dispatch_fan_profile_event(
	fan_id: String,
	event: AudienceEvent,
	event_intensity: float,
	parasocial_affinity: float,
	loyalty: float,
	now_seconds: float,
	priority: int = -1
) -> bool:
	var fan := _get_fan_profile(fan_id)
	if fan == null:
		return false
	if not fan.wallet.should_trigger_llm(event_intensity, parasocial_affinity, loyalty, now_seconds):
		return false
	event.livestream_context = _build_livestream_context()
	fan_profile_manager.submit_to_fan(fan_id, event, fan.wallet.to_llm_budget_labels(), priority)
	return true


## 根据主播上下文构建直播间状态摘要。
func _build_livestream_context() -> String:
	var suffix := ""
	if not _entry_exit_summary.is_empty():
		suffix = "\n观众进退场：%s" % _entry_exit_summary
	if active_anchor_context.is_empty():
		return "直播间安静，主播在待机中%s" % suffix
	var fan_id := str(active_anchor_context.get("fan_id", ""))
	if fan_id != "":
		return "主播正在和%s互动中%s" % [fan_id, suffix]
	return "主播正在直播中%s" % suffix


## 将已发布结果应用到会话统计（关注、礼物、SC）。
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
	_apply_group_state_delta(result)


## 连接群体管理器和粉丝管理器的 audience_result_ready 信号到 publish_result。
func _connect_manager_signals() -> void:
	if group_manager != null and not group_manager.audience_result_ready.is_connected(publish_result):
		group_manager.audience_result_ready.connect(publish_result)
	if fan_profile_manager != null and not fan_profile_manager.audience_result_ready.is_connected(publish_result):
		fan_profile_manager.audience_result_ready.connect(publish_result)


## 校验消费类（SC、礼物）结果的钱包余额和额度限制，返回修正后的结果或 null。
func _validate_result_for_publish(result: AudienceEventResult) -> AudienceEventResult:
	if result.result_type != "sc" and result.result_type != "gift":
		return result
	var wallet_owner: Object = _get_fan_profile(result.fan_id) if _is_fan_profile_result(result) else null
	if wallet_owner == null:
		push_warning("消费结果缺少可校验的钱包: %s" % result.fan_id)
		return null
	var amount_intent := int(result.metadata.get("amount_intent", result.amount))
	var action_type := result.result_type
	var wallet: Variant = wallet_owner.get("wallet")
	var clamp_result: Dictionary = wallet.call("clamp_action_amount", action_type, amount_intent, {"gift_id": result.gift_id})
	if not bool(clamp_result.get("valid", false)):
		return null
	var final_action_type := str(clamp_result.get("final_action_type", "message"))
	result.result_type = final_action_type
	result.amount = int(clamp_result.get("final_amount", 0))
	result.metadata["action_type"] = final_action_type
	result.metadata["amount"] = result.amount
	if final_action_type == "sc" or final_action_type == "gift":
		wallet.call("apply_spending", result.amount, Time.get_ticks_msec() / 1000.0)
	return result


## 根据结果类型构建发布元数据字典，包含类型、优先级、主播触发标记等。
func _build_publish_metadata(result: AudienceEventResult) -> Dictionary:
	match result.result_type:
		"fan_profile_message":
			return {
				"type": "fan_profile_intent",
				"action_type": "message",
				"fan_id": result.fan_id,
				"is_core_fan": bool(result.metadata.get("is_core_fan", false)),
				"anchor_trigger": _should_trigger_anchor("message"),
				"anchor_priority": _get_anchor_priority("message", result.priority),
				"anchor_reason": "fan_profile_message",
			}
		"sc":
			return {
				"type": "fan_profile_intent",
				"action_type": "sc",
				"fan_id": result.fan_id,
				"is_core_fan": bool(result.metadata.get("is_core_fan", false)),
				"amount": result.amount,
				"amount_intent": int(result.metadata.get("amount_intent", result.amount)),
				"anchor_trigger": _should_trigger_anchor("sc"),
				"anchor_priority": _get_anchor_priority("sc", result.priority),
				"anchor_reason": "fan_profile_sc",
			}
		"gift":
			return {
				"type": "fan_profile_intent",
				"action_type": "gift",
				"fan_id": result.fan_id,
				"is_core_fan": bool(result.metadata.get("is_core_fan", false)),
				"gift_id": result.gift_id,
				"amount": result.amount,
				"amount_intent": int(result.metadata.get("amount_intent", result.amount)),
				"anchor_trigger": _should_trigger_anchor("gift"),
				"anchor_priority": _get_anchor_priority("gift", result.priority),
				"anchor_reason": "fan_profile_gift",
			}
		"follow":
			return {
				"type": "fan_profile_intent",
				"action_type": "follow",
				"fan_id": result.fan_id,
				"is_core_fan": bool(result.metadata.get("is_core_fan", false)),
				"anchor_trigger": _should_trigger_anchor("follow"),
				"anchor_priority": _get_anchor_priority("follow", result.priority),
				"anchor_reason": "fan_profile_follow",
			}
		_:
			var metadata := result.metadata.duplicate()
			metadata["type"] = result.metadata.get("type", result.result_type)
			return metadata


## 将群体 LLM 的多条样本弹幕排入轻量发布队列。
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
func _get_atmosphere_speaker_name(result: AudienceEventResult) -> String:
	var group_id := str(result.metadata.get("audience_group", ""))
	if group_id != "" and group_manager != null:
		var character := group_manager.get_group(group_id)
		if character != null and character.llm_speaker_name != "":
			return character.llm_speaker_name
	return result.viewer_name


## 发布下一条氛围弹幕，并在队列未空时启动短间隔 timer。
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
func _start_atmosphere_timer() -> void:
	if _atmosphere_timer == null:
		_atmosphere_timer = Timer.new()
		_atmosphere_timer.one_shot = true
		_atmosphere_timer.timeout.connect(_publish_next_atmosphere_message)
		add_child(_atmosphere_timer)
	if _atmosphere_timer.is_stopped():
		_atmosphere_timer.start(atmosphere_message_interval_seconds)


## 处理 Group LLM 输出的粉丝激活意图。
func _handle_group_fan_activation(result: AudienceEventResult) -> void:
	if result.result_type != "normal" or fan_profile_manager == null:
		return
	var raw_activation: Variant = result.metadata.get("fan_activation", {})
	if not (raw_activation is Dictionary):
		return
	var activation: Dictionary = raw_activation
	var intent := str(activation.get("intent", "none"))
	if intent == "none":
		return
	var target_group := str(activation.get("target_affinity", result.audience_group))
	if target_group.is_empty():
		target_group = result.audience_group
	var count := clampi(int(activation.get("count", 1)), 1, 5)
	var woken_count := 0
	if intent == "wake_existing" or intent == "need_new_fan":
		woken_count = _wake_lurking_fans(target_group, count)
	if intent == "need_new_fan":
		for i in range(maxi(count - woken_count, 0)):
			_request_dynamic_fan_generation(target_group, result, activation)


## 从 lurking 粉丝中唤醒与目标群体最匹配的候选。
func _wake_lurking_fans(target_group: String, count: int) -> int:
	var candidates: Array[FanProfileCharacter] = []
	for character: FanProfileCharacter in fan_profile_manager.characters.values():
		if character.online_status != FanProfileCharacter.OnlineStatus.LURKING:
			continue
		if _fan_matches_group(character, target_group):
			candidates.append(character)
	candidates.sort_custom(func(a: FanProfileCharacter, b: FanProfileCharacter) -> bool:
		return _fan_activation_score(a, target_group) > _fan_activation_score(b, target_group)
	)
	var now := Time.get_ticks_msec() / 1000.0
	var woken := 0
	for character: FanProfileCharacter in candidates:
		if woken >= count:
			break
		character.online_status = FanProfileCharacter.OnlineStatus.ACTIVE
		character.last_active_at = now
		character.recent_activity = clampf(character.recent_activity + 0.1, 0.0, 1.0)
		woken += 1
	fan_profile_manager.recalculate_group_counts()
	return woken


## 判断粉丝是否贴合目标群体。
func _fan_matches_group(fan: FanProfileCharacter, target_group: String) -> bool:
	if target_group.is_empty():
		return true
	return fan.primary_group_id == target_group or float(fan.group_affinities.get(target_group, 0.0)) > 0.0


## 计算粉丝被群体唤醒的优先级。
func _fan_activation_score(fan: FanProfileCharacter, target_group: String) -> float:
	var affinity := 1.0 if fan.primary_group_id == target_group else float(fan.group_affinities.get(target_group, 0.0))
	return affinity * 0.45 + fan.recent_activity * 0.25 + fan.anchor_loyalty * 0.20 + fan.core_fan_score * 0.10


## 在预算允许时发起动态 FanProfile 生成。
func _request_dynamic_fan_generation(target_group: String, result: AudienceEventResult, activation: Dictionary) -> bool:
	if not _can_dispatch_dynamic_fan_generation():
		return false
	var generator := _ensure_dynamic_fan_generator()
	if generator == null:
		return false
	var profile := group_manager.get_profile(target_group) if group_manager != null else null
	var context := {
		"target_group": target_group,
		"reason": str(activation.get("reason", result.reason)),
		"livestream_context": _build_livestream_context(),
		"existing_online_count": int(fan_profile_manager.group_online_counts.get(target_group, 0)),
	}
	if profile != null:
		context["group_id"] = profile.group_id
		context["group_identity_prompt"] = profile.group_identity_prompt
		context["crowd_voice_prompt"] = profile.crowd_voice_prompt
		context["spending_power"] = profile.spending_power
	generator.request_generation(context, 1)
	_dynamic_gen_this_tick += 1
	_fan_calls_this_tick += 1
	_llm_calls_this_tick += 1
	return true


## 确保动态粉丝生成器存在并连接回调。
func _ensure_dynamic_fan_generator() -> DynamicFanGenerator:
	if _dynamic_fan_generator != null:
		return _dynamic_fan_generator
	_dynamic_fan_generator = get_node_or_null("动态粉丝生成器") as DynamicFanGenerator
	if _dynamic_fan_generator == null:
		_dynamic_fan_generator = DynamicFanGenerator.new()
		_dynamic_fan_generator.name = "动态粉丝生成器"
		add_child(_dynamic_fan_generator)
	if not _dynamic_fan_generator.fan_created.is_connected(_on_dynamic_fan_created):
		_dynamic_fan_generator.fan_created.connect(_on_dynamic_fan_created)
	return _dynamic_fan_generator


## 动态 FanProfile 生成完成后加入粉丝管理器。
func _on_dynamic_fan_created(profile: FanProfileResource) -> void:
	if profile == null or fan_profile_manager == null:
		return
	var previous_group_counts := fan_profile_manager.group_online_counts.duplicate()
	var character := fan_profile_manager.add_dynamic_fan(profile)
	_entry_exit_summary = "%s进入直播间" % character.display_name
	_append_group_entry_notices(previous_group_counts)
	_sync_session_online_viewers_from_fans()
	_publish_lifecycle_notice()


func _get_fan_profile(fan_id: String) -> FanProfileCharacter:
	if fan_profile_manager == null:
		return null
	return fan_profile_manager.get_character(fan_id)


func _is_fan_profile_result(result: AudienceEventResult) -> bool:
	return str(result.metadata.get("type", "")) == "fan_profile_intent" or result.result_type == "fan_profile_message"


## 创建会话统计实例，优先使用 session_config 中的配置，否则使用默认构造。
func _create_session_stats() -> StreamSessionStats:
	if session_config != null:
		return session_config.create_session_stats()
	return StreamSessionStats.new()


## 将主播回复事件分发到对应的粉丝或群体，优先匹配粉丝。
func _dispatch_anchor_reply_event(event: AudienceEvent) -> void:
	var fan_id := str(event.metadata.get("fan_id", ""))
	if fan_id != "" and fan_profile_manager != null:
		var fan := _get_fan_profile(fan_id)
		if fan != null:
			_apply_anchor_reply_to_fan(fan, event.content_text)
			_apply_anchor_reply_to_group(fan.primary_group_id)
			fan_profile_manager.update_core_fan_statuses(Time.get_ticks_msec() / 1000.0)
			return
	var group_id := str(event.metadata.get("audience_group", ""))
	if group_id != "" and group_manager != null:
		_apply_anchor_reply_to_group(group_id)


## 主播回流只更新粉丝关系状态，不触发新的 FanProfile LLM。
func _apply_anchor_reply_to_fan(fan: FanProfileCharacter, reply_text: String) -> void:
	fan.anchor_affinity = clampf(fan.anchor_affinity + 0.03, 0.0, 1.0)
	fan.anchor_loyalty = clampf(fan.anchor_loyalty + 0.02, 0.0, 1.0)
	fan.recent_activity = clampf(fan.recent_activity + 0.08, 0.0, 1.0)
	fan.online_status = FanProfileCharacter.OnlineStatus.ACTIVE
	fan.last_active_at = Time.get_ticks_msec() / 1000.0
	var summary := reply_text.strip_edges().left(80)
	if summary != "":
		var memory_line := "主播回应过我：%s" % summary
		fan.memory_summary = memory_line if fan.memory_summary.is_empty() else "%s\n%s" % [fan.memory_summary, memory_line]
	if fan_profile_manager != null:
		fan_profile_manager.recalculate_group_counts()


## 主播回流更新群体满意度和话题动量，不触发新的 Group LLM。
func _apply_anchor_reply_to_group(group_id: String) -> void:
	if group_id == "" or group_manager == null:
		return
	var profile := group_manager.get_profile(group_id)
	if profile == null:
		return
	profile.satisfaction = clampf(profile.satisfaction + 0.03, 0.0, 1.0)
	profile.topic_momentum = clampf(profile.topic_momentum + 0.02, 0.0, 1.0)


## 应用群体工具输出中的状态增量。
func _apply_group_state_delta(result: AudienceEventResult) -> void:
	if result.audience_group == "" or group_manager == null:
		return
	var profile := group_manager.get_profile(result.audience_group)
	if profile == null:
		return
	match str(result.metadata.get("satisfaction_delta", "flat")):
		"up":
			profile.satisfaction = clampf(profile.satisfaction + 0.04, 0.0, 1.0)
		"down":
			profile.satisfaction = clampf(profile.satisfaction - 0.04, 0.0, 1.0)
	var topic_shift := str(result.metadata.get("topic_shift", "")).strip_edges()
	if topic_shift != "":
		profile.topic_momentum = clampf(profile.topic_momentum + 0.03, 0.0, 1.0)


## 判断指定结果类型是否应触发主播回复。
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
			return session_config.fan_message_triggers_anchor


## 获取指定结果类型对应的主播回复优先级，无配置时使用 fallback。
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


## tick 超时回调：根据生命周期阶段分发。
func _on_tick() -> void:
	if _lifecycle_phase == LifecyclePhase.TEARDOWN:
		return
	_reset_tick_budget()
	var now := Time.get_ticks_msec() / 1000.0
	_update_fan_online_states(now)
	var event := _create_tick_event()
	match _lifecycle_phase:
		LifecyclePhase.WARMUP:
			_warmup_tick_count += 1
			_try_dispatch_group_tick(event, now)
			_try_dispatch_fan_tick(event, now)
			var warmup_ticks := 5
			if session_config != null and session_config.lifecycle != null:
				warmup_ticks = session_config.lifecycle.warmup_duration_ticks
			if _warmup_tick_count >= warmup_ticks:
				_lifecycle_phase = LifecyclePhase.RUNNING
		LifecyclePhase.RUNNING:
			_try_dispatch_group_tick(event, now)
			_try_dispatch_fan_tick(event, now)
	if _tick_timer != null:
		_tick_timer.start(_next_tick_interval())


## 创建 tick 心跳事件，强度随机低-中档。
func _create_tick_event() -> AudienceEvent:
	var event := AudienceEvent.new()
	event.event_type = "tick_30s"
	event.timestamp = Time.get_ticks_msec() / 1000.0
	event.source = "system"
	event.content_text = _entry_exit_summary
	var intensities := ["low", "normal", "normal", "normal", "high"]
	event.intensity_label = intensities[randi() % intensities.size()]
	return event


## 更新粉丝在线状态：warmup 进场、active 衰减和观看时长累计。
func _update_fan_online_states(now: float) -> void:
	_entry_exit_summary = ""
	if fan_profile_manager == null or session_config == null or session_config.lifecycle == null:
		return
	var previous_group_counts := fan_profile_manager.group_online_counts.duplicate()
	_update_watch_durations(now)
	match _lifecycle_phase:
		LifecyclePhase.WARMUP:
			_enter_waiting_fans(now, session_config.lifecycle.max_entries_per_tick)
		LifecyclePhase.RUNNING:
			_decay_active_fans(now)
	fan_profile_manager.recalculate_group_counts()
	_append_group_entry_notices(previous_group_counts)
	_sync_session_online_viewers_from_fans()
	_publish_lifecycle_notice()


## 累计本场观看时长。
func _update_watch_durations(now: float) -> void:
	for character: FanProfileCharacter in fan_profile_manager.characters.values():
		if character.online_status == FanProfileCharacter.OnlineStatus.OFFLINE:
			continue
		if character.entered_at <= 0.0:
			character.entered_at = now
		character.session_watch_duration = maxf(now - character.entered_at, character.session_watch_duration)


## warmup 阶段按忠诚、CoreFan 分数和近期活跃排序，让粉丝逐步进场。
func _enter_waiting_fans(now: float, max_count: int) -> void:
	if max_count <= 0:
		return
	var waiting: Array[FanProfileCharacter] = []
	for character: FanProfileCharacter in fan_profile_manager.characters.values():
		if character.online_status == FanProfileCharacter.OnlineStatus.OFFLINE:
			waiting.append(character)
	waiting.sort_custom(func(a: FanProfileCharacter, b: FanProfileCharacter) -> bool:
		return _entry_priority(a) > _entry_priority(b)
	)
	var entries: Array[String] = []
	for character: FanProfileCharacter in waiting:
		if entries.size() >= max_count:
			break
		character.enter_stream(now, _should_enter_active(character))
		entries.append("%s进入直播间" % character.display_name)
	if not entries.is_empty():
		_entry_exit_summary = "；".join(entries)


## 将 FanProfileManager 的在线粉丝数同步到会话统计。
func _sync_session_online_viewers_from_fans() -> void:
	if session_stats == null or fan_profile_manager == null:
		return
	session_stats.online_viewers = fan_profile_manager.get_online_fans().size()


## 追加群体首次有在线粉丝时的进场提示，保证群体发言前先在弹幕区出现。
func _append_group_entry_notices(previous_group_counts: Dictionary) -> void:
	if group_manager == null or fan_profile_manager == null:
		return
	var entries: Array[String] = []
	for group_id: String in fan_profile_manager.group_online_counts.keys():
		var previous_count := int(previous_group_counts.get(group_id, 0))
		var current_count := int(fan_profile_manager.group_online_counts.get(group_id, 0))
		if previous_count > 0 or current_count <= 0 or bool(_announced_online_groups.get(group_id, false)):
			continue
		_announced_online_groups[group_id] = true
		entries.append("%s进入直播间" % _get_group_display_name(group_id))
	if entries.is_empty():
		return
	if _entry_exit_summary.is_empty():
		_entry_exit_summary = "；".join(entries)
	else:
		_entry_exit_summary = "%s；%s" % [_entry_exit_summary, "；".join(entries)]


## 获取群体展示名；缺少 profile 时回退到 group_id。
func _get_group_display_name(group_id: String) -> String:
	var profile := group_manager.get_profile(group_id) if group_manager != null else null
	if profile == null or profile.display_name.strip_edges().is_empty():
		return group_id
	return profile.display_name


## 发布观众进退场提示，作为氛围消息渲染，不进入主播回复缓冲。
func _publish_lifecycle_notice() -> void:
	if _entry_exit_summary.is_empty():
		return
	audience_event_ready.emit("系统", _entry_exit_summary, {
		"type": "normal",
		"atmosphere": true,
		"anchor_trigger": false,
		"audience_lifecycle": true,
	})


## 进场优先级：老粉和核心粉更早进场。
func _entry_priority(fan: FanProfileCharacter) -> float:
	return fan.anchor_loyalty * 0.45 + fan.anchor_affinity * 0.25 + fan.recent_activity * 0.20 + fan.core_fan_score * 0.10


## 高活跃或核心粉进场时直接 active，其余先 lurking。
func _should_enter_active(fan: FanProfileCharacter) -> bool:
	return fan.is_core_fan or fan.recent_activity >= 0.65 or fan.anchor_loyalty >= 0.75


## 长时间未互动的 active 粉丝退回 lurking。
func _decay_active_fans(now: float) -> void:
	var decay_seconds := session_config.lifecycle.active_decay_seconds
	var changed: Array[String] = []
	for character: FanProfileCharacter in fan_profile_manager.characters.values():
		if character.online_status != FanProfileCharacter.OnlineStatus.ACTIVE:
			continue
		if character.last_active_at <= 0.0:
			character.last_active_at = now
			continue
		if now - character.last_active_at >= decay_seconds:
			character.online_status = FanProfileCharacter.OnlineStatus.LURKING
			character.recent_activity = clampf(character.recent_activity - 0.1, 0.0, 1.0)
			changed.append("%s暂时潜水" % character.display_name)
	if not changed.is_empty():
		_entry_exit_summary = "；".join(changed)


## 尝试向随机群体分发 tick 事件，遵守 LLM 调用预算窗口。
func _try_dispatch_group_tick(event: AudienceEvent, now: float) -> void:
	if group_manager == null or group_manager.groups.is_empty():
		return
	if not _can_dispatch_group_llm():
		return
	var window := 30.0
	if session_config != null:
		window = session_config.group_llm_window_seconds
	if _last_group_tick > 0.0 and now - _last_group_tick < window:
		return
	var keys: Array = []
	if fan_profile_manager != null:
		keys = group_manager.get_groups_with_online_fans(fan_profile_manager)
	if keys.is_empty():
		return
	var group_id: String = keys[randi() % keys.size()]
	var profile := group_manager.get_profile(group_id)
	if profile == null:
		return
	var trigger_score := randf_range(0.3, 0.8)
	if dispatch_group_event(group_id, event, profile, trigger_score):
		_group_calls_this_tick += 1
		_llm_calls_this_tick += 1
		_last_group_tick = now


## 尝试向随机在线粉丝分发 tick 事件，遵守 LLM 调用预算窗口。
func _try_dispatch_fan_tick(event: AudienceEvent, now: float) -> void:
	if fan_profile_manager == null:
		return
	if not _can_dispatch_fan_llm():
		return
	var trigger_count := _calculate_fan_trigger_count()
	var candidates := fan_profile_manager.select_candidates(trigger_count)
	if candidates.is_empty():
		candidates = fan_profile_manager.get_online_fans()
	if candidates.is_empty():
		return
	var window := 30.0
	if session_config != null:
		window = session_config.fan_profile_llm_window_seconds
	if _last_fan_tick > 0.0 and now - _last_fan_tick < window:
		return
	candidates.shuffle()
	for fan: FanProfileCharacter in candidates:
		if not _can_dispatch_fan_llm():
			break
		var intensity := randf_range(0.3, 0.7)
		if dispatch_fan_profile_event(
			fan.fan_id,
			event,
			intensity,
			fan.anchor_affinity,
			fan.anchor_loyalty,
			now
		):
			_fan_calls_this_tick += 1
			_llm_calls_this_tick += 1
			_last_fan_tick = now


## 按当前会话热度、活跃度和在线人数计算本窗口 FanProfile 候选数量。
func _calculate_fan_trigger_count() -> int:
	if session_config == null or session_stats == null:
		return 1
	return session_config.calculate_fan_profile_trigger_count(
		session_stats.online_viewers,
		clampf(session_stats.heat / 100.0, 0.0, 1.0),
		session_stats.average_activity
	)


## 生成下一次 tick 间隔，保证配置反转时仍有有效范围。
func _next_tick_interval() -> float:
	var min_seconds := maxf(tick_interval_min_seconds, 0.1)
	var max_seconds := maxf(tick_interval_max_seconds, min_seconds)
	return randf_range(min_seconds, max_seconds)


## 开始下播收尾流程。
func begin_teardown() -> void:
	_lifecycle_phase = LifecyclePhase.TEARDOWN
	if _tick_timer != null:
		_tick_timer.stop()
	_evaluate_persistence()
	if fan_profile_manager != null and session_config != null and session_config.lifecycle != null:
		fan_profile_manager.archive_persistent_fans(session_config.lifecycle.dynamic_fan_archive_path)
		fan_profile_manager.clear_session_only_fans()
	_reset_group_runtime_state()
	_announced_online_groups.clear()


## 评估动态 FanProfile 持久化：满足条件的 SESSION_ONLY 粉丝升级为 PERSISTENT。
func _evaluate_persistence() -> void:
	if fan_profile_manager == null or session_config == null or session_config.lifecycle == null:
		return
	var threshold := session_config.lifecycle.persistence_loyalty_threshold
	for character in fan_profile_manager.characters.values():
		if character.profile_persistence != FanProfileResource.Persistence.SESSION_ONLY:
			continue
		if not character.memory_summary.is_empty() and character.anchor_loyalty >= threshold:
			character.profile_persistence = FanProfileResource.Persistence.PERSISTENT


## 下播时重置群体运行时状态，避免上一场 topic/mood 泄漏到下一场。
func _reset_group_runtime_state() -> void:
	if group_manager == null:
		return
	for profile: AudienceGroupProfileResource in group_manager.profiles.values():
		profile.topic_momentum = 0.0
		profile.mood = "neutral"


## 判断是否可以发起 Group LLM 调用。
func _can_dispatch_group_llm() -> bool:
	var budget := _get_llm_budget()
	if budget == null:
		return true
	return _group_calls_this_tick < budget.max_group_llm_per_tick and _llm_calls_this_tick < budget.max_total_llm_per_tick


## 判断是否可以发起 FanProfile LLM 调用。
func _can_dispatch_fan_llm() -> bool:
	var budget := _get_llm_budget()
	if budget == null:
		return true
	return _fan_calls_this_tick < budget.max_fan_profile_llm_per_tick and _llm_calls_this_tick < budget.max_total_llm_per_tick


## 判断是否可以发起动态 FanProfile 生成调用。
func _can_dispatch_dynamic_fan_generation() -> bool:
	var budget := _get_llm_budget()
	if budget == null:
		return true
	return _dynamic_gen_this_tick < budget.max_dynamic_fan_generation_per_tick \
		and _fan_calls_this_tick < budget.max_fan_profile_llm_per_tick \
		and _llm_calls_this_tick < budget.max_total_llm_per_tick


## 重置单 tick LLM 预算计数。
func _reset_tick_budget() -> void:
	_llm_calls_this_tick = 0
	_group_calls_this_tick = 0
	_fan_calls_this_tick = 0
	_dynamic_gen_this_tick = 0


## 获取 LLM 预算配置。
func _get_llm_budget() -> LLMBudgetConfig:
	if session_config != null:
		return session_config.llm_budget
	return null
