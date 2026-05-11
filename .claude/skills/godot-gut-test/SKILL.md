---
name: godot-gut-test
description: Use only when the user explicitly asks to write, add, run, or review Godot 4.x GUT tests; also applies to 写测试, 添加测试, 单元测试, GUT测试, write test, unit test, and integration test requests. Do not add tests when the user says 不要写test, 不用写test, or no tests.
---

# GUT 测试编写指南

## 触发边界

- 只有用户明确要求写测试、添加测试、运行测试、GUT 测试、单元测试或集成测试时才使用本 skill。
- 如果用户说“不要写test”“不用写test”“no tests”，不得新增 GUT 文件、测试任务或测试验收项。
- 纯场景运行、MCP 调试输出、脚本解析检查不等同于 GUT 测试；这些优先按 `godot-interactive` 的验证协议处理。

## 项目约定

### 目录结构

```
res://test/
├── unit/                    # 纯逻辑单元测试（不依赖场景树）
│   ├── test_skill_validator.gd
│   ├── test_ai_evaluator.gd
│   ├── test_phase_manager.gd
│   └── test_victory_checker.gd
└── integration/             # 集成测试（涉及多模块协作）
    ├── test_ai_full_turn.gd
    └── test_skill_pipeline.gd
```

### 配置文件

项目根目录 `res://.gutconfig.json`:

```json
{
  "dirs": ["res://test/unit/", "res://test/integration/"],
  "include_subdirs": true,
  "should_exit": true,
  "log_level": 3,
  "prefix": "test_",
  "suffix": ".gd"
}
```

### 命令行运行

```bash
godot -d -s --path "$PWD" addons/gut/gut_cmdln.gd
# 运行指定文件
godot -d -s --path "$PWD" addons/gut/gut_cmdln.gd -gtest=res://test/unit/test_skill_validator.gd -gexit
# 运行指定目录
godot -d -s --path "$PWD" addons/gut/gut_cmdln.gd -gdir=res://test/unit/ -gexit
# 运行名称匹配的测试
godot -d -s --path "$PWD" addons/gut/gut_cmdln.gd -gunit_test_name=validate -gexit
```

---

## 测试脚本基础结构

```gdscript
extends GutTest

# 被测模块（纯逻辑类用 RefCounted/静态方法，无需场景树）
# 如果是 class_name 注册的类可直接引用，否则 load/preload

func before_all() -> void:
    # 整个脚本执行前运行一次
    pass

func before_each() -> void:
    # 每个 test_ 方法前运行
    pass

func after_each() -> void:
    # 每个 test_ 方法后运行
    pass

func after_all() -> void:
    # 整个脚本执行后运行一次
    pass

func test_方法名必须以test_开头() -> void:
    assert_true(true, "描述信息")
```

---

## 常用断言速查

| 断言 | 用途 | 示例 |
|------|------|------|
| `assert_eq(got, expected, text)` | 相等 | `assert_eq(hp, 100)` |
| `assert_ne(got, expected, text)` | 不等 | `assert_ne(id, "")` |
| `assert_true(got, text)` | 为真 | `assert_true(result.valid)` |
| `assert_false(got, text)` | 为假 | `assert_false(result.valid)` |
| `assert_null(got, text)` | 为null | `assert_null(unit)` |
| `assert_not_null(got, text)` | 非null | `assert_not_null(cmd)` |
| `assert_gt(got, expected, text)` | 大于 | `assert_gt(score, 0)` |
| `assert_lt(got, expected, text)` | 小于 | `assert_lt(score, 100)` |
| `assert_gte(got, expected, text)` | 大于等于 | `assert_gte(ap, 2)` |
| `assert_lte(got, expected, text)` | 小于等于 | `assert_lte(ap, 10)` |
| `assert_between(got, low, high, text)` | 范围内 | `assert_between(score, -100, 100)` |
| `assert_has(obj, element, text)` | 包含元素 | `assert_has(array, "detective")` |
| `assert_does_not_have(obj, element, text)` | 不包含 | `assert_does_not_have(arr, "x")` |
| `assert_eq_deep(v1, v2)` | 深度比较 | `assert_eq_deep(dict_a, dict_b)` |
| `assert_string_contains(text, search)` | 字符串包含 | `assert_string_contains(msg, "失败")` |
| `assert_is(obj, cls, text)` | 类型判断 | `assert_is(cmd, RefCounted)` |
| `assert_has_method(obj, method)` | 方法存在 | `assert_has_method(obj, "validate")` |

### 信号断言

```gdscript
func test_signal_emitted() -> void:
    var pm := PhaseManager.new()
    watch_signals(pm)
    pm.advance_phase()
    assert_signal_emitted(pm.phase_changed)
    assert_signal_emitted_with_parameters(pm.phase_changed, [Constants.Phase.NOON])
    assert_signal_emit_count(pm.phase_changed, 1)
```

### 标记测试状态

```gdscript
func test_not_implemented_yet() -> void:
    pending("等待 G3 接口就绪")

func test_manual_pass() -> void:
    pass_test("手动通过")

func test_manual_fail() -> void:
    fail_test("发现缺陷")
```

---

## 常用测试模式

### 模式 1: 纯静态方法测试（最常用）

`RefCounted` 类 + 静态方法的测试，无需场景树。

```gdscript
extends GutTest

# class_name 注册的类可直接使用

func test_validate_invalid_input() -> void:
    var result := MyValidator.validate("invalid_id")
    assert_false(result.valid, "无效输入应返回 invalid")
    assert_string_contains(result.message, "不存在")

func test_validate_insufficient_resource() -> void:
    var result := MyValidator.validate("id", 1) # 资源不足
    assert_false(result.valid, "资源不足应返回 invalid")

# 辅助工厂方法（在测试脚本内定义）
func _make_empty_snapshot() -> RefCounted:
    # 构造最小可用的 mock snapshot
    ...
```

### 模式 2: 实例方法测试

```gdscript
extends GutTest

var _manager: GameManager

func before_each() -> void:
    _manager = GameManager.new()

func test_initial_state() -> void:
    assert_eq(_manager.get_current_level(), 1)

func test_advance_level() -> void:
    for i in 6:
        _manager.advance_level()
    assert_eq(_manager.get_current_level(), 7, "6次推进后应到第7关")
```

### 模式 3: Inner Test Classes 分组

```gdscript
extends GutTest

class TestConfigRangeCheck:
    extends GutTest

    func test_weapon_range_is_3() -> void:
        assert_eq(Config.WEAPON_RANGES.get("sword"), 3)

    func test_punch_range_is_1() -> void:
        assert_eq(Config.WEAPON_RANGES.get("punch"), 1)

    func test_default_range() -> void:
        assert_eq(Config.DEFAULT_RANGE, 1)

class TestSkillValidation:
    extends GutTest

    func test_dead_caster_cannot_use_skill() -> void:
        # ...
        pass
```

### 模式 4: 参数化测试

```gdscript
extends GutTest

func test_weapon_ranges(params = use_parameters([
    ["sword", 3],
    ["spear", 2],
    ["shield_bash", 1],
    ["punch", 1],
    ["bow", 5],
    ["dagger", 1],
])) -> void:
    var weapon_id: String = params[0]
    var expected_range: int = params[1]
    assert_eq(
        Config.WEAPON_RANGES.get(weapon_id),
        expected_range,
        "%s 的范围应为 %d" % [weapon_id, expected_range]
    )
```

### 模式 5: 需要场景树的测试

```gdscript
extends GutTest

func test_node_based_component() -> void:
    var node := SomeNode.new()
    add_child_autofree(node)  # 测试结束自动 free
    # node 现在在场景树中，可以测试 _ready/_process 等
    assert_not_null(node)
```

---

## Mock / 辅助数据构造

使用 `class_name` 注册的数据类或 Resource 构造测试数据：

```gdscript
# 构造指令对象
var move_cmd := ActionCommand.create_move("unit_1", Vector2i(3, 4))
var attack_cmd := ActionCommand.create_attack("unit_1", "unit_2")

# 构造结果对象
var ok_result := CommandResult.ok("操作成功")
var fail_result := CommandResult.fail("资源不足")
```

对于复杂对象，在测试文件中编写轻量级工厂函数：

```gdscript
func _make_unit(id: String, role: String, team: int, hp: int, pos: Vector2i) -> UnitSnapshot:
    var unit := UnitSnapshot.new()
    unit.unit_id = id
    unit.role = role
    unit.team = team
    unit.hp = hp
    unit.position = pos
    unit.is_alive = true
    return unit
```

---

## 编写规范

1. **文件命名**: `test_<被测模块snake_case>.gd`，放在 `res://test/unit/` 或 `res://test/integration/`
2. **方法命名**: `test_<被测行为>_<预期结果>`，例如 `test_validate_skill_ap_insufficient`
3. **每个测试方法至少一个断言**，否则 GUT 标记为 risky
4. **优先测试纯逻辑**：`RefCounted` 类的静态方法、数据转换、规则验证等
5. **不要在测试中依赖 Autoload**：如需枚举值，直接引用定义类；命令行模式下 Autoload 不可用时改用类内常量
6. **内存管理**: Node 类型使用 `autofree()` 或 `add_child_autofree()`；RefCounted 自动回收
7. **断言消息使用中文**，与项目文档风格一致

---

## 补充参考

- GUT 官方文档: https://gut.readthedocs.io/en/latest/
- GutTest API: https://gut.readthedocs.io/en/latest/class_ref/class_guttest.html
- 命令行参数: https://gut.readthedocs.io/en/latest/Command-Line.html
