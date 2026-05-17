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
var fan_id: String = ""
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


## 创建 FanProfile 普通消息结果。
## [param user] 粉丝昵称
## [param message] 消息文本
## [param id] 粉丝唯一标识
## [param message_priority] 消息优先级
## [param is_core_fan] 是否为本场运行时核心粉
static func fan_profile_message(user: String, message: String, id: String, message_priority: int, is_core_fan: bool = false) -> AudienceEventResult:
	var result := AudienceEventResult.new()
	result.result_type = "fan_profile_message"
	result.viewer_name = user
	result.text = message
	result.fan_id = id
	result.priority = message_priority
	result.metadata = {
		"type": "fan_profile_intent",
		"fan_id": id,
		"action_type": "message",
		"is_core_fan": is_core_fan,
	}
	return result


## 创建 FanProfile Super Chat 结果。
## [param user] 粉丝昵称
## [param message] SC 伴随消息
## [param id] 粉丝唯一标识
## [param amount_intent] 意图金额
## [param message_priority] 消息优先级
## [param is_core_fan] 是否为本场运行时核心粉
static func fan_profile_sc(user: String, message: String, id: String, amount_intent: int, message_priority: int, is_core_fan: bool = false) -> AudienceEventResult:
	var result := fan_profile_message(user, message, id, message_priority, is_core_fan)
	result.result_type = "sc"
	result.amount = amount_intent
	result.metadata["type"] = "fan_profile_intent"
	result.metadata["action_type"] = "sc"
	result.metadata["amount_intent"] = amount_intent
	return result


## 创建 FanProfile 礼物结果。
## [param user] 粉丝昵称
## [param message] 礼物伴随消息
## [param id] 粉丝唯一标识
## [param gift] 礼物 ID
## [param amount_intent] 意图金额
## [param message_priority] 消息优先级
## [param is_core_fan] 是否为本场运行时核心粉
static func fan_profile_gift(user: String, message: String, id: String, gift: String, amount_intent: int, message_priority: int, is_core_fan: bool = false) -> AudienceEventResult:
	var result := fan_profile_message(user, message, id, message_priority, is_core_fan)
	result.result_type = "gift"
	result.gift_id = gift
	result.amount = amount_intent
	result.metadata["type"] = "fan_profile_intent"
	result.metadata["action_type"] = "gift"
	result.metadata["gift_id"] = gift
	result.metadata["amount_intent"] = amount_intent
	return result


## 创建 FanProfile 关注结果。
## [param user] 粉丝昵称
## [param message] 关注伴随消息
## [param id] 粉丝唯一标识
## [param message_priority] 消息优先级
## [param is_core_fan] 是否为本场运行时核心粉
static func fan_profile_follow(user: String, message: String, id: String, message_priority: int, is_core_fan: bool = false) -> AudienceEventResult:
	var result := fan_profile_message(user, message, id, message_priority, is_core_fan)
	result.result_type = "follow"
	result.metadata["type"] = "fan_profile_intent"
	result.metadata["action_type"] = "follow"
	return result
