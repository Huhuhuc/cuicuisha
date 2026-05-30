# 她的房间 / 记忆空间设计

## 背景

本设计替代原 `2026-05-20-pre-stream-preparation-interface-design.md` 的直播前整备页方向。新的首版目标不是在直播前做一个独立整备页面，而是建立“她的房间”作为游戏的长期配置空间和主入口。

资产仓库中的房间设计将房间与直播间区分为两个不同状态：直播间有观众、表演性强、压力高；房间没有观众、压力低，核心功能是塑造人格、建立关系、解锁 Prompt、影响 Memory 形成和长期关系沉淀。当前实现应尊重这个边界：房间是长期配置层，直播间是运行层。

本轮已确认的范围是“房间壳子 + 入口占位”。首版不实现完整记忆系统、养成系统、换装系统、商店系统，也不实现复杂的身体点位导航。首版只需要提供一个轻量房间感的主场景，让玩家能从房间进入现有直播间，并能从直播间结束后返回房间。

参考文档：

- `docs/cuicuisha_asset/策划文档/02_系统设计/直播外/GDD-Room.md`
- `docs/cuicuisha_asset/策划文档/02_系统设计/直播中/直播系统.md`
- `docs/cuicuisha_asset/策划文档/02_系统设计/直播外/养成系统.md`
- `docs/cuicuisha_asset/策划文档/00_总案/GDD-onepage.md`
- `docs/cuicuisha_asset/策划文档/02_系统设计/直播外/GDD-商店.md`

## 用户确认的决策

1. 首版范围采用“房间壳子 + 记忆优先”的方向，但由于当前没有记忆系统，实际可操作功能只保留直播入口。
2. 首版不考虑复杂 UI，不做身体点位、连接线、局部放大或伪相机层。
3. 功能入口使用右侧竖排按钮。
4. 右侧按钮展示完整主入口：`直播 / 记忆 / 养成 / 换装 / 商店`。
5. 首版只有 `直播` 可用，其余入口都是占位提示。
6. 点击 `直播` 直接进入现有 `res://scene/LiveStream.tscn`，不生成开播配置，不传递 `pre_stream_config`。
7. 直播间增加“结束直播/返回房间”入口，点击后直接回到 `res://scene/Room.tscn`，不做结算页，不生成候选记忆。
8. 新场景命名为 `Room`：`scene/Room.tscn` + `script/room/Room.gd`。
9. `Room.tscn` 设为 `project.godot` 的 `run/main_scene`。
10. 玩家可见主标题使用“她的房间”。
11. 首版 UI 使用轻量房间感：简单背景、主播站位/占位展示区、右侧按钮和状态文案。
12. 不新增 GUT 测试，只做 Godot headless 场景加载验证。

## 系统关系

本项目的非直播系统应按职责分层：

```text
商店：购买资源、能力、装扮、房间/直播间外观
  -> 房间 / 记忆空间：长期配置层，承载人格、记忆、养成、换装和进入直播
  -> 直播间：运行层，执行主播自驱、观众系统、礼物/SC 和直播 UI
  -> 下播返回房间：未来沉淀记忆、结算收益、继续配置
```

首版只实现其中最薄的一条闭环：

```text
Room.tscn
  -> 点击“直播”
  -> LiveStream.tscn
  -> 点击“结束直播 / 返回房间”
  -> Room.tscn
```

这个闭环是后续接入记忆系统、商店系统、换装系统和养成系统的基础。首版不应该在 `Room` 中复制 `LiveStream` 的观众系统、主播队列、LLM 请求或礼物逻辑。

## 页面定位

`Room.tscn` 是项目主场景，是玩家进入游戏后看到的默认界面。玩家可见标题为“她的房间”。

页面职责：

- 提供进入直播间的主按钮。
- 展示完整的长期系统入口结构：直播、记忆、养成、换装、商店。
- 对未接入模块给出明确占位提示，避免误认为功能已经实现。
- 提供轻量房间感，让它看起来是主界面而不是调试菜单。
- 作为后续记忆系统和配置系统的稳定挂载点。

页面不负责：

- 管理真实记忆卡。
- 生成候选记忆。
- 将记忆回注到主播 prompt。
- 扣 Token。
- 展示或购买商店商品。
- 管理换装库存。
- 管理能力卡、Skill 或插件配置。
- 展示直播结算。
- 在进入直播前选择主题、策略或开播配置。

## 主界面布局

首版采用低复杂度的 Control UI。目标是可读、可点击、可扩展，而不是完成最终美术。

建议结构：

```text
她的房间 (Control) [Room.gd]
├── 背景 (ColorRect)
├── 主布局 (HBoxContainer)
│   ├── 房间展示区 (PanelContainer)
│   │   └── 房间展示布局 (VBoxContainer)
│   │       ├── 标题 (Label)              # 她的房间
│   │       ├── 主播站位 (PanelContainer)  # 轻量占位，不依赖真实美术
│   │       └── 状态提示 (Label)
│   └── 功能按钮区 (PanelContainer)
│       └── 功能按钮布局 (VBoxContainer)
│           ├── 直播按钮 (Button)
│           ├── 记忆按钮 (Button)
│           ├── 养成按钮 (Button)
│           ├── 换装按钮 (Button)
│           ├── 商店按钮 (Button)
│           └── 模块提示 (Label)
```

布局原则：

- `主布局` 使用左右结构，左侧展示“房间感”，右侧展示操作按钮。
- 右侧按钮不需要图标，不需要复杂卡片。首版以清楚可用为优先。
- `直播按钮` 是唯一可用按钮，视觉上应比占位按钮更突出。
- 占位按钮可以保持 enabled，点击后更新 `模块提示`；也可以 disabled，但 disabled 无法展示点击反馈。首版推荐保持 enabled，通过点击提示“尚未接入”。
- 主播站位使用 `PanelContainer` 或简单 `ColorRect`/`Label` 组合表示，不依赖 Live2D 资源，不在房间中实例化 `scene/Vtuber.tscn`。

## 按钮行为

### 直播

点击 `直播按钮`：

1. 调用 `get_tree().change_scene_to_file("res://scene/LiveStream.tscn")`。
2. 如果跳转失败，在 `模块提示` 显示“无法进入直播间”。
3. 不写入 tree meta。
4. 不创建开播配置。
5. 不修改 `LiveStream` 的主播、观众、礼物、模型或配置资源。

### 记忆

点击 `记忆按钮`：

1. 不跳转。
2. 不打开真实记忆面板。
3. 在 `模块提示` 显示“记忆系统尚未接入”。

该提示是明确占位。由于当前没有记忆系统数据层，首版不得创建伪记忆卡、候选记忆、长期记忆或回注逻辑。

### 养成

点击 `养成按钮`：

1. 不跳转。
2. 在 `模块提示` 显示“养成系统尚未接入”。

首版不实现能力卡、Skill 路线、模型升级、Token 成本或插槽系统。

### 换装

点击 `换装按钮`：

1. 不跳转。
2. 在 `模块提示` 显示“换装系统尚未接入”。

首版不实现库存、穿戴、Live2D 替换或装扮 Tag 效果。

### 商店

点击 `商店按钮`：

1. 不跳转。
2. 在 `模块提示` 显示“商店系统尚未接入”。

首版不实现商品、购买、Token 扣费、稀有度价格或 Tag 权重计算。

## 直播间返回房间

`LiveStream.tscn` 需要新增一个简单返回入口，用于完成最小闭环。

推荐行为：

1. 在直播间 UI 的输入区或顶部信息栏附近增加 `结束直播按钮`。
2. 点击按钮后调用 `get_tree().change_scene_to_file("res://scene/Room.tscn")`。
3. 如果跳转失败，使用 `push_error()` 记录错误。

首版不做：

- 下播结算。
- 收益统计页。
- 候选记忆生成。
- FanProfile 持久化额外 UI。
- 动态粉丝存档 UI。
- 直播报告。

现有 `AudienceDirector`、`AnchorRuntime` 和 `LiveStream` 的运行逻辑保持原样。返回按钮只负责场景切换。

## 直播会话生命周期管理

首版将 `LiveStream` 从一次性主场景改为可反复进入的直播会话。`Room → LiveStream → Room → LiveStream` 循环要求下播时显式清理运行时状态，避免旧会话的 LLM 请求、异步回调、计时器和队列泄漏到新会话。

### 问题

`LiveStream` 原本是 `project.godot` 的 `run/main_scene`，整个进程生命周期只存在一个直播会话。改为可反复进入后，以下问题需要在首版解决：

1. **LLM 请求残留**：角色节点（`VtuberCharacter`、`Live2DController`、`AudienceGroupCharacter`、`FanProfileCharacter`、`DynamicFanGenerationCharacter`）持有的 `_current_request` 引用指向 Autoload `LLMConnect` 中的活跃请求。节点随场景释放后，旧请求的完成回调会访问已释放对象。
2. **自驱循环残留**：`AnchorRuntime` 的自驱循环使用 `await create_timer()` 实现错误退避，旧 timer 的回调会在新会话中继续驱动旧逻辑。
3. **假流式字幕残留**：`VtuberCharacter` 的假流式字幕使用 `await create_timer()` 逐字输出，旧 coroutine 会跨场景继续执行。
4. **观众系统残留**：`AudienceDirector` 的 tick timer、atmosphere timer、氛围队列、主播上下文和动态粉丝生成器在下播后仍持续运行。
5. **粉丝本场状态残留**：`FanProfileCharacter` 的在线状态、观看时长和 `FanWallet` 的疲劳/冷却值泄漏到下一场。
6. **`cancel_all()` 取消安全**：`LLMConnect.cancel_all()` 在取消过程中可能通过 `_on_request_finished` → `_dequeue_next()` 启动新请求。

### 设计决策

| 编号 | 决策 | 理由 |
|------|------|------|
| L1 | 下播时按 `AnchorRuntime.begin_teardown()` → `AudienceDirector.begin_teardown()` 顺序显式收尾 | 自驱循环和观众系统有独立状态，需要独立清理 |
| L2 | 角色节点通过 `_exit_tree()` 取消当前 LLM 请求并设置 `_is_exiting_tree` guard | Autoload `LLMConnect` 不随场景释放，回调保护必须在角色侧 |
| L3 | `VtuberCharacter` 使用 presentation token 让假流式字幕 coroutine 失效 | Godot 的 `create_timer()` 无法外部取消，token guard 是最简方案 |
| L4 | `BaseAICharacter` 的 `_exit_tree()` 加 `Engine.is_editor_hint()` 保护 | 该类使用 `@tool`，编辑器模式下不应触发运行时取消逻辑 |
| L5 | `cancel_all()` 使用 `_is_cancelling_all` flag 阻止取消期间 dequeue | 防止取消循环中意外启动新请求 |
| L6 | `DynamicFanGenerator.begin_teardown()` 调用 `generation_character._exit_tree()` | 需要完整的 `_is_exiting_tree` 保护，不仅是 `cancel_current_request()` |
| L7 | 群体 satisfaction 重置为资源默认值 `0.0` | 保持与 `AudienceGroupProfileResource` 默认值一致，下一场 `load_profiles()` 会重新加载 |
| L8 | 下播收尾是场景切换前的同步操作，不引入异步等待 | `change_scene_to_file()` 是 deferred 执行，同步 teardown 在切换前完成 |

### 影响文件

以下文件需要新增生命周期 guard 或 teardown 方法。这些改动不改变现有业务策略（自驱优先级、观众调度频率、礼物/SC 触发逻辑），只添加"下播时停止并清理"的能力：

| 文件 | 改动类型 |
|------|---------|
| `script/LLM/llm_connect.gd` | `cancel_all()` 加 `_is_cancelling_all` guard，防止取消期间 dequeue |
| `script/vtuber/BaseCharacterLLM.gd` | 新增 `_exit_tree()` + `cancel_current_request()`，加编辑器 guard |
| `script/vtuber/VtuberCharacter.gd` | 新增 presentation token 和 exiting guard，让假流式字幕跨场景失效 |
| `script/vtuber/Live2DController.gd` | 新增 `_exit_tree()` 取消控制 LLM 请求 |
| `script/audience/fans/DynamicFanGenerator.gd` | 新增 `begin_teardown()` 调用 `generation_character._exit_tree()` |
| `script/livestream/AnchorRuntime.gd` | 新增 `begin_teardown()` 和 `_is_tearing_down` guard，停止自驱循环 |
| `script/audience/AudienceDirector.gd` | 扩展 `begin_teardown()`，补充 timer 停止和状态重置 |
| `script/audience/fans/FanProfileManager.gd` | 新增 `reset_session_state()`，重置粉丝本场在线和观看状态 |
| `script/audience/fans/FanWallet.gd` | 新增 `reset_session_state()`，重置本场消费和疲劳 |

### 不改变的内容

- 主播自驱优先级、轮次类型、gift/SC 通道分配策略
- 观众 tick 频率、氛围弹幕间隔、动态粉丝生成参数
- LLM Function Calling 工具定义和调用协议
- 礼物/SC 渲染、弹幕飘屏、字幕文本内容
- 资源文件（.tres）中的策划配置值
- 钱包的月度和 lifetime 累计字段

## 数据与状态

首版 `Room` 不持久化任何业务数据。状态只存在于当前场景运行期：

| 状态 | 类型 | 作用 |
| --- | --- | --- |
| `LIVE_STREAM_SCENE` | `String` 常量 | 直播场景路径 |
| `PLACEHOLDER_MESSAGES` | `Dictionary` 常量或变量 | 模块按钮对应的占位提示 |
| `模块提示.text` | `String` | 显示点击反馈 |

首版不需要 Resource 文件。后续系统接入时可以逐步增加：

- `MemorySpaceStateResource`
- `RoomModuleResource`
- `MemoryCardResource`
- `ShopCatalogResource`
- `OutfitInventoryResource`
- `StreamLoadoutResource`

这些资源不在本次实现范围内。

## 与现有代码的边界

### 新建文件

| 文件 | 职责 |
|------|------|
| `scene/Room.tscn` | 新建主场景。不实例化 `LiveStream.tscn`，只通过按钮切换场景 |
| `script/room/Room.gd` | 新建轻量控制器。职责只包括：连接按钮、跳转直播场景、显示占位提示 |

### 最小改动文件

| 文件 | 允许改动 |
|------|---------|
| `project.godot` | `run/main_scene` 从 `res://scene/LiveStream.tscn` 改为 `res://scene/Room.tscn` |
| `scene/LiveStream.tscn` | 只新增返回按钮。不要移动现有 `观众事件`、`观众调度器`、`主播运行时`、`虚拟主播` 或右侧弹幕区域 |
| `script/livestream/LiveStream.gd` | 新增返回房间常量、按钮引用、按钮连接、下播收尾入口和返回处理函数。下播收尾只在 `_stream_is_ending` 为 true 时跳过后续事件/渲染，不改变事件处理和渲染的业务逻辑本身 |

### 生命周期改动文件

以下文件按"直播会话生命周期管理"章节的决策表新增 teardown guard 或 teardown 方法。改动不改变现有业务策略，只添加"下播时停止并清理"的能力：

| 文件 | 改动说明 |
|------|---------|
| `script/LLM/llm_connect.gd` | `cancel_all()` 加取消安全 guard |
| `script/vtuber/BaseCharacterLLM.gd` | `_exit_tree()` 取消请求 + 编辑器保护 |
| `script/vtuber/VtuberCharacter.gd` | presentation token 让假流式字幕失效 |
| `script/vtuber/Live2DController.gd` | `_exit_tree()` 取消控制请求 |
| `script/audience/fans/DynamicFanGenerator.gd` | `begin_teardown()` 停止生成 |
| `script/livestream/AnchorRuntime.gd` | `begin_teardown()` + 入口 guard |
| `script/audience/AudienceDirector.gd` | 扩展 `begin_teardown()` |
| `script/audience/fans/FanProfileManager.gd` | `reset_session_state()` |
| `script/audience/fans/FanWallet.gd` | `reset_session_state()` |

### 不允许改动

- 任何 `.tres` 资源文件中的策划配置值
- `script/vtuber/tools/` 下的 Function Calling 工具定义
- `script/audience/tools/` 下的 Function Calling 工具定义
- `config/model_setting.cfg` 和 `config/model_secrets.local.cfg`

## 错误与空状态

首版只处理最关键的运行错误：

- 直播场景跳转失败：留在房间，提示“无法进入直播间”。
- 返回房间失败：直播间中 `push_error("LiveStream 无法返回她的房间")`。
- 占位模块点击：显示对应“尚未接入”提示，不抛错。

没有业务数据，因此不存在存档失败、记忆加载失败、Token 不足或库存缺失处理。

## 不做的内容

本次明确不实现：

- 旧整备页 `PreStreamPreparation.tscn`。
- 身体点位导航。
- 身体连接线。
- 局部放大。
- 伪相机层。
- 直播前主题/策略选择。
- 记忆卡列表。
- 候选记忆。
- 长期记忆库。
- 核心记忆。
- 记忆回注。
- 记忆压缩、合并、钉选至灵魂。
- OCEAN 趋势处理。
- 养成能力卡。
- 商店商品。
- Token 扣费。
- 换装库存。
- 直播结算。

这些内容保留为后续独立 spec 和 plan。

## 验证标准

实现完成后至少验证：

1. `project.godot` 主场景是 `res://scene/Room.tscn`。
2. `Room.tscn` headless 加载成功。
3. `LiveStream.tscn` headless 加载成功。
4. `Room` 场景包含玩家可见标题“她的房间”。
5. `Room` 右侧显示 `直播 / 记忆 / 养成 / 换装 / 商店` 五个入口。
6. 点击 `直播` 能切换到 `LiveStream.tscn`。
7. 点击 `记忆 / 养成 / 换装 / 商店` 不跳转，只显示对应尚未接入提示。
8. `LiveStream` 中点击 `结束直播` 或 `返回房间` 能切回 `Room.tscn`。
9. 没有新增 GUT 测试。
10. 生命周期改动仅新增 teardown guard 和 teardown 方法，没有改变 `AnchorRuntime`、`AudienceDirector`、`VtuberCharacter` 的核心业务策略（自驱优先级、观众调度频率、礼物/SC 触发逻辑、假流式字幕速度、表情/动作选择）。
11. `Room → LiveStream → Room → LiveStream` 循环中，返回房间后旧直播间的字幕、弹幕、氛围消息、礼物回复和主播自驱不再继续。

推荐验证命令：

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" --import
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/Room.tscn --quit-after 3
/Applications/Godot.app/Contents/MacOS/Godot --headless --path "$PWD" res://scene/LiveStream.tscn --quit-after 3
```

如果需要视觉确认，优先使用 Godot MCP Native 或编辑器运行检查。若当前 Codex 会话没有暴露 `mcp__godot__*` 包装工具，不应据此判断 Godot MCP 不可用；先按项目规则检查 live MCP 服务，再选择 headless Godot 作为 fallback。

## 后续扩展顺序

建议后续按以下顺序拆成独立设计：

1. 记忆系统数据层：记忆卡、候选记忆、长期记忆库、优先级。
2. 记忆空间可操作 UI：查看、保留、放弃、标记优先级。
3. 直播结束沉淀：从直播日志生成候选记忆。
4. 开播回注：将核心记忆注入主播 prompt。
5. 商店与换装：商品、库存、穿戴、Tag 效果。
6. 养成系统：Skill、能力卡、模型/上下文窗口路线和 Token 成本。
