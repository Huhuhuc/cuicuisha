@tool
class_name RankedViewerCharacter
extends BaseAICharacter

## LLM 驱动的榜上观众人格。
## 每个实例代表一个持久粉丝，独立保存 prompt、history、memory 和 wallet。
## 删除条件：当榜上观众机制被移除或合并到统一观众角色系统时。

## 榜上观众 LLM 响应完成时发射，携带解析后的行动结果。
## [param result] 观众行动结果（消息、SC、礼物、关注等）。
signal audience_result_ready(result: AudienceEventResult)


## 观众的唯一标识
@export var viewer_id: String = ""

## 观众显示名称，直播间展示用。
@export var display_name: String = "榜上观众"
@export_multiline var persona_prompt: String = ""
@export_multiline var speech_style: String = ""
@export_multiline var relationship_to_anchor: String = ""
@export_multiline var memory_summary: String = ""
@export var message_priority: int = 15
@export var tool_failure_backoff_seconds: float = 2.0

var wallet: RankedViewerWallet = RankedViewerWallet.new()
var _pending_tool_action: RankedViewerAction = null
var tool_failure_count: int = 0
var _tool_failure_backoff_until_msec: int = 0


## 初始化榜上观众角色：构建系统提示词并调用父类就绪逻辑。
## 编辑器模式下跳过运行时初始化。
## 删除条件：当 _ready 生命周期不再需要额外初始化时。
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = _build_system_prompt()
	_register_audience_tool()
	super._ready()


## 向榜上观众角色提交一个观众事件，触发 LLM 生成行动。
## [param event] 观众事件（弹幕、礼物、SC 等）。
## [param budget_labels] 钱包状态语义标签字典。
## [param priority] 请求优先级，-1 使用默认 message_priority。
## 删除条件：当榜上观众事件提交接口被重构为统一事件总线时。
func submit_audience_event(event: AudienceEvent, budget_labels: Dictionary, priority: int = -1) -> void:
	if Time.get_ticks_msec() < _tool_failure_backoff_until_msec:
		return
	var request_priority := message_priority if priority < 0 else priority
	var context := event.to_llm_context()
	context["budget"] = budget_labels
	context["memory_summary"] = memory_summary
	var user_message := ""
	if event.livestream_context != "":
		user_message += "当前直播间状态：%s\n" % event.livestream_context
	user_message += JSON.stringify(context)
	_pending_tool_action = null
	send_message(
		user_message,
		request_priority,
		false,
		true
	)


## LLM 响应流式完成后回调，发布工具提交的行动意图。
## [param full_text] LLM 完整输出文本。
## [param finish_reason] 停止原因（stop / length / tool_calls 等）。
## [param usage] token 用量字典。
## 删除条件：当流式完成回调改为统一事件分发时。
func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	# 工具未调用时尝试从纯文本 JSON 回退解析
	if _pending_tool_action == null:
		var fallback := RankedViewerAction.from_json_text(full_text)
		if fallback.valid:
			_pending_tool_action = fallback
		else:
			_record_tool_failure("榜上观众 LLM 未调用工具且 JSON 回退解析失败: %s | 输出: %s" % [fallback.error_message, full_text.left(120)])
			return
	var action := _pending_tool_action
	_pending_tool_action = null
	tool_failure_count = 0
	_tool_failure_backoff_until_msec = 0
	_apply_memory_update(action.memory_update)
	var result := _action_to_result(action)
	if result != null:
		audience_result_ready.emit(result)


## 拼接 persona、speech_style、relationship 与记忆摘要，附加强制 Tool Call 指令和示例。
## 删除条件：当系统提示词构建逻辑迁移到外部资源或配置驱动时。
func _build_system_prompt() -> String:
	return "%s\n%s\n%s\n当前记忆摘要：%s\n你必须且只能调用 submit_ranked_viewer_action 工具提交行动意图，禁止输出普通文本、解释或 markdown。action_type 只能是 none、message、gift、sc、follow；即使决定沉默也必须提交 none。message/gift/sc/follow 必须给出直播间可显示的短文本，预算紧张时优先降级为 message 或 follow。不用的字段填空字符串或 0。\n示例：{\"action_type\":\"message\",\"message\":\"哈哈说得对\",\"gift_id\":\"\",\"amount_intent\":0,\"sc_speech_act\":\"\",\"memory_update\":\"觉得主播今天状态不错\",\"reason\":\"认同主播观点\"}" % [
		persona_prompt,
		speech_style,
		relationship_to_anchor,
		memory_summary,
	]


## 将 LLM 输出的 memory_update 字段写入角色记忆摘要。
## 空白文本会被忽略，不覆盖已有记忆。
## [param update_text] LLM 输出的新记忆摘要文本。
## 删除条件：当记忆管理迁移到独立的 MemoryStore 类时。
func _apply_memory_update(update_text: String) -> void:
	var trimmed := update_text.strip_edges()
	if trimmed.is_empty():
		return
	memory_summary = trimmed


## 注册榜上观众行动提交工具。
## 删除条件：当工具注册改为声明式配置时。
func _register_audience_tool() -> void:
	remove_tool(SubmitRankedViewerActionTool.TOOL_NAME)
	register_tool(SubmitRankedViewerActionTool.new(Callable(self, "_on_ranked_viewer_tool_action")))


## 接收工具生成的榜上观众行动意图。
## 删除条件：当工具执行结果改由统一 Action Store 承载时。
func _on_ranked_viewer_tool_action(action: RankedViewerAction) -> void:
	_pending_tool_action = action


## 将解析后的行动意图转换为 AudienceEventResult 工厂调用。
## 支持 message / sc / gift / follow 四种行动类型，未知类型返回 null。
## [param action] 已解析的行动意图对象。
## 删除条件：当行动转换逻辑迁移到独立的 ActionMapper 时。
func _action_to_result(action: RankedViewerAction) -> AudienceEventResult:
	match action.action_type:
		"none":
			return null
		"message":
			return AudienceEventResult.ranked_viewer_message(display_name, action.message, viewer_id, message_priority)
		"sc":
			return AudienceEventResult.ranked_viewer_sc(display_name, action.message, viewer_id, action.amount_intent, message_priority)
		"gift":
			return AudienceEventResult.ranked_viewer_gift(display_name, action.message, viewer_id, action.gift_id, action.amount_intent, message_priority)
		"follow":
			return AudienceEventResult.ranked_viewer_follow(display_name, action.message, viewer_id, message_priority)
		_:
			return null


## 记录工具调用协议失败并进入短退避，下一轮调度可继续恢复。
## 删除条件：当 LLM 请求层支持强制工具失败自动重试时。
func _record_tool_failure(message: String) -> void:
	tool_failure_count += 1
	_tool_failure_backoff_until_msec = Time.get_ticks_msec() + int(tool_failure_backoff_seconds * 1000.0)
	if LLM.log_level >= LLM.LogLevel.SIMPLE:
		print(message)
