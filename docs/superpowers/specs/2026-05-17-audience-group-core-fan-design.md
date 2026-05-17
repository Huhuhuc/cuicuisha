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

## 观众在线与进退场

FanProfile 有在线状态，不是所有粉丝都同时在看。直播间氛围密度和触发候选池都只基于在线观众。

```text
FanProfile 在线状态
  online_status: offline | lurking | active
  entered_at: 进入直播间的模拟时间
  session_watch_duration: 本场累计观看时长
  last_active_at: 最近一次发言/互动时间
```

状态含义：

```text
offline   不在直播间，不参与任何触发和氛围
lurking   在线但潜水，不出现在弹幕中，贡献氛围人数但不贡献互动
active    在线且活跃，可以被 FanProfile LLM 触发
```

进退场机制：

- 直播开始时 FanProfile 按概率逐步进场，不是同时涌入。
- 进场概率受 `anchor_loyalty`、`anchor_affinity`、`core_fan_score` 影响，核心粉丝更早进场。
- 退场概率受 `session_watch_duration`、`spending_fatigue`、`satisfaction` 下降影响。
- 长时间 `lurking` 不互动的粉丝有更高退场概率。
- 进退场事件作为 Group 上下文注入 Group LLM（例如"有个老粉刚进来"）。

Group 层面聚合：

```text
group_online_count    该群体当前在线 FanProfile 数（offline 不计）
group_active_count    该群体当前 active 状态 FanProfile 数
```

- `group_online_count` 影响 CrowdVoice 生成频率和条数。
- `group_active_count` 影响 FanProfile 候选池大小。
- 两者都影响氛围渲染密度。

对编排流程的影响：

- 触发候选池只从 `online_status != offline` 的 FanProfile 中选取。
- `lurking` 状态的 FanProfile 可被 Group LLM 的 `fan_trigger_intent` 唤醒为 `active`。
- `active` 状态的 FanProfile 一段时间无互动后退回 `lurking`。
- `recent_activity` 字段与在线状态关联：`offline` 时衰减更快。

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
online_status
entered_at
session_watch_duration
last_active_at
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

### FanProfile 来源

FanProfile 有两种来源：

```text
static    由 .tres 资源预配制，开播时加载
dynamic   由 LLM 在直播过程中动态生成
```

**静态 FanProfile**：现有 `.tres` 资源迁移后直接使用。人设、钱包、关系、记忆都是预定义的。适合作为直播间的常驻角色或初始核心粉丝。

**动态 FanProfile**：LLM 在以下时机生成新粉丝：

- Group LLM 判断某群体需要更多活跃代表，但现有在线 FanProfile 不足。
- CrowdVoice 中出现高互动潜力的发言者（如被其他观众回应、被主播点名），值得升级为具体粉丝。
- 直播间热度上升，触发数量公式要求更多 FanProfile，但候选池不够。

动态生成的字段：

```text
LLM 生成：
  display_name
  persona_prompt
  speech_style
  primary_group_id          基于 fan_activation_context 选定
  group_affinities
  relationship_to_anchor    初始值，通常较低

系统填充：
  fan_id                    自动分配
  wallet                    基于群体平均或随机分布生成，不是由 LLM 决定金额
  anchor_loyalty            初始低值
  anchor_affinity           初始低值
  memory_summary            空或简短进场描述
  online_status             生成即为 active
```

约束：

- 动态 FanProfile 的钱包由系统根据群体消费分布生成，LLM 不能自行设定高消费能力。
- 动态 FanProfile 生成时不是 CoreFan，必须通过后续互动积累 `core_fan_score`。
- 动态 FanProfile 的 `profile_persistence` 决定其生命周期：

```text
profile_persistence:
  session_only    本场直播结束后丢弃，不持久化
  persistent      直播结束后保存，下场直播可再次进场
```

- 静态 FanProfile 默认 `persistent`。
- 动态 FanProfile 默认 `session_only`，只有互动深度达到阈值后才升级为 `persistent`。
- 持久化判断可用简化规则，例如：直播结束时 `memory_summary` 非空且 `anchor_loyalty` 超过阈值。

动态生成流程：

```text
Group LLM 输出 fan_trigger_intent
  -> FanProfileManager 检查候选池
  -> 候选不足 -> 请求 LLM 生成新 FanProfile
  -> LLM 输出 display_name / persona / speech_style / group_affinities
  -> 系统补全 fan_id / wallet / 初始关系值
  -> 新 FanProfile 加入候选池，online_status = active
  -> 该 FanProfile 进入后续 FanProfile LLM 编排
```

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

## 直播生命周期

### 开播引导

开播时不是所有观众同时涌入，需要引导阶段逐步建立直播间氛围。

```text
开播流程：
  1. 加载静态 FanProfile（.tres），初始 online_status = offline
  2. 加载 AudienceGroupProfile，初始 activity = 低值
  3. 进入引导阶段（warmup），逐步推进：
     - 按 anchor_loyalty / core_fan_score 排序，核心粉丝优先进场
     - 每个 warmup tick 进场一批，数量由 warmup_entry_rate 控制
     - 进场的 FanProfile 初始为 lurking，高活跃粉丝直接 active
     - 引导阶段 CrowdVoice 生成频率较低，模拟刚开播的稀疏氛围
  4. 引导阶段结束后进入正常 tick 循环
```

建议配置：

```text
warmup_duration          引导阶段时长（tick 数）
warmup_entry_rate        每个 warmup tick 的进场人数
initial_atmosphere_level 引导阶段的 CrowdVoice 基础频率系数
```

### 正常运行

引导阶段结束后进入正常 tick 循环，按”LLM 编排流程”调度。

### 下播收尾

```text
下播流程：
  1. 停止 tick 循环和新的 LLM 调用
  2. 等待进行中的 LLM 调用完成或超时
  3. 评估动态 FanProfile 持久化：
     - session_only FanProfile 丢弃
     - 满足升级条件的 session_only -> persistent
       条件：memory_summary 非空 且 anchor_loyalty >= persistence_upgrade_threshold
  4. 持久化 FanProfile 的本场状态写入存档（memory_summary、关系值、钱包）
  5. Group 状态重置（mood、topic_momentum 等不跨场保留）
  6. 清理所有 session_only FanProfile
```

持久化存储：

- 不写入 `.tres`（那是手工编辑的预制资源）。
- 使用独立存档文件（JSON 或自定义格式）存储动态生成的 persistent FanProfile。
- 下场开播时加载预制 `.tres` + 上次持久化的动态 FanProfile。

## LLM 编排流程

观众系统有三种触发路径，不由同一个管线处理。每条路径的触发时机、处理内容和 LLM 调用预算不同。

### 事件驱动路径

外部事件到达时立即处理，不等待 tick 周期。

```text
外部事件（玩家输入、API 注入、系统消息）
  -> AudienceEventHub 接收
  -> 按事件类型分发：
     - 玩家输入 -> system_direct 直接进入 AnchorRuntime
     - 外部观众事件 -> 触发对应 Group / FanProfile
  -> 结果发布到直播间
```

事件驱动路径跳过 Group LLM，直接触发目标 FanProfile 或直接进入主播队列。

### 周期调度路径

定时 tick 驱动的后台编排，负责氛围生成和观众行为调度。

```text
tick
  -> 更新 FanProfile 在线状态（进退场判定）
  -> 按在线状态计算各 Group 的 group_online_count / group_active_count
  -> 选择受影响 AudienceGroupProfile（只看有在线观众的群体，受 LLM 调用预算限制）
  -> Group LLM 生成:
     - CrowdVoice（生成后立即发布到直播间，不等 FanProfile）
     - fan_trigger_intent（只触发 online_status != offline 的 FanProfile）
     - group_state_delta
  -> 从 active FanProfile 中选择候选（受 LLM 调用预算限制）
  -> 候选不足且动态生成预算有剩余时，触发动态 FanProfile 生成
  -> FanProfile LLM 决定:
     - message / gift / sc / follow / silence
  -> FanWallet 校准消费动作
  -> FanProfile 行动发布到直播间
```

关键约束：

- CrowdVoice 不等 FanProfile，生成后立即发布。
- Group LLM 和 FanProfile LLM 可以并行（不同 Group 的 FanProfile 不依赖彼此）。
- 单个 tick 内的 LLM 调用总数受”LLM 调用预算”限制。
- 超过预算的 Group 或 FanProfile 跳过本轮，不排队到下个 tick，避免累积雪崩。

### 回流路径

主播完成表现后触发状态更新，不直接产生新的观众行动。

```text
presentation_completed
  -> AnchorRuntime 准备观众上下文
  -> AudienceEventHub.notify_anchor_reply()
  -> AudienceDirector.receive_anchor_reply()
  -> 更新相关 AudienceGroupProfile（topic_momentum、satisfaction、mood）
  -> 更新相关 FanProfile（memory_summary、关系值、online_status）
  -> 重算 core_fan_score
```

回流路径不触发新的 LLM 调用。状态更新在下一个 tick 中生效。

## LLM 调用预算

每个 tick 的 LLM 调用量有上限，防止延迟爆炸和 token 消耗失控。

调用分类：

| 调用类型 | 说明 | 所属路径 |
|---------|------|---------|
| Group LLM | 生成 CrowdVoice + fan_trigger_intent + group_state_delta | 周期调度 |
| FanProfile 动态生成 | LLM 生成新粉丝人设 | 周期调度 |
| FanProfile 行动 | LLM 决定具体粉丝行动 | 周期调度 |
| 事件驱动 FanProfile | 外部事件触发的 FanProfile 行动 | 事件驱动 |

建议配置：

```text
max_group_llm_per_tick         单个 tick 最多触发的 Group LLM 调用数
max_fan_profile_llm_per_tick   单个 tick 最多触发的 FanProfile LLM 调用数（含动态生成和行动）
max_dynamic_gen_per_tick       单个 tick 最多动态生成的 FanProfile 数
max_total_llm_per_tick         单个 tick 的 LLM 调用总上限
```

与全局并发的关系：

- 这些是单 tick 预算上限，不是并发上限。
- 实际并发仍受 `LLMConnect` 的 `max_concurrent` 控制。
- 如果单 tick 发起的请求超过 `max_concurrent`，溢出进入优先级队列。
- FanProfile 行动优先级高于 Group LLM（具体粉丝比群体氛围更影响直播体验）。

建议默认值（基于当前 `max_concurrent=3`）：

```text
max_group_llm_per_tick = 2
max_fan_profile_llm_per_tick = 3
max_dynamic_gen_per_tick = 1
max_total_llm_per_tick = 5
```

溢出处理：

- 超过单 tick 预算的 Group 或 FanProfile 跳过本轮，不排队到下个 tick。
- 动态生成预算不足时，用现有候选池凑数，不再生成新粉丝。
- 事件驱动路径不受 tick 预算限制，但仍受 `max_concurrent` 全局限制。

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

回流路径的具体更新规则。回流流程见"LLM 编排流程 > 回流路径"。

更新字段：

```text
Group 层面
  topic_momentum    主播话题匹配群体兴趣时上升
  satisfaction      被回应的群体上升
  mood              受主播语气和内容影响

FanProfile 层面
  memory_summary    追加本轮互动摘要
  anchor_loyalty    被主播正面回应时小幅上升
  anchor_affinity   被主播记住/点名时上升
  online_status     被回应时刷新为 active
  spending_fatigue  消费被回应后小幅恢复（感受到花钱值得）
```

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
- `FanProfile` 有在线状态（offline / lurking / active），不是所有粉丝同时在场。
- 进退场机制与忠诚度、满意度、观看时长挂钩。
- Group 层面的氛围密度和触发候选池只基于在线观众。
- 直播生命周期覆盖开播引导、正常运行、下播收尾三个阶段。
- 下播收尾明确动态 FanProfile 的持久化条件和存储方式。
- 编排流程拆分为事件驱动、周期调度、回流三条独立路径。
- 周期调度路径中 CrowdVoice 立即发布，不等 FanProfile。
- 回流路径不触发新的 LLM 调用，状态更新在下一 tick 生效。
- LLM 调用预算限制单 tick 的 Group / FanProfile / 动态生成调用量。
- 事件驱动路径不受 tick 预算限制，但仍受全局并发限制。
- 字段命名能从直播间语义直接理解。
- 主播回应设计明确接入现有 `system_direct`、`gift_sc_response`、`audience_response` 三通道。
- FanProfile 触发数量是配置项，并与直播间人数、热度、活跃度挂钩。
- FanProfile 支持静态（.tres 预制）和动态（LLM 生成）两种来源。
- 动态 FanProfile 的钱包和初始关系值由系统生成，LLM 不能自行决定消费能力。
- `profile_persistence` 区分 session_only 和 persistent，动态粉丝默认 session_only。
