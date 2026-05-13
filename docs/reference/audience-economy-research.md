# 观众经营系统参考资料

本文档收集 `docs/superpowers/specs/2026-05-13-audience-economy-design.md` 使用的外部研究依据，并说明每个来源如何映射到项目内的观众经营参数。原始 PDF、HTML 页面和 DOI 入口保存在 `docs/reference/sources/`。

## 直播打赏与虚拟礼物

### Fans' donations in esports livestreaming

- Citation: Kneisel, S., & Sternadori, M. (2023). Fans' donations in esports livestreaming: The mediation effect of parasocial relationships and the moderation effect of past presence. *Convergence*.
- Link: https://doi.org/10.1177/13548565221114461
- Design mapping:
  - `parasocial_affinity`
  - `affection`
  - `loyalty`
- Usage:
  - 用于解释榜上观众为什么会因为长期陪伴感、拟社会亲近和主播回应而增加打赏、关注或 SC 倾向。

### What drives viewers gifting in live streaming?

- Citation: Ma, Y., Liu, W., & Shen, Z. (2022). What drives viewers gifting in live streaming? The perspectives of emotional attachment and flow experience. *Simulation & Gaming*.
- Link: https://doi.org/10.1177/10949968221095550
- Design mapping:
  - `social_interaction_score`
  - `gift_intent`
  - `heat_delta`
  - `activity`
- Usage:
  - 用于支持“直播间社交互动越强，群体活跃与礼物意向越高”的规则。

### What affects gift giving in live streaming

- Citation: Li, Y., Guo, Y., Wang, L., & Zhang, X. (2021). What affects gift giving in live streaming? The impact of viewer sentiment and live content. *Information & Management*.
- Link: https://doi.org/10.1016/j.im.2020.103406
- Design mapping:
  - `RankedViewerWallet`
  - `income_level`
  - `spending_power`
  - `session_budget`
- Usage:
  - 用于支持“少数高消费用户贡献大部分付费礼物”的分层设计，即普通观众群体与榜上观众钱包分离。

### Gift-giving intentions in pan-entertainment live streaming

- Citation: Zhang, M., & Liu, Y. (2024). The impact of perceived streamer attractiveness, perceived expertise, para-social interaction, and self-presentation on gift-giving intentions in pan-entertainment live streaming. *PLOS ONE*.
- Link: https://doi.org/10.1371/journal.pone.0296908
- Design mapping:
  - `live2d_appeal`
  - `expertise_score`
  - `parasocial_affinity`
  - `status_display_need`
- Usage:
  - 用于支持颜值观众、游戏观众、对话观众分别对形象吸引力、表现专业度、关系亲近和自我展示的不同权重。

### Virtual gifts in live streaming: planned behavior

- Citation: Xu, Y., Ye, Y., & Liu, Y. (2022). Understanding virtual gifts purchase intention in live streaming from the perspective of theory of planned behavior. *Mobile Information Systems*.
- Link: https://doi.org/10.1155/2022/8148077
- Design mapping:
  - `pleasure_gain`
  - `support_motivation`
  - `perceived_control`
  - `disposable_budget`
- Usage:
  - 用于支持观众钱包中的“可支配控制”约束：即使 LLM 判断情绪上想打赏，经济控制感不足时也应降级为普通发言或关注。

## Super Chat 与可见性

### Coloured live chat messages

- Citation: Lin, J. (2024). Let's purchase coloured live chat messages: The impact of user engagement metrics and algorithmic visibility on YouTube Super Chat comments. *Information, Communication & Society*.
- Link: https://doi.org/10.1080/1369118X.2024.2442407
- Design mapping:
  - `visibility_reward`
  - `status_display_need`
  - `sc_speech_act`
- Usage:
  - 用于支持 SC 和普通礼物的分流：当观众需要可见性、话语权或榜单展示时，更倾向 SC；当主要动机是支持主播时，更倾向礼物。

## VTuber 与虚拟形象

### More Kawaii than a Real-Person Live Streamer

- Citation: Lu, Z., Shen, C., Li, J., Shen, H., & Wigdor, D. (2021). More Kawaii than a Real-Person Live Streamer: Understanding how the otaku community engages with and perceives virtual YouTubers. *CHI 2021*.
- Link: https://doi.org/10.1145/3411764.3445660
- Design mapping:
  - `avatar_performance_score`
  - `live2d_appeal`
  - `appearance` audience group
- Usage:
  - 用于支持颜值观众对 Live2D 表情、动作、角色一致性和虚拟形象表演的独立反应。

### Speech acts in VTuber Super Chat

- Citation: Kurniasih, N., et al. (2022). An analysis of expressive speech act used in Super Chat comments of Hololive VTubers. *UNCLLE*.
- Link: https://publikasi.dinus.ac.id/unclle/article/view/6038
- Design mapping:
  - `sc_speech_act`
  - `expressive`
  - `assertive`
  - `directive`
  - `commissive`
- Usage:
  - 用于约束榜上观众 SC 文案类型。第一版应提高表达性与陈述性 SC 权重，降低连续指令式 SC，避免观众总像在命令主播。

## 参数汇总

| Parameter | Source basis | Used by |
| --- | --- | --- |
| `parasocial_affinity` | 拟社会关系与捐赠、礼物意向 | `RankedViewerCharacter`, `RankedViewerWallet` |
| `social_interaction_score` | 互动密度与礼物行为 | `AudienceGroupCharacter`, `AudienceEvent` |
| `status_display_need` | 自我呈现、SC 可见性 | `RankedViewerWallet`, `AudienceGroupCharacter` |
| `visibility_reward` | Super Chat 高亮可见性 | `RankedViewerWallet` |
| `perceived_control` | 计划行为理论中的金钱资源/控制感 | `RankedViewerWallet` |
| `support_motivation` | 支持主播动机 | `AudienceGroupCharacter`, `RankedViewerWallet` |
| `live2d_appeal` | VTuber 形象吸引力 | `AudienceEvent`, `appearance` group |
| `avatar_performance_score` | 虚拟形象表演机会 | `AudienceEvent`, `appearance` group |
| `expertise_score` | 主播专业度/表现质量 | `AudienceEvent`, `gameplay` group |
| `sc_speech_act` | Super Chat 言语行为类型 | `RankedViewerAction` |
