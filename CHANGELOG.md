# 更新日志

本项目所有值得注意的变更都会记录在此文件。

格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [1.0.0] — V1

### 新增

- 品牌与包名全面切换为 **AgentController**（Bundle ID `com.agentcontroller.app`，固定签名证书 `AgentController Dev`，配置目录 `~/Library/Application Support/AgentController/config.json`，首次启动支持从旧 `MiRemote/config.json` 自动只读导入）。
- 预留多遥控器扩展按键枚举（`mute`、`playPause`、`inputSource`、`youtube`、`netflix`、`star`）。
- 引入 V1 设计系统规范 `DESIGN.md` 与技术架构文档 `Architecture.md`。
