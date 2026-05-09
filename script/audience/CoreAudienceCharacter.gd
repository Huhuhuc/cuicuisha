class_name CoreAudienceCharacter
extends "res://script/vtuber/BaseCharacterLLM.gd"

## LLM 驱动的核心观众角色。
## 继承 BaseAICharacter 以复用 Provider、模型、对话历史和上下文压缩。

enum AudienceState {
	IDLE,
	GENERATING,
	WAITING_ANCHOR,
	COOLDOWN,
	ERROR_BACKOFF,
}

## 核心观众生成弹幕时触发。
## [param user] 观众显示名。
## [param text] 弹幕文本。
## [param metadata] 弹幕元数据。
signal barrage_received(user: String, text: String, metadata: Dictionary)

@export_file_path("*.cfg")
var config_path: String = "res://config/audience.cfg"

@export var display_name: String = "核心观众"
@export var min_cooldown: float = 3.0
@export var max_cooldown: float = 8.0
@export var max_memory_rounds: int = 8
@export var message_priority: int = 10

var _state: AudienceState = AudienceState.IDLE
var _initial_message: String = "直播刚开始，请你作为核心观众发出第一条自然弹幕。"
var _reply_prefix: String = "主播刚才回复你："
var _cooldown_timer: Timer = null


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_load_config()
	# 保存配置值，因为 super._ready() 会用全局默认值覆盖 _provider/_model
	var cfg_provider := _provider
	var cfg_model := _model
	super._ready()
	if cfg_provider != "" and cfg_model != "":
		switch_provider(cfg_provider, cfg_model)
	_setup_cooldown_timer()


## 启动核心观众对话闭环。
func start() -> void:
	if _state != AudienceState.IDLE:
		return
	_generate_from_prompt(_initial_message)


## 停止核心观众生成。
func stop() -> void:
	if _cooldown_timer != null:
		_cooldown_timer.stop()
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null
	_state = AudienceState.IDLE


## 接收主播回复，并在冷却后生成下一条核心观众弹幕。
## [param full_text] 主播完整回复文本。
func receive_anchor_reply(full_text: String) -> void:
	if _state != AudienceState.WAITING_ANCHOR:
		return
	var trimmed := full_text.strip_edges()
	if trimmed.is_empty():
		_enter_error_backoff()
		return
	_state = AudienceState.COOLDOWN
	var wait_time := randf_range(min_cooldown, max_cooldown)
	_cooldown_timer.start(wait_time)
	history.append(LLMMessage.new("user", "%s%s" % [_reply_prefix, trimmed]))
	_trim_runtime_memory()


func _load_config() -> void:
	var config := ConfigFile.new()
	var err := config.load(config_path)
	if err != OK:
		push_warning("核心观众配置加载失败，使用默认值: %s" % config_path)
		system_prompt = "你是直播间的一名核心观众。只输出一条自然弹幕。"
		return

	display_name = str(config.get_value("core_viewer", "display_name", display_name))
	_provider = str(config.get_value("core_viewer", "provider", ""))
	_model = str(config.get_value("core_viewer", "model", ""))
	min_cooldown = float(config.get_value("core_viewer", "min_cooldown", min_cooldown))
	max_cooldown = float(config.get_value("core_viewer", "max_cooldown", max_cooldown))
	max_memory_rounds = int(config.get_value("core_viewer", "max_memory_rounds", max_memory_rounds))
	message_priority = int(config.get_value("core_viewer", "priority", message_priority))
	system_prompt = str(config.get_value("prompt", "system_prompt", "你是直播间的一名核心观众。只输出一条自然弹幕。"))
	_initial_message = str(config.get_value("seed", "initial_message", _initial_message))
	_reply_prefix = str(config.get_value("seed", "reply_prefix", _reply_prefix))


func _setup_cooldown_timer() -> void:
	_cooldown_timer = Timer.new()
	_cooldown_timer.one_shot = true
	_cooldown_timer.timeout.connect(_on_cooldown_timeout)
	add_child(_cooldown_timer)


func _generate_from_prompt(prompt: String) -> void:
	if _state == AudienceState.GENERATING:
		return
	_state = AudienceState.GENERATING
	send_message(prompt, message_priority)


func _on_cooldown_timeout() -> void:
	match _state:
		AudienceState.COOLDOWN:
			_state = AudienceState.IDLE
			_generate_from_prompt("请根据刚才主播的回复，继续发一条自然、简短的弹幕。")
		AudienceState.ERROR_BACKOFF:
			_state = AudienceState.IDLE
			_generate_from_prompt(_initial_message)


func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	var viewer_text := _sanitize_viewer_text(full_text)
	if viewer_text.is_empty():
		_enter_error_backoff()
		return
	_state = AudienceState.WAITING_ANCHOR
	_trim_runtime_memory()
	barrage_received.emit(display_name, viewer_text, {
		"type": "core_viewer",
		"priority": message_priority
	})


func _on_error(msg: String) -> void:
	super._on_error(msg)
	push_warning("核心观众 LLM 请求失败: %s" % msg)
	_enter_error_backoff()


func _enter_error_backoff() -> void:
	_state = AudienceState.ERROR_BACKOFF
	if _cooldown_timer != null:
		_cooldown_timer.start(max_cooldown)


func _sanitize_viewer_text(raw_text: String) -> String:
	var text := raw_text.strip_edges()
	text = text.replace("\n", " ")
	text = text.replace("\r", " ")
	if text.begins_with("\"") and text.ends_with("\"") and text.length() >= 2:
		text = text.substr(1, text.length() - 2).strip_edges()
	return text


func _trim_runtime_memory() -> void:
	var max_messages := maxi(1, max_memory_rounds) * 2 + 1
	while history.size() > max_messages:
		history.remove_at(1)
	if history_str.size() > 0:
		history_str.clear()
		for msg: LLMMessage in history:
			history_str.append(msg._to_string())
