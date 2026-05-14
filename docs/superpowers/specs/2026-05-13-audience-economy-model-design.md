# 观众经营数值与打赏经济设计

## 目标

本设计定义观众经营系统的数值层：何时触发观众 LLM、如何维护本场直播账本、如何校准榜上观众打赏金额，以及如何把科研变量转成可调参数。

配套 Agent 架构见：`docs/superpowers/specs/2026-05-13-audience-agent-architecture-design.md`。

## 核心原则

LLM 不读取公式系数、阈值、原始评分或钱包内部数字。

数值层负责：

- 用公式判断是否触发 LLM。
- 把原始数值转成语义标签。
- 校准 LLM 输出的行动是否合法。
- 更新本场直播账本。

LLM 负责：

- 根据人格、记忆和语义化事件上下文生成反应。
- 给出行动意图、文案和理由。
- 不决定最终金额，不决定是否绕过预算，不决定是否触发主播。

## 科研依据

外部研究资料和原始资源放在：

- `docs/reference/audience-economy-research.md`
- `docs/reference/sources/`

本设计只把研究观察转译为游戏参数。所有权重都是第一版调参初值，不宣称为科研模型复现。

## 参数映射

| 研究观察 | 参数 | 用途 |
| --- | --- | --- |
| 拟社会亲近影响捐赠或虚拟礼物 | `parasocial_affinity` | 提升发言、关注、礼物、SC 倾向 |
| 社交互动越多，礼物行为越强 | `social_interaction_score` | 影响群体活跃、热度和礼物意向 |
| 少数付费用户贡献大部分礼物 | `income_level`、`RankedViewerWallet` | 分离普通群体与榜上观众钱包 |
| 主播吸引力、专业度、自我呈现影响礼物意愿 | `live2d_appeal`、`expertise_score`、`status_display_need` | 区分颜值、游戏、对话观众动机 |
| 计划行为理论强调金钱资源和控制感 | `perceived_control`、`disposable_budget` | 钱包校准和降级行为 |
| Super Chat 有高亮可见性 | `visibility_reward`、`status_display_need` | 决定 SC 与普通礼物分流 |
| VTuber 虚拟形象带来特殊表演机会 | `avatar_performance_score`、`live2d_appeal` | 支撑颜值观众对 Live2D 的独立反应 |
| VTuber SC 多为表达性言语行为 | `sc_speech_act` | 约束 SC 文案类型 |

## StreamSessionStats

`StreamSessionStats` 是本场直播账本，只维护已确认结算：

```text
stream_id
elapsed_seconds
online_viewers
heat
followers_gained
revenue
total_gifts
total_sc
average_satisfaction
average_activity
```

跨场字段只预留，不落盘：

```text
long_term_memory_summary
relationship_milestones
lifetime_spend
lifetime_loyalty
last_seen_stream_id
```

## AudienceGroup 数值状态

观众群体状态：

```text
group_id
display_name
group_size
activity
satisfaction
spending_power
parasocial_affinity
social_interaction_score
support_motivation
status_display_need
follow_intent_cache
gift_intent_cache
```

群体 LLM 触发评分只在数值层使用：

```text
group_trigger_score =
  event_match * 0.30
  + event_intensity * 0.25
  + satisfaction_delta_abs * 0.15
  + social_interaction_score * 0.15
  + heat_pressure * 0.15
```

触发规则：

- `group_trigger_score >= group_trigger_threshold` 才调用 `AudienceGroupCharacter`。
- 未达阈值时，只更新账本，不触发 LLM。
- 触发 LLM 前，将分数转成标签：`low`、`normal`、`high`、`surge`。

LLM 可见上下文示例：

```text
event_intensity_label="high"
group_mood="positive"
interaction_state="active"
budget_context="low_spending_group"
```

LLM 不可见：

```text
group_trigger_score
group_trigger_threshold
0.30 / 0.25 / 0.15 等公式系数
```

## RankedViewerWallet

每个榜上观众有独立钱包：

```text
income_level: low | normal | comfortable | wealthy | whale
disposable_budget: int
session_budget: int
monthly_spend_limit: int
spent_this_session: int
spent_this_month: int
lifetime_spend: int
base_tip_unit: int
preferred_gift_ids: Array[String]
max_single_sc: int
risk_tolerance: 0.0..1.0
impulse: 0.0..1.0
value_sensitivity: 0.0..1.0
perceived_control: 0.0..1.0
visibility_reward: 0.0..1.0
status_display_need: 0.0..1.0
fatigue: 0.0..1.0
cooldown_after_spending: float
cooldown_until: float
```

经济类型：

| 类型 | 合理行为 |
| --- | --- |
| 学生党 | 多发言，偶尔小礼物，很少高额 SC |
| 上班族老粉 | 重要节点送礼，节制但稳定 |
| 冲动型粉丝 | 情绪峰值时可能连续打赏，之后疲劳快速上升 |
| 理性大额粉 | 只在认真回应或重大事件时打赏 |
| 鲸鱼 | 可大额 SC，但仍受疲劳和月度上限约束 |

## 榜上观众 LLM 触发公式

榜上观众是否进入 LLM，由钱包和关系公式决定：

```text
available_session_budget = session_budget - spent_this_session
available_month_budget = monthly_spend_limit - spent_this_month
available_budget = min(available_session_budget, available_month_budget, disposable_budget)

event_affordance = event_intensity * (1.0 - value_sensitivity)
relationship_push = parasocial_affinity * 0.25 + affection * 0.20 + loyalty * 0.20
social_push = support_motivation * 0.15 + status_display_need * visibility_reward * 0.15
emotion_push = relationship_push + social_push + impulse * 0.20 - fatigue * 0.40
spend_pressure = spent_this_session / max(session_budget, 1)
control_penalty = 1.0 - perceived_control

spend_score = event_affordance + emotion_push - spend_pressure - control_penalty * 0.25
```

调用 `RankedViewerCharacter` 必须满足：

- `available_budget > 0`。
- `fatigue < 0.9`。
- `spend_score >= trigger_threshold`。
- `perceived_control >= 0.2`。
- 当前时间不在 `cooldown_until` 前。

如果不满足阈值，不调用 LLM。可以只做账本更新或保留沉默。

## LLM 输入降维

触发 LLM 后，`AudienceDirector` 把内部数值转换为标签：

```text
budget_state: exhausted | tight | enough | abundant
fatigue_state: fresh | normal | tired
relationship_state: distant | familiar | loyal | devoted
visibility_motivation: low | normal | high
support_motivation: low | normal | high
event_intensity: low | normal | high | peak
```

LLM 看到的是标签和事件摘要，不看到：

- `spend_score`
- `trigger_threshold`
- `available_budget`
- `session_budget`
- `monthly_spend_limit`
- 系数权重

这样能避免 LLM 学会绕过数值系统，或输出看似“精确”但不符合内部经济约束的金额。

## 金额与礼物校准

LLM 输出 `amount_intent` 只是意向，不是最终金额。

```text
final_amount = clamp(amount_intent, min_reasonable_amount, max_reasonable_amount)
final_amount = min(final_amount, available_budget)
```

金额区间由钱包类型决定：

```text
low / normal:
- 优先 heart、star、小额 SC
- 禁止 rocket，除非配置显式允许

comfortable:
- 可使用 heart、star、gift_box
- 高强度事件允许中额 SC

wealthy / whale:
- 可使用所有礼物
- 高强度事件允许高额 SC
```

如果 LLM 输出与钱包画像冲突：

- 学生党请求大额 SC：降级为普通发言或小礼物。
- 疲劳过高还连续打赏：降级为普通发言。
- 超过月度上限：降级为关注、普通发言或沉默。
- 礼物 ID 不存在：改为允许范围内最接近的礼物。

只有字段缺失、JSON 错误或金额无法校准时才丢弃结果。

## SC 与礼物分流

```text
if status_display_need * visibility_reward >= 0.5:
  优先考虑 sc
elif support_motivation >= 0.5:
  优先考虑 gift
else:
  降级为 message 或 follow
```

SC 文案类型：

| sc_speech_act | 文案倾向 |
| --- | --- |
| `expressive` | 感谢、激动、安慰、赞美 |
| `assertive` | 陈述看法、解释原因 |
| `directive` | 点歌、请求、建议 |
| `commissive` | 承诺下次再来、长期支持 |

第一版提高 `expressive` 和 `assertive` 权重，降低连续 `directive` 概率。

## 成功消费后的账本更新

```text
spent_this_session += final_amount
spent_this_month += final_amount
lifetime_spend += final_amount
fatigue += fatigue_delta_by_amount
cooldown_until = now + cooldown_after_spending
revenue += final_amount
total_gifts += 1 或 total_sc += 1
```

`spent_this_month` 和 `lifetime_spend` 第一版只在运行期存在，不写入跨场存档。

## 验收条件

- LLM 输入不包含系数、阈值或原始钱包数字。
- 未达到群体触发阈值时，不调用 `AudienceGroupCharacter`。
- 未达到钱包触发条件时，不调用 `RankedViewerCharacter`。
- 学生党钱包不会直接产生大额 SC。
- 鲸鱼钱包可以产生大额 SC，但受疲劳、冷却和月度上限约束。
- 预算不足时，LLM 行动被降级为发言、关注或沉默。
- 所有收入只在 `AudienceDirector` 校验后写入 `StreamSessionStats`。

