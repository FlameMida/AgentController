# AgentController

[项目官网](https://flamemida.github.io/AgentController/) · [English website](https://flamemida.github.io/AgentController/en/) · [反馈问题](https://github.com/FlameMida/AgentController/issues/new/choose)

蓝牙遥控器驱动的 macOS AI Agent 控制台（v1.0.0）。原生 Swift 6 / SwiftUI / AppKit / SceneKit，零第三方依赖。

> 注：本文件为 V1 工程重写前的过渡说明；待 V1 全部子项目实机界面完工并采集真机截图后，将按最终 V1 视觉素材重写完整版 README。

## 设计与架构文档

- 设计系统规范：[DESIGN.md](DESIGN.md)
- 技术架构说明：[Architecture.md](Architecture.md)
- 演进路线图：[.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md](.spec-dev/roadmaps/2026-12-07-01-miremote-v2-overhaul.md)

## 构建与自检

```bash
./build.sh
.build/AgentController --self-test
```

## 开源许可

[GNU General Public License v3.0 (GPL-3.0)](LICENSE)

上游与第三方开源声明见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
