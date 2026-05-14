extends GutTest

const COVERED_SCRIPTS: Array[String] = [
	"res://script/LLM/llm_message.gd",
	"res://script/LLM/llm_provider.gd",
	"res://script/LLM/llm_tool.gd",
	"res://script/LLM/llm_tool_call.gd",
]


func test_message_factories_match_openai_shape() -> void:
	assert_eq_deep(LLMMessage.system("sys"), {"role": "system", "content": "sys"})
	assert_eq_deep(LLMMessage.user("hello"), {"role": "user", "content": "hello"})
	assert_eq_deep(LLMMessage.assistant("reply"), {"role": "assistant", "content": "reply"})
	assert_eq_deep(LLMMessage.tool_result("call_1", "ok"), {
		"role": "tool",
		"tool_call_id": "call_1",
		"content": "ok",
	})


func test_provider_registry_tracks_default_and_models() -> void:
	var manager := ProviderManager.new()
	var provider := ProviderManager.ProviderConfig.new()
	provider.name = "local"
	provider.default_model = "chat"
	var model := ProviderManager.ModelConfig.new()
	model.name = "chat"
	model.max_context = 256
	provider.models["chat"] = model

	assert_true(manager.register_provider(provider))
	assert_true(manager.set_default_provider("local"))
	assert_eq(manager.get_default_provider(), "local")
	assert_has(manager.list_providers(), "local")
	assert_has(manager.list_models("local"), "chat")
	assert_eq(manager.get_model_config("local", "chat").max_context, 256)
	assert_true(manager.unregister_provider("local"))
	assert_eq(manager.get_default_provider(), "")


func test_parse_config_collects_provider_and_model_sections() -> void:
	var config := ConfigFile.new()
	config.set_value("settings", "default_provider", "local")
	config.set_value("settings", "max_concurrent", 7)
	config.set_value("provider.local", "base_url", "http://127.0.0.1:9")
	config.set_value("provider.local", "default_model", "chat")
	config.set_value("local.chat", "performance_level", 4)
	config.set_value("local.chat", "max_context", 4096)
	var path := "user://provider_parse_test.cfg"
	assert_eq(config.save(path), OK)

	var parsed := ProviderManager.parse_config(path)

	assert_eq(parsed.default_provider, "local")
	assert_eq(parsed.max_concurrent, 7)
	assert_eq(parsed.providers.local.base_url, "http://127.0.0.1:9")
	assert_eq(parsed.models.local.chat.performance_level, 4)
	assert_eq(parsed.models.local.chat.max_context, 4096)


func test_tool_contract_serializes_function_definition() -> void:
	var tool := LLMTool.new()
	tool.name = "noop"
	tool.description = "No operation"
	tool.parameters = {"type": "object", "properties": {}}

	var serialized := tool.to_dict()

	assert_eq(serialized.type, "function")
	assert_eq(serialized.function.name, "noop")
	assert_eq(serialized.function.description, "No operation")
	assert_eq_deep(serialized.function.parameters, tool.parameters)


func test_tool_call_parses_arguments_and_serializes_results() -> void:
	var tool_call := LLMToolCall.from_dict({
		"id": "call_1",
		"type": "function",
		"function": {
			"name": "set_expression",
			"arguments": "{\"expression_id\":\"exp_03\"}",
		},
	})

	assert_eq(tool_call.id, "call_1")
	assert_eq(tool_call.function_name, "set_expression")
	assert_eq(tool_call.function_arguments.expression_id, "exp_03")
	assert_eq(tool_call.to_result_message("done").tool_call_id, "call_1")
	assert_string_contains(tool_call.to_assistant_message().tool_calls[0].function.arguments, "exp_03")
