class_name LocalSimulator
extends BarrageSource

@export_range(0.5, 30.0, 0.1)
var min_interval: float = 2.0

@export_range(0.5, 30.0, 0.1)
var max_interval: float = 5.0

var _timer: Timer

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

var _sc_messages: Array[Dictionary] = [
	{"user": "单推老哥", "text": "红色SC！主播求你骂我一句", "amount": 1000},
	{"user": "石油王", "text": "打钱，不听歌，主播快去休息！", "amount": 2000},
	{"user": "结婚候补", "text": "这是明天的饭钱，拿去买好吃的！", "amount": 500},
	{"user": "DD之王", "text": "虽然我是DD，但我这一刻只爱你一个！", "amount": 800},
	{"user": "棉花糖达人", "text": "主播今天也辛苦了，早点休息哦", "amount": 300}
]

var _gift_ids: Array[String] = ["heart", "star", "gift_box", "rocket"]


func _ready() -> void:
	randomize()
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_on_timeout)
	add_child(_timer)


func start() -> void:
	_schedule_next()


func stop() -> void:
	if _timer != null:
		_timer.stop()


func _schedule_next() -> void:
	_timer.wait_time = randf_range(min_interval, max_interval)
	_timer.start()


func _on_timeout() -> void:
	var roll := randf()
	if roll > 0.95:
		var sc: Dictionary = _sc_messages.pick_random()
		barrage_received.emit(sc.user, sc.text, {
			"type": "sc",
			"amount": int(sc.amount),
			"priority": 20
		})
	elif roll > 0.85:
		var gift_id := _pick_gift_id()
		barrage_received.emit(_viewer_names.pick_random(), gift_id, {
			"type": "gift",
			"gift_id": gift_id,
			"priority": 0
		})
	else:
		barrage_received.emit(_viewer_names.pick_random(), _viewer_messages.pick_random(), {
			"type": "normal",
			"priority": 1
		})

	_schedule_next()


func _pick_gift_id() -> String:
	var weight_roll := randf()
	if weight_roll > 0.98:
		return "rocket"
	if weight_roll > 0.90:
		return "gift_box"
	if weight_roll > 0.60:
		return "star"
	return "heart"
