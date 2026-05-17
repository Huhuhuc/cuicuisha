# cuicuisha — AI VTuber 直播系统

## 项目概述

基于 Godot 4.6 的虚拟主播直播应用。核心管线是：**观众/玩家事件 → LLM 对话生成 → Live2D 表情/动作控制 → 直播 UI 呈现 → 主播回复回流观众系统**。

- 引擎：Godot 4.6+，GL Compatibility 渲染
- 项目名：`project_cuicuisha`
- 主场景：`res://scene/LiveStream.tscn`
- Autoload：`LLM` → `res://script/LLM/llm_connect.gd`
- 分辨率：1920x1080，60 FPS，borderless
- 插件：`addons/godot_mcp/plugin.cfg`、`addons/gut/plugin.cfg`
- GDExtension：`gd_cubism=true`
- 渲染：`gl_compatibility`
- 物理：Jolt Physics

`AGENTS.md` 是指向 `CLAUDE.md` 的 symlink，项目级 agent 说明应维护本文件。

## 新 Agent 快速入口

接手本仓库时先读本文件，再按任务类型查看对应代码。不要先大范围重构；本项目已经有 LLM、VTuber、观众系统、直播队列、资源配置和 Godot MCP 工作流，优先复用现有基础设施。

推荐熟悉顺序：

1. `project.godot`：确认 Autoload、插件、主场景、渲染和分辨率。
2. `scene/LiveStream.tscn` + `script/livestream/LiveStream.gd`：直播主场景、弹幕/礼物渲染、观众事件入口。
3. `script/livestream/AnchorRuntime.gd`：主播消息优先级队列、字幕转发、主播回复回流。
4. `scene/Vtuber.tscn` + `script/vtuber/VtuberCharacter.gd` + `script/vtuber/BaseCharacterLLM.gd`：VTuber 两阶段 LLM 管线、假流式字幕、Live2D 表情/动作完成信号。
5. `script/LLM/`：Provider、请求队列、SSE/非流式解析、Function Calling、并发控制。
6. `script/audience/` + `resources/audience/`：观众调度、群体观众、榜上观众、钱包/经济模型、会话配置。
7. `config/model_setting.cfg` + 本地 `config/model_secrets.local.cfg`：模型配置与密钥来源；密钥文件不得提交。

常见任务定位：

| 任务 | 优先查看 |
|------|---------|
| 主播回复、字幕、表情/动作时序 | `script/vtuber/VtuberCharacter.gd`、`script/vtuber/Live2DController.gd`、`scene/Vtuber.tscn` |
| 主播队列、完成后继续处理下一条 | `script/livestream/AnchorRuntime.gd`、`script/livestream/LiveStream.gd` |
| LLM 请求、工具调用、队列问题 | `script/LLM/llm_connect.gd`、`script/LLM/llm_request.gd`、`script/LLM/llm_tool*.gd` |
| 弹幕、礼物、SC、直播 UI | `script/livestream/LiveStream.gd`、`script/livestream/DanmakuLabel.gd`、`script/livestream/ScPanel.gd`、`script/livestream/GiftEffect.gd` |
| 观众系统、群体分类、核心粉丝 | `script/audience/AudienceDirector.gd`、`script/audience/groups/`、`script/audience/fans/` |
| 观众 Function Calling | `script/audience/tools/SubmitAudienceGroupReactionTool.gd`、`script/audience/tools/SubmitFanProfileActionTool.gd` |
| 资源字段与 Inspector 配置 | `script/*/resources/*.gd`、`resources/**/*.tres` |
| 场景节点、Inspector 属性、运行日志 | Godot MCP Native 优先，必要时才 fallback 到 headless Godot。调用 `godot-interactive` skill |
| GUT 测试与覆盖率 | `.gutconfig.json`、`test/unit/`、`test/integration/`、`tools/test_coverage.gd`。调用 `godot-gut-test` skill |

开发时保持中文说明优先；命令、路径、类名、工具名、commit hash 等可执行标识保持原样。用户明确说“不要写 test / 不用写 test”时，不新增测试任务。

## 目录结构

```
config/             # LLM Provider、公用模型配置、本地密钥
config/audience/    # 观众配置补充目录
scene/              # Godot 场景文件（Entry / LiveStream / Vtuber）
scene/prefab/       # 独立场景 prefab（GiftEffect / ScPanel 等，由 LiveStream 实例化）
script/LLM/         # LLM 集成层（Provider、请求、消息、工具、工具调用）
script/vtuber/      # VTuber 角色、Live2D 控制、角色配置、Live2D Function Calling 工具
script/livestream/  # 直播主场景、主播运行时、弹幕、SC 面板、礼物特效、礼物资源脚本
script/audience/    # 观众系统（调度、事件、群体、榜上观众、资源、会话、工具）
resources/          # 入库 Resource 数据（VTuber、礼物、观众群体、榜上观众、会话）
addons/             # gd_cubism、godot_mcp、gut
assets/             # Live2D 模型与直播素材
third_party/        # git 子模块（gd_cubism、live-scene）
test/               # GUT 测试，按模块分为 unit / integration
tools/              # 项目内验证脚本，例如覆盖率门禁
docs/superpowers/   # specs / plans 设计与实施计划
docs/reference/     # 外部参考资料与调研文档
.claude/skills/     # 项目级技能说明
.codex/config.toml  # Codex MCP 配置
.mcp.json           # MCP 客户端配置
```

## 场景结构

### `scene/LiveStream.tscn`

根节点 `直播间`（Control），脚本 `script/livestream/LiveStream.gd`。

```
直播间 (Control)
├── 背景 (ColorRect)
├── 主布局 (HBoxContainer)
│   ├── 左侧面板 (VBoxContainer)
│   │   ├── 主播信息栏 (Label)
│   │   └── 直播画面 (Control)
│   │       ├── 虚拟主播  ← 实例化 scene/Vtuber.tscn，主播角色和 Live2D
│   │       └── 字幕区 (Label)  ← VtuberCharacter / AnchorRuntime 转发更新
│   └── 右侧面板 (VBoxContainer)
│       ├── 醒目留言标题 (Label)
│       ├── 醒目留言区 (VBoxContainer)  ← 动态实例化 scene/prefab/ScPanel.tscn
│       ├── 分隔线 (HSeparator)
│       ├── 弹幕标题 (Label)
│       ├── 弹幕滚动区 (ScrollContainer)
│       │   └── 弹幕列表 (VBoxContainer)
│       └── 输入区 (HBoxContainer)
│           ├── 输入框
│           ├── 发送按钮
│           └── 送礼按钮
├── 弹幕飘屏层 (Control)  ← 飘屏弹幕和礼物特效父节点，动态实例化 scene/prefab/GiftEffect.tscn
├── 观众事件 (Node) [AudienceEventHub]  ← 汇总子源观众事件并通知主播回复
│   └── 观众调度器 (Node) [AudienceDirector]  ← 观众系统调度入口
│       ├── 观众群体管理器 (Node) [AudienceGroupManager]
│       └── 粉丝管理器 (Node) [FanProfileManager]
└── 主播运行时 (Node) [AnchorRuntime]  ← 自驱循环调度主播消息
	└── 主播角色 (Node)  ← VtuberCharacter 引用，由 AnchorRuntime 解析赋值
```

### `scene/prefab/GiftEffect.tscn`

根节点 `GiftEffect`（TextureRect），脚本 `script/livestream/GiftEffect.gd`。礼物图标特效，由 `弹幕飘屏层` 动态实例化。

### `scene/prefab/ScPanel.tscn`

根节点 `ScPanel`（PanelContainer），脚本 `script/livestream/ScPanel.gd`。

```
ScPanel (PanelContainer)
└── VBoxContainer
	├── NameLabel (%NameLabel)  ← 发送者名称
	└── ContentLabel (%ContentLabel)  ← SC 正文
```

### `scene/Vtuber.tscn`

根节点 `Vtuber` 使用 `script/vtuber/VtuberCharacter.gd`。

```
Vtuber
└── GDCubismUserModel
	├── GDCubismEffectBreath
	├── GDCubismEffectEyeBlink
	└── Live2dController (script/vtuber/Live2DController.gd)
```
- `Live2dController` → `script/vtuber/Live2DController.gd`

场景和节点编辑优先使用 Godot MCP Native。`.tscn` 手工编辑只作为 MCP 缺失或无法完成时的 fallback，并需要说明原因。

## 运行管线

### 主播两阶段 LLM 管线

```
玩家/观众触发主播回复
  → LiveStream._on_audience_event_received()
  → AnchorRuntime.enqueue_anchor_message(user, text, priority)
  → VtuberCharacter.submit_chat_message()
  → BaseAICharacter.send_message()
  → LLMConnect.start_chat()
  → LLMRequest 驱动 OpenAI-compatible /chat/completions
  → VtuberCharacter 收集对话文本
  → Live2DController.analyze_and_apply()
  → set_expression / set_motion / set_parameters
  → 表情开始后 VtuberCharacter 按配置假流式输出字幕
  → presentation_completed
  → AnchorRuntime.notify_anchor_reply()
  → AudienceEventHub.notify_anchor_reply()
  → AudienceDirector.receive_anchor_reply()
```

关键要求：

- `VtuberCharacter` 是表现完成门：只有 `presentation_completed` 后，`AnchorRuntime` 才继续下一轮。
- 假流式字幕由 `fake_stream_enabled`、`fake_stream_chars_per_second`、`fake_stream_punctuation_pause` 控制。
- 对话文本先生成，Live2D 控制再分析并触发表情/动作；字幕应在表情开始后逐步显示。
- `response_error` 会释放 `AnchorRuntime` 队列锁并继续下一条。

### 主播自驱循环

`AnchorRuntime` 启动后立即进入自驱循环，无需外部触发即可持续输出直播内容。

轮次类型：

| 类型 | 说明 |
|------|------|
| `self_driven` | 自驱轮：主播自主发言，观众弹幕作为上下文注入 |
| `audience_response` | 观众回复轮：高优先级观众事件触发主播回应 |
| `gift_sc_response` | 礼物/SC 回复轮：独立谢礼物通道，与自驱轮串行 |
| `system_direct` | 系统直发轮：跳过 LLM，直接输出指定文本 |

自驱循环机制：

- 每轮自驱开始时快照观众事件缓冲，轮结束后清空已消费快照。
- Gift/SC 回复走独立通道，不占用自驱轮；连续谢礼物有上限（`MAX_CONSECUTIVE_GIFT_SC`），防止自驱饥饿。
- 观众事件通过 `buffer_audience_event()` 缓冲，自驱轮消费快照作为上下文。
- LLM 使用 `speak` 工具分段输出语段，`VtuberCharacter` 收集后按顺序假流式显示。
- 错误退避：连续错误时暂停自驱，指数退避后重试。

### 观众事件管线

```
AudienceDirector tick / anchor_reply_completed / 外部事件
  → AudienceGroupManager / FanProfileManager
  → AudienceGroupCharacter / FanProfileCharacter
  → BaseAICharacter + LLMConnect
  → submit_audience_group_reaction / submit_fan_profile_action
  → AudienceEventResult
  → AudienceDirector.publish_result()
  → AudienceEventHub.audience_event_received
  → LiveStream 渲染弹幕 / SC / 礼物 / 关注
  → metadata.anchor_trigger 为 true 时进入 AnchorRuntime
```

观众系统原则：

- 群体观众和 FanProfile 粉丝都由 LLM 驱动，不使用纯随机文本替代。
- 群体观众复用 `BaseAICharacter`，每个 `AudienceGroupCharacter` 表示一类观众的群体意识。
- FanProfile 粉丝复用 `BaseAICharacter`，每个 `FanProfileCharacter` 有独立 persona、speech_style、relationship、memory_summary、在线状态和 wallet。
- FanProfile 粉丝消费由 `FanWallet` 校准，LLM 只看语义预算标签，不直接拿内部预算数字。
- 观众模型选择使用 `AudienceModelSelector` 按 `performance_level` 选最低满足模型，不另造模型等级体系。

## 核心类

### LLM 层

| 类 | 脚本 | 职责 |
|----|------|------|
| `LLMConnect` | `script/LLM/llm_connect.gd` | 全局 Autoload，Provider 管理、并发控制、优先队列、请求驱动 |
| `ProviderManager` | `script/LLM/llm_provider.gd` | 加载 `config/model_setting.cfg` 与 `config/model_secrets.local.cfg`，注册 Provider / Model |
| `LLMRequest` | `script/LLM/llm_request.gd` | 单次请求状态机，HTTPClient、SSE、非流式 JSON、tool_calls 重入 |
| `LLMMessage` | `script/LLM/llm_message.gd` | 消息数据与 OpenAI 格式转换 |
| `LLMTool` | `script/LLM/llm_tool.gd` | Function Calling 工具基类 |
| `LLMToolCall` | `script/LLM/llm_tool_call.gd` | LLM 返回工具调用解析 |

### VTuber 层

| 类 | 脚本 | 职责 |
|----|------|------|
| `BaseAICharacter` | `script/vtuber/BaseCharacterLLM.gd` | AI 角色基类：历史、工具、Provider 切换、上下文压缩、请求回调 |
| `VtuberCharacter` | `script/vtuber/VtuberCharacter.gd` | 主播角色：对话 LLM、Live2D 控制、假流式字幕、`presentation_completed` |
| `Live2DController` | `script/vtuber/Live2DController.gd` | 控制 LLM：根据对话调用 Live2D 工具 |
| `VtuberCharacterConfigResource` | `script/vtuber/resources/VtuberCharacterConfigResource.gd` | 主播系统提示词、对话模型、控制模型、控制上下文轮数 |

### 直播层

| 类 | 脚本 | 职责 |
|----|------|------|
| `LiveStream` | `script/livestream/LiveStream.gd` | 主场景控制器：观众事件分发、弹幕/SC/礼物渲染、主播消息提交 |
| `AnchorRuntime` | `script/livestream/AnchorRuntime.gd` | 主播运行时：自驱循环调度、观众事件快照、gift/SC 独立通道、字幕转发、回复回流 |
| `DanmakuLabel` | `script/livestream/DanmakuLabel.gd` | 飘屏弹幕 Label |
| `ScPanel` | `script/livestream/ScPanel.gd` | SC 面板 |
| `GiftEffect` | `script/livestream/GiftEffect.gd` | 礼物特效 |
| `GiftCatalogResource` | `script/livestream/resources/GiftCatalogResource.gd` | 礼物目录 Resource |
| `GiftTypeResource` | `script/livestream/resources/GiftTypeResource.gd` | 单个礼物 Resource |

### 观众层

| 类 | 脚本 | 职责 |
|----|------|------|
| `AudienceEventHub` | `script/audience/AudienceEventHub.gd` | 直播间内部观众事件入口，连接子源并广播主播回复 |
| `AudienceDirector` | `script/audience/AudienceDirector.gd` | 观众调度入口：消费校验、主播触发、会话统计、事件路由 |
| `AudienceModelSelector` | `script/audience/AudienceModelSelector.gd` | 按 `performance_level` 选择最低满足模型 |
| `AudienceEvent` | `script/audience/events/AudienceEvent.gd` | 观众输入事件上下文 |
| `AudienceEventResult` | `script/audience/events/AudienceEventResult.gd` | 观众 LLM 行动结果 |
| `AudienceGroupManager` | `script/audience/groups/AudienceGroupManager.gd` | 加载群体 Profile，实例化/提交群体事件 |
| `AudienceGroupCharacter` | `script/audience/groups/AudienceGroupCharacter.gd` | LLM 驱动的群体意识角色 |
| `FanProfileManager` | `script/audience/fans/FanProfileManager.gd` | 加载粉丝 Profile，管理在线状态、动态粉丝和 CoreFan 判定 |
| `FanProfileCharacter` | `script/audience/fans/FanProfileCharacter.gd` | LLM 驱动的持久粉丝人格 |
| `FanWallet` | `script/audience/fans/FanWallet.gd` | 钱包、预算、消费触发、金额校准 |
| `FanAction` | `script/audience/fans/FanAction.gd` | 粉丝行动意图 |
| `StreamSessionStats` | `script/audience/session/StreamSessionStats.gd` | 直播会话统计 |
| `StreamStatsSnapshot` | `script/audience/session/StreamStatsSnapshot.gd` | 会话统计快照 |
| `AudienceGroupProfileResource` | `script/audience/resources/AudienceGroupProfileResource.gd` | 群体观众配置 |
| `FanProfileResource` | `script/audience/fans/FanProfileResource.gd` | 粉丝档案配置 |
| `AudienceSessionConfigResource` | `script/audience/resources/AudienceSessionConfigResource.gd` | 会话触发窗口、主播触发策略、优先级 |

## LLM Function Calling 工具

| 工具名 | 脚本 | 功能 |
|--------|------|------|
| `set_expression` | `script/vtuber/tools/SetExpressionTool.gd` | 切换表情（`exp_01` ~ `exp_08`） |
| `set_motion` | `script/vtuber/tools/SetMotionTool.gd` | 播放动作（Idle/默认组，优先级 0-3） |
| `set_parameters` | `script/vtuber/tools/SetParametersTool.gd` | 微调 Live2D 参数（眼部、眉毛、嘴型、头部旋转） |
| `speak` | `script/vtuber/tools/SpeakTool.gd` | 主播分段语段输出，LLM 一次响应中可多次调用 |
| `submit_audience_group_reaction` | `script/audience/tools/SubmitAudienceGroupReactionTool.gd` | 群体观众提交弹幕/反应结果 |
| `submit_fan_profile_action` | `script/audience/tools/SubmitFanProfileActionTool.gd` | 粉丝提交 message / sc / gift / follow 行动 |

## 直播事件与优先级

`LiveStream._on_audience_event_received()` 按 `metadata.type` 分发事件。

| 类型 | 说明 | 主播触发 |
|------|------|----------|
| `player` | 本地玩家输入，渲染为青色弹幕 | 总是触发，默认优先级 30 |
| `sc` | 醒目留言，渲染 SC、弹幕 | 由 `metadata.anchor_trigger` / session config 决定 |
| `gift` | 礼物事件，渲染礼物特效 | 由 `metadata.anchor_trigger` / session config 决定 |
| `follow` | 关注事件 | 由 `metadata.anchor_trigger` / session config 决定 |
| `fan_profile_intent` | FanProfile 行动，按 `metadata.action_type` 渲染 message / sc / gift / follow | 由 `metadata.anchor_trigger` / session config 决定 |
| `normal` | 普通弹幕 | 默认不触发，除非 metadata 指定 |

主播队列由 `AnchorRuntime` 维护，优先级数值越大越先处理。当前配置中玩家输入通常为 30，SC 默认主播优先级来自 `AudienceSessionConfigResource.sc_anchor_priority`，礼物/关注/普通榜上观众消息由会话配置控制。

## 配置文件与资源

| 文件 | 用途 | 入库 |
|------|------|------|
| `config/model_setting.cfg` | Provider、模型、`performance_level`、`max_context`、`max_concurrent` | 是 |
| `config/model_secrets.local.cfg` | API 密钥 | 否，绝对不能提交 |
| `.mcp.json` | 通用 MCP 客户端配置，`godot` 使用 `streamable-http` 指向 `http://localhost:9080/mcp` | 是 |
| `.codex/config.toml` | Codex MCP 配置，`godot` 使用 `streamableHttp` 指向同一地址 | 是 |
| `.gutconfig.json` | GUT 测试目录与递归配置 | 是 |
| `resources/vtuber/default_vtuber_config.tres` | 主播角色设定、对话模型、控制模型、系统提示词 | 是 |
| `resources/livestream/gifts/default_gift_catalog.tres` | 礼物目录 | 是 |
| `resources/livestream/gifts/*.tres` | 单个礼物类型（heart/star/rocket/gift_box） | 是 |
| `resources/audience/groups/*.tres` | 群体观众 Profile（girlfriend_fans/cp_fans/gameplay_fans/dialogue_fans/meme_fans/data_support_fans/critical_fans） | 是 |
| `resources/audience/fans/*.tres` | FanProfile 粉丝 Profile（持久人格、钱包配置） | 是 |
| `resources/audience/session/default_session.tres` | 会话触发窗口、主播触发策略、经济参数 | 是 |

当前模型配置：

- 默认 Provider：`deepseek`
- 全局并发：`max_concurrent=3`
- `deepseek.deepseek-v4-flash`：`performance_level=4`
- `deepseek.deepseek-v4-pro`：`performance_level=5`
- `openrouter.z-ai/glm-4.5-air`：`performance_level=2`
- `openrouter.nvidia/nemotron-3-nano-30b-a3b`：`performance_level=2`
- `openrouter.openai/gpt-oss-20b`：`performance_level=1`

## Godot MCP Native

项目使用 `addons/godot_mcp` 中的 Godot MCP Native 插件作为编辑器侧 MCP 服务。插件通过 `res://addons/godot_mcp/plugin.cfg` 启用，本仓库当前 HTTP 地址为 `http://localhost:9080/mcp`，配置见 `.mcp.json` 和 `.codex/config.toml`。

### 新机启用步骤

1. **打开 Godot 编辑器**，用 Godot 4.6+ 打开本项目。
2. **确认插件已启用**：Project > Project Settings > Plugins，勾选 `Godot MCP Native`（`project.godot` 已写入 `enabled=PackedStringArray("res://addons/godot_mcp/plugin.cfg", ...)`）。
3. **配置传输模式**：编辑器顶部出现 `MCP` 面板 > Settings 标签 > 传输模式选 `http` > 端口设为 `9080`（默认值）。
4. **启动服务**：勾选 `Auto Start`（`plugin.cfg` 中 `auto_start=true` 已默认开启），或手动点击 `Start Server`。
5. **验证连通**：MCP 面板显示 `Status: Running`，URL 显示 `http://localhost:9080/mcp`。
6. **确认客户端配置**：`.mcp.json` 已配置 `streamable-http` 指向 `http://localhost:9080/mcp`，无需额外修改。

### 故障排查

重要状态：**Godot MCP Native 在本项目中是可用能力**。如果当前会话没有暴露 `mcp__godot__*` 工具，优先判断为客户端侧工具暴露 bug 或会话桥接问题，不要直接下结论说 Godot MCP 不可用。排查顺序：

1. Godot 编辑器已打开本项目？
2. 插件已启用（Project Settings > Plugins）？
3. MCP 面板显示 `Running`？
4. `http://localhost:9080/mcp` 可访问？
5. `.mcp.json` 中 URL 与插件端口一致？

只有在确认编辑器/插件/端口确实不可用后，才记录 MCP 不可用并选择 fallback。

MCP 使用规则：

- 场景、节点、Inspector 属性、编辑器运行、截图、调试日志优先走 Godot MCP Native。
- 每次使用前以当前会话实际暴露的 `mcp__godot__*` 工具为准；不要把 README 或其他客户端的工具名当作硬前置。
- 常见能力可能覆盖 `get_project_info`、`get_scene_tree`、`create_node`、`update_node_property`、`read_script`、`modify_script`、`create_scene`、`save_scene`、`run_project`、`get_editor_logs` 等；实际命名可能在 MCP 客户端中显示为 snake_case 或 kebab-case。
- 若需要的 MCP 能力不存在，记录缺口，再选择文件编辑、手动编辑器检查或 headless Godot fallback。
- `headless Godot` 主要用于 CI 批处理、导入、GUT、覆盖率脚本，或 MCP 前置条件不满足时的 fallback。

## 测试与验证

- 框架：GUT（`addons/gut/`）。编写测试前调用 `godot-gut-test` skill。
- 配置：`.gutconfig.json`
- 测试目录：`test/unit/`、`test/integration/`，`include_subdirs=true`
- 常规运行：`godot -d -s --path "$PWD" addons/gut/gut_cmdln.gd`
- 覆盖率门禁：`tools/test_coverage.gd`
- 覆盖率运行：`godot -d -s --path "$PWD" tools/test_coverage.gd`

`tools/test_coverage.gd` 使用项目内文件级覆盖率度量：扫描 `res://script/**/*.gd`，再从测试文件中收集显式出现的 `res://script/...` 路径，阈值为 `90.0%`。新增测试时保持精确的 `res://script/...` 字面路径，避免覆盖率脚本漏计。

## Skill 决策矩阵

执行下表对应的任务前，**必须先通过 Skill 工具调用对应 skill**，不要跳过 skill 直接操作。

| 触发条件 | 调用 Skill |
|---------|-----------|
| 编辑场景/节点、运行编辑器、截图、调试日志、MCP fallback | `godot-interactive` |
| 设计场景架构、规划节点层级、选择布局容器或资源边界 | `godot-scene-design` |
| 编写/审查/重构 GDScript 代码（命名、类型、信号、反模式） | `godot-gdscript-guide` |
| 用户明确要求写测试、跑测试、GUT、单元测试或集成测试 | `godot-gut-test` |
| 编写或修改 .gdshader 文件 | `godot-shader` |
| 编写 `docs/superpowers/plans/` 或 `specs/` 下的实施计划 | `cuicuisha-plan-docs` |

场景设计决策用 `godot-scene-design`；设计确认后的实际 .tscn 编辑用 `godot-interactive`。用户说"不要写 test"时不触发 `godot-gut-test`。

## 开发约束

- **API 密钥**：绝对不提交 `config/model_secrets.local.cfg`。
- **Live2D 资源**：模型文件在 `assets/model3/`，通过 `gd_cubism` GDExtension 加载。
- **场景文件**：`.tscn` 结构复杂，优先使用 Godot MCP Native 操作和验证。
- **MCP 优先**：场景、节点、运行、截图、调试输出优先走 Godot MCP Native；headless Godot 是 fallback 或批处理验证工具。
- **编辑器 vs 运行时**：`BaseAICharacter`、`VtuberCharacter`、`AudienceGroupCharacter`、`FanProfileCharacter` 使用 `@tool`，运行时逻辑需用 `Engine.is_editor_hint()` 保护。
- **上下文压缩**：`BaseAICharacter.compress_history()` FIFO 删除较早消息，保留 system prompt，以模型硬限制和角色软限制中较小值为准。
- **并发控制**：LLM 请求全局并发限制默认 3，溢出进入优先级队列。
- **Function Calling**：观众与 Live2D 工具都复用 `LLMTool` / `LLMToolCall`，不要另起工具协议。
- **观众系统**：复用 `BaseAICharacter`、`LLMConnect`、`performance_level`、现有 managers/resources；不要另建平行 LLM 门户或模型等级。
- **主播完成门**：不要绕过 `presentation_completed` 推进主播队列；否则会破坏表情、字幕和下一条消息的时序。
- **文档计划**：Superpowers plan/spec 放在 `docs/superpowers/plans/` 和 `docs/superpowers/specs/`，中文说明优先。
- **测试约束**：用户说“不要写 test / 不用写 test / no tests”时，不新增 GUT 或覆盖率任务。
