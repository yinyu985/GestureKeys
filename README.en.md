<h1 align="center">
  <img src="site/assets/icon.png" width="76" alt=""><br>
  GestureKeys
</h1>

<p align="center">
  <strong>Draw your Mac shortcuts.</strong><br>
  Close a tab, switch desktops, or open an app with a mouse or trackpad gesture.<br>
  The same gesture can do something different in each app.
</p>

<p align="center">
  <strong><a href="https://github.com/yinyu985/GestureKeys/releases/latest">Download for macOS</a></strong> ·
  <a href="https://github.com/yinyu985/GestureKeys/issues">Report an issue</a><br>
  <a href="README.md">简体中文</a> / <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="docs/images/gestures.webp" width="760" alt="Demo in Chinese. Draw ↗ to close a tab, V to quit the app, or ↙ to minimize a window">
</p>

## 11 rules you can use right away

Hold the right mouse button and drag up and to the right to close the current tab. Drag straight up to see all your windows in Mission Control. A regular right-click still opens the menu.

| Input | Action |
| --- | --- |
| Right-drag ↗ | Close the current tab or window with <kbd>⌘</kbd> <kbd>W</kbd> |
| Draw a V with the right button | Quit the current app |
| Right-drag ↑ | Open Mission Control |
| Right-drag ← / → | Switch to the previous or next desktop |
| Mouse button 5 / 4 | Copy / paste |
| <kbd>Ctrl</kbd> + <kbd>1</kbd> / <kbd>2</kbd> | Go back / forward in a browser |
| <kbd>Ctrl</kbd> + <kbd>3</kbd> / <kbd>4</kbd> | Jump to the top / bottom of the page |

## One leftward gesture, three uses

By default, dragging left with the right mouse button switches desktops. Add a rule for Safari and another for Finder, and the same gesture can do three things.

- In **Safari**, go back a page.
- In **Finder**, open your Downloads folder.
- In **other apps**, switch to the previous desktop as usual.

GestureKeys picks the rule for the app in front, so you never have to switch profiles.

## Draw your own gestures or remap a key

### Mouse gestures and buttons

Pick a preset such as a line, circle, or V, or draw your own shape and assign an action. Try drawing a circle to open Notes, double-clicking the middle button to open Downloads, or pressing a side button to reopen a closed tab.

Mouse and trackpad gestures can leave a visible trail. Choose from **10 styles**, including Line, Ribbon, Meteor, and Fireflies, and set a color for each.

<p align="center">
  <a href="site/assets/editor.webp"><img src="site/assets/editor.webp" width="394" alt="Gesture editor showing the stroke, action, and apps the rule applies to"></a>
</p>

### MacBook trackpad

Keep two fingers together to draw on the built-in trackpad. For example, assign a V to **Start Dictation** and start speaking when you lift your fingers. You can also assign actions to swipes and double-taps with two, three, or four fingers.

### Keyboard shortcuts

Keep forgetting the shortcut to reopen a tab? Make <kbd>Ctrl</kbd> + <kbd>T</kbd> send <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>T</kbd> in your browser. Shortcuts can also open an app, website, file, or folder directly.

<p align="center">
  <a href="site/assets/rules.webp"><img src="site/assets/rules.webp" width="48%" alt="Custom trackpad rules for swipes, double-taps, and drawn gestures"></a>
  <a href="site/assets/keyboard.webp"><img src="site/assets/keyboard.webp" width="48%" alt="Custom keyboard shortcuts"></a><br>
  <em>Example trackpad and keyboard rules shown in Chinese.</em>
</p>

GestureKeys stores rules on your Mac. You can export a backup or import rules from BetterAndBetter.

## Installation

Requires an **Apple silicon Mac running macOS 13 or later**.

1. Download `GestureKeys-VERSION-arm64-self-signed.dmg` from the [latest release](https://github.com/yinyu985/GestureKeys/releases/latest).
2. Open the DMG, drag `GestureKeys.app` into **Applications**, and open it from there.
3. In GestureKeys, open **General**. Click **Grant Access** next to **Accessibility** and **Input Monitoring** in turn and follow the prompts to enable both in System Settings.

This self-signed build hasn’t been notarized by Apple. If macOS blocks it, verify that the download came from the project’s release page. If you trust the file, go to **System Settings → Privacy & Security**, find GestureKeys, and click **Open Anyway**.
