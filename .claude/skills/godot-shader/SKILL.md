---
name: godot-shader
description: 当编写或修改 Godot 4.x .gdshader 文件时使用，覆盖 2D 效果、3D 材质、粒子、天空、雾效和后处理。运行时视觉验证通过 godot-interactive 完成。
---

# Godot Shader 编写指南

本 skill 用于编写 Godot 4.x `.gdshader` 文件，覆盖 2D、3D、粒子、天空、雾效和后处理。Shader 文件用常规文件编辑；需要运行或视觉确认时，再通过 `godot-interactive` 使用 MCP 运行、日志或截图工具验证。

## Shader 类型

```glsl
shader_type canvas_item;    // 2D、UI、CanvasItem
shader_type spatial;        // 3D 材质
shader_type particles;      // GPU 粒子
shader_type sky;            // 天空/环境
shader_type fog;            // 体积雾
```

## 基础结构

```glsl
shader_type canvas_item;

render_mode unshaded, blend_mix;

uniform vec4 tint_color : source_color = vec4(1.0);
uniform float intensity : hint_range(0.0, 1.0) = 0.5;
uniform sampler2D noise_texture : hint_default_white;

varying vec2 world_position;

void vertex() {
    world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
    vec4 tex_color = texture(TEXTURE, UV);
    COLOR = tex_color * tint_color;
}
```

## Uniform 提示

```glsl
uniform vec4 color : source_color = vec4(1.0);
uniform float value : hint_range(0.0, 1.0, 0.01) = 0.5;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal;
uniform sampler2D noise_tex : hint_default_white;
uniform sampler2D mask_tex : hint_default_black;
instance uniform vec4 instance_color : source_color = vec4(1.0);
```

## 常用内置变量

### `canvas_item`

| 变量 | 用途 |
|------|------|
| `VERTEX` | 顶点位置 |
| `UV` | 纹理坐标 |
| `COLOR` | 顶点颜色或输出颜色 |
| `SCREEN_UV` | 屏幕空间 UV |
| `FRAGCOORD` | 片元坐标 |
| `NORMAL` | 2D 光照法线 |
| `TEXTURE` | 当前纹理 |
| `TEXTURE_PIXEL_SIZE` | 单像素尺寸 |
| `TIME` | shader 时间 |

### `spatial`

| 输出 | 用途 |
|------|------|
| `ALBEDO` | 基础颜色 |
| `ALPHA` | 透明度 |
| `METALLIC` | 金属度 |
| `ROUGHNESS` | 粗糙度 |
| `EMISSION` | 自发光 |
| `NORMAL_MAP` | 法线贴图 |
| `AO` | 环境遮蔽 |
| `RIM` / `RIM_TINT` | 边缘光 |

## 常见 2D 模式

### 受击闪白

```glsl
shader_type canvas_item;

uniform vec4 flash_color : source_color = vec4(1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
    vec4 tex_color = texture(TEXTURE, UV);
    COLOR = mix(tex_color, flash_color, flash_amount);
    COLOR.a = tex_color.a;
}
```

### 描边

```glsl
shader_type canvas_item;

uniform vec4 outline_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float outline_width : hint_range(0.0, 10.0) = 1.0;

void fragment() {
    vec2 size = TEXTURE_PIXEL_SIZE * outline_width;
    float outline = texture(TEXTURE, UV + vec2(-size.x, 0.0)).a;
    outline += texture(TEXTURE, UV + vec2(size.x, 0.0)).a;
    outline += texture(TEXTURE, UV + vec2(0.0, -size.y)).a;
    outline += texture(TEXTURE, UV + vec2(0.0, size.y)).a;
    outline = min(outline, 1.0);

    vec4 tex_color = texture(TEXTURE, UV);
    COLOR = mix(outline_color * outline, tex_color, tex_color.a);
}
```

### 溶解

```glsl
shader_type canvas_item;

uniform sampler2D dissolve_texture : hint_default_white;
uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;
uniform float edge_width : hint_range(0.0, 0.2) = 0.05;
uniform vec4 edge_color : source_color = vec4(1.0, 0.5, 0.0, 1.0);

void fragment() {
    vec4 tex_color = texture(TEXTURE, UV);
    float noise = texture(dissolve_texture, UV).r;
    float edge = smoothstep(dissolve_amount, dissolve_amount + edge_width, noise);
    float alpha = step(dissolve_amount, noise);
    COLOR = mix(edge_color, tex_color, edge);
    COLOR.a = tex_color.a * alpha;
}
```

### 波浪扭曲

```glsl
shader_type canvas_item;

uniform float wave_amplitude : hint_range(0.0, 0.1) = 0.02;
uniform float wave_frequency : hint_range(0.0, 50.0) = 10.0;
uniform float wave_speed : hint_range(0.0, 10.0) = 2.0;

void fragment() {
    vec2 uv = UV;
    uv.x += sin(uv.y * wave_frequency + TIME * wave_speed) * wave_amplitude;
    COLOR = texture(TEXTURE, uv);
}
```

## 常见 3D 模式

### 基础 PBR 覆盖

```glsl
shader_type spatial;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_texture : source_color, hint_default_white;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float roughness : hint_range(0.0, 1.0) = 0.5;

void fragment() {
    vec4 tex = texture(albedo_texture, UV);
    ALBEDO = tex.rgb * albedo_color.rgb;
    METALLIC = metallic;
    ROUGHNESS = roughness;
    ALPHA = tex.a * albedo_color.a;
}
```

### Fresnel 边缘光

```glsl
shader_type spatial;

uniform vec4 rim_color : source_color = vec4(1.0);
uniform float rim_power : hint_range(0.0, 10.0) = 3.0;

void fragment() {
    float fresnel = pow(1.0 - dot(NORMAL, VIEW), rim_power);
    EMISSION = rim_color.rgb * fresnel * rim_color.a;
}
```

## 编写规则

- 优先暴露可调 `uniform`，避免硬编码关键参数。
- 为美术可调参数加 `hint_range` 或 `source_color`。
- 需要实例差异时用 `instance uniform`。
- 2D 透明效果保留原贴图 alpha，避免边缘脏色。
- 3D 材质注意 `ALPHA` 与 render mode 的关系。
- 屏幕空间效果说明输入纹理、节点类型和验证方式。

## 验证

- 语法和资源引用可用 Godot 编辑器导入/运行验证。
- 视觉效果优先通过 `godot-interactive` 运行场景并截图；如果没有截图工具，记录人工视觉检查缺口。
- 修改 shader 后若影响材质或场景资源，确认引用路径和资源保存状态。
