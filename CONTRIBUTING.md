# 参与贡献

欢迎给 AgentController 提 Issue 和 PR。项目零第三方依赖，上手门槛低。

参与前请阅读 [行为准则](CODE_OF_CONDUCT.md)。发现安全问题请走
[SECURITY.md](SECURITY.md) 的私密通报渠道，不要开公开 Issue。

## 构建环境

只需要 macOS 14+ 和 **Command Line Tools**（`xcode-select --install`），不用装完整
Xcode。CLT 自带的 Swift 6 就能编译。

```bash
./build.sh                        # swiftc 直编到 .build/AgentController
.build/AgentController --self-test   # 跑内置自检（应全绿）
.build/AgentController --ui-preview  # 只看 GUI，不启动蓝牙/HID
.build/AgentController --doctor      # 环境体检
```

> 用 `./build.sh` 而不是 `swift build`：CLT 不带 XCTest/Swift Testing，测试是编进
> 二进制、用 `--self-test` 跑的；`build.sh` 还会用 `-sectcreate` 把 Info.plist
> 嵌进二进制（CLI 用 CoreBluetooth 必需）。

改动运行时行为后，请确保 `--self-test` 仍然全绿。

## 代码风格

跟着现有代码走：四空格缩进、类型和协议用大驼峰、其余小驼峰；模块边界通过
`App/Contracts.swift` 里的契约类型交互。注释只写「为什么」，不写「做了什么」。

## 提交 PR

1. 从 `main` 切分支，一个 PR 只做一件事。
2. 本地或 CI `./build.sh && .build/AgentController --self-test` 通过。
3. 若改了打包/签名，跑 `bash -n scripts/*.sh` 确认脚本语法无误。
4. 描述里写清动机和实机或 CI 验证方式。

## 反馈和自动审查

[新建 Issue](https://github.com/FlameMida/AgentController/issues/new/choose) 时按实际情况选择应用故障、机型适配、功能建议、官网与文档或使用求助。日志只截取与问题有关的部分，移除个人信息、账号、令牌和音频。安全问题请使用[私密报告](https://github.com/FlameMida/AgentController/security/advisories/new)。

新建 Issue 会按表单类型自动打标签，默认由 `@FlameMida` 负责。应用故障按所选功能补充蓝牙、按键映射、语音、界面或安装标签。机型适配和官网反馈分别带有 `area:hardware` 和 `area:website`。通过命令行或 API 新建时，可以使用 `[Bug]`、`[Remote]`、`[Feature]`、`[Web]` 或 `[Help]` 标题前缀。无法识别类型时使用 `needs-triage`。已有标签和负责人会保留。

当 GitHub 为待审 PR 请求 CI 时，[自动审查](.github/workflows/pr-review.yml) 会读取本次补丁，在标准 Ubuntu 运行器上用 [Qwen2.5-Coder 7B Instruct](https://huggingface.co/Qwen/Qwen2.5-Coder-7B-Instruct-GGUF) 生成建议。模型由 [llama.cpp](https://github.com/ggml-org/llama.cpp) 在本机运行，使用固定版本并核对 SHA-256。贡献者不用提供推理密钥。自动审查不批准、不合并 PR，不改变原有 CI 的要求。

- 模型只读补丁文本。审查工作流使用默认分支的脚本，不运行贡献者的代码或复用 PR 工作流产物。模型所在的任务没有评论写权限。
- 每次审查最多读取前 100 个文件中的 6,500 字节文本，针对新增行给出最多三条定位建议。二进制、超长行、部分凭据文件和缺失的补丁会被跳过。大改动请尽量拆分并人工检查未覆盖部分。
- 若有新提交或 PR 已关闭，旧版本不会继续发布。若推理失败，请查看工作流状态。维护者可以在 Actions 中手动运行固定的 Swift 样例检查推理，不会向实际 PR 留言。

表单结构参考 [Vite 的复现说明](https://github.com/vitejs/vite/blob/main/.github/ISSUE_TEMPLATE/bug_report.yml) 和 [Homebrew 的环境诊断](https://github.com/Homebrew/brew/blob/main/.github/ISSUE_TEMPLATE/bug.yml)。权限拆分参考 [PyTorch 的分阶段审查](https://github.com/pytorch/pytorch/blob/main/.github/workflows/hardened-pr-review-run.yml)。
