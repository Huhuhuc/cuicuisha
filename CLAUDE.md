# cuicuisha — AI VTuber 直播系统

## 项目概述

基于 Godot 4.6 的虚拟主播直播应用。核心管线：**LLM 对话生成 → Live2D 表情/动作控制 → 直播 UI 呈现**。

- 引擎：Godot 4.6+，GL Compatibility 渲染
- 主场景：`scene/LiveStream.tscn`
- 分辨率：1920x1080，60 FPS

## 目录结构

```
config/          # LLM Provider、模型密钥
scene/           # Godot 场景文件（Entry / LiveStream / Vtuber）
script/LLM/      # LLM 集成层（连接、消息、工具调用、Provider 管理）
script/vtuber/   # VTuber 角色（基类、Live2D 控制、Function Calling 工具）
script/audience/ # 观众系统（调度器、事件中心、群体管理、榜上观众、经济模型）
script/livestream/ # 直播逻辑（主场景控制器、礼物资源）
resources/       # Godot Resource 文件（角色配置、礼物目录、观众配置、会话配置）
addons/          # gd_cubism（Live2D）、godot_mcp（MCP 桥接）、gut（测试）
assets/          # Live2D 模型、直播素材
third_party/     # git 子模块（gd_cubism、live-scene）
```

## 架构

### Autoload 单例

| 名称 | 脚本 | 职责 |
|------|------|------|
| `LLM` | `script/LLM/llm_connect.gd` | 全局 LLM 连接管理，请求队列，流式/非流式，Function Calling |

### Godot MCP Native

项目使用 `addons/godot_mcp` 中的 Godot MCP Native 插件作为编辑器侧 MCP 服务。插件通过 `res://addons/godot_mcp/plugin.cfg` 启用，本仓库当前插件代码默认使用 HTTP `http://localhost:9080/mcp`，本地 MCP 配置见 `.mcp.json`。

与旧版 `godot-mcp` 的区别：

- 旧版插件依赖外部 `npx @coding-solo/godot-mcp` 服务，通过 Godot 内 WebSocket 桥接到端口 `6550`。
- 旧版插件会注册 `MCPGameBridge` autoload；Native 版不再需要该 autoload，也不保留 `addons/godot_mcp/game_bridge/`。
- Native 版服务器在 Godot 插件内原生实现，支持 HTTP/stdio 传输，默认 HTTP 端口由插件 `http_port` 决定。
- Native 版工具面覆盖节点、脚本、场景、编辑器、调试、项目/资源管理；上游 README 可能比当前仓库插件代码更新，因此每次使用前仍以当前会话暴露的 MCP 工具为准。

### 两阶段 LLM 管线

```
用户/弹幕输入 → VtuberCharacter.submit_chat_message()
  ↓
[阶段 1: 对话] BaseAICharacter.send_message()
  → 对话 LLM 流式生成文本
  → chunk_received 实时更新字幕
  ↓
[阶段 2: Live2D 控制] Live2DController.analyze_and_apply()
  → 控制 LLM 分析对话内容
  → Function Calling 调用工具（set_expression / set_motion / set_parameters）
  → 执行于 GDCubismUserModel
  ↓
[presentation_completed] → UI 更新，处理队列中下一条弹幕
```

### 核心类

| 类 | 脚本 | 职责 |
|----|------|------|
| `LLMConnect` | `script/LLM/llm_connect.gd` | API 客户端，HTTP 连接状态机，并发控制，工具自动执行 |
| `ProviderManager` | `script/LLM/llm_provider.gd` | 多 Provider 注册，模型配置，API 密钥管理 |
| `LLMMessage` | `script/LLM/llm_message.gd` | 消息数据，OpenAI 格式转换 |
| `LLMTool` | `script/LLM/llm_tool.gd` | Function Calling 工具基类（子类实现 `execute()`） |
| `LLMToolCall` | `script/LLM/llm_tool_call.gd` | LLM 返回的工具调用解析 |
| `BaseAICharacter` | `script/vtuber/BaseCharacterLLM.gd` | AI 角色基类：对话历史、工具注册、上下文压缩、Provider 切换 |
| `VtuberCharacter` | `script/vtuber/VtuberCharacter.gd` | VTuber 角色：两阶段管线协调、字幕呈现 |
| `Live2DController` | `script/vtuber/Live2DController.gd` | 控制 LLM：分析对话 → 驱动 Live2D 表情/动作 |
| `LiveStream` | `script/livestream/LiveStream.gd` | 直播主场景：弹幕渲染、礼物系统、优先级队列 |
| `AudienceDirector` | `script/audience/AudienceDirector.gd` | 观众调度入口：消费校验、主播回复上下文、事件路由 |
| `AudienceEventHub` | `script/audience/AudienceEventHub.gd` | 直播间内部事件总线：子源连接、主播回复广播 |
| `AudienceModelSelector` | `script/audience/AudienceModelSelector.gd` | 按 performance_level 选择最低满足模型 |
| `AudienceGroupManager` | `script/audience/groups/AudienceGroupManager.gd` | 群体意识弹幕管理：Profile 加载、群体分发 |
| `RankedViewerManager` | `script/audience/ranked_viewers/RankedViewerManager.gd` | 榜上观众管理：持久粉丝人格、钱包、经济模型 |

### LLM Function Calling 工具

| 工具 | 脚本 | 功能 |
|------|------|------|
| `SetExpressionTool` | `script/vtuber/tools/SetExpressionTool.gd` | 切换表情（exp_01 ~ exp_08） |
| `SetMotionTool` | `script/vtuber/tools/SetMotionTool.gd` | 播放动作（Idle/默认组，优先级 0-3） |
| `SetParametersTool` | `script/vtuber/tools/SetParametersTool.gd` | 微调 Live2D 参数（眼部、眉毛、嘴型、头部旋转） |

### 直播事件优先级

| 类型 | 优先级 | 说明 |
|------|--------|------|
| 玩家输入 | 30 | 最高优先 |
| Super Chat | 20 | 付费消息 |
| 普通弹幕 | 1 | 串行处理 |

## 配置文件

| 文件 | 用途 | 入库 |
|------|------|------|
| `config/model_setting.cfg` | Provider 注册、模型配置、默认值 | 是 |
| `config/model_secrets.local.cfg` | API 密钥 | **否**（gitignore） |
| `resources/vtuber/default_vtuber_config.tres` | VTuber 角色设定、控制模型配置、系统提示词 | 是 |
| `resources/livestream/gifts/default_gift_catalog.tres` | 礼物类型目录（名称、价格、好感度、图标） | 是 |
| `resources/audience/groups/*.tres` | 观众群体 Profile（权重、阈值、触发规则） | 是 |
| `resources/audience/ranked_viewers/*.tres` | 榜上观众 Profile（属性、钱包配置） | 是 |
| `resources/audience/session/default_session.tres` | 直播会话配置（触发阈值、优先级、经济参数） | 是 |

## 开发约束

- **API 密钥**：绝对不提交 `config/model_secrets.local.cfg`，密钥仅存于本地
- **Live2D 资源**：模型文件在 `assets/model3/`，通过 gd_cubism GDExtension 加载
- **场景文件 (.tscn)**：结构复杂，优先使用 Godot MCP Native 的场景/节点工具操作，避免手动编辑
- **Godot 验证协议**：场景、节点、运行、截图、调试输出优先走 Godot MCP Native；仅在 MCP 不满足前置条件、CI 批处理、无编辑器环境、或用户明确要求时使用 headless Godot，并在结果中说明 fallback 原因
- **编辑器 vs 运行时**：`BaseAICharacter` 使用 `@tool`，`Engine.is_editor_hint()` 区分编辑器和运行时逻辑
- **上下文压缩**：FIFO 删除最早消息（保留 system_prompt），以模型硬限制和角色软限制中较小值为准
- **并发控制**：LLM 请求全局并发限制（默认 3），溢出进入优先级队列

## Skill 决策矩阵

| Skill | 适用场景 |
|-------|---------|
| `godot-interactive` | 场景/节点/运行验证/截图/调试输出；优先 Godot MCP Native，先检查当前 MCP 工具面 |
| `godot-scene-design` | 设计场景层级、节点类型、布局结构；只产出设计意图，实际 .tscn 创建或修改交给 Godot MCP Native |
| `godot-gdscript-guide` | 编写或审查 GDScript 代码（命名、类型、信号、反模式）；不负责场景结构编辑 |
| `godot-gut-test` | 仅当用户明确要求写测试、跑测试、GUT、单元测试或集成测试时使用；若用户要求“不要写 test/不用写 test”，不得新增测试任务 |
| `godot-shader` | 编写或修改 Shader（2D/3D 效果、后处理） |
| `cuicuisha-plan-docs` | 编写 `docs/superpowers/plans/` 实施计划；中文 plan、Superpowers 结构、MCP 优先验证与无测试约束 |

## 测试

- 框架：GUT（`addons/gut/`）
- 运行：`godot -d -s --path "$PWD" addons/gut/gut_cmdln.gd`
- 测试目录：`test/unit/`、`test/integration/`

## MCP

- Godot MCP Native 插件已替换旧版 `godot-mcp`；不要再依赖 `MCPGameBridge` autoload、`game_bridge/` 路径、WebSocket `6550` 或 `npx @coding-solo/godot-mcp`。
- 本仓库当前 Native 插件默认 HTTP 地址为 `http://localhost:9080/mcp`，`.mcp.json` 使用该地址连接；若后续按上游 README 改为其他端口，需同步插件 `http_port`、`.mcp.json` 和本节说明。
- 使用前需 Godot 编辑器打开项目且插件已启用。若 MCP 客户端不能直连 HTTP，需要按客户端要求使用 `streamableHttp` 或 `mcp-remote` 适配。
- 每次使用前以当前会话实际暴露的 `mcp__godot__*` 工具为准；不要把旧版、上游 README、或其他客户端的工具名当作硬前置。
- Native 常见能力覆盖 `get_project_info`、`get_scene_tree`、`create_node`、`update_node_property`、`read_script`、`modify_script`、`create_scene`、`save_scene`、`run_project`、`get_editor_logs` 等；实际命名可能在 MCP 客户端中显示为 snake_case 或 kebab-case。
- 若需要的 MCP 能力不存在，记录缺口并选择文件编辑、手动编辑器检查或 headless fallback。
