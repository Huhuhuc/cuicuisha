## VTuber 角色配置资源，定义对话模型、控制模型和系统提示词。
## 由 VtuberCharacter 在初始化时加载，驱动两阶段 LLM 管线。
## 删除条件：当角色配置被合并到 VtuberCharacter 内联或配置系统重构时。
class_name VtuberCharacterConfigResource
extends Resource

## 对话阶段的默认系统提示词，定义角色的基本行为准则。
@export_multiline var default_system_prompt: String = "你是一个vtuber主播，正在直播的你需要尽可能聊日常内容，同时需要回应观众的评论。禁止在回复中使用括号包裹动作描写（如\"（笑）\"、\"（挥手）\"等），只输出纯对话文本。"

@export_group("Dialogue Model")
## 对话阶段使用的 LLM Provider 名称，对应 config/model_setting.cfg 中的注册名。
## 空字符串时回退到全局默认 Provider（[code]default_provider[/code] 配置项）。
@export var dialogue_provider: String = ""
## 对话阶段使用的模型名称，如 [code]"gpt-4o"[/code] / [code]"deepseek-v4-chat"[/code]。
## 空字符串时回退到 Provider 的默认模型（[code]default_model[/code] 配置项）。
@export var dialogue_model: String = ""

@export_group("Control Model")
## 控制 LLM 的 Provider 名称，用于 Live2D 表情/动作分析。
## 控制 LLM 需要支持 Function Calling，驱动 [code]set_expression[/code] / [code]set_motion[/code] / [code]set_parameters[/code] 三个工具。
@export var control_provider: String = "deepseek"
## 控制 LLM 的模型名称，用于 Function Calling 驱动 Live2D 参数。
## 模型需支持 OpenAI 兼容的 function calling 协议。
@export var control_model: String = "deepseek-v4-flash"
## 控制 LLM 上下文中保留的历史对话轮数，范围 0-20。
## [code]0[/code] 无历史（仅当前对话），推荐 [code]2-5[/code] 平衡效果与 token 消耗，[code]20[/code] 为上限但 token 开销较大。
@export_range(0, 20, 1) var context_rounds: int = 2
## 控制 LLM 的系统提示词，定义表情/动作分析的指令。
@export_multiline var control_system_prompt: String = ""

@export_group("Stream Content")
## 直播内容描述，定义主播本次直播的话题、活动、状态。
## 开播前由场景或 UI 注入。当前为纯文本，后续扩展为独立 StreamContentResource。
## 删除条件：当迁移到独立 StreamContentResource 时。
@export_multiline var stream_content: String = ""

@export_group("Gift Response")
## 谢礼物/SC 的系统提示词。生成简短感谢语，1-2 句话。
## 删除条件：当谢礼物 prompt 改为动态构建时。
@export_multiline var gift_response_prompt: String = "你是一个 VTuber 主播，正在感谢观众的支持。用简短自然的语气表达感谢，1-2 句话即可。不要使用括号包裹动作描写。"
