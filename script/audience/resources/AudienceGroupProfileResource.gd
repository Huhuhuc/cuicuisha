## 观众群体档案资源，定义单个群体的人设、状态权重与触发逻辑。
## 由 AudienceDirector 在运行时加载，驱动群体行为模拟和 LLM 触发判定。
## 删除条件：当群体系统被移除或合并到单一 Agent 架构时。
class_name AudienceGroupProfileResource
extends Resource

const DEFAULT_TRIGGER_THRESHOLD: float = 0.45

## 群体唯一标识，对应配置中的群体名称。
@export var group_id: String = ""
## 群体在 UI 上显示的名称。
@export var display_name: String = ""
## 群体身份提示词。策划填写这类观众是谁、为什么在直播间、与主播的关系。
@export_multiline var group_identity_prompt: String = ""
## 群体声音提示词。策划填写他们常见弹幕语气、梗、句长、复读习惯。
@export_multiline var crowd_voice_prompt: String = ""
## 当前群体话题动量，0.0-1.0。高值表示该群体更容易持续带动同一话题。
@export_range(0.0, 1.0, 0.01) var topic_momentum: float = 0.0
## 群体当前情绪标签，供策划预设冷场、兴奋或观望等状态。
@export var mood: String = "neutral"
## 粉丝激活策略。passive 偏少唤醒，normal 常规，aggressive 更容易唤醒具体粉丝。
@export_enum("passive", "normal", "aggressive") var fan_activation_policy: String = "normal"
## 触发关键词。当前直播文本包含这些词时，该群体可提高匹配度或唤醒概率。
@export var trigger_keywords: Array[String] = []
## 群体消息在队列中的优先级，范围 0-100，越高越优先。
## AnchorRuntime 按降序处理，群体默认 [code]5[/code]（低优先级），玩家消息固定 [code]30[/code]。
@export_range(0, 100, 1) var message_priority: int = 5
## 触发该群体所需的最低演出等级，范围 1-5。
## 对应 config/model_setting.cfg 中模型的 performance_level，由 [method AudienceModelSelector.apply_to_character] 选最低满足的模型。
@export_range(1, 5, 1) var min_performance_level: int = 1

@export_group("Audience State")
## 群体当前人数。
@export var group_size: int = 0
## 群体活跃度，范围 0.0-1.0，越高表示越活跃。
## 分档——[code]>= 0.7[/code] active、[code]>= 0.35[/code] normal、其余 quiet（由 [method _activity_to_state] 生成标签）。
@export_range(0.0, 1.0, 0.01) var activity: float = 0.0
## 群体满意度，范围 0.0-1.0，影响情绪标签生成。
## 分档——[code]>= 0.75[/code] excited、[code]>= 0.55[/code] positive、[code]>= 0.35[/code] neutral、其余 negative（由 [method _satisfaction_to_mood] 生成标签）。
@export_range(0.0, 1.0, 0.01) var satisfaction: float = 0.0
## 群体消费能力，范围 0.0-1.0，影响预算标签生成。
## 分档——[code]>= 0.7[/code] high_spending_group、[code]>= 0.35[/code] normal_spending_group、其余 low_spending_group（由 [method _spending_to_budget_label] 生成标签）。
@export_range(0.0, 1.0, 0.01) var spending_power: float = 0.0
## 群体对主播的拟社会亲密度，范围 0.0-1.0。
@export_range(0.0, 1.0, 0.01) var parasocial_affinity: float = 0.0
## 群体社交互动得分，范围 0.0-1.0，参与触发评分计算。
## 直接作为触发评分公式中 social_interaction_weight 对应的输入值。
@export_range(0.0, 1.0, 0.01) var social_interaction_score: float = 0.0
## 群体支持动机强度，范围 0.0-1.0。
@export_range(0.0, 1.0, 0.01) var support_motivation: float = 0.0
## 群体身份展示需求，范围 0.0-1.0。
@export_range(0.0, 1.0, 0.01) var status_display_need: float = 0.0
## 关注意图缓存值，范围 0.0-1.0，由系统动态更新。
## 缓存群体整体的关注意图强度，用于决定是否生成关注事件。
@export_range(0.0, 1.0, 0.01) var follow_intent_cache: float = 0.0
## 送礼意图缓存值，范围 0.0-1.0，由系统动态更新。
## 缓存群体整体的送礼意图强度，用于决定是否生成礼物事件。
@export_range(0.0, 1.0, 0.01) var gift_intent_cache: float = 0.0
## 群体触发 LLM 的最低阈值分数，范围 0.0-1.0。
## 默认 [constant DEFAULT_TRIGGER_THRESHOLD] [code]0.45[/code]，触发分数由 [method calculate_trigger_score] 计算。
@export_range(0.0, 1.0, 0.01) var group_trigger_threshold: float = DEFAULT_TRIGGER_THRESHOLD

@export_group("Trigger Weights")
## 事件匹配权重，范围 0.0-1.0，衡量事件与群体的相关程度。
## 默认 [code]0.30[/code]，在触发评分公式中权重最高，衡量事件与群体偏好的匹配度。
@export_range(0.0, 1.0, 0.01) var event_match_weight: float = 0.30
## 事件强度权重，范围 0.0-1.0，衡量事件的激烈程度。
## 默认 [code]0.25[/code]，第二高权重，事件越激烈越容易触发群体反应。
@export_range(0.0, 1.0, 0.01) var event_intensity_weight: float = 0.25
## 满意度变化权重，范围 0.0-1.0，衡量满意度波动的幅度。
## 默认 [code]0.15[/code]，满意度突变越大越容易触发群体反应。
@export_range(0.0, 1.0, 0.01) var satisfaction_delta_weight: float = 0.15
## 社交互动权重，范围 0.0-1.0，参与触发评分计算。
## 默认 [code]0.15[/code]，与 [member social_interaction_score] 相乘。
@export_range(0.0, 1.0, 0.01) var social_interaction_weight: float = 0.15
## 热度压力权重，范围 0.0-1.0，反映直播间热度对群体的推动力。
## 默认 [code]0.15[/code]，直播间热度越高，群体越容易被推动产生反应。
@export_range(0.0, 1.0, 0.01) var heat_pressure_weight: float = 0.15


## 根据事件参数和配置权重计算综合触发分数。
## [param event_match] 事件与群体的匹配度，范围 0.0-1.0。
## [param event_intensity] 事件强度，范围 0.0-1.0。
## [param satisfaction_delta_abs] 满意度变化量的绝对值，范围 0.0-1.0。
## [param heat_pressure] 直播间热度压力，范围 0.0-1.0。
## 返回综合触发分数，范围 0.0-1.0。
## 删除条件：当触发评分算法被外部系统替代或群体系统移除时。
func calculate_trigger_score(
	event_match: float,
	event_intensity: float,
	satisfaction_delta_abs: float,
	heat_pressure: float
) -> float:
	return clampf(
		event_match * event_match_weight
		+ event_intensity * event_intensity_weight
		+ satisfaction_delta_abs * satisfaction_delta_weight
		+ social_interaction_score * social_interaction_weight
		+ heat_pressure * heat_pressure_weight,
		0.0,
		1.0
	)


## 判断给定触发分数是否达到群体 LLM 触发阈值。
## [param trigger_score] 触发分数，范围 0.0-1.0。
## 返回是否应触发 LLM 调用。
## 删除条件：当触发判定逻辑被 AudienceDirector 接管或群体系统移除时。
func should_trigger_llm(trigger_score: float) -> bool:
	return trigger_score >= group_trigger_threshold


## 生成供 LLM 上下文使用的语义标签字典。
## [param trigger_score] 当前触发分数，用于生成强度标签。
## 返回包含 event_intensity_label、group_mood、interaction_state、budget_context 的字典。
## 删除条件：当 LLM 上下文标签格式变更或群体系统移除时。
func to_llm_context_labels(trigger_score: float) -> Dictionary:
	return {
		"event_intensity_label": _score_to_intensity_label(trigger_score),
		"group_mood": _satisfaction_to_mood(),
		"interaction_state": _activity_to_state(),
		"budget_context": _spending_to_budget_label(),
	}



## 将触发分数转换为事件强度标签（surge / high / normal / low）。
## [param score] 触发分数，范围 0.0-1.0。
## 返回强度标签字符串。
## 删除条件：当强度标签分级策略变更或群体系统移除时。
func _score_to_intensity_label(score: float) -> String:
	if score >= 0.85:
		return "surge"
	if score >= 0.55:
		return "high"
	if score >= 0.25:
		return "normal"
	return "low"


## 将满意度转换为群体情绪标签（excited / positive / neutral / negative）。
## 返回情绪标签字符串。
## 删除条件：当情绪标签分级策略变更或群体系统移除时。
func _satisfaction_to_mood() -> String:
	if satisfaction >= 0.75:
		return "excited"
	if satisfaction >= 0.55:
		return "positive"
	if satisfaction >= 0.35:
		return "neutral"
	return "negative"


## 将活跃度转换为互动状态标签（active / normal / quiet）。
## 返回互动状态标签字符串。
## 删除条件：当互动状态分级策略变更或群体系统移除时。
func _activity_to_state() -> String:
	if activity >= 0.7:
		return "active"
	if activity >= 0.35:
		return "normal"
	return "quiet"


## 将消费能力转换为预算等级标签（high_spending_group / normal_spending_group / low_spending_group）。
## 返回预算等级标签字符串。
## 删除条件：当预算标签分级策略变更或群体系统移除时。
func _spending_to_budget_label() -> String:
	if spending_power >= 0.7:
		return "high_spending_group"
	if spending_power >= 0.35:
		return "normal_spending_group"
	return "low_spending_group"
