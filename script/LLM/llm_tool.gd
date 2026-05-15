## LLM Function Calling 的工具基类。
##
## 所有自定义工具必须继承此类，在 [method _init] 中设置 [member name]、[member description]、
## [member parameters]，并重写 [method execute]。
##
## 删除条件：当 Function Calling 机制被移除或替换为其他工具调用协议时。
class_name LLMTool
extends RefCounted
##
## 使用示例：
## [codeblock]
## class_name WeatherTool
## extends LLMTool
##
## func _init() -> void:
##     name = "get_weather"
##     description = "获取指定城市的天气"
##     parameters = {
##         "type": "object",
##         "properties": {"city": {"type": "string", "description": "城市名"}},
##         "required": ["city"]
##     }
##
## func execute(args: Dictionary) -> String:
##     var city: String = args.get("city", "")
##     return "晴天，25°C"
## [/codeblock]


## 工具函数名称，LLM 调用时使用此名称。
var name: String = ""

## 工具的功能描述，帮助 LLM 判断何时调用。
var description: String = ""

## 参数的 JSON Schema 定义。
var parameters: Dictionary = {}

## 是否请求 Provider 使用严格工具参数校验。
var strict: bool = false


## 执行工具调用。子类必须重写此方法。
## [param args] LLM 传入的参数字典。
## 返回工具执行结果文本。基类默认实现输出错误并返回空字符串。
## 删除条件：当工具执行接口签名变更时。
func execute(_args: Dictionary) -> String:
	push_error("LLMTool.execute() 未重写: " + name)
	return ""


## 将工具定义序列化为 OpenAI [tools] 数组项格式。
## 返回包含 type 和 function 两个键的字典。
## 删除条件：当工具序列化格式不再采用 OpenAI 标准时。
func to_dict() -> Dictionary:
	var tool_dict := {
		"type": "function",
		"function": {
			"name": name,
			"description": description,
			"parameters": parameters,
		}
	}
	if strict:
		tool_dict["function"]["strict"] = true
	return tool_dict
