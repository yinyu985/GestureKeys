<h1 align="center">
  <img src="site/assets/icon.png" width="76" alt=""><br>
  GestureKeys
</h1>

<p align="center">
  <strong>把 Mac 快捷键画出来。</strong><br>
  用鼠标或触控板画一个手势，就能关闭标签页、切换桌面、打开应用。<br>
  同一个手势，还能在不同 App 里做不同的事。
</p>

<p align="center">
  <strong><a href="https://github.com/yinyu985/GestureKeys/releases/latest">下载 macOS 版</a></strong> ·
  <a href="https://github.com/yinyu985/GestureKeys/issues">反馈问题</a><br>
  <a href="README.md">简体中文</a> / <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="docs/images/gestures.webp" width="760" alt="手势演示，向右上划关闭标签页，画 V 退出应用，向左下划最小化窗口">
</p>

## 装好就能用的 11 条规则

浏览网页时，按住右键往右上方一划，当前标签页就关了。想看所有窗口？往上一划，打开调度中心。平时单击右键，菜单照常弹出。

| 输入 | 动作 |
| --- | --- |
| 右键 ↗ | 关闭当前标签页或窗口，等同于 <kbd>⌘</kbd> <kbd>W</kbd> |
| 右键画 V | 退出当前应用 |
| 右键 ↑ | 打开调度中心 |
| 右键 ← / → | 切到上一个或下一个桌面 |
| 鼠标第 5 键 / 第 4 键 | 复制 / 粘贴 |
| <kbd>Ctrl</kbd> + <kbd>1</kbd> / <kbd>2</kbd> | 网页后退 / 前进 |
| <kbd>Ctrl</kbd> + <kbd>3</kbd> / <kbd>4</kbd> | 跳到页顶 / 页底 |

## 一个左划，三个用法

右键左划默认切换桌面。给 Safari 和访达各加一条专属规则，同一个手势就有了三种用法。

- 在 **Safari** 里左划，回到上一页。
- 在 **访达** 里左划，打开「下载」文件夹。
- 切回 **其他应用**，左划仍然切换桌面。

规则跟着前台应用走，切换 App 时不需要手动换配置。

## 画自己的手势，也能直接改键

### 鼠标手势和按键

可以用直线、圆、V 等预设，也可以在画板上画一笔，给它指定一个动作。比如画圈打开备忘录，双击中键打开「下载」文件夹，按侧键恢复刚关掉的标签页。

鼠标和触控板都能显示笔迹。直线、丝带、流星、萤火等 **10 种轨迹**可以分别设置颜色。

<p align="center">
  <a href="site/assets/editor.webp"><img src="site/assets/editor.webp" width="394" alt="手势编辑器示例，绘制轨迹、选择动作和应用范围"></a>
</p>

### MacBook 触控板

在内建触控板上并拢两指，可以像用笔一样画出形状。比如把双指画 V 设为开始听写，手指一抬就能说话。也可以给两到四指的滑动、双击分配动作。

### 键盘快捷键

总是记不住恢复标签页的组合键？可以让 <kbd>Ctrl</kbd> + <kbd>T</kbd> 在浏览器里发送 <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>T</kbd>。也可以让快捷键直接打开指定应用、网址、文件或文件夹。

<p align="center">
  <a href="site/assets/rules.webp"><img src="site/assets/rules.webp" width="48%" alt="触控板手势示例，滑动、双击和轨迹绘图"></a>
  <a href="site/assets/keyboard.webp"><img src="site/assets/keyboard.webp" width="48%" alt="键盘快捷键映射示例"></a><br>
  <em>触控板和键盘的自定义规则示例。</em>
</p>

规则保存在本机，可以导出备份，也支持从 BetterAndBetter 导入规则。

## 安装

适用于 **Apple 芯片 Mac，需 macOS 13 或更高版本**。

1. 在[最新版发布页](https://github.com/yinyu985/GestureKeys/releases/latest)下载 `GestureKeys-版本号-arm64-self-signed.dmg`。
2. 双击打开 DMG，把 `GestureKeys.app` 拖到旁边的「应用程序」文件夹，再从「应用程序」中打开。
3. 在 GestureKeys 的「通用」中，分别点击「辅助功能」和「输入监控」旁的「授权」，按提示在系统设置中启用这两项权限。

当前自签名版本尚未经过 Apple 公证。如果 macOS 阻止打开，请先核实安装包来自项目发布页。确认信任后，在「系统设置 → 隐私与安全性」中找到 GestureKeys，点击「仍要打开」。
