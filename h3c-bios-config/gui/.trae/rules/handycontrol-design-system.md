---
alwaysApply: false
globs: "**/*.xaml"
description: >
  当创建或修改 WPF XAML 界面时必须使用此规则。它强制遵循基于 HandyControl
  的色彩、间距、字体、控件和交互规范，禁止硬编码视觉属性，确保界面风格一致。
  适用于任何涉及 .xaml 文件的 UI 开发任务。
---

# HandyControl 设计系统规则（WPF + .NET 8）

## 核心原则

所有 XAML 界面实现必须遵循本设计系统。**禁止凭感觉随意设置视觉属性**。
UI 的“好看”来自一致的设计系统，而不是单点的视觉堆砌。

---

## 1. 色彩系统（强制）

**绝对禁止在 XAML 中硬编码颜色**，例如 `#FF5722`、`Red`、`Blue`、`Black`。
所有颜色必须通过 `{DynamicResource ...}` 引用 HandyControl 的主题资源键[reference:1]。

### 语义色资源键

| 用途 | 资源键 |
|---|---|
| 主色调 | `PrimaryBrush` |
| 主色调（浅/悬浮） | `LightPrimaryBrush` |
| 主色调（深/按下） | `DarkPrimaryBrush` |
| 危险操作 | `DangerBrush` |
| 成功提示 | `SuccessBrush` |
| 警告提示 | `WarningBrush` |
| 信息提示 | `InfoBrush` |
| 主背景 | `BackgroundBrush` |
| 区域块背景 | `RegionBrush` |
| 次级区域背景 | `SecondaryRegionBrush` |

### 文本色

使用 HandyControl 的三级文本语义，禁止自行定义文本颜色：
- `PrimaryTextBrush`：主要文本
- `SecondaryTextBrush`：次要文本
- `ThirdlyTextBrush`：辅助/占位文本

### 正确 vs 错误示例

```xml
<!-- ✅ 正确 -->
<TextBlock Foreground="{DynamicResource PrimaryTextBrush}" />

<!-- ❌ 错误：硬编码颜色 -->
<TextBlock Foreground="Black" />
<Border Background="#FFFFFF" />
```
