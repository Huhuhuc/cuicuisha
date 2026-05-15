class_name AudienceEventResult
extends RefCounted

## 观众系统输出事件。
## 只有 AudienceDirector 应创建 anchor_trigger=true 的最终 metadata。
## 删除条件：当输出事件结构改为由数据类资源（Resource）承载时。

var result_type: String = "normal"
var viewer_name: String = ""
var text: String = ""
var amount: int = 0
var gift_id: String = ""
var priority: int = 0
var audience_group: String = ""
var viewer_id: String = ""
var spending_tier: String = ""
var reason: String = ""
var metadata: Dictionary = {}


## 创建普通群体消息结果。
## [param user] 观众昵称
## [param message] 消息文本
## [param group_id] 所属群体标识
## 返回类型为 normal 的 AudienceEventResult 实例。
## 删除条件：当结果构造改为工厂类或资源加载方式时。
static func normal_message(user: String, message: String, group_id: String) -> AudienceEventResult:
	var result := AudienceEventResult.new()
	result.result_type = "normal"
	result.viewer_name = user
	result.text = message
	result.audience_group = group_id
	result.metadata = {"type": "normal", "audience_group": group_id}
	return result


## 创建榜上观众消息结果。
## [param user] 观众昵称
## [param message] 消息文本
## [param id] 观众唯一标识
## [param message_priority] 消息优先级
## 返回类型为 ranked_viewer_message 的 AudienceEventResult 实例。
## 删除条件：当结果构造改为工厂类或资源加载方式时。
static func ranked_viewer_message(user: String, message: String, id: String, message_priority: int) -> AudienceEventResult:
	var result := AudienceEventResult.new()
	result.result_type = "ranked_viewer_message"
	result.viewer_name = user
	result.text = message
	result.viewer_id = id
	result.priority = message_priority
	result.metadata = {
		"type": "ranked_viewer_intent",
		"viewer_id": id,
		"viewer_role": "ranked_viewer",
	}
	return result


## 创建榜上观众 Super Chat 结果。
## [param user] 观众昵称
## [param message] SC 伴随消息
## [param id] 观众唯一标识
## [param amount_intent] 意图金额
## [param message_priority] 消息优先级
## 返回类型为 sc 的 AudienceEventResult 实例。
## 删除条件：当结果构造改为工厂类或资源加载方式时。
static func ranked_viewer_sc(user: String, message: String, id: String, amount_intent: int, message_priority: int) -> AudienceEventResult:
	var result := ranked_viewer_message(user, message, id, message_priority)
	result.result_type = "sc"
	result.amount = amount_intent
	result.metadata["type"] = "ranked_viewer_intent"
	result.metadata["action_type"] = "sc"
	result.metadata["amount_intent"] = amount_intent
	return result


## 创建榜上观众礼物结果。
## [param user] 观众昵称
## [param message] 礼物伴随消息
## [param id] 观众唯一标识
## [param gift] 礼物标识
## [param amount_intent] 意图金额
## [param message_priority] 消息优先级
## 返回类型为 gift 的 AudienceEventResult 实例。
## 删除条件：当结果构造改为工厂类或资源加载方式时。
static func ranked_viewer_gift(user: String, message: String, id: String, gift: String, amount_intent: int, message_priority: int) -> AudienceEventResult:
	var result := ranked_viewer_message(user, message, id, message_priority)
	result.result_type = "gift"
	result.gift_id = gift
	result.amount = amount_intent
	result.metadata["type"] = "ranked_viewer_intent"
	result.metadata["action_type"] = "gift"
	result.metadata["gift_id"] = gift
	result.metadata["amount_intent"] = amount_intent
	return result


## 创建榜上观众关注结果。
## [param user] 观众昵称
## [param message] 关注伴随消息
## [param id] 观众唯一标识
## [param message_priority] 消息优先级
## 返回类型为 follow 的 AudienceEventResult 实例。
## 删除条件：当结果构造改为工厂类或资源加载方式时。
static func ranked_viewer_follow(user: String, message: String, id: String, message_priority: int) -> AudienceEventResult:
	var result := ranked_viewer_message(user, message, id, message_priority)
	result.result_type = "follow"
	result.metadata["type"] = "ranked_viewer_intent"
	result.metadata["action_type"] = "follow"
	return result
