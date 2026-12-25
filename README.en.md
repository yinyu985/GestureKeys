<p align="center"><img src="site/assets/icon.png" width="80" alt=""></p>

<h1 align="center">GestureKeys</h1>

<p align="center">
  <strong>Draw your Mac shortcuts.</strong><br>
  Close a tab, switch desktops, or open an app with a mouse or trackpad gesture.<br>
  The same gesture can do something different in each app.
</p>

<p align="center">
  <strong><a href="https://github.com/yinyu985/GestureKeys/releases/latest">Download&nbsp;for&nbsp;macOS</a></strong> ·
  <a href="#installation">Installation</a> ·
  <a href="#everyday-use">Everyday&nbsp;use</a> ·
  <a href="#custom-rules">Custom&nbsp;rules</a> ·
  <a href="https://gesturekeys.pages.dev/">Website</a> ·
  <a href="https://github.com/yinyu985/GestureKeys/issues">Feedback</a> ·
  <a href="#support">Support</a><br>
  <a href="README.md">简体中文</a> / <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="docs/images/gestures-en.webp"><img src="docs/images/gestures-en.webp" width="760" alt="Two mouse gestures trigger ⌘W and ⌘Q"></a><br>
  <em>Hold the right mouse button: a swipe closes a tab or window, and drawing a V quits the current app.</em>
</p>

<a id="11-rules-you-can-use-right-away"></a>

## Everyday use

To close a tab, you don’t have to aim for the little ×. Hold the right mouse button over a blank spot on the page, drag diagonally up and right, and release. A regular right-click still opens the menu.

GestureKeys comes with 11 rules. Once you’ve [installed the app and granted access](#installation), you can close the settings window and start using them.

| Action | Default controls |
| --- | --- |
| Close the current tab or window (⌘W) | Right-drag ↗ |
| Quit the current app (⌘Q) | Hold the right button and draw a V |
| See all windows in Mission Control | Right-drag ↑ |
| Switch desktops | Right-drag ← for the previous desktop or → for the next |
| Copy and paste | Mouse button 5 to copy, button 4 to paste |
| Go back or forward in a browser | <kbd>Ctrl</kbd> + <kbd>1</kbd> to go back, <kbd>Ctrl</kbd> + <kbd>2</kbd> to go forward |
| Jump to the top or bottom of a page | <kbd>Ctrl</kbd> + <kbd>3</kbd> for the top, <kbd>Ctrl</kbd> + <kbd>4</kbd> for the bottom |

### One leftward gesture, three uses

By default, dragging left with the right mouse button switches to the previous desktop. If you’d rather go back a page in Safari, keep the original rule and add an exception:

1. In **Mouse**, find the **←** rule and click its **Copy** icon.
2. Set **Action** to **Page Back** and choose Safari under **Scope**.
3. Click **Save**, then **enable the new rule** in the list. Copies start out disabled.

Make another copy of the original rule, this time just for Finder. Choose **Open File or Folder**, select Downloads, then save and enable the rule.

Now the same gesture does three different things:

- **Safari**: go back a page.
- **Finder**: open Downloads.
- **Other apps**: switch to the previous desktop as usual.

<p align="center">
  <a href="site/assets/mouse-en.png"><img src="site/assets/mouse-en.png" width="600" alt="Seven default mouse rules, with the leftward gesture for Previous Space in the fourth row"></a><br>
  <em>Default mouse rules. The Copy button sits between the pencil and the trash can on each row.</em>
</p>

<a id="draw-your-own-gestures-or-remap-a-key"></a>

## Custom rules

### Mouse gestures and buttons

In **Mouse**, click **Add Rule**, pick a button, and choose **Gesture**. Select a preset or draw your own shape in one stroke. For example, draw a circle to open Notes, or give a familiar shortcut a shape of your own.

<p align="center">
  <a href="site/assets/editor-en.png"><img src="site/assets/editor-en.png" width="220" alt="Rule editor mapping a freehand curve to ⌘W with the right mouse button"></a><br>
  <em>Custom rule: a curve replaces the diagonal stroke but still sends ⌘W.</em>
</p>

You can also assign actions to single or double clicks on the middle or side buttons. For example, double-click the middle button to reopen a closed tab.

### MacBook trackpad

To start dictation with a gesture, add a **Trackpad drawing** rule in **Trackpad**, draw a V, and choose **Start Dictation**. Next time you write an email, click in the message body and draw a V with two fingers close together on the built-in trackpad. Lift your fingers to start dictating.

You can also assign actions to two-, three-, and four-finger swipes and double taps. If macOS already uses a gesture, the editor flags the conflict so you can pick another one.

### Keyboard shortcuts

Prefer a different shortcut for jumping to the bottom of a page? In **Keyboard**, click <kbd>Ctrl</kbd> + <kbd>4</kbd> next to **Page Bottom**, then press the combination you want instead.

Shortcuts can also open an app, website, file, or folder directly.

| [Trackpad · Example custom rules](site/assets/rules-en.png) | [Keyboard · Defaults](site/assets/keyboard-en.png) |
| :---: | :---: |
| <a href="site/assets/rules-en.png"><img src="site/assets/rules-en.png" width="520" alt="Example trackpad rules: three-finger swipes switch spaces and control Safari tabs, four-finger double tap opens Mission Control, and trackpad drawing V starts dictation"></a> | <a href="site/assets/keyboard-en.png"><img src="site/assets/keyboard-en.png" width="520" alt="Keyboard rules: Ctrl plus 1 through 4 for Back, Forward, Page Top, and Page Bottom"></a> |

### General settings

- **Gesture trails**: Choose from 10 styles for mouse and trackpad gestures. Each style has its own color setting.
- **Backups and migration**: Rules stay on your Mac. You can export a backup or import keyboard and mouse rules from BetterAndBetter.

## Installation

Requires an **Apple silicon Mac running macOS 13 or later**. Trackpad gestures require a MacBook’s built-in trackpad. Mouse and keyboard rules work independently.

1. Download `GestureKeys-VERSION-arm64-self-signed.dmg` from the [latest release](https://github.com/yinyu985/GestureKeys/releases/latest).
2. Open the DMG, drag `GestureKeys.app` into **Applications**, and open it from there.
3. In **General**, click **Grant Access** next to **Accessibility** and **Input Monitoring** in turn. Follow the prompts to enable both permissions for GestureKeys in System Settings.

**If macOS blocks GestureKeys:** This self-signed build hasn’t been notarized by Apple. First verify that the file came from the project’s release page. If you trust it, go to **System Settings → Privacy & Security**, find GestureKeys, and click **Open Anyway**.

## Support

If GestureKeys saves you time, you can [buy me a coffee on Ko-fi](https://ko-fi.com/yinyu985).
