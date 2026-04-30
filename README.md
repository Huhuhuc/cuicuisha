# cuicuisha_project

## 文件结构

```
cuicuisha_project/
├── project.godot                  # Godot 项目配置
├── icon.svg                       # 项目图标
├── config/
│   └── model_setting.local.cfg    # 语言模型本地配置（需要自己配！）
├── scene/
│   └── Entry.tscn                 # 入口场景
├── script/
│   ├── LLM/ <--开发中
│   │   ├── llm_connect.gd         # LLM 连接逻辑
│   │   └── llm_tool.gd            # LLM 工具函数
│   └── vtuber/  <--开发中
│       └── BaseCharacterLLM.gd    # 角色LLM基类
├── addons/             
│   └── gd_cubism/  <------Cubism Live2D 插件 
│       ├── gd_cubism.gdextension  # 插件扩展配置
│       ├── bin/                   # 编译产物
│       │   ├── libgd_cubism.macos.debug.framework/
│       │   ├── libgd_cubism.macos.release.framework/
│       │   ├── libgd_cubism.windows.debug.x86_64.dll
│       │   └── libgd_cubism.windows.release.x86_64.dll
│       └── res/
│           └── shader/            # Cubism 渲染着色器
├── third_party/
│   └── gd_cubism/  <------gd_cubism 源码仓库（git submodule）
│                          仅作源码参考，不参与项目实际运行
│                          Godot 已通过 .gdignore 跳过此目录
│   
└── .godot/                        # Godot 编辑器缓存（已忽略）
```
