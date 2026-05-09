class_name LocalSimulator
extends BarrageSource

## 本地弹幕模拟器，用于开发调试。
## 按随机间隔发射模拟弹幕，支持普通弹幕、礼物和 SC 三种事件。
##
## 事件概率分布：
##   普通弹幕: 85%（roll <= 0.85）
##   礼物:    10%（0.85 < roll <= 0.95）
##   SC:      5% （roll > 0.95）
##
## 删除条件：当项目上线并接入真实弹幕源后不再需要本地模拟时。

## 弹幕最小间隔（秒）
@export_range(0.5, 30.0, 0.1)
var min_interval: float = 5.0

## 弹幕最大间隔（秒）
@export_range(0.5, 30.0, 0.1)
var max_interval: float = 12.0

var _timer: Timer

# 模拟观众名称池
var _viewer_names: Array[String] = [
	"单推狂魔",
	"DD头子",
	"草上飞",
	"kksk酱",
	"贴贴狂魔",
	"棉花糖",
	"烤肉man",
	"混沌势",
	"清楚代表"
]

# 模拟普通弹幕内容池
var _viewer_messages: Array[String] = [
	"草",
	"kksk",
	"贴贴！",
	"主播好清楚啊",
	"又是混沌的一天",
	"单推了单推了",
	"救命，主播太可爱了",
	"awsl",
	"只有我是DD吗？",
	"主播唱歌要命",
	"今天的直播也是满分！",
	"给大佬递茶",
	"打钱打钱"
]

# 模拟 SC 数据，包含用户名、内容和金额
var _sc_messages: Array[Dictionary] = [
	{"user": "单推老哥", "text": "红色SC！主播求你骂我一句", "amount": 1000},
	{"user": "石油王", "text": "打钱，不听歌，主播快去休息！", "amount": 2000},
	{"user": "结婚候补", "text": "这是明天的饭钱，拿去买好吃的！", "amount": 500},
	{"user": "DD之王", "text": "虽然我是DD，但我这一刻只爱你一个！", "amount": 800},
	{"user": "棉花糖达人", "text": "主播今天也辛苦了，早点休息哦", "amount": 300}
]

# 礼物 ID 池（按权重在 _pick_gift_id 中选取）
var _gift_ids: Array[String] = ["heart", "star", "gift_box", "rocket"]


## 创建并配置单次触发定时器，绑定超时回调。
## 删除条件：当定时器移至场景节点预配置时。
func _ready() -> void:
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_timeout)
	add_child(_timer)


## 启动模拟器，开始按间隔发射弹幕。
## 删除条件：当项目上线并接入真实弹幕源后不再需要本地模拟时。
func start() -> void:
	_schedule_next()


## 停止模拟器。
## 删除条件：当项目上线并接入真实弹幕源后不再需要本地模拟时。
func stop() -> void:
	if _timer != null:
		_timer.stop()


## 随机间隔后触发下一次弹幕。
## 删除条件：当项目上线并接入真实弹幕源后不再需要本地模拟时。
func _schedule_next() -> void:
	_timer.wait_time = randf_range(min_interval, max_interval)
	_timer.start()


## 定时器回调：按概率随机发射一种弹幕事件。
## 删除条件：当项目上线并接入真实弹幕源后不再需要本地模拟时。
func _on_timeout() -> void:
	var roll := randf()
	if roll > 0.95:
		# 5% 概率：SC 醒目留言
		var sc: Dictionary = _sc_messages.pick_random()
		barrage_received.emit(sc.user, sc.text, {
			"type": "sc",
			"amount": int(sc.amount),
			"priority": 20
		})
	elif roll > 0.85:
		# 10% 概率：礼物
		var gift_id := _pick_gift_id()
		barrage_received.emit(_viewer_names.pick_random(), gift_id, {
			"type": "gift",
			"gift_id": gift_id,
			"priority": 0
		})
	else:
		# 85% 概率：普通弹幕
		barrage_received.emit(_viewer_names.pick_random(), _viewer_messages.pick_random(), {
			"type": "normal",
			"priority": 1
		})

	_schedule_next()


## 按权重随机选取礼物 ID。
## 权重分布：heart(60%) > star(30%) > gift_box(8%) > rocket(2%)
## [return] 礼物 ID 字符串。
## 删除条件：当项目上线并接入真实弹幕源后不再需要本地模拟时。
func _pick_gift_id() -> String:
	var weight_roll := randf()
	if weight_roll > 0.98:
		return "rocket"
	if weight_roll > 0.90:
		return "gift_box"
	if weight_roll > 0.60:
		return "star"
	return "heart"
