# 观众群体与 CoreFan 编排设计

## 目标

重新定义观众系统的 LLM 编排模型：`Group` 作为观众文化和观看动机分类，`CoreFan` 不再与 `Group` 平级，而是 `FanProfile` 在高忠诚、高亲密、高影响或高消费状态下的运行时身份。

本设计只讨论 LLM 编排、直播间节奏和数据语义，不讨论 Godot 场景节点结构。场景改动和 Inspector 配置在后续实施计划中单独处理。

## 研究依据

粉丝分类不应只按消费能力划分。中文粉圈研究中常见分类包括 casual fans、die-hard fans、data fans、work fans、mom fans、girlfriend fans、couple fans，并且粉丝组织常呈现核心层、追随层、普通外层的结构。CP 粉研究也表明，粉丝行为围绕关系想象、社群互动、内容生产和消费形成动态机制，而不是单一身份标签。

直播和 VTuber 研究中，准社会互动、主播人格、社群参与和礼物机制会共同影响粉丝行动。设计上应把“观看动机”和“粉丝强度”分开：前者属于 `AudienceGroupProfile`，后者属于 `FanProfile` 的状态和钱包约束。

参考资料：

- `https://journalofchinesesociology.springeropen.com/counter/pdf/10.1186/s40711-023-00197-2.pdf`
- `https://www.mdpi.com/2076-328X/13/1/30`
- `https://journals.sagepub.com/doi/abs/10.1177/13548565221114461`
- `https://arxiv.org/abs/2502.01553`
- `https://arxiv.org/abs/2509.10427`

## 核心决策

采用 Group 主导编排。

```text
AudienceGroupProfile = 观众群体分类
CrowdVoice = Group 的匿名或弱身份群体发声
FanProfile = 可持久化的具体粉丝
CoreFan = FanProfile 的高忠诚、高影响运行时状态
FanWallet = 具体粉丝的钱包和消费校准
```

`RankedViewer` 命名废弃。后续代码和资源应逐步迁移到 `FanProfile` / `CoreFan` 语义。

`NamedFan` 不作为独立架构层。临时昵称只是 `CrowdVoice` 的表现；需要长期人格、记忆、关系或钱包时才进入 `FanProfile`。

## AudienceGroupProfile

`AudienceGroupProfile` 表示观众文化、观看动机和群体话语体系，而不是消费等级。

第一版推荐群体：

| group_id | 名称 | 说明 |
| --- | --- | --- |
| `girlfriend_fans` | 女友粉 / 恋爱投射粉 | 重视陪伴感、独占感、亲密称呼和情绪回应 |
| `cp_fans` | CP 粉 / 关系脑补粉 | 重视角色关系、互动蛛丝马迹和可嗑内容 |
| `gameplay_fans` | 游戏粉 / 操作粉 | 重视操作、胜负、节目效果和技术讨论 |
| `appearance_fans` | 颜值形象粉 | 重视 Live2D、表情、动作、服装和视觉表现 |
| `dialogue_fans` | 对话陪伴粉 | 重视回复质量、接梗、倾听和持续陪伴 |
| `meme_fans` | 梗和氛围粉 | 重视复读、起哄、整活和直播间共同梗 |
| `data_support_fans` | 数据应援粉 | 重视在线人数、礼物榜、热度和应援目标 |
| `critical_fans` | 锐评 / 挑刺 / 拱火粉 | 重视吐槽、挑战主播、带话题冲突 |

建议字段：

```text
group_id
display_name
group_identity_prompt
crowd_voice_prompt
trigger_keywords
mood
activity
satisfaction
topic_momentum
fan_activation_policy
```

字段命名原则：裸抽象词尽量加直播间语义。例如不用 `culture_prompt`，改为 `group_identity_prompt`；不用 `topic_pressure`，改为 `topic_momentum`。

## CrowdVoice

`CrowdVoice` 是 `AudienceGroupProfile` 的群体氛围输出，不是观众身份。

它负责生成真实直播间中的背景反应：

- 刷屏。
- 跟风。
- 起哄。
- 复读梗。
- 短句吐槽。
- 短暂沉默或冷场。

`CrowdVoice` 默认设置：

```text
metadata.atmosphere = true
anchor_trigger = false
```

它只渲染为弹幕和直播氛围，不进入 `AnchorRuntime` 的主播回应缓冲。只有当后续设计明确把某条群体代表问题升级为具体粉丝行动时，才转入 `FanProfile` 流程。

## FanProfile

`FanProfile` 表示一个可持久化的具体粉丝。它可以主要属于一个群体，也可以贴合多个群体。

建议字段：

```text
fan_id
display_name
primary_group_id
group_affinities
persona_prompt
speech_style
relationship_to_anchor
memory_summary
anchor_loyalty
anchor_affinity
chat_influence
recognition_need
recent_activity
profile_persistence
wallet
```

`group_affinities` 示例：

```text
{
  "girlfriend_fans": 0.8,
  "dialogue_fans": 0.5,
  "data_support_fans": 0.2
}
```

`group_affinities` 比 `group_memberships` 更准确，因为它表达粉丝对不同观众文化的贴合权重，而不是简单成员关系。

## FanWallet

`FanWallet` 继承现有 `RankedViewerWallet` 的职责，但更名为粉丝钱包语义。

建议字段：

```text
income_level
disposable_budget
session_budget
monthly_spend_limit
base_tip_unit
preferred_gift_ids
max_single_sc
spending_impulse
risk_tolerance
value_sensitivity
perceived_control
spending_fatigue
cooldown_after_spending
```

LLM 只能读取预算语义标签，不能读取钱包内部原始数字或公式权重。消费金额必须由 `FanWallet` 校准，不能由 Group LLM 直接决定。

## CoreFan 判定

`CoreFan` 是运行时状态，不是独立资源类型。

```text
core_fan_score =
  anchor_loyalty * anchor_loyalty_weight
+ anchor_affinity * anchor_affinity_weight
+ chat_influence * chat_influence_weight
+ wallet_strength * wallet_strength_weight
+ memory_depth * memory_depth_weight
+ recent_activity * recent_activity_weight
```

```text
is_core_fan = core_fan_score >= core_fan_threshold
```

设计含义：

- 普通 `FanProfile` 可以成长为 `CoreFan`。
- `CoreFan` 可以因为冷却、疲劳、关系下降或长期不活跃而暂时降级。
- `CoreFan` 提高优先级和被主播回应概率，但不能绕过主播表现完成门。

## LLM 编排流程

```text
直播事件 / 主播回复 / tick
  -> AudienceDirector 汇总直播上下文
  -> 选择 1-n 个受影响 AudienceGroupProfile
  -> Group LLM 生成:
     - CrowdVoice
     - fan_trigger_intent
     - group_state_delta
  -> 按直播间规模配置选择 FanProfile 候选
  -> FanProfile LLM 决定:
     - message
     - gift
     - sc
     - follow
     - silence
  -> FanWallet 校准消费动作
  -> AudienceDirector 发布到直播间
  -> 主播回复完成后回流更新 Group 和 FanProfile
```

Group LLM 负责“这类观众现在如何反应”和“是否需要唤醒具体粉丝”。FanProfile LLM 负责“这个具体粉丝是否行动”。钱包和主播回应策略由系统校验，不能交给 LLM 自行决定。

## 触发数量配置

`FanProfile` 触发数量不写死，应与直播间人数、活跃度和热度挂钩。

```text
fan_profile_trigger_count =
  base_fan_actions
  + online_viewers / fan_actions_viewer_unit * fan_actions_per_unit
  + heat_bonus
  + activity_bonus
```

建议配置：

```text
base_fan_actions
fan_actions_viewer_unit
fan_actions_per_unit
max_fan_actions_per_window
max_paid_actions_per_window
```

行动类型分层：

```text
light_action
- 普通弹幕、跟风、接梗、吐槽
- 随在线人数明显增加

relationship_action
- 提问、回应主播、表达强关系感
- 中等频率

paid_action
- gift / sc / follow
- 受 FanWallet、冷却和消费疲劳约束

anchor_visible_action
- 可能影响主播回应节奏
- 必须接入 AnchorRuntime 现有通道
```

## 主播回应接入

不重写主播回应机制。新观众系统接入现有 `AnchorRuntime` 三通道。

```text
system_direct
- 最高优先级
- 用于玩家输入、系统强制消息、明确必须立即回应的事件
- 通过 enqueue_anchor_message()

gift_sc_response
- 用于 sc / gift / follow
- 进入独立队列
- 主播当前表现完成后串行处理
- 连续处理有上限，避免自驱内容饿死

audience_response
- 用于普通弹幕、FanProfile 普通发言、CoreFan 普通发言
- 进入 audience buffer
- 累积达到回应阈值后，下一轮自驱变成强制回应轮
```

接入规则：

```text
CrowdVoice
- metadata.atmosphere = true
- 只渲染，不进入 AnchorRuntime buffer

FanProfile light_action
- 进入 audience buffer
- 不单独打断主播

CoreFan high_value_message
- 进入 audience buffer
- 贡献更高 buffer weight
- 让 audience_response 更快触发

FanProfile paid_action
- gift / sc / follow
- 继续走 gift_sc_response

system_direct
- 保留给玩家或明确系统事件
- 不滥用于 CoreFan
```

现有 `audience_response_threshold` 后续应升级为加权阈值：

```text
CrowdVoice = 0
FanProfile light_action = 1
active FanProfile message = 1.5
CoreFan normal message = 2
CoreFan high_value_question = 3
player input = system_direct
```

这能保持当前主播节奏，又让核心粉更容易被主播回应。

## 回流更新

主播完成表现后，现有流程通过 `presentation_completed` 推进队列。新系统必须继续尊重这个完成门。

```text
presentation_completed
  -> AnchorRuntime 准备观众上下文
  -> AudienceEventHub.notify_anchor_reply()
  -> AudienceDirector.receive_anchor_reply()
  -> 更新相关 AudienceGroupProfile
  -> 更新相关 FanProfile.memory_summary
  -> 调整 core_fan_score、topic_momentum、satisfaction、recent_activity
```

回流规则：

- 对 CrowdVoice 的回应只更新 Group 状态。
- 对 FanProfile 的回应更新该粉丝记忆和关系分。
- 对 CoreFan 的回应权重更高，但仍是 FanProfile 记忆更新。
- 对 gift / sc 的回应同时更新钱包疲劳和关系变化。

## 与现有实现的迁移关系

当前实现中的并列关系：

```text
AudienceGroupManager / AudienceGroupCharacter
RankedViewerManager / RankedViewerCharacter / RankedViewerWallet
```

目标语义：

```text
AudienceGroupManager / AudienceGroupCharacter
FanProfileManager / FanProfileCharacter / FanWallet
CoreFan = FanProfileCharacter 的运行时状态
```

迁移不要求一次性删除旧类。实施时可以先做兼容更名和字段映射：

```text
RankedViewerProfileResource -> FanProfileResource
RankedViewerCharacter -> FanProfileCharacter
RankedViewerWallet -> FanWallet
ranked_viewer_profiles -> fan_profiles
viewer_id -> fan_id
viewer_role = "core_fan" 或 "fan_profile"
```

`AudienceDirector` 的发布 metadata 也应逐步从 `viewer_role = "ranked_viewer"` 改成更直观的：

```text
viewer_role = "fan_profile"
is_core_fan = true / false
primary_group_id
group_affinities
```

## 非目标

- 不新增独立 LLM 客户端。
- 不新增模型等级体系。
- 不把 `CoreFan` 做成与 `Group` 平级的管理器。
- 不让 Group LLM 直接决定消费金额。
- 不把所有匿名观众都实例化为 `FanProfile`。
- 不绕过 `presentation_completed` 推进主播队列。

## 验收标准

- 设计文档中不再把 `ranked viewer` 作为与 `group` 平级的概念。
- `Group` 明确表示观众文化和观看动机分类。
- `CrowdVoice` 明确是群体输出形态，不是身份层级。
- `FanProfile` 明确表示可持久化具体粉丝。
- `CoreFan` 明确是 `FanProfile` 的运行时状态。
- 字段命名能从直播间语义直接理解。
- 主播回应设计明确接入现有 `system_direct`、`gift_sc_response`、`audience_response` 三通道。
- FanProfile 触发数量是配置项，并与直播间人数、热度、活跃度挂钩。
