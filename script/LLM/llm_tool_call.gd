## LLM 返回的单个工具调用，由响应解析生成。
##
## 包含调用 ID、函数名和解析后的参数字典。
## 执行完成后通过 [method to_result_message] 生成 OpenAI 格式的工具结果消息。
class_name LLMToolCall
extends RefCounted


## 调用唯一标识，用于关联工具结果。
var id: String = ""

## 工具类型，当前固定为 [function]。
var type: String = "function"

## 被调用的函数名称。
var function_name: String = ""

## 解析后的函数参数。
var function_arguments: Dictionary = {}


## 从 OpenAI 响应中的 [tool_calls] 项构造实例。
## [param d] 原始字典，包含 [id]、[type]、[function] 字段。
static func from_dict(d: Dictionary) -> LLMToolCall:
	var tc: LLMToolCall = LLMToolCall.new()
	tc.id = str(d.get("id", ""))
	tc.type = str(d.get("type", "function"))
	var fn: Dictionary = d.get("function", {})
	tc.function_name = str(fn.get("name", ""))
	var args_str: String = str(fn.get("arguments", "{}"))
	var json: JSON = JSON.new()
	if json.parse(args_str) == OK:
		tc.function_arguments = json.data
	return tc


## 生成 assistant 角色带 [tool_calls] 的消息，用于追加到历史。
func to_assistant_message() -> Dictionary:
	return {
		"role": "assistant",
		"tool_calls": [{
			"id": id,
			"type": type,
			"function": {
				"name": function_name,
				"arguments": JSON.stringify(function_arguments),
			}
		}]
	}


## 生成 [tool] 角色的结果消息。
## [param content] 工具执行结果文本。
func to_result_message(content: String) -> Dictionary:
	return {
		"role": "tool",
		"tool_call_id": id,
		"content": content,
	}
