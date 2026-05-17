class_name AudienceEvent
extends RefCounted

## 观众系统输入事件。
## 给 LLM 的上下文只包含语义标签，不包含原始评分、阈值或公式系数。
## 删除条件：当观众事件结构改为由数据类资源（Resource）承载时。

var event_type: String = ""
var timestamp: float = 0.0
var source: String = ""
var content_text: String = ""
var content_tags: Array[String] = []
var intensity_label: String = "normal"
var anchor_reply_quality_label: String = "normal"
var live2d_appeal_label: String = "normal"
var avatar_performance_label: String = "normal"
var expertise_label: String = "normal"
var social_interaction_label: String = "normal"
var gameplay_score_label: String = "normal"
var target_group: String = ""
var livestream_context: String = ""
var metadata: Dictionary = {}


## 将事件转换为 LLM 上下文字典，仅包含语义标签字段，不暴露原始数值。
## 返回可用于 LLM 提示词的事件上下文字典。
## 删除条件：当 LLM 上下文构建改为由专门的序列化器或资源导出方法处理时。
func to_llm_context() -> Dictionary:
	return {
		"event_type": event_type,
		"source": source,
		"content_text": content_text,
		"content_tags": content_tags,
		"intensity_label": intensity_label,
		"anchor_reply_quality_label": anchor_reply_quality_label,
		"live2d_appeal_label": live2d_appeal_label,
		"avatar_performance_label": avatar_performance_label,
		"expertise_label": expertise_label,
		"social_interaction_label": social_interaction_label,
		"gameplay_score_label": gameplay_score_label,
		"target_group": target_group,
		"livestream_context": livestream_context,
	}
