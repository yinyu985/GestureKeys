<h1 align="center">
  <img src="site/assets/icon.png" width="80" alt=""><br>
  GestureKeys
</h1>

<p align="center">把自定义手势、鼠标按键或键盘快捷键映射到另一组快捷键，或直接执行 Mac 上的常用操作。</p>

<p align="center">
  <strong><a href="https://github.com/yinyu985/GestureKeys/releases/latest">下载 macOS 版</a></strong> ·
  <a href="https://gesturekeys.pages.dev/">官网</a> ·
  <a href="docs/GUIDE.md">使用指南</a>
</p>

<p align="center">
  <a href="site/assets/mouse.webp"><img src="site/assets/mouse.webp" width="49%" alt="鼠标规则，右键向右上划发送 ⌘W"></a>
  <a href="site/assets/rules.webp"><img src="site/assets/rules.webp" width="49%" alt="MacBook 触控板规则，多指滑动、双击和双指绘图"></a>
</p>

## 手势和快捷键怎么映射？

在浏览器里误关了标签页？你可以把 `⌘⇧T` 绑定到鼠标侧键，单击就能恢复刚关闭的标签页。也可以把 `Control + T` 映射到 `⌘⇧T`，用更顺手的组合键完成同一件事。

如果你想最小化窗口、打开文件夹或开始听写，直接在动作列表里选就行，不用先查对应的快捷键。

| 触发方式 | 映射到的快捷键或动作 |
| --- | --- |
| 按住鼠标右键向右上划 ↗ | 发送 `⌘W`，关闭当前标签页 |
| 按住鼠标右键向左下划 ↙ | 最小化当前窗口 |
| 双击鼠标中键 | 打开「下载」文件夹 |
| 在 MacBook 内建触控板上并拢两指画 V | 开始听写 |
| 按 `Control + 3` | 跳到网页顶部 |
| 按 `Control + T` | 发送 `⌘⇧T`，恢复刚关闭的标签页 |

## 按自己的习惯设置

- **手绘轨迹**　可以选直线、V、圆等预设，也可以在画板上画出自己的手势。右键只绑定手势时，单击仍能打开菜单。
- **按 App 设置规则**　例如，右键左划默认切换到上一个桌面，单独给 Safari 设置为网页后退。离开 Safari，左划仍然切换桌面。
- **显示手势轨迹**　鼠标和触控板共用 10 种轨迹样式，包括丝带、流星和萤火。每种样式都能单独设置颜色。

## 安装

适用于搭载 Apple 芯片、运行 macOS 13 或更新版本的 Mac。

1. 解压下载的 ZIP，把 `GestureKeys.app` 拖进「应用程序」并打开。
2. 在「通用」里为「辅助功能」和「输入监控」分别点「授权」，按提示在系统设置中允许访问。
3. 进入「键盘」「鼠标」或「触控板」，点「添加规则」，选好触发方式、动作和生效范围，保存即可。

在「关于」里可以检查更新。[旧版升级](docs/GUIDE.md#升级)和[常见问题](docs/GUIDE.md#常见问题)见使用指南。

规则和诊断日志只保存在本机。
