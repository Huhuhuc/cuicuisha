## Provider 管理器，负责模型提供商的注册、查询与配置管理。
##
## 管理多个 Provider（如 DeepSeek、OpenRouter），每个 Provider 下可挂载多个模型。
## 支持运行时动态注册/注销 Provider 和查询模型配置。
## 所有 Provider 均走 OpenAI 兼容 /chat/completions 接口格式。
class_name ProviderManager
extends RefCounted


# ============================================================
#  内部类：模型配置
# ============================================================

## 单个模型的配置数据，包含性能等级和上下文窗口。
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
func register_provider(config: ProviderConfig) -> bool:
	if config.name == "":
		push_error("Provider 名称不能为空")
		return false
	_providers[config.name] = config
	return true


## 注销一个 provider。若为默认 provider 则同时清空默认值。
## [param name] 要注销的 provider 名称。
## 返回是否成功（不存在则返回 false）。
func unregister_provider(name: String) -> bool:
	if not _providers.has(name):
		return false
	_providers.erase(name)
	if _default_provider == name:
		_default_provider = ""
	return true


## 获取指定 provider 的配置，未找到返回 null。
## [param name] provider 名称。
func get_provider(name: String) -> ProviderConfig:
	if _providers.has(name):
		return _providers[name]
	return null


## 返回所有已注册 provider 的名称列表。
func list_providers() -> PackedStringArray:
	var names: PackedStringArray = []
	for key: String in _providers:
		names.append(key)
	return names


## 设置全局默认 provider。
## [param name] 要设为默认的 provider 名称，必须已注册。
## 返回是否成功。
func set_default_provider(name: String) -> bool:
	if not _providers.has(name):
		push_error("Provider '%s' 未注册" % name)
		return false
	_default_provider = name
	return true


## 获取全局默认 provider 名称。
func get_default_provider() -> String:
	return _default_provider


## 返回指定 provider 下的所有模型名称。
## [param provider_name] provider 名称。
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
func get_model_config(provider_name: String, model_name: String) -> ModelConfig:
	var p: ProviderConfig = get_provider(provider_name)
	if p == null:
		return null
	if p.models.has(model_name):
		return p.models[model_name]
	return null


## 获取指定 provider 的默认模型名称。
## [param provider_name] provider 名称。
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


## 从配置文件加载所有 provider 和模型，并合并密钥。
## [param on_settings_loaded] 回调，签名为 [(max_concurrent: int) -> void]，用于将全局设置回传给调用者。
## 返回是否成功加载。
func load_from_config(on_settings_loaded: Callable = Callable()) -> bool:
	var config: ConfigFile = ConfigFile.new()

	# 加载公开配置
	if config.load(PUBLIC_CFG) != OK:
		printerr("加载配置文件 %s 失败，请检查文件是否存在。" % PUBLIC_CFG)
		return false

	# 读取全局设置
	var default_provider: String = config.get_value("settings", "default_provider", "")
	var max_concurrent: int = config.get_value("settings", "max_concurrent", 3)
	if on_settings_loaded.is_valid():
		on_settings_loaded.call(max_concurrent)

	# 第一遍：注册所有 [provider.*] section
	for sec: String in config.get_sections():
		if sec.begins_with("provider."):
			var pname: String = sec.substr("provider.".length())
			var pcfg: ProviderConfig = ProviderConfig.new()
			pcfg.name = pname
			pcfg.base_url = config.get_value(sec, "base_url", "")
			pcfg.default_model = config.get_value(sec, "default_model", "")
			register_provider(pcfg)

	# 第二遍：注册所有 [provider_name.model_name] section 为 ModelConfig
	for sec: String in config.get_sections():
		if sec == "settings" or sec.begins_with("provider."):
			continue
		# sec 格式: "deepseek.deepseek-v4-flash" 或 "openrouter.nvidia/nemotron-3-super"
		var dot_idx: int = sec.find(".")
		if dot_idx == -1:
			continue
		var pname: String = sec.substr(0, dot_idx)
		var mname: String = sec.substr(dot_idx + 1)
		var pcfg: ProviderConfig = get_provider(pname)
		if pcfg == null:
			push_warning("模型 section [%s] 引用了未注册的 provider '%s'，跳过" % [sec, pname])
			continue
		var mcfg: ModelConfig = ModelConfig.new()
		mcfg.name = mname
		mcfg.performance_level = config.get_value(sec, "performance_level", 1)
		mcfg.max_context = config.get_value(sec, "max_context", 128000)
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

	# 校验：无 provider
	var provider_names: PackedStringArray = list_providers()
	if provider_names.is_empty():
		printerr("未注册任何 provider，请检查 %s 配置。" % PUBLIC_CFG)
		return false

	# 校验：缺 api_key 的 provider
	for pname: String in provider_names:
		var pcfg: ProviderConfig = get_provider(pname)
		if pcfg.api_key == "":
			push_warning("Provider '%s' 未配置 api_key，请在 %s 中填写。" % [pname, SECRETS_CFG])

	return true
