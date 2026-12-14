# AgentController · 小遥

小遥是一只会眨眼的电视遥控器。跑步时抬起食指，像在示意「按一下」。鞋子、机身上的提示灯和确认键用了同一种红。空间缩小时，先收起四肢和速度线，再留下眨眼的面屏。

## 从哪里开始

打开素材包根目录的 [index.html](../../index.html) 浏览整套设计。点图可以放大并下载，切换「四语图稿」里的语言可以核对每一张图。单张总览见 [Overview.png](../../Overview.png)，矢量样式板见 [style-tile.svg](style-tile.svg)。

| 使用位置 | 文件 | 使用方式 |
| --- | --- | --- |
| 横向署名 | [Lockup.svg](../../identity/Lockup.svg) · [深底版](../../identity/Lockup-reverse.svg) | 面屏和字标一起使用，建议宽度至少 180 px |
| 小尺寸标志 | [Mark.svg](../../identity/Mark.svg) · [深底版](../../identity/Mark-reverse.svg) | 适合头像或页角，建议宽度至少 32 px |
| 主视觉标题 | [Wordmark.svg](../../identity/Wordmark.svg) | 保留双行斜体、闪星和红色笔划，建议宽度至少 175 px |
| 角色插画 | [Xiaoyao.svg](../../identity/Xiaoyao.svg) · [透明 PNG](../../identity/Xiaoyao.png) | 给食指前方和红鞋下方留出空白，避免裁掉指尖和鞋底 |
| 应用图标 | [AppIcon-master.png](../../../../Resources/AppIcon-master.png) · [AppIcon.icns](../../../../Resources/AppIcon.icns) | PNG 为 1024 × 1024 母版。ICNS 含 16、32、128、256、512 点各自的 1× 和 2× 图层 |
| 图标绘制稿 | [AppIcon-artwork.svg](../../app/AppIcon-artwork.svg) | 可编辑人物、底色和裁切轮廓。最终高光、边缘与投影以 PNG 母版为准 |
| macOS 菜单栏 | [MenuBarTemplate.svg](../../app/MenuBarTemplate.svg) · [1×](../../../../Resources/MenuBarTemplate.png) · [2×](../../../../Resources/MenuBarTemplate@2x.png) | 22 点画布。眼睛和嘴巴镂空，按模板图像使用，由系统着色 |

## 色彩与字形

| 色彩 | 色值 | 位置 |
| --- | --- | --- |
| 明黄 | `#FFDF42` | 主视觉底色、方向键、标志的眼睛 |
| 墨黑 | `#19191A` | 标题、轮廓、阴影和反白底板 |
| 奶白 | `#FFFCED` | 机身、手套和长图底色 |
| 朱红 | `#FF4534` | 确认键、鞋子、下划线和重点提示 |
| 天蓝、薄荷、樱粉 | `#B9DBFF`、`#A8E6CB`、`#FFC9D9` | 硬件底板、章节插画和信息分类 |

标志四周至少留出面屏高度的四分之一。明黄或奶白底用墨黑字，墨黑底用奶白字。较长的说明用墨黑，红色仅作点缀。保留标志的倾角和原始比例。菜单栏用单独的小尺寸模板。

品牌名为 AgentController，两个单词之间不空格。字标以 Avenir Next Heavy Italic 排版并调整字距，已转为矢量路径。图中文字仍可编辑，拉丁字母使用 Helvetica Neue 或 Arial。中文、日文、韩文分别优先使用苹方、Hiragino Sans、Apple SD Gothic Neo。不同系统的候补字体可能改变字宽。

## 四语 README 素材

本目录的上一级共有 44 项。简体中文、英文、日文和韩文各 10 张 SVG，另有一张共用的硬件图和三份源文件。下面以简体中文为例，切换语言时把 `zh-CN` 换成 `en`、`ja` 或 `ko`。

| 位置 | 素材 |
| --- | --- |
| 首屏 | [主视觉](../zh-CN/hero.svg) |
| 01 项目简介 | [遥控器章头](../zh-CN/section-01.svg) |
| 02 设备与界面 | [相机章头](../zh-CN/section-02.svg) · [四机陈列](../hardware-lineup.png) |
| 03 安装方法 | [安装包章头](../zh-CN/section-03.svg) · [配对与安装](../zh-CN/install-path.svg) |
| 04 功能与技术 | [调节器章头](../zh-CN/section-04.svg) · [两条蓝牙通道](../zh-CN/ble-channels.svg) · [应用与语音](../zh-CN/scene-voice-map.svg) |
| 05 开源鸣谢 | [爱心章头](../zh-CN/section-05.svg) |
| 06 贡献与反馈 | [对话章头](../zh-CN/section-06.svg) |

图像按容器宽度缩放。把安装命令、许可链接和反馈入口保留在 README 正文里。仓库根目录使用相对路径的示例如下。

```html
<img src="./assets/brand-e/readme/zh-CN/hero.svg" width="100%" alt="AgentController 让你用电视遥控器单手操控 Mac 上的 AI 助手。">
<img src="./assets/brand-e/readme/hardware-lineup.png" width="100%" alt="四款遥控器同尺度正投影渲染，从左到右为 RC003-MS、RC001-MS、G9N9N 和 GY3LE。">
```

## 硬件图

[构图原稿](hardware-lineup-layout.svg) 已嵌入四款机身的透明正面渲染，可单独打开。原图来自项目的 `RemoteStudio-20261212/Previews/*-front.png`。每毫米对应 1.97 个画布单位，底端对齐 y = 334，PNG 按两倍尺寸导出为 2400 × 920。图中外观来自 Blender 模型，尺寸标注为标称长宽。

| 型号 | 设备 | 长 × 宽 | 按键区域 |
| --- | --- | --- | --- |
| RC003-MS | 小米蓝牙遥控器 2 Pro | 138 × 35 mm | 13 |
| RC001-MS | 小米蓝牙遥控器 2 | 146.5 × 37 mm | 13 |
| G9N9N | Chromecast Voice Remote | 122 × 38 mm | 15 |
| GY3LE | Google TV Streamer Voice Remote | 137 × 38 mm | 15 |
