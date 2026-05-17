class_name StreamLifecycleConfig
extends Resource

## 直播生命周期配置，控制预热、运行和收尾阶段的粉丝进退场。

## 预热阶段持续时间（秒），此阶段更适合让老粉陆续进场。
@export var warmup_seconds: float = 120.0
## 预热阶段持续 tick 数，tick 到达后转为 RUNNING。
@export_range(1, 50, 1) var warmup_duration_ticks: int = 5
## 正式运行阶段持续时间（秒），超过后可进入收尾。
@export var running_seconds: float = 3600.0
## 收尾阶段持续时间（秒），用于感谢和归档动态粉丝。
@export var teardown_seconds: float = 180.0
## 每个 tick 允许新进场的粉丝上限。
@export_range(0, 20, 1) var max_entries_per_tick: int = 3
## 每个 tick 允许退场的粉丝上限。
@export_range(0, 20, 1) var max_exits_per_tick: int = 2
## active 粉丝无互动后退回 lurking 的秒数。
@export_range(10.0, 600.0, 5.0) var active_decay_seconds: float = 120.0
## 动态粉丝升级为 persistent 的 anchor_loyalty 阈值。
@export_range(0.0, 1.0, 0.01) var persistence_loyalty_threshold: float = 0.7
## 动态 FanProfile 持久化存档路径，不写入手工维护的 .tres。
@export var dynamic_fan_archive_path: String = "user://dynamic_fan_profiles.json"
