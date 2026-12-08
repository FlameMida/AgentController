# AgentController v1.0.0 · B 版「黑曜玻璃精密指令台」

为在 Mac 上使用 AI Agent 的开发者设计。蓝牙电视遥控器变成单手控制器，方向键负责动作，麦克风把语音送到输入法。首次使用时，按下一个已映射的键即可验证前台应用是否响应。Hero 选用小米蓝牙遥控器 2 Pro（RC003-MS），读者可以从真实的方向盘和麦克风位置追到两条独立的 BLE 通道。

## 色彩与材质

| 色值 | 用途 |
| --- | --- |
| `#0B0D12` / `#161923` | 黑曜底板 / 磨砂玻璃面。用局部明度差交代面与面的高度。 |
| `#272D3F` | 每张图的内框发丝线，让玻璃边缘在 GitHub 白底和 `#0D1117` 深底上都可见。 |
| `#F8FAFC` / `#CBD5E1` | 标题与当前按键铭文 / 说明、协议信息与次级坐标。 |
| `#0066D6` / `#3B82F6` | 选中态的底色 / 暗面上的焦点环和活动 HID 轨迹。映射名称沿用白墨。 |
| `#B45309` / `#F59E0B` | 暖琥珀基色 / 暗面高亮。键帽旁直径 6 的实心点表示当前场景覆盖。语音线用空心或方形端子。 |
| `#54C7E9` → `#6DD9A0` → `#F4D56F` → `#F59E0B` → `#F38B79` | 仅用于 ATVV 短声谱，色序取自 AppIcon。波形是通路示意。 |

## 字体与制图

- UI 栈为 `-apple-system, BlinkMacSystemFont, 'SF Pro Display', 'PingFang SC', 'Hiragino Sans', 'Apple SD Gothic Neo', 'Segoe UI', sans-serif`。en 使用系统拉丁字，zh-CN、ja、ko 分别由苹方、Hiragino Sans、Apple SD Gothic Neo 承接对应字形，并为文本标注语言。
- 协议、版本、十六进制值用 `ui-monospace, 'SF Mono', SFMono-Regular, Menlo, Monaco, monospace`。日、韩版将各自的本地字体排在中文字体之前。四语共用字号阶梯，以 SVG 单位计。品牌名 72/700，章名 42/600，导语 28/600，节点 20–23，键铭 23–29，辅助说明 18–21，版本与坐标 16–18。中日韩文用自然字距，英文品牌名微收字距，逐行排版。
- 画布宽 1200，正文左右基线留 52–56，间距依 4 单位递进。外框圆角 22，玻璃槽 14，切角键帽 7。内框与制图线宽 1，信号线约 2，选中环用深蓝底与亮蓝细缘叠出厚度。遥控器长边按 `DESIGN.md` 的 138 mm 标注，每 5 mm 一格，整十加长。按键位置取自 `Resources/RemoteArtwork/rc003-xiaomi-2-pro/hotspots.json`。
- 先读品牌名与用途，再沿遥控器从拇指落点读到 HID 阶跃线，从麦克风读到 ATVV 连续曲线。中英文 Hero 共用标题、行基线、投影和底部铭牌。第 4 章保留悬浮方向盘，其余章头沿用制图线宽与金属边缘，分别绘制通道、机身、安装包、许可证和贡献分支。架构图把两条通道拉直，语音输入图用切角键帽展示右侧修饰键。

## 定稿文件与 README 嵌入路径

本包共有 44 个文件。四个语言目录各含 10 张 SVG，另有一张四语共用的硬件图和 3 份设计源文件。将本包放入仓库的 `assets/readme/` 后，仓库根目录中的四语 README 可直接使用下表的相对路径。各 SVG 的 `<title>` 与 `<desc>` 提供相应语言的短标题和长说明，嵌入时把读者需要的内容写入 `alt`。

| 位置 | zh-CN | en | ja | ko |
| --- | --- | --- | --- | --- |
| 首屏 | `./assets/readme/zh-CN/hero.svg` | `./assets/readme/en/hero.svg` | `./assets/readme/ja/hero.svg` | `./assets/readme/ko/hero.svg` |
| 01 项目简介 | `./assets/readme/zh-CN/section-01.svg` | `./assets/readme/en/section-01.svg` | `./assets/readme/ja/section-01.svg` | `./assets/readme/ko/section-01.svg` |
| 02 实拍图 | `./assets/readme/zh-CN/section-02.svg` | `./assets/readme/en/section-02.svg` | `./assets/readme/ja/section-02.svg` | `./assets/readme/ko/section-02.svg` |
| 03 安装方法 | `./assets/readme/zh-CN/section-03.svg` | `./assets/readme/en/section-03.svg` | `./assets/readme/ja/section-03.svg` | `./assets/readme/ko/section-03.svg` |
| 04 功能介绍与技术介绍 | `./assets/readme/zh-CN/section-04.svg` | `./assets/readme/en/section-04.svg` | `./assets/readme/ja/section-04.svg` | `./assets/readme/ko/section-04.svg` |
| 05 开源鸣谢 | `./assets/readme/zh-CN/section-05.svg` | `./assets/readme/en/section-05.svg` | `./assets/readme/ja/section-05.svg` | `./assets/readme/ko/section-05.svg` |
| 06 贡献与反馈 | `./assets/readme/zh-CN/section-06.svg` | `./assets/readme/en/section-06.svg` | `./assets/readme/ja/section-06.svg` | `./assets/readme/ko/section-06.svg` |
| 第 3 章 · 安装流程 | `./assets/readme/zh-CN/install-path.svg` | `./assets/readme/en/install-path.svg` | `./assets/readme/ja/install-path.svg` | `./assets/readme/ko/install-path.svg` |
| 第 4 章 · 双 BLE 通道 | `./assets/readme/zh-CN/ble-channels.svg` | `./assets/readme/en/ble-channels.svg` | `./assets/readme/ja/ble-channels.svg` | `./assets/readme/ko/ble-channels.svg` |
| 第 4 章 · 场景与语音输入 | `./assets/readme/zh-CN/scene-voice-map.svg` | `./assets/readme/en/scene-voice-map.svg` | `./assets/readme/ja/scene-voice-map.svg` | `./assets/readme/ko/scene-voice-map.svg` |

| 共用文件 | 最终路径 | 用途 |
| --- | --- | --- |
| 硬件陈列图 | `./assets/readme/hardware-lineup.png` | 第 2 章，2400 × 920 的四机同尺度 Blender 正投影图。 |
| 品牌规范 | `./assets/readme/source/style-brief.md` | 材质、字阶、逐文件清单与嵌入示例。 |
| 样式板 | `./assets/readme/source/style-tile.svg` | 审定的色票、四语字体、场景覆盖标记与实体键帽样张。 |
| 硬件构图原稿 | `./assets/readme/source/hardware-lineup-layout.svg` | 1200 × 460 的可编辑底板、原图位置框、刻度、台座与铭牌。 |

## 六章图形语言

| 章节 | 识别图形 | 阅读线索 |
| --- | --- | --- |
| 01 | 两个输入端子与双通道小示波窗 | 按键走 HID，麦克风走 ATVV。 |
| 02 | 共用基线的四种机身轮廓 | 在硬件陈列图中比较外形、尺寸、键数和识别标记。 |
| 03 | 安装包分别接入 AX 与 BLE 权限端子 | 先配对、安装或构建，再授予辅助功能与蓝牙权限。使用遥控器语音时加装可选的 BlackHole 2ch 驱动。 |
| 04 | 带蓝色焦点环的悬浮方向盘与两路信号 | 顺着独立通道读到按键映射和音频输出，再配合场景图查看前台应用、语音工具及浮层。 |
| 05 | 上游项目与许可证节点 | AgentController 与 BlackHole 2ch 采用 GPL-3.0，MiRemote 采用 MIT。 |
| 06 | Pull Request 分支与 Issue 准星 | 提交改动或报告遇到的问题。 |

`scene-voice-map.svg` 将 7 个 AI Agent 和 4 款音乐播放器列在上层。蓝色 Auto-Follow 表明场景随前台应用切换，直径 6 单位的琥珀点标记场景覆盖。下层的 4 种语音工具独立于场景。三个键帽是本机配置中可能读取到的快捷键示例，R 表示右侧修饰键。系统菜单的 3.0 秒长按用于危险操作。

## 硬件陈列图的复排

四个机身共用 1.70 个 SVG 单位／毫米、纵坐标 321 的落脚线。沿各自机身每 5 mm 刻一格，每 10 mm 加长。左起的第一条标尺还标出 0 与 100 mm。图中宽度随原图等比缩放，包含机壳边缘与侧键的实际轮廓。

| 型号 | 仓库内的透明正投影原图 | 长 × 宽（mm） | 键数 | 识别标记 | 槽位中心 x |
| --- | --- | --- | --- | --- | --- |
| RC003-MS | `Resources/RemoteArtwork/rc003-xiaomi-2-pro/dark@3x.png` | 138.0 × 35.0 | 13 | `0x2717:0x32B8` | 188 |
| RC001-MS | `Resources/RemoteArtwork/rc001-xiaomi-2/dark@3x.png` | 146.5 × 37.0 | 13 | `0x2717:0x32B9` | 464 |
| G9N9N | `Resources/RemoteArtwork/g9n9n-chromecast/dark@3x.png` | 122.0 × 38.0 | 15 | `0x18D1:0x9450` | 740 |
| GY3LE | `Resources/RemoteArtwork/gy3le-google-streamer/dark@3x.png` | 137.0 × 38.0 | 15 | `BLE DIS · GY3LE` | 1016 |

布局 SVG 的四个 `placement-*` 组保留原图相对路径、物理尺寸、比例和落脚线。组内的 `frame-*` 矩形是透明的预留区域。将底板按 2 倍渲染，读取原图 alpha 通道的非零边界并等比缩放，再按各组的中心线和落脚线合成。铭牌中的 VID/PID 顺序为厂商、产品，GY3LE 使用 BLE 设备信息服务的型号字段。

## README 嵌入

图按容器宽度显示。首屏下面的语言切换、安装命令、许可证链接和反馈入口使用 Markdown。第 2 章通过图片说明注明 Blender 正投影来源。

```html
<img src="./assets/readme/zh-CN/hero.svg" width="100%" alt="AgentController 把蓝牙电视遥控器变成 Mac 上的单手控制器，并把遥控器麦克风接入语音输入。">
<img src="./assets/readme/hardware-lineup.png" width="100%" alt="四款自动识别的遥控器按实际尺寸比例排列，从左至右为 RC003-MS、RC001-MS、G9N9N 和 GY3LE。Blender 正投影渲染。">
```

共用硬件图的其他语言 alt 如下。

| 语言 | 建议 alt |
| --- | --- |
| en | Four auto-detected remotes at a common physical scale. From left to right, RC003-MS, RC001-MS, G9N9N and GY3LE. Orthographic Blender renders. |
| ja | 自動認識に対応する4機種を同じ縮尺で並べた Blender の正投影図。左から RC003-MS、RC001-MS、G9N9N、GY3LE。 |
| ko | 자동 인식되는 리모컨 4종을 같은 축척으로 나란히 배치한 Blender 정투영 이미지. 왼쪽부터 RC003-MS, RC001-MS, G9N9N, GY3LE. |

窄屏下，第 4 章可在正文中保留下列两条说明。

- **按键**　BLE HID（0x07 + 0x0C）→ hidutil 重映射 → CGEventTap / 安全输入 → MappingEngine → 前台应用的操作。
- **语音**　ATVV GATT（AB5E000x）→ 16 kHz IMA ADPCM → AudioBridge → BlackHole 2ch v0.7.1 → 语音输入。AudioBridge 绑定 `BlackHole2ch_UID`，设备不可用时停止转发。
