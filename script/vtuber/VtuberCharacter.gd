extends "res://script/vtuber/BaseCharacterLLM.gd"

## 虚拟主播类，玩家需要培养的角色，具有情感模块和可升级的记忆系统。
## 目前只实现基础功能。

const CONFIG_PATH: String = "res://config/vtuber.cfg"



func _ready() -> void:
    # 从配置文件加载相关配置文件
    var config: ConfigFile = ConfigFile.new()
    config.load(CONFIG_PATH)
    self.system_prompt = config.get_value("prompt", "default_system_prompt")
    super._ready()

