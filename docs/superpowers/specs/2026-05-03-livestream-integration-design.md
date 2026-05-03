# 直播间 + VTuber 整合设计

## 目标

将 `third_party/live-scene/` 的直播间 UI（弹幕/SC/礼物/好感度）与现有 `Vtuber.tscn`（Live2D 皮套 + 两阶段 LLM 管线）整合为一个可运行的直播场景。每条弹幕触发 LLM 对话，皮套实时响应。

## 场景结构

```
LiveStreamUI (Control, 全屏) ← 根场景，挂 LiveStream.gd
├── Background (ColorRect)
├── HBoxContainer
│   ├── LeftPanel (VBoxContainer)
│   │   ├── InfoBar (Label) ← 主播信息栏
│   │   ├── AffectionBar (ProgressBar) + AffectionLabel
│   │   ├── LiveFrame (Control) ← 皮套容器（clip_contents=true）
│   │   │   └── Vtuber (instance Vtuber.tscn) ← 皮套预制体，嵌入布局
│   │   │       └── GDCubismUserModel + Live2dController
│   │   └── SubtitleArea (Label) ← 主播回话区域
│   └── RightPanel (VBoxContainer)
│       ├── SC 区域 (VBoxContainer)
│       ├── 弹幕列表 (ScrollContainer > VBoxContainer)
│       └── InputArea (HBoxContainer: LineEdit + SendButton + GiftButton)
├── BarrageOverlay (Control, 全屏, clip_contents=true) ← 弹幕飘屏层（z_index 更高）
├── LocalSimulator (Node) ← 模拟弹幕源
└── Camera2D
```

关键设计决策：
- 根场景为 Control，整个布局统一在 UI 坐标系内
- `Vtuber.tscn` 保持独立预制体不变，实例化后嵌入 `LiveFrame` 容器
- 皮套作为 Node2D 放在 Control 容器下，手动设置 position/scale 对齐容器大小
- 弹幕飘屏通过 z_index 叠在皮套之上
- 不使用 SubViewport，不使用 CanvasLayer 分层

## 数据流

```
1. 弹幕源发射信号 barrage_received(user, text, metadata)
2. LiveStreamUI 接收 → 渲染弹幕到列表 + 飘屏动画
3. LiveStream 根节点接收 → 调用 Vtuber.send_message(text)
4. Vtuber 管线执行：
   a. 第一阶段：对话 LLM 生成回复（流式 chunk_received）
   b. 第二阶段：控制 LLM 驱动表情/动作
5. Vtuber 回复完成 → response_completed 信号
6. LiveStreamUI 在 SubtitleArea 显示主播回话
```

### 弹幕/SC/礼物的处理差异

| 事件类型 | UI 渲染 | 触发 LLM | 好感度 |
|---------|---------|---------|-------|
| 普通弹幕 | 弹幕列表 + 飘屏 | 是 | 否 |
| SC（醒目留言） | SC 面板 + 弹幕列表 | 是 | 是（按金额） |
| 礼物 | 弹幕列表 + 礼物特效动画 | 否 | 是（按配置） |
| 玩家输入 | 弹幕列表（高亮）+ 飘屏 | 是 | 否 |

## 弹幕源架构

```
BarrageSource (extends Node)
├── signal barrage_received(user: String, text: String, metadata: Dictionary)
├── virtual start()
└── virtual stop()

LocalSimulator (extends BarrageSource)
├── Timer 驱动（2-5秒随机间隔）
├── 模拟观众弹幕池（复用 live-scene 的数据）
├── 随机 SC 生成（低概率，5%）
└── 随机礼物生成（15%）
```

后续扩展：新增 `PlatformBarrageSource` 子类接入 B站/YouTube API，无需修改下游逻辑。

## 脚本职责

### 新建脚本

| 脚本 | 类型 | 职责 |
|------|------|------|
| `LiveStream.gd` | 根节点脚本（挂 Control 根节点） | 协调弹幕源、桥接 UI 与 Vtuber 信号、管理模拟器启停、弹幕列表渲染、飘屏动画、SC 面板、礼物特效、好感度 |
| `BarrageSource.gd` | Node 基类 | 定义 `barrage_received` 信号和 start/stop 接口 |
| `LocalSimulator.gd` | 弹幕源实现 | Timer 驱动的随机观众弹幕、SC、礼物生成 |

### 修改脚本

| 脚本 | 改动 |
|------|------|
| `VtuberCharacter.gd` | 确保 `response_completed` 和 `chunk_received` 信号对父场景可达（当前已在 BaseCharacterLLM 中定义，无需改动信号本身；可能需要移除 Vtuber.tscn 中对 LineEdit 的硬依赖） |

### 不动

- `BaseCharacterLLM.gd` — 对话管线不变
- `Live2DController.gd` — 控制管线不变
- LLM 基础设施（`llm_connect.gd`、`llm_tool.gd` 等）— 不变

## Vtuber.tscn 改造

Vtuber.tscn 需要小幅调整以适配作为预制体被实例化：

1. 移除 `LineEdit` 节点及其信号连接（输入框由直播间 UI 提供）
2. 保留 `Label`（可移除，由直播间 SubtitleArea 替代）
3. `GDCubismUserModel` 及其子节点全部保留
4. `VtuberCharacter.gd` 的 `_on_line_edit_text_submitted` 改为可选（检测节点是否存在再连接）

## 好感度系统

- 纯 UI 展示，不影响 LLM 行为
- 好感度来源：SC 金额、礼物价值
- 显示为 ProgressBar + Label
- 计算逻辑在 `LiveStreamUI.gd` 中

## 入口切换

- `project.godot` 的 `run/main_scene` 从 `Entry.tscn` 切换为新的 `LiveStream.tscn`（根节点为 Control）
- `Entry.tscn` 保留作为开发/调试入口

## 文件布局

```
scene/
├── Entry.tscn          ← 保留，开发入口
├── LiveStream.tscn     ← 新建，直播间主场景（根节点 Control）
└── Vtuber.tscn         ← 微调，移除 LineEdit

script/
├── livestream/
│   ├── LiveStream.gd       ← 新建（协调器 + UI 逻辑）
│   ├── BarrageSource.gd    ← 新建（弹幕源基类）
│   └── LocalSimulator.gd   ← 新建（本地模拟弹幕源）
├── vtuber/                  ← 现有，微调 VtuberCharacter.gd
└── LLM/                     ← 现有，不动
```
