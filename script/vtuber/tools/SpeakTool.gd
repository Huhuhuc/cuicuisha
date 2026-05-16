## 主播自驱语段输出工具。
## LLM 在一次响应中调用多次，每次生成一条独立语段。
## VtuberCharacter 收集所有 speak() 调用后按顺序假流式显示。
## 删除条件：当主播输出改为纯文本流式时。
class_name SpeakTool
extends "res://script/LLM/llm_tool.gd"

## 语段收集回调，由 VtuberCharacter 注册。
## 删除条件：当主播输出改为纯文本流式时。
var _on_speak: Callable = Callable()


## 构造工具实例。
## [param on_speak] 语段收集回调，签名为 (text: String) -> void。
## 删除条件：当主播输出改为纯文本流式时。
func _init(on_speak: Callable = Callable()) -> void:
	_on_speak = on_speak
	name = "speak"
	description = "输出一段直播语段。每次调用代表一段独立的发言，可以在一次响应中多次调用。"
	parameters = {
		"type": "object",
		"properties": {
			"text": {
				"type": "string",
				"description": "这段语段的完整文本内容。",
			},
		},
		"required": ["text"],
	}


## 工具执行：将语段文本通过回调传递给 VtuberCharacter。
## [param args] 工具参数（包含 text）。
## 返回执行结果字符串。
## 删除条件：当主播输出改为纯文本流式时。
func execute(args: Dictionary) -> String:
	var text := str(args.get("text", "")).strip_edges()
	if not text.is_empty() and _on_speak.is_valid():
		_on_speak.call(text)
	return "语段已记录"
