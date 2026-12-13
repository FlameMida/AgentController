---
spec_dev:
  version: 1
  feature: community
  status: active
  covers:
    - ".github/ISSUE_TEMPLATE/**"
    - ".github/PULL_REQUEST_TEMPLATE.md"
    - ".github/workflows/pr-review.yml"
    - ".github/workflows/issue-triage.yml"
    - ".github/triage/**"
    - ".github/review/**"
---
# 社区反馈与 PR 审查

## 目标与成功标准

为公开仓库配置 Issue 表单和免费模型驱动的自动 PR 审查。帮助贡献者提供复现信息，帮助维护者定位具体的代码问题。模型仅提供参考意见。

## 非目标

不自动批准、合并、改代码或阻断合并，不发布安全漏洞信息，不调用按量计费的推理服务，不把密钥或贡献者代码发送至外部推理服务。

## 关键决策

- 参考 Vite 的复现步骤、Homebrew 的环境诊断、PyTorch 的受信流程隔离。报告按场景分流，隐私数据先脱敏。
- 使用现有 CI 的 PR 请求触发可信默认分支工作流；草稿转为待审时同样触发。模型在公开仓库的标准 Ubuntu 运行器中执行，读取 API 返回的变更文本。审查和写入分两个任务。手动运行使用固定的无害测试样例，不写 PR。
- 模型及推理程序固定版本并核验 SHA-256，模型文本限制长度、行号和格式。大变更说明覆盖范围，失败明确提示，不能冒充通过。

## 行为规范

### Requirement: Issue 分流
创建 Issue 时 SHALL 展示可复现故障、功能建议、机型适配、官网反馈和使用帮助表单，安全问题通过私密渠道提交。
#### Scenario: 区分设备与网站
- **GIVEN** 在公开仓库选择问题类型
- **WHEN** 反馈设备问题或官网问题
- **THEN** 前者包含设备和系统信息，后者包含浏览器、网址和操作路径，均提示先移除敏感信息

### Requirement: 新建 Issue 自动打标签和分配
系统 SHALL 给新建的 Issue 补齐分类标签，并在没有负责人时分配给仓库维护者 FlameMida。
#### Scenario: 使用表单或从 API 新建
- **GIVEN** 用户通过五类表单、命令行或 API 创建 Issue
- **WHEN** Issue 打开，工作流按表单、标题前缀和已有分类识别类型
- **THEN** 五种分类沿用 bug、enhancement、documentation、question 标签，机型、官网及已知故障模块补充区域标签。无分类依据时添加 needs-triage。分配目标固定，报告内容不能指定其他用户
#### Scenario: 人工处理后运行或重试
- **GIVEN** 已有人工标签或者负责人
- **WHEN** 工作流读取最新状态
- **THEN** 仅追加缺少的标签，保留已有负责人，不重复写入。关闭的 Issue 和 PR 跳过，手动运行只核验配置

### Requirement: PR 审查
待审 PR 有新版本时 SHALL 在 GitHub 的受信任务中处理可审查的文本差异并将建议关联到对应提交。
#### Scenario: 新提交与重复事件
- **GIVEN** PR 处于打开且非草稿状态
- **WHEN** 触发审查或重复运行
- **THEN** 当前版本有一份注明范围的结果，以提交和实际审查内容的摘要确认版本。过期提交和已审版本跳过，目标分支前进但补丁相同时仍可评论。只有评论权限的发布步骤可以写反馈
#### Scenario: 安全与可复查性
- **GIVEN** 无法审查的文件或模型返回无效位置
- **WHEN** 提取变更并解析结果
- **THEN** 可验证建议限于真实改动行，评论显示保留源路径、比较运算符和数组下标，跳过或失败情况明确可见。审查任务不执行 PR 代码，不下载上游工作流产物
