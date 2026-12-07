# 安全政策

## 支持的版本

AgentController 目前仅对**最新发布版本（v1.x）**与 `main` 分支提供安全修复。

## 如何报告漏洞

请勿在公开 Issue 中披露未修复的安全问题。请通过以下渠道私下联系：

1. 打开 [Security Advisories](https://github.com/FlameMida/AgentController/security/advisories/new) 创建私密安全报告。
2. 说明复现步骤、macOS 版本与影响范围。

## 安全边界说明

- AgentController 需要蓝牙、输入监控与辅助功能权限以接管遥控器按键和语音通道。
- Secure Input（密码框等安全输入）期间 `CGEventTap` 不可见按键，AgentController 切换至安全输入映射形态，确保中转键不会泄漏进密码输入框。
- 所有脚本、打包与自检均无第三方闭源依赖。
