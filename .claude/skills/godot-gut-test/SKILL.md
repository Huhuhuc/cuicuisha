---
name: godot-gut-test
description: 仅当用户明确要求编写、添加、运行或审查 Godot 4.x GUT 测试时使用；也适用于"写测试""添加测试""单元测试""GUT测试""write test""unit test""integration test"。用户说"不要写test""不用写test"或"no tests"时不得新增测试。
---

# GUT 测试编写指南

## 触发边界

- 只有用户明确要求写测试、添加测试、运行测试、GUT 测试、单元测试或集成测试时才使用本 skill。
- 如果用户说"不要写test""不用写test""no tests"，不得新增 GUT 文件、测试任务或测试验收项。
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

## 编写规范

1. **文件命名**: `test_<被测模块snake_case>.gd`，放在 `res://test/unit/` 或 `res://test/integration/`
2. **方法命名**: `test_<被测行为>_<预期结果>`，例如 `test_validate_skill_ap_insufficient`
3. **每个测试方法至少一个断言**，否则 GUT 标记为 risky
4. **优先测试纯逻辑**：`RefCounted` 类的静态方法、数据转换、规则验证等
5. **不要在测试中依赖 Autoload**：如需枚举值，直接引用定义类；命令行模式下 Autoload 不可用时改用类内常量
6. **内存管理**: Node 类型使用 `autofree()` 或 `add_child_autofree()`；RefCounted 自动回收
7. **断言消息使用中文**，与项目文档风格一致

## 参考资源

- **断言速查、测试模式、Mock 构造**：见 [references/gut-patterns.md](references/gut-patterns.md)
- GUT 官方文档: https://gut.readthedocs.io/en/latest/
- GutTest API: https://gut.readthedocs.io/en/latest/class_ref/class_guttest.html
- 命令行参数: https://gut.readthedocs.io/en/latest/Command-Line.html
