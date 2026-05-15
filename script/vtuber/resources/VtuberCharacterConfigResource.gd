## VTuber 角色配置资源，定义对话模型、控制模型和系统提示词。
## 由 VtuberCharacter 在初始化时加载，驱动两阶段 LLM 管线。
## 删除条件：当角色配置被合并到 VtuberCharacter 内联或配置系统重构时。
class_name VtuberCharacterConfigResource
extends Resource

## 对话阶段的默认系统提示词，定义角色的基本行为准则。
@export_multiline var default_system_prompt: String = "你是一个vtuber主播，正在直播的你需要尽可能聊日常内容，同时需要回应观众的评论。禁止在回复中使用括号包裹动作描写（如\"（笑）\"、\"（挥手）\"等），只输出纯对话文本。"

@export_group("Dialogue Model")
## 对话阶段使用的 LLM Provider 名称，对应 config/model_setting.cfg 中的注册名。
@export var dialogue_provider: String = ""
## 对话阶段使用的模型名称，如 "gpt-4o" / "deepseek-v4-chat"。
@export var dialogue_model: String = ""

@export_group("Control Model")
## 控制 LLM 的 Provider 名称，用于 Live2D 表情/动作分析。
@export var control_provider: String = "deepseek"
## 控制 LLM 的模型名称，用于 Function Calling 驱动 Live2D 参数。
@export var control_model: String = "deepseek-v4-flash"
## 控制 LLM 上下文中保留的历史对话轮数，范围 0-20。
@export_range(0, 20, 1) var context_rounds: int = 2
## 控制 LLM 的系统提示词，定义表情/动作分析的指令。
@export_multiline var control_system_prompt: String = ""
