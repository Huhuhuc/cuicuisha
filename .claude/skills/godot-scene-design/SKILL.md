---
name: godot-scene-design
description: 用于设计 Godot 4.x 场景架构、节点层级、布局和资源选择。在本项目中它只负责设计/参考；实际 .tscn 创建或修改交给 godot-interactive 与 Godot MCP Native，除非 MCP 不可用并明确记录 fallback。
---

# Godot 场景设计

本 skill 用于设计 Godot 4.x 场景结构、节点层级和布局。它产出场景设计决策，不作为直接编辑序列化 `.tscn` 文件的默认路径。

## 项目边界

- 用于选择根节点类型、子节点层级、布局容器、资源边界和场景组合模式。
- 实际 `.tscn` 创建或修改交给 `godot-interactive`，并使用当前可用的 Godot MCP Native `mcp__godot__*` 工具。
- 当前工具面暴露时，优先使用 `get_scene_tree`、`create_node`、`update_node_property`、`move_node`、`connect_signal`、`save_scene` 等场景/节点能力。
- 不要手写或大规模重写 `.tscn`，除非 Godot MCP Native 不可用、窄范围文本编辑更安全，或用户明确要求文件编辑；必须记录 fallback 原因。
- 任务同时涉及脚本和场景时，`.gd` 代码使用 `godot-gdscript-guide`，场景/节点操作使用 `godot-interactive`。

## TSCN 阅读规则

Godot `.tscn` 是文本格式，但本项目把它视为脆弱序列化状态。下面结构用于理解和审查，不是鼓励手动编辑。

```ini
[gd_scene load_steps=3 format=3 uid="uid://abc123"]

[ext_resource type="Script" path="res://scripts/player.gd" id="1_abc"]
[ext_resource type="Texture2D" path="res://sprites/player.png" id="2_def"]

[sub_resource type="CircleShape2D" id="CircleShape2D_xyz"]
radius = 16.0

[node name="Player" type="CharacterBody2D"]
script = ExtResource("1_abc")

[node name="Sprite2D" type="Sprite2D" parent="."]
texture = ExtResource("2_def")

[connection signal="body_entered" from="." to="." method="_on_body_entered"]
```

关键段落：

- Header：`[gd_scene load_steps=N format=3]`
- External resources：脚本、纹理、子场景等外部资源引用
- Sub-resources：形状、材质、曲线等内联资源
- Nodes：场景树节点结构和 parent 关系
- Connections：节点信号连接

## 常见场景模式

### 2D 玩家角色

```text
Player (CharacterBody2D)
├── Sprite2D
├── CollisionShape2D
├── AnimationPlayer
├── Camera2D
├── Hitbox (Area2D)
│   └── CollisionShape2D
└── RayCast2D
```

### 3D 玩家角色

```text
Player (CharacterBody3D)
├── CollisionShape3D
├── MeshInstance3D
├── AnimationTree
├── Camera3D
│   └── SpringArm3D
└── Marker3D
```

### UI 界面

```text
UIScreen (Control)
├── Background (TextureRect/ColorRect)
├── VBoxContainer
│   ├── Title (Label)
│   └── ButtonContainer (VBoxContainer)
│       ├── StartButton (Button)
│       ├── OptionsButton (Button)
│       └── QuitButton (Button)
└── AnimationPlayer
```

### HUD

```text
HUD (CanvasLayer)
└── Control
    ├── MarginContainer
    │   └── HBoxContainer
    │       ├── HealthBar (ProgressBar)
    │       └── ScoreLabel (Label)
    └── DialogBox (PanelContainer)
```

### 关卡/世界

```text
Level (Node2D)
├── TileMapLayer
├── Entities (Node2D)
│   ├── Player
│   ├── Enemies (Node2D)
│   └── Items (Node2D)
├── NavigationRegion2D
├── ParallaxBackground
└── Camera2D
```

## 节点选择速查

| 类别 | 节点 | 用途 |
|------|------|------|
| 物理 | `CharacterBody2D/3D` | 玩家、敌人、NPC 自定义移动 |
| 物理 | `RigidBody2D/3D` | 受物理驱动的物体 |
| 物理 | `StaticBody2D/3D` | 墙、地板等静态碰撞 |
| 触发 | `Area2D/3D` | 触发区、检测区、拾取物 |
| 2D 视觉 | `Sprite2D`、`AnimatedSprite2D` | 静态图与帧动画 |
| 2D 关卡 | `TileMapLayer` | 关卡几何和背景 |
| 3D 视觉 | `MeshInstance3D`、`MultiMeshInstance3D` | 模型和大量实例 |
| UI | `Control`、`Label`、`Button` | 基础 UI |
| UI 布局 | `HBoxContainer`、`VBoxContainer`、`MarginContainer` | 自动布局和留白 |
| 音频 | `AudioStreamPlayer`、`AudioStreamPlayer2D/3D` | 全局或空间音频 |
| 工具 | `Timer`、`AnimationPlayer`、`AnimationTree` | 延时、动画和状态机 |

## 碰撞层建议

```text
Layer 1: World
Layer 2: Player
Layer 3: Enemies
Layer 4: Player projectiles
Layer 5: Enemy projectiles
Layer 6: Pickups
Layer 7: Triggers/areas
Layer 8: Interactables
```

设置时优先用语义常量或配置说明，不要在代码和场景里散落魔法数字。

## Groups 组织建议

常见 groups：

- `enemies`：所有敌人节点
- `damageable`：可受伤对象
- `interactable`：可交互对象
- `persistent`：跨场景保留对象
- `pausable`：受暂停影响对象

使用 groups 时同时考虑运行时查找和场景保存持久化；实际设置优先通过 MCP 节点工具或编辑器完成。

## 场景设计检查清单

- 根节点类型符合场景职责：UI 用 `Control`，2D 世界用 `Node2D`，3D 世界用 `Node3D`。
- 节点命名表达职责，而不是表现细节。
- 容器节点用于组织结构，不承担业务逻辑。
- 信号方向清晰：子节点向上发信号，父节点协调子节点。
- 资源边界清楚：可复用内容拆成独立 scene/resource。
- 需要保存的节点拥有正确 owner；保存前通过 MCP 或编辑器验证。
- 涉及视觉布局时，说明需要截图或人工视觉 QA 的证据。
