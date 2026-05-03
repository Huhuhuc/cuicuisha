---
name: godot-gdscript-guide
description: Use when writing or reviewing GDScript code — covers naming conventions, type hints, signals, script structure order, and common anti-patterns in Godot 4.x projects
---

# Godot GDScript 编写规范

Godot 4.x GDScript 编码标准与架构模式参考。仅覆盖 GDScript（不含 C#、GDExtension 或 Godot 3.x）。

## 适用场景

- 编写或审查 GDScript 代码
- 创建/组织 Godot 场景和节点层级
- 实现状态机、对象池、存档系统等模式
- Godot 模式或 GDScript 惯用法相关问题

**不适用于：** Godot 中的 C#、Godot 3.x、GDExtension/C++、编辑器插件。

## Naming Conventions

| Type | Convention | Example |
|------|-----------|---------|
| Classes | PascalCase | `class_name PlayerController` |
| Signals | past_tense_snake_case | `signal health_changed(hp: int)` |
| Constants | SCREAMING_SNAKE_CASE | `const MAX_SPEED: float = 200.0` |
| Variables/Functions | snake_case | `var current_health: int` |
| Private members | _leading_underscore | `var _internal: float` |

## Core Rules

| Category | Prefer | Avoid |
|----------|--------|-------|
| Node refs | `@onready var x: Type = $Path` | `get_node()` in `_ready()` |
| Unique nodes | `%UniqueName` | Deep paths `$A/B/C/D` |
| Resources | `preload()` for small/critical | `load()` everywhere |
| Signals | Typed: `signal x(val: int)`, `.emit()` | String: `emit_signal("x")` |
| Types | Explicit type hints everywhere | Untyped variables |
| Coroutines | `await` | `yield` (deprecated) |
| Communication | Signal up, call down | Child calling parent methods |
| Properties | Setters/getters | Direct mutation |
| Null checks | `is_instance_valid(node)` | `node != null` for freed nodes |

## Doc Comments

- `##` for documented members (shown in editor tooltips)
- `#` for internal notes (not shown in editor)
- Doc comment must immediately precede the member or its annotations
- `[param name]` for parameter references in doc comments

## Script Structure Order

```
class_name → extends → Doc block (##) → Signals → Enums
→ Exports → Constants → Public Variables → Private Variables
→ @onready → Lifecycle Methods → Public Methods → Private Methods
```

## Common Anti-Patterns

| Anti-Pattern | Fix |
|--------------|-----|
| Polling in `_process` for state | Use signals |
| `get_parent().get_parent()` | Signal up or use groups |
| `load()` in `_process` | `preload()` or cache |
| String signals `emit_signal("x")` | Typed: `signal_name.emit()` |
| Untyped `@onready var x = $Node` | Always add type hint |
| Magic numbers | Use `const` or `@export` |
| Circular dependencies | DI or signals |
| Logic in autoloads | Keep autoloads thin, services only |

## Detailed References

Load on demand for implementation details:

- **Patterns:** `references/patterns/state-machine.md`, `object-pooling.md`, `save-load-system.md`, `input-handling.md`
- **Architecture:** `references/architecture/project-structure.md`, `scene-composition.md`, `node-communication.md`
- **GDScript:** `references/gdscript/type-system.md`, `coroutines-await.md`
- **Templates:** `assets/templates/base-script.gd.md`, `state-machine.gd.md`, `autoload-manager.gd.md`
