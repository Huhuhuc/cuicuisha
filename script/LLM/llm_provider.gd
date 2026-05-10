## Provider 管理器，负责模型提供商的注册、查询与配置管理。
##
## 管理多个 Provider（如 DeepSeek、OpenRouter），每个 Provider 下可挂载多个模型。
## 支持运行时动态注册/注销 Provider 和查询模型配置。
## 所有 Provider 均走 OpenAI 兼容 /chat/completions 接口格式。
##
## 删除条件：当 LLM 接入层重构为统一的插件/适配器架构，不再需要手动 Provider 管理时。
class_name ProviderManager
extends RefCounted


# ============================================================
#  内部类：模型配置
# ============================================================

## 单个模型的配置数据，包含性能等级和上下文窗口。
## 删除条件：当模型配置结构变更（如增加新字段导致旧结构不兼容）时需同步更新。
class ModelConfig:
	extends RefCounted

	## 模型名称。
	var name: String = ""
	## 性能等级（1-5，数字越大越强）。
	var performance_level: int = 1
	## 模型上下文窗口大小（token 数），作为硬限制安全网。
	var max_context: int = 128000


# ============================================================
#  内部类：Provider 配置
# ============================================================

## 单个 Provider 的配置数据，包含 API 连接信息和旗下的模型列表。
## 删除条件：当 Provider 配置结构变更（如增加认证方式导致旧结构不兼容）时需同步更新。
class ProviderConfig:
	extends RefCounted

	## Provider 名称（如 "openai"、"deepseek"）。
	var name: String = ""
	## API 基础地址，游戏开始时从配置文件加载。
	var base_url: String = ""
	## API 密钥，游戏开始时从配置文件加载。
	var api_key: String = ""
	## 模型字典 {model_name: ModelConfig}。
	var models: Dictionary = {}
	## 默认模型名称。
	var default_model: String = ""


# ============================================================
#  Provider 注册表
# ============================================================

## 已注册的 provider 字典 {name: ProviderConfig}
var _providers: Dictionary = {}

## 全局默认 provider 名称
var _default_provider: String = ""


## 注册一个 provider，同名覆盖（热更新配置）。返回是否成功。
## [param config] ProviderConfig 实例，name 不能为空。
## 返回 [true] 注册成功，[false] 表示名称为空。
## 删除条件：当 Provider 注册机制被重构为声明式或自动发现方式时。
func register_provider(config: ProviderConfig) -> bool:
	if config.name == "":
		push_error("Provider 名称不能为空")
		return false
	_providers[config.name] = config
	return true


## 注销一个 provider。若为默认 provider 则同时清空默认值。
## [param name] 要注销的 provider 名称。
## 返回 [true] 注销成功，[false] 表示名称不存在。
## 删除条件：当不再需要运行时动态注销 Provider 时。
func unregister_provider(name: String) -> bool:
	if not _providers.has(name):
		return false
	_providers.erase(name)
	if _default_provider == name:
		_default_provider = ""
	return true


## 获取指定 provider 的配置，未找到返回 null。
## [param name] provider 名称。
## 返回匹配的 [ProviderConfig]，不存在则返回 [null]。
## 删除条件：当 Provider 查询机制变更时。
func get_provider(name: String) -> ProviderConfig:
	if _providers.has(name):
		return _providers[name]
	return null


## 返回所有已注册 provider 的名称列表。
## 删除条件：当 Provider 列表查询不再需要时。
func list_providers() -> PackedStringArray:
	var names: PackedStringArray = []
	for key: String in _providers:
		names.append(key)
	return names


## 设置全局默认 provider。
## [param name] 要设为默认的 provider 名称，必须已注册。
## 返回 [true] 设置成功，[false] 表示名称未注册。
## 删除条件：当默认 Provider 选择机制变更（如改为按模型自动路由）时。
func set_default_provider(name: String) -> bool:
	if not _providers.has(name):
		push_error("Provider '%s' 未注册" % name)
		return false
	_default_provider = name
	return true


## 获取全局默认 provider 名称。
## 返回默认 provider 名称字符串，未设置时返回空字符串。
## 删除条件：当默认 Provider 查询机制变更时。
func get_default_provider() -> String:
	return _default_provider


## 返回指定 provider 下的所有模型名称。
## [param provider_name] provider 名称。
## 返回模型名称数组，Provider 不存在时返回空数组。
## 删除条件：当模型列表查询不再需要时。
func list_models(provider_name: String) -> PackedStringArray:
	var p: ProviderConfig = get_provider(provider_name)
	if p == null:
		return []
	var names: PackedStringArray = []
	for key: String in p.models:
		names.append(key)
	return names


## 获取指定 provider 下指定模型的配置，未找到返回 null。
## [param provider_name] provider 名称。
## [param model_name] 模型名称。
## 返回匹配的 [ModelConfig]，不存在则返回 [null]。
## 删除条件：当模型配置查询机制变更时。
func get_model_config(provider_name: String, model_name: String) -> ModelConfig:
	var p: ProviderConfig = get_provider(provider_name)
	if p == null:
		return null
	if p.models.has(model_name):
		return p.models[model_name]
	return null


## 获取指定 provider 的默认模型名称。
## [param provider_name] provider 名称。
## 返回默认模型名称字符串，Provider 不存在时返回空字符串。
## 删除条件：当默认模型查询机制变更时。
func get_default_model(provider_name: String) -> String:
	var p: ProviderConfig = get_provider(provider_name)
	if p == null:
		return ""
	return p.default_model


# ============================================================
#  配置文件加载
# ============================================================

## 公开配置文件路径。
const PUBLIC_CFG: String = "res://config/model_setting.cfg"

## 密钥配置文件路径。
const SECRETS_CFG: String = "res://config/model_secrets.local.cfg"


## 解析公开配置文件，返回结构化数据，无副作用。
## [param path] 配置文件路径，默认 PUBLIC_CFG。
## 返回包含以下键的 Dictionary：default_provider、max_concurrent、
## providers（{name: {"base_url", "default_model"}}）、
## models（{pname: {mname: {"performance_level", "max_context"}}}）。
## 加载失败返回空 Dictionary。
## 删除条件：当配置文件格式变更或改用其他配置加载方案（如 Resource）时。
static func parse_config(path: String = "") -> Dictionary:
	if path == "":
		path = PUBLIC_CFG
	var config: ConfigFile = ConfigFile.new()
	if config.load(path) != OK:
		return {}

	var result: Dictionary = {}
	result["default_provider"] = config.get_value("settings", "default_provider", "")
	result["max_concurrent"] = config.get_value("settings", "max_concurrent", 3)

	# 收集所有 [provider.*] 段
	var providers: Dictionary = {}
	for sec: String in config.get_sections():
		if sec.begins_with("provider."):
			var pname: String = sec.substr("provider.".length())
			providers[pname] = {
				"base_url": config.get_value(sec, "base_url", ""),
				"default_model": config.get_value(sec, "default_model", ""),
			}
	result["providers"] = providers

	# 收集所有 [pname.mname] 段
	var models: Dictionary = {}
	for sec: String in config.get_sections():
		if sec == "settings" or sec.begins_with("provider."):
			continue
		var dot_idx: int = sec.find(".")
		if dot_idx == -1:
			continue
		var pname: String = sec.substr(0, dot_idx)
		var mname: String = sec.substr(dot_idx + 1)
		if not models.has(pname):
			models[pname] = {}
		models[pname][mname] = {
			"performance_level": config.get_value(sec, "performance_level", 1),
			"max_context": config.get_value(sec, "max_context", 128000),
		}
	result["models"] = models
	return result


## 从配置文件加载所有 provider 和模型，并合并密钥。
## [param on_settings_loaded] 回调，签名为 [(max_concurrent: int) -> void]，用于将全局设置回传给调用者。
## 返回 [true] 加载成功，[false] 表示配置文件读取失败或未注册任何 Provider。
## 删除条件：当配置加载方式重构（如改为 Resource 或 JSON）时。
func load_from_config(on_settings_loaded: Callable = Callable()) -> bool:
	var parsed: Dictionary = ProviderManager.parse_config(PUBLIC_CFG)
	if parsed.is_empty():
		printerr("加载配置文件 %s 失败，请检查文件是否存在。" % PUBLIC_CFG)
		return false

	# 回传全局设置
	var default_provider: String = parsed.get("default_provider", "")
	var max_concurrent: int = parsed.get("max_concurrent", 3)
	if on_settings_loaded.is_valid():
		on_settings_loaded.call(max_concurrent)

	# 注册 provider
	var parsed_providers: Dictionary = parsed.get("providers", {})
	for pname: String in parsed_providers:
		var pdata: Dictionary = parsed_providers[pname]
		var pcfg: ProviderConfig = ProviderConfig.new()
		pcfg.name = pname
		pcfg.base_url = pdata.get("base_url", "")
		pcfg.default_model = pdata.get("default_model", "")
		register_provider(pcfg)

	# 注册 model
	var parsed_models: Dictionary = parsed.get("models", {})
	for pname: String in parsed_models:
		var pcfg: ProviderConfig = get_provider(pname)
		if pcfg == null:
			push_warning("模型数据引用了未注册的 provider '%s'" % pname)
			continue
		for mname: String in parsed_models[pname]:
			var mdata: Dictionary = parsed_models[pname][mname]
			var mcfg: ModelConfig = ModelConfig.new()
			mcfg.name = mname
			mcfg.performance_level = mdata.get("performance_level", 1)
			mcfg.max_context = mdata.get("max_context", 128000)
			pcfg.models[mname] = mcfg

	# 加载密钥文件，合并 api_key
	var secrets: ConfigFile = ConfigFile.new()
	if secrets.load(SECRETS_CFG) == OK:
		for sec: String in secrets.get_sections():
			if sec.begins_with("provider."):
				var pname: String = sec.substr("provider.".length())
				var pcfg: ProviderConfig = get_provider(pname)
				if pcfg != null:
					pcfg.api_key = secrets.get_value(sec, "api_key", "")
				else:
					push_warning("密钥文件中引用了未注册的 provider '%s'，跳过" % pname)
	else:
		printerr("密钥文件 %s 加载失败，请创建并填入 api_key。" % SECRETS_CFG)

	# 设置默认 provider
	if default_provider != "":
		set_default_provider(default_provider)

	# 校验
	var provider_names: PackedStringArray = list_providers()
	if provider_names.is_empty():
		printerr("未注册任何 provider，请检查 %s 配置。" % PUBLIC_CFG)
		return false
	for pname: String in provider_names:
		var pcfg: ProviderConfig = get_provider(pname)
		if pcfg.api_key == "":
			push_warning("Provider '%s' 未配置 api_key，请在 %s 中填写。" % [pname, SECRETS_CFG])

	return true
