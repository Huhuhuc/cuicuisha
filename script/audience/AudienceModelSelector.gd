class_name AudienceModelSelector
extends RefCounted

## 观众系统模型选择器，根据性能等级从 Provider 配置中筛选最优模型。
## 删除条件：当模型选择逻辑合并到 BaseAICharacter 或由全局策略管理器统一调度时。


## 根据最低性能等级从配置中筛选最优模型，返回包含 provider、model、performance_level 的字典。
## [param min_performance_level] 最低性能等级要求
## [param provider_settings_path] Provider 配置文件路径，默认空字符串使用全局配置
## 返回最优模型信息字典，无匹配时返回空字典。
## 删除条件：当模型选择逻辑合并到全局策略管理器时。
static func select_model_by_performance(min_performance_level: int, provider_settings_path: String = "") -> Dictionary:
	var parsed := ProviderManager.parse_config(provider_settings_path)
	var models: Dictionary = parsed.get("models", {})
	var best: Dictionary = {}
	for provider_name: String in models:
		var provider_models: Dictionary = models[provider_name]
		for model_name: String in provider_models:
			var model_data: Dictionary = provider_models[model_name]
			var level := int(model_data.get("performance_level", 1))
			if level < min_performance_level:
				continue
			if _is_better_candidate(best, provider_name, model_name, level):
				best = {
					"provider": provider_name,
					"model": model_name,
					"performance_level": level,
				}
	return best


## 选择模型并应用到指定角色。
## 角色已在场景树中时调用 switch_provider 进行带验证的切换；
## 未入树时（如 Manager.load_profiles 中 .new() 后直接调用）通过虚拟属性赋值，
## 因为此时 _llm autoload 尚未可用。
## [param character] 目标 AI 角色实例
## [param min_performance_level] 最低性能等级要求
## [param provider_settings_path] Provider 配置文件路径，默认空字符串使用全局配置
## 返回是否成功切换 Provider。
## 删除条件：当角色模型切换逻辑改为由角色自身管理时。
static func apply_to_character(character: BaseAICharacter, min_performance_level: int, provider_settings_path: String = "") -> bool:
	var selection := select_model_by_performance(min_performance_level, provider_settings_path)
	if selection.is_empty():
		return false
	if character.is_inside_tree():
		character.switch_provider(selection.provider, selection.model)
	else:
		character.set("current_provider", selection.provider)
		character.set("current_model", selection.model)
	return true


## 判断新候选模型是否优于当前最优，优先选性能等级最低（最经济）的，同等级按字典序。
## [param current] 当前最优候选字典
## [param provider_name] 候选 Provider 名称
## [param model_name] 候选模型名称
## [param level] 候选性能等级
## 返回候选是否更优。
## 删除条件：当选择策略改为可配置的排序/权重系统时。
static func _is_better_candidate(current: Dictionary, provider_name: String, model_name: String, level: int) -> bool:
	if current.is_empty():
		return true
	var current_level := int(current.get("performance_level", 999))
	if level != current_level:
		return level < current_level
	var current_key := "%s/%s" % [str(current.get("provider", "")), str(current.get("model", ""))]
	var next_key := "%s/%s" % [provider_name, model_name]
	return next_key < current_key
