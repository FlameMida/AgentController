# AgentController 小遥介绍页

[打开网站](https://flamemida.github.io/AgentController/) · [English](https://flamemida.github.io/AgentController/en/) · [观看宣传片](https://flamemida.github.io/AgentController/#player) · [应用源码](https://github.com/FlameMida/AgentController/tree/main)

GitHub Pages 发布本分支的 `docs/`。在工作树根目录运行 `python3 -m http.server 8080 --directory docs` 可本地预览。模型、视频和脚本都使用相对路径，无需第三方 CDN。

- 宣传片为 32 秒的 1080p H.264 视频，含原创 120 BPM 配乐、按键提示音和可选字幕，中文和英文页面各自使用相应语言的成片。首屏点击小遥胸前的红色播放键即可原位观看。控制栏支持定位、静音、字幕和全屏。视频内容为示意动画。
- 可点击或触摸四款机身上的 56 个键区，反馈仅用于网页演示。四个 GLB 使用独立的按键节点。定位来自模型的局部坐标。移动端可以左右拖动，键盘可以使用方向键和 Home。没有 WebGL 时使用同一套模型的多角度渲染。
- 机身是依据标称尺寸和照片制作的外观模型，按键标注用于讲解功能。网站不会连接访客的蓝牙设备或请求麦克风权限。
- 应用的安装要求和授权步骤以主分支文档及向导为准。站点采用「小遥」品牌素材，演示中的配色和按键配置不代表应用的默认设置。

## 维护

`python3 tests/check.py` 检查静态入口、影片和模型。站点脚本位于 `docs/site.js`。更换模型后运行 `python3 viewer/key_layout.py` 同步静态预览的按键位置。如需改动 3D 渲染器，先编辑 `viewer/remote.js`，再运行下列命令。

```sh
npm install --no-save --no-package-lock three@0.180.0 esbuild@0.25.10
./node_modules/.bin/esbuild viewer/remote.js --bundle --minify --format=esm --legal-comments=inline --outfile=docs/viewer.js
```

[Three.js 许可](docs/three-license.txt) 随网页分发。
