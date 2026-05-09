class_name CoreAudienceCharacter
extends "res://script/vtuber/BaseCharacterLLM.gd"

## LLM 驱动的核心观众角色。
## 继承 BaseAICharacter 以复用 Provider、模型、对话历史和上下文压缩。
## 删除条件：当核心观众弹幕生成机制不再需要独立角色类时。

## 核心观众生成状态。
## IDLE: 空闲，可发起下一轮生成。
## GENERATING: 正在等待 LLM 响应。
## WAITING_ANCHOR: 已发出弹幕，等待主播回复。
## COOLDOWN: 冷却中，计时结束后自动触发下一轮。
## ERROR_BACKOFF: 请求失败后退避中。
## 删除条件：当状态机改用 StringName 或其他枚举方式时。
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
## [param metadata] 弹幕元数据（包含 type 和 priority）。
## 删除条件：当核心观众不再通过信号推送弹幕时。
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


## 初始化核心观众角色：加载配置、设置 Provider、启动冷却计时器。
## 编辑器模式下跳过全部初始化逻辑。
## 无参数，无返回值。
## 删除条件：当初始化流程合并到基类或改用资源加载方式时。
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


## 启动核心观众对话闭环，发送初始弹幕。
## 仅在 IDLE 状态下生效，非 IDLE 状态直接返回。
## 无参数，无返回值。
## 删除条件：当核心观众启动逻辑不再需要显式调用时。
func start() -> void:
	if _state != AudienceState.IDLE:
		return
	_generate_from_prompt(_initial_message)


## 停止核心观众生成，取消进行中的 LLM 请求并重置状态为 IDLE。
## 无参数，无返回值。
## 删除条件：当核心观众生命周期不再需要外部显式停止时。
func stop() -> void:
	if _cooldown_timer != null:
		_cooldown_timer.stop()
	if _current_request != null and not _current_request.is_done():
		_current_request.cancel()
	_current_request = null
	_state = AudienceState.IDLE


## 接收主播回复，记录到对话历史，并在随机冷却后触发下一轮弹幕生成。
## 仅在 WAITING_ANCHOR 状态下生效；回复为空时进入错误退避。
## [param full_text] 主播完整回复文本。
## 无返回值。
## 删除条件：当核心观众不再需要回复主播时。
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


## 从配置文件加载核心观众参数，包括显示名、Provider、模型、冷却时间和系统提示词。
## 加载失败时使用默认值并输出警告。
## 无参数，无返回值。
## 删除条件：当核心观众配置改用 Resource 或硬编码方式时。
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


## 创建并配置一次性冷却计时器，绑定超时回调。
## 无参数，无返回值。
## 删除条件：当冷却逻辑改用 await 或其他计时机制时。
func _setup_cooldown_timer() -> void:
	_cooldown_timer = Timer.new()
	_cooldown_timer.one_shot = true
	_cooldown_timer.timeout.connect(_on_cooldown_timeout)
	add_child(_cooldown_timer)


## 以指定提示词触发 LLM 生成弹幕，仅在非 GENERATING 状态下执行。
## [param prompt] 发送给 LLM 的提示文本。
## 无返回值。
## 删除条件：当弹幕生成入口合并为单一方法时。
func _generate_from_prompt(prompt: String) -> void:
	if _state == AudienceState.GENERATING:
		return
	_state = AudienceState.GENERATING
	send_message(prompt, message_priority)


## 冷却计时器超时回调：根据当前状态决定下一轮生成的提示词。
## COOLDOWN 状态使用跟随回复提示；ERROR_BACKOFF 状态使用初始提示。
## 无参数，无返回值。
## 删除条件：当冷却回调改为内联 lambda 或其他调度方式时。
func _on_cooldown_timeout() -> void:
	match _state:
		AudienceState.COOLDOWN:
			_state = AudienceState.IDLE
			_generate_from_prompt("请根据刚才主播的回复，继续发一条自然、简短的弹幕。")
		AudienceState.ERROR_BACKOFF:
			_state = AudienceState.IDLE
			_generate_from_prompt(_initial_message)


## LLM 生成完成回调：清洗生成文本，发射弹幕信号，进入等待主播回复状态。
## 生成文本为空时进入错误退避。
## [param full_text] LLM 返回的完整文本。
## [param finish_reason] 完成原因（如 "stop"）。
## [param usage] Token 用量字典。
## 无返回值。
## 删除条件：当生成完成回调不再需要在此子类中覆写时。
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


## LLM 请求错误回调：输出警告并进入错误退避状态。
## [param msg] 错误信息文本。
## 无返回值。
## 删除条件：当错误处理统一由基类管理时。
func _on_error(msg: String) -> void:
	super._on_error(msg)
	push_warning("核心观众 LLM 请求失败: %s" % msg)
	_enter_error_backoff()


## 进入错误退避状态，以 max_cooldown 作为退避时间启动计时器。
## 无参数，无返回值。
## 删除条件：当错误退避逻辑改为指数退避或统一错误策略时。
func _enter_error_backoff() -> void:
	_state = AudienceState.ERROR_BACKOFF
	if _cooldown_timer != null:
		_cooldown_timer.start(max_cooldown)


## 清洗 LLM 生成的文本：去除首尾空白、合并换行、移除首尾引号。
## [param raw_text] LLM 原始输出文本。
## 返回清洗后的弹幕字符串，可能为空。
## 删除条件：当文本清洗逻辑移至工具类或不再需要时。
func _sanitize_viewer_text(raw_text: String) -> String:
	var text := raw_text.strip_edges()
	text = text.replace("\n", " ")
	text = text.replace("\r", " ")
	if text.begins_with("\"") and text.ends_with("\"") and text.length() >= 2:
		text = text.substr(1, text.length() - 2).strip_edges()
	return text


## 按运行时记忆轮数上限裁剪对话历史，保留系统提示（索引 0）。
## 同时同步 history_str 缓存以保持一致性。
## 无参数，无返回值。
## 删除条件：当基类的上下文压缩机制足够且不再需要独立裁剪时。
func _trim_runtime_memory() -> void:
	var max_messages := maxi(1, max_memory_rounds) * 2 + 1
	while history.size() > max_messages:
		history.remove_at(1)
	if history_str.size() > 0:
		history_str.clear()
		for msg: LLMMessage in history:
			history_str.append(msg._to_string())
