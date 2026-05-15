## 对话消息数据类，同时提供 OpenAI 格式的静态工厂方法。
##
## 实例用于存储对话历史（role、content、token_count），
## 静态方法用于快速构造 OpenAI 格式消息字典（system、user、assistant、tool_result）。
##
## 删除条件：当消息格式迁移为非 OpenAI 标准（如自定义协议）且不再需要字典序列化时。
class_name LLMMessage
extends RefCounted

## 消息角色（system / user / assistant / tool）。
var role: String
## 消息内容。
var content: String
## 该条消息的 token 数，由 API usage 填充。
var token_count: int
## DeepSeek reasoner 模型的推理内容，重入时必须传回。
var reasoning_content: String = ""


## 初始化消息。
## [param p_role] 消息角色（system / user / assistant / tool）。
## [param p_content] 消息内容文本。
## [param p_token] 该条消息的 token 数，默认 0。
## 删除条件：当消息数据结构变更导致构造参数不同时。
func _init(p_role: String, p_content: String, p_token: int = 0) -> void:
	role = p_role
	content = p_content
	token_count = p_token


## 转换为 OpenAI 格式字典，用于发送请求。
## 返回包含 role 和 content 的字典。
## 删除条件：当消息序列化格式不再采用 OpenAI 标准时。
func to_openai_dict() -> Dictionary:
	var dict: Dictionary = {"role": role, "content": content}
	if role == "assistant" and reasoning_content != "":
		dict["reasoning_content"] = reasoning_content
	return dict


## 供调试用的字符串表示。
## 返回格式为 "[role] content (tokens: n)" 的字符串。
## 删除条件：当调试输出格式变更或改用其他序列化方式时。
func _to_string() -> String:
	return "[%s] %s (tokens: %d)" % [role, content, token_count]


# ============================================================
#  静态工厂方法（生成 OpenAI 格式消息字典）
# ============================================================

## 构造 system 角色消息。
## [param p_content] 系统指令文本。
## 返回 OpenAI 格式的 system 消息字典。
## 删除条件：当消息格式不再采用 OpenAI 标准时。
static func system(p_content: String) -> Dictionary:
	return {"role": "system", "content": p_content}


## 构造 user 角色消息。
## [param p_content] 用户输入文本。
## 返回 OpenAI 格式的 user 消息字典。
## 删除条件：当消息格式不再采用 OpenAI 标准时。
static func user(p_content: String) -> Dictionary:
	return {"role": "user", "content": p_content}


## 构造 assistant 角色消息。
## [param p_content] 助手回复文本。
## 返回 OpenAI 格式的 assistant 消息字典。
## 删除条件：当消息格式不再采用 OpenAI 标准时。
static func assistant(p_content: String) -> Dictionary:
	return {"role": "assistant", "content": p_content}


## 构造 tool 角色的结果消息。
## [param tool_call_id] 对应的工具调用 ID。
## [param p_content] 工具执行结果。
## 返回 OpenAI 格式的 tool 消息字典。
## 删除条件：当消息格式不再采用 OpenAI 标准时。
static func tool_result(tool_call_id: String, p_content: String) -> Dictionary:
	return {"role": "tool", "tool_call_id": tool_call_id, "content": p_content}
