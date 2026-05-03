## 对话消息数据类，同时提供 OpenAI 格式的静态工厂方法。
##
## 实例用于存储对话历史（role、content、token_count），
## 静态方法用于快速构造 OpenAI 格式消息字典（system、user、assistant、tool_result）。
class_name LLMMessage
extends RefCounted

## 消息角色（system / user / assistant / tool）。
var role: String
## 消息内容。
var content: String
## 该条消息的 token 数，由 API usage 填充。
var token_count: int


## 初始化消息。
##[param p_role] 角色
##[param p_content] 内容
##[param p_token] token 用量
func _init(p_role: String, p_content: String, p_token: int = 0) -> void:
	role = p_role
	content = p_content
	token_count = p_token


## 转换为 OpenAI 格式字典，用于发送请求。
func to_openai_dict() -> Dictionary:
	return {"role": role, "content": content}


## 供调试用的字符串表示。
func _to_string() -> String:
	return "[%s] %s (tokens: %d)" % [role, content, token_count]


# ============================================================
#  静态工厂方法（生成 OpenAI 格式消息字典）
# ============================================================

## 构造 system 角色消息。
## [param content] 系统指令文本。
static func system(content: String) -> Dictionary:
	return {"role": "system", "content": content}


## 构造 user 角色消息。
## [param content] 用户输入文本。
static func user(content: String) -> Dictionary:
	return {"role": "user", "content": content}


## 构造 assistant 角色消息。
## [param content] 助手回复文本。
static func assistant(content: String) -> Dictionary:
	return {"role": "assistant", "content": content}


## 构造 tool 角色的结果消息。
## [param tool_call_id] 对应的工具调用 ID。
## [param content] 工具执行结果。
static func tool_result(tool_call_id: String, content: String) -> Dictionary:
	return {"role": "tool", "tool_call_id": tool_call_id, "content": content}
