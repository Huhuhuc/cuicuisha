extends "res://script/vtuber/BaseCharacterLLM.gd"

## 虚拟主播类，挂载到vtuber场景下。玩家需要培养的角色，具有情感模块和可升级的记忆系统。
## 目前只实现基础功能。 后续计划将live2d挂载到这下面。

@export_file_path("*.cfg")
var config_path: String = "res://config/vtuber_config.cfg"




func _ready() -> void:
    # 从配置文件加载相关配置文件
    var config: ConfigFile = ConfigFile.new()
    config.load(config_path)
    self.system_prompt = config.get_value("prompt", "default_system_prompt")
    super._ready()

