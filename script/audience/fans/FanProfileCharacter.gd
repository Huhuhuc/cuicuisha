@tool
class_name FanProfileCharacter
extends BaseAICharacter

## FanProfile LLM 角色，管理单个粉丝的人设、在线状态和 CoreFan 判定。

signal audience_result_ready(result: AudienceEventResult)

enum OnlineStatus { OFFLINE, LURKING, ACTIVE }

@export var fan_id: String = ""
@export var display_name: String = "粉丝"
@export_multiline var persona_prompt: String = ""
@export_multiline var speech_style: String = ""
@export_multiline var relationship_to_anchor: String = ""
@export_multiline var memory_summary: String = ""
@export var group_affinities: Dictionary = {}
@export var primary_group_id: String = ""
@export var online_status: OnlineStatus = OnlineStatus.OFFLINE
@export var entered_at: float = 0.0
@export var session_watch_duration: float = 0.0
@export var last_active_at: float = 0.0
@export_range(0.0, 1.0, 0.01) var anchor_loyalty: float = 0.3
@export_range(0.0, 1.0, 0.01) var anchor_affinity: float = 0.2
@export_range(0.0, 1.0, 0.01) var chat_influence: float = 0.3
@export_range(0.0, 1.0, 0.01) var recognition_need: float = 0.3
@export_range(0.0, 1.0, 0.01) var recent_activity: float = 0.3
@export_range(0, 100, 1) var message_priority: int = 15
@export var profile_persistence: FanProfileResource.Persistence = FanProfileResource.Persistence.PERSISTENT
@export var tool_failure_backoff_seconds: float = 2.0

var wallet: FanWallet = FanWallet.new()
var is_core_fan: bool = false
var core_fan_score: float = 0.0
var last_core_fan_change_at: float = 0.0
var tool_failure_count: int = 0

var _pending_tool_action: FanAction = null
var _tool_failure_backoff_until_msec: int = 0
var _event_result_script: Script = preload("res://script/audience/events/AudienceEventResult.gd")


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = _build_system_prompt()
	_register_audience_tool()
	super._ready()


func load_from_resource(resource: FanProfileResource) -> void:
	fan_id = resource.fan_id
	display_name = resource.display_name
	name = resource.display_name if not resource.display_name.strip_edges().is_empty() else resource.fan_id
	profile_persistence = resource.profile_persistence
	primary_group_id = resource.primary_group_id
	persona_prompt = resource.persona_prompt
	speech_style = resource.speech_style
	relationship_to_anchor = resource.relationship_to_anchor
	memory_summary = resource.memory_summary
	group_affinities = resource.group_affinities.duplicate(true)
	online_status = _online_status_from_string(resource.online_status)
	entered_at = resource.entered_at
	session_watch_duration = resource.session_watch_duration
	last_active_at = resource.last_active_at
	anchor_loyalty = resource.anchor_loyalty
	anchor_affinity = resource.anchor_affinity
	chat_influence = resource.chat_influence
	recognition_need = resource.recognition_need
	recent_activity = resource.recent_activity
	message_priority = resource.message_priority
	wallet = resource.create_wallet()
	system_prompt = _build_system_prompt()


func submit_audience_event(event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
	if online_status == OnlineStatus.OFFLINE:
		return
	if Time.get_ticks_msec() < _tool_failure_backoff_until_msec:
		return
	var request_priority := message_priority if priority < 0 else priority
	var context := event.to_llm_context()
	context["budget"] = budget_labels
	context["memory_summary"] = memory_summary
	context["online_status"] = _online_status_to_string(online_status)
	context["core_fan"] = is_core_fan
	context["group_affinities"] = group_affinities
	var user_message := ""
	if event.livestream_context != "":
		user_message += "当前直播间状态：%s\n" % event.livestream_context
	user_message += JSON.stringify(context)
	_pending_tool_action = null
	send_message(user_message, request_priority, false, true)


func update_core_fan_status(scorer: Object, now_seconds: float) -> void:
	if scorer == null:
		return
	var was_core := is_core_fan
	core_fan_score = scorer.call("calculate_score", self)
	is_core_fan = scorer.call("is_core_fan", self, now_seconds)
	if was_core != is_core_fan:
		last_core_fan_change_at = now_seconds


func enter_stream(now_seconds: float, active: bool = false) -> void:
	online_status = OnlineStatus.ACTIVE if active else OnlineStatus.LURKING
	entered_at = now_seconds
	last_active_at = now_seconds


func leave_stream() -> void:
	online_status = OnlineStatus.OFFLINE


func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	if _pending_tool_action == null:
		var fallback := FanAction.from_json_text(full_text)
		if fallback.valid:
			_pending_tool_action = fallback
		else:
			_record_tool_failure("FanProfileCharacter[%s] tool failure: %s | finish_reason=%s" % [fan_id, fallback.error_message, finish_reason])
			return
	var action := _pending_tool_action
	_pending_tool_action = null
	tool_failure_count = 0
	_tool_failure_backoff_until_msec = 0
	_apply_memory_update(action.memory_update)
	_apply_status_change(action.status_change)
	var result := _action_to_result(action)
	if result != null:
		audience_result_ready.emit(result)


func _build_system_prompt() -> String:
	return "%s\n%s\n%s\n当前记忆摘要：%s\n你正在看直播。必须且只能调用 submit_fan_profile_action 工具提交行动意图，禁止输出普通文本、解释或 markdown。action_type 只能是 none、message、gift、sc、follow；即使决定沉默也必须提交 none。status_change 只能是 stay_active、go_lurking、leave_stream。\n示例：{\"action_type\":\"message\",\"message\":\"哈哈说得对\",\"gift_id\":\"\",\"amount_intent\":0,\"sc_speech_act\":\"\",\"memory_update\":\"觉得主播今天状态不错\",\"status_change\":\"stay_active\",\"reason\":\"认同主播观点\"}" % [
		persona_prompt,
		speech_style,
		relationship_to_anchor,
		memory_summary,
	]


func _register_audience_tool() -> void:
	remove_tool(SubmitFanProfileActionTool.TOOL_NAME)
	register_tool(SubmitFanProfileActionTool.new(Callable(self, "_on_fan_tool_action")))


func _on_fan_tool_action(action: FanAction) -> void:
	_pending_tool_action = action


func _action_to_result(action: FanAction) -> AudienceEventResult:
	match action.action_type:
		"none":
			return null
		"message":
			return _event_result_script.call("fan_profile_message", display_name, action.message, fan_id, message_priority, is_core_fan)
		"sc":
			return _event_result_script.call("fan_profile_sc", display_name, action.message, fan_id, action.amount_intent, message_priority, is_core_fan)
		"gift":
			return _event_result_script.call("fan_profile_gift", display_name, action.message, fan_id, action.gift_id, action.amount_intent, message_priority, is_core_fan)
		"follow":
			return _event_result_script.call("fan_profile_follow", display_name, action.message, fan_id, message_priority, is_core_fan)
		_:
			return null


func _apply_memory_update(update_text: String) -> void:
	var trimmed := update_text.strip_edges()
	if not trimmed.is_empty():
		if memory_summary.strip_edges().is_empty():
			memory_summary = trimmed
		else:
			memory_summary = "%s\n%s" % [memory_summary, trimmed]


func _apply_status_change(status_change: String) -> void:
	match status_change:
		"go_lurking":
			online_status = OnlineStatus.LURKING
		"leave_stream":
			online_status = OnlineStatus.OFFLINE
		_:
			online_status = OnlineStatus.ACTIVE


func _record_tool_failure(message: String) -> void:
	tool_failure_count += 1
	_tool_failure_backoff_until_msec = Time.get_ticks_msec() + int(tool_failure_backoff_seconds * 1000.0)
	if LLM.log_level >= LLM.LogLevel.SIMPLE:
		print(message)


func _online_status_from_string(value: String) -> OnlineStatus:
	match value:
		"active":
			return OnlineStatus.ACTIVE
		"lurking":
			return OnlineStatus.LURKING
		_:
			return OnlineStatus.OFFLINE


func _online_status_to_string(value: OnlineStatus) -> String:
	match value:
		OnlineStatus.ACTIVE:
			return "active"
		OnlineStatus.LURKING:
			return "lurking"
		_:
			return "offline"
