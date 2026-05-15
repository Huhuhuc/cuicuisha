@tool
class_name AudienceGroupCharacter
extends "res://script/vtuber/BaseCharacterLLM.gd"

## LLM 驱动的观众群体角色。
## 一个实例代表一类观众的群体意识，不代表单个用户。
## 删除条件：当观众群体机制被移除或合并到统一观众角色系统时。

## 观众群体 LLM 响应完成时发射，携带解析后的行动结果。
## [param result] 群体行动结果（弹幕消息、情绪等）。
signal audience_result_ready(result: AudienceEventResult)

@export var group_id: String = ""
@export var display_name: String = "观众群体"
@export_multiline var persona_prompt: String = ""
@export_multiline var preference_prompt: String = ""
@export var message_priority: int = 5
@export var tool_failure_backoff_seconds: float = 2.0

var _pending_tool_result: AudienceEventResult = null
var tool_failure_count: int = 0
var _tool_failure_backoff_until_msec: int = 0


## 初始化群体角色：构建系统提示词并调用父类就绪逻辑。
## 编辑器模式下跳过运行时初始化。
## 删除条件：当 _ready 生命周期不再需要额外初始化时。
func _ready() -> void:
	if Engine.is_editor_hint():
		return
	system_prompt = _build_system_prompt()
	_register_audience_tool()
	super._ready()


## 向群体角色提交一个观众事件，触发 LLM 生成群体反应。
## [param event] 观众事件（弹幕、礼物、SC 等）。
## [param priority] 请求优先级，-1 表示使用默认 message_priority。
## 删除条件：当群体事件提交接口被重构为统一事件总线时。
func submit_audience_event(event: AudienceEvent, priority: int = -1) -> void:
	if Time.get_ticks_msec() < _tool_failure_backoff_until_msec:
		return
	var request_priority := message_priority if priority < 0 else priority
	_pending_tool_result = null
	send_message(
		JSON.stringify(event.to_llm_context()),
		request_priority,
		SubmitAudienceGroupReactionTool.TOOL_NAME,
		true
	)


## LLM 响应流式完成后回调，发布工具提交的群体反应。
## [param full_text] LLM 完整输出文本。
## [param finish_reason] 停止原因（stop / length / tool_calls 等）。
## [param usage] token 用量字典。
## 删除条件：当流式完成回调改为统一事件分发时。
func _on_complete(full_text: String, finish_reason: String, usage: Dictionary) -> void:
	super._on_complete(full_text, finish_reason, usage)
	if _pending_tool_result == null:
		_record_tool_failure("观众群体 LLM 未调用 submit_audience_group_reaction，已丢弃本轮输出: %s" % full_text.left(120))
		return
	tool_failure_count = 0
	_tool_failure_backoff_until_msec = 0
	audience_result_ready.emit(_pending_tool_result)
	_pending_tool_result = null


## 拼接 persona_prompt 与 preference_prompt，附加强制 Tool Call 指令。
## 删除条件：当系统提示词构建逻辑迁移到外部资源或配置驱动时。
func _build_system_prompt() -> String:
	return "%s\n%s\n你必须调用 submit_audience_group_reaction 工具提交群体反应，禁止输出普通文本、解释或 markdown。sample_messages 必须包含 2-5 条非空短弹幕，每条像真实直播间观众发言，不要编号，不要写候选说明。" % [
		persona_prompt,
		preference_prompt,
	]


## 注册群体反应提交工具。
## 删除条件：当工具注册改为声明式配置时。
func _register_audience_tool() -> void:
	remove_tool(SubmitAudienceGroupReactionTool.TOOL_NAME)
	register_tool(SubmitAudienceGroupReactionTool.new(display_name, group_id, Callable(self, "_on_group_tool_result")))


## 接收工具生成的群体反应结果。
## 删除条件：当工具执行结果改由统一 Action Store 承载时。
func _on_group_tool_result(result: AudienceEventResult) -> void:
	_pending_tool_result = result


## 记录工具调用协议失败并进入短退避，下一轮 tick 仍可恢复调度。
## 删除条件：当 LLM 请求层支持强制工具失败自动重试时。
func _record_tool_failure(message: String) -> void:
	tool_failure_count += 1
	_tool_failure_backoff_until_msec = Time.get_ticks_msec() + int(tool_failure_backoff_seconds * 1000.0)
	print(message)
