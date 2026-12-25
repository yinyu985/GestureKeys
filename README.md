<p align="center"><img src="site/assets/icon.png" width="80" alt=""></p>

<h1 align="center">GestureKeys</h1>

<p align="center">
  <strong>把 Mac 快捷键画出来。</strong><br>
  用鼠标或触控板一划，就能关标签页、切换桌面。<br>
  同一个手势，在不同应用里可以做不同的事。
</p>

<p align="center">
  <strong><a href="https://github.com/yinyu985/GestureKeys/releases/latest">下载 Mac 版</a></strong> ·
  <a href="#安装">安装</a> ·
  <a href="#常用操作">常用操作</a> ·
  <a href="#自定义规则">自定义规则</a> ·
  <a href="https://gesturekeys.pages.dev/">官网</a> ·
  <a href="https://github.com/yinyu985/GestureKeys/issues">反馈问题</a> ·
  <a href="#支持项目">支持项目</a><br>
  <a href="README.md">简体中文</a> / <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="docs/images/gestures.webp"><img src="docs/images/gestures.webp" width="760" alt="鼠标画出两条轨迹，分别触发 ⌘W 和 ⌘Q"></a><br>
  <em>按住右键，向右上划关闭标签页，画 V 退出应用。</em>
</p>

<a id="装好就能用的-11-条规则"></a>

## 常用操作

浏览网页时，不用把鼠标移到标签页上的「×」。在网页空白处按住右键，往右上方一划，松手就能关掉当前标签页。单击右键，菜单照常弹出。

[安装并授权](#安装)后，下面这 **11 条规则** 就能直接用。关闭设置窗口不会停用手势和快捷键。

| 想做什么 | 默认操作 |
| --- | --- |
| 关闭当前标签页或窗口（⌘W） | 按住右键，向右上划 ↗ |
| 退出当前应用（⌘Q） | 按住右键画 V |
| 打开调度中心，查看所有窗口 | 按住右键，向上划 ↑ |
| 切换桌面 | 按住右键，向左划 ← 或向右划 → |
| 复制、粘贴 | 鼠标第 5 键复制，第 4 键粘贴 |
| 网页后退、前进 | <kbd>Ctrl</kbd> + <kbd>1</kbd> 后退，<kbd>Ctrl</kbd> + <kbd>2</kbd> 前进 |
| 跳到页顶、页底 | <kbd>Ctrl</kbd> + <kbd>3</kbd> 到顶，<kbd>Ctrl</kbd> + <kbd>4</kbd> 到底 |

### 一个左划，三个用法

按住右键向左划，默认会切到上一个桌面。如果你在 Safari 里更常用「后退」，不必改掉原来的规则。

1. 打开「鼠标」，找到向左划 **←** 的规则，点这一行的「复制」图标。
2. 把「执行动作」改为「网页后退」，在「应用范围」里选择 Safari。
3. 点「保存」，回到列表**启用新规则**。复制出来的规则默认关闭。

再复制一次原来的规则，把「应用范围」设为访达，动作选「打开文件或文件夹」，指定「下载」文件夹。保存并启用后，同一个手势就有了三种用法：

- **Safari**：回到上一页。
- **访达**：打开「下载」文件夹。
- **其他应用**：照常切换到上一个桌面。

<p align="center">
  <a href="site/assets/mouse.png"><img src="site/assets/mouse.png" width="600" alt="鼠标页的七条默认规则，第四行是向左划切换到上一个空间"></a><br>
  <em>鼠标页的默认规则。点铅笔和垃圾桶之间的按钮，就能复制这一行。</em>
</p>

<a id="画自己的手势也能直接改键"></a>

## 自定义规则

### 鼠标手势和按键

在「鼠标」页点「添加规则」，选好按键和「手势」，再从预设里挑一个形状，或在画板上自己画一笔。比如画圈打开备忘录，或者把常用的快捷键换成自己顺手的画法。

<p align="center">
  <a href="site/assets/editor.png"><img src="site/assets/editor.png" width="220" alt="编辑规则：用右键画一条向右上方弯曲的线，松手时发送 ⌘W"></a><br>
  <em>手绘示例：把原来的直线改成弧线，松手时仍然发送 ⌘W。</em>
</p>

中键和侧键也能区分单击和双击。比如把双击中键设为「重新打开关闭的标签页」，误关了网页就能找回来。

### MacBook 触控板

在「触控板」页添加一条「轨迹绘图」规则，把画 V 设为「开始听写」。下次写邮件时，点一下正文输入框，在内建触控板上并拢两指画 V，抬指就能开始听写。

两指、三指和四指的滑动、双击也能单独设置。如果某个手势已被 macOS 占用，编辑器会提示冲突，可以换一个手势。

### 键盘快捷键

经常要跳到网页底部？在「键盘」页点「网页到底」这一行的 <kbd>Ctrl</kbd> + <kbd>4</kbd>，按下你更顺手的组合键就能替换它。

快捷键也可以直接打开应用、网址、文件或文件夹。

| [触控板 · 自定义手势示例](site/assets/rules.png) | [键盘 · 默认快捷键](site/assets/keyboard.png) |
| :---: | :---: |
| <a href="site/assets/rules.png"><img src="site/assets/rules.png" width="520" alt="触控板规则示例：三指滑动操作 Safari 标签页，双指画 V 开始听写"></a> | <a href="site/assets/keyboard.png"><img src="site/assets/keyboard.png" width="520" alt="键盘页：Ctrl 加数字 1 到 4 分别用于网页后退、前进、到顶和到底"></a> |

### 通用设置

- **手势轨迹**：鼠标和触控板共用 10 种轨迹样式，每种都能单独调色。
- **备份与迁移**：规则保存在本机。你可以导出备份，也可以从 BetterAndBetter 导入键盘和鼠标规则。

## 安装

适用于搭载 **Apple 芯片** 的 Mac，需 **macOS 13 及以上版本**。触控板手势需要 MacBook 内建触控板。只用鼠标或键盘也可以。

1. 从[最新版发布页](https://github.com/yinyu985/GestureKeys/releases/latest)下载 `GestureKeys-版本号-arm64-self-signed.dmg`。
2. 打开 DMG，把 `GestureKeys.app` 拖进「应用程序」文件夹，再从那里打开。
3. 在 GestureKeys 的「通用」页，分别点「辅助功能」和「输入监控」旁的「授权」，按提示在系统设置中为 GestureKeys 开启两项权限。

**如果 macOS 阻止打开：** 当前自签名版本尚未经过 Apple 公证。请先核实安装包来自上面的项目发布页。确认信任后，在「系统设置 → 隐私与安全性」中找到 GestureKeys，点击「仍要打开」。

## 支持项目

如果 GestureKeys 让你的日常操作更顺手，欢迎用微信或支付宝请我喝杯咖啡。

<p align="center">
  <img src="docs/images/support.png" width="440" alt="微信支付与支付宝收款码">
</p>
