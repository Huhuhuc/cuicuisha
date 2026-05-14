---
name: godot-gdscript-guide
description: 用于在 Godot 4.x 项目中编写或审查 GDScript 代码，覆盖命名、类型标注、信号、脚本结构顺序和常见反模式。不要把它作为场景/节点层级编辑的主 skill；场景操作使用 godot-interactive 或 godot-scene-design。
---

# Godot GDScript 编写规范

Godot 4.x GDScript 编码标准与架构模式参考。仅覆盖 GDScript，不覆盖 C#、GDExtension 或 Godot 3.x。

## 适用场景

- 编写或审查 GDScript 代码。
- 实现状态机、对象池、存档系统、输入处理等常见模式。
- 处理 Godot 模式或 GDScript 惯用法问题。

不适用于 C#、Godot 3.x、GDExtension/C++、编辑器插件、场景/节点层级编辑。场景结构变更使用 `godot-interactive`，场景方案设计使用 `godot-scene-design`。

## 命名约定

| 类型 | 约定 | 示例 |
|------|------|------|
| 类 | PascalCase | `class_name PlayerController` |
| 信号 | 过去式 snake_case | `signal health_changed(hp: int)` |
| 常量 | SCREAMING_SNAKE_CASE | `const MAX_SPEED: float = 200.0` |
| 变量/函数 | snake_case | `var current_health: int` |
| 私有成员 | 前导下划线 | `var _internal: float` |

## 核心规则

| 类别 | 优先 | 避免 |
|------|------|------|
| 节点引用 | `@onready var x: Type = $Path` | 在 `_ready()` 中大量 `get_node()` |
| 唯一节点 | `%UniqueName` | 过深路径 `$A/B/C/D` |
| 资源 | 小型/关键资源用 `preload()` | 到处 `load()` |
| 信号 | 类型化信号 + `.emit()` | 字符串 `emit_signal("x")` |
| 类型 | 尽量显式类型标注 | 无类型变量 |
| 协程 | `await` | 已废弃的 `yield` |
| 通信 | signal up, call down | 子节点直接调用父节点细节方法 |
| 属性 | 使用 setter/getter 管控副作用 | 到处直接改内部状态 |
| 空值检查 | `is_instance_valid(node)` | 对已释放节点只做 `node != null` |

## 文档注释

- `##` 用于公开成员文档，会显示在编辑器提示中。
- `#` 用于内部说明。
- 文档注释必须紧贴成员或注解前一行。
- 参数引用使用 `[param name]`。

## 脚本结构顺序

```text
class_name → extends → 文档块(##) → signals → enums
→ exports → constants → public variables → private variables
→ @onready → lifecycle methods → public methods → private methods
```

## 常见反模式

| 反模式 | 修正 |
|--------|------|
| 在 `_process` 轮询状态 | 使用信号或事件 |
| `get_parent().get_parent()` | signal up 或使用 groups |
| 在 `_process` 中 `load()` | `preload()` 或缓存 |
| 字符串信号 `emit_signal("x")` | 类型化 `signal_name.emit()` |
| `@onready var x = $Node` 无类型 | 加显式类型 |
| 魔法数字 | 使用 `const` 或 `@export` |
| 循环依赖 | 依赖注入、信号或接口边界 |
| autoload 放太多业务逻辑 | autoload 保持薄服务层 |

## 按需参考

- 模式：`references/patterns/state-machine.md`、`object-pooling.md`、`save-load-system.md`、`input-handling.md`
- 架构：`references/architecture/project-structure.md`、`scene-composition.md`、`node-communication.md`
- GDScript：`references/gdscript/type-system.md`、`coroutines-await.md`
- 模板：`assets/templates/base-script.gd.md`、`state-machine.gd.md`、`autoload-manager.gd.md`
