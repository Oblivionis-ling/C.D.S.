# C.D.S. — Codex DeepSeek Switch

当前版本：1.0.1

**C.D.S.** = **C**odex **D**eep**S**witch（仓库名缩写，全称 Codex DeepSeek Switch）。

> 给 OpenAI Codex 装一个「备用油箱」：ChatGPT Plus 额度用完时一键切到 DeepSeek 继续干活，额度恢复后一键切回 GPT。
>
> A one-click provider switcher for OpenAI Codex — fall back to DeepSeek when your ChatGPT Plus quota runs out, and switch back when it recovers.

## 为什么会有这个项目

我订阅了 ChatGPT Plus，但每月的额度总是不够用：任务做到一半就撞上配额上限，只能干等额度恢复，很影响节奏。DeepSeek 的 API 便宜、质量也不错，官方也提供了把 DeepSeek 接入 Codex 的一键脚本。但官方脚本用起来有几个别扭的地方：

1. **每次都要联网**：`irm ... | iex` 每次运行都要重新下载并执行远程脚本；
2. **恢复会丢改动**：菜单里的「恢复默认配置」恢复到的是安装那一刻的备份，之后新增的项目信任、插件开关、桌面设置会被一起还原；
3. **来回切换要重复输入 API Key**：恢复原配置后 Key 不在了，下次切回去还得再输一遍。

所以我写了这个本地一键切换工具：

- 双击就切，**不需要联网**，脚本完全在本地；
- 每次切换**自动备份**，写坏了自动回滚；
- 两种模式的配置**各自保留**，不再互相覆盖丢改动；
- API Key **按设备保存**，首次手动输入，之后免输入；
- 整个文件夹**拷到任何 Windows 设备即拷即用**，不绑死某一台机器。

## 特性

- 🖱️ 一键切换：DeepSeek ⇄ ChatGPT Plus (GPT)
- 🛟 自动备份 + 写入校验失败自动回滚
- 🔑 API Key 按设备本地保存，仓库内不含任何密钥
- 📦 多设备即拷即用（路径占位符自动适配 + 内置 models.json）
- 📴 断网可用，不依赖远程脚本
- 🧩 保留各模式下的插件、项目信任、桌面设置

## 快速开始

### 首次使用

1. 把整个文件夹拷贝到你的 Windows 电脑（任意位置）；
2. 打开 Codex 并登录你的 ChatGPT Plus 账号；
3. 双击 `启用DeepSeek.bat`，按提示输入 DeepSeek API Key（在 [DeepSeek Platform](https://platform.deepseek.com/) 创建，以 `sk-` 开头）；
4. **完全退出并重新打开 Codex**，切换即生效。

### 日常切换

| 场景 | 双击运行 |
| --- | --- |
| 额度用完，切到 DeepSeek | `启用DeepSeek.bat` |
| 额度恢复，切回 GPT | `切回GPT.bat` |
| 来回自动切（当前是什么就切到什么的反面） | `一键切换.bat` |
| 只看当前是哪个模式 | `查看状态.bat` |

也可以直接在 PowerShell 里执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\toggle_codex_provider.ps1 -Action toggle
```

> 切换后请完全退出并重新打开 Codex 客户端（或新开 CLI 终端）才会生效。

## 它是怎么工作的

Codex 的模型提供方由 `%USERPROFILE%\.codex\config.toml` 控制。这个工具维护两份「占位符化」的配置模板：

- `config.gptplus.toml` — GPT 模式（`chatgpt-http` provider）
- `config.deepseek.toml` — DeepSeek 模式（Responses API）

每次切换时脚本会：

1. 把当前 `config.toml` 备份到 `~/.codex/backup-toggle/`（带时间戳）；
2. 用目标模板覆盖 `config.toml`，并把 `__USERPROFILE__` 占位符替换成当前设备的用户目录；
3. 校验写入结果，失败则自动恢复备份；
4. 把刚离开的模式下的配置同步回模板（路径还原为占位符），保留你在该模式下做的改动。

API Key 不写进模板：首次切换时手动输入，保存在 `~/.codex/deepseek_api_key.txt`，之后切回 DeepSeek 自动读取。

## 多设备使用

- 模板里没有任何具体设备的路径，用户目录统一用 `__USERPROFILE__` 占位符，脚本写入时自动替换成当前设备路径；
- 新设备缺 `models.json` 时会自动从文件夹复制过去；
- 每台设备的 API Key 各自保存，首次切 DeepSeek 时输入一次即可；
- ChatGPT 登录（`auth.json`）不随文件夹走，每台设备登录自己的账号即可。

## 与官方脚本的对比

| | 官方 DeepSeek 脚本 | 本项目 |
| --- | --- | --- |
| 联网要求 | 每次 `irm \| iex` 拉取远程脚本 | 本地运行，断网可用 |
| 恢复配置 | 恢复到安装时的备份，丢失后续改动 | 两种模式各自独立模板，保留改动 |
| API Key | 恢复后需重新输入 | 按设备保存，免重复输入 |
| 备份/回滚 | 有备份，无自动回滚 | 时间戳备份 + 校验失败自动回滚 |
| 多设备 | 每台设备都要重跑安装 | 文件夹拷过去即用 |

## FAQ

- **切换后看不到历史会话？** 请先确认 GPT 配置使用 `chatgpt-http` provider；旧版 `chatgpt_http` 会在下一次切换时自动规范化。DeepSeek 会话仍按独立 provider 分组。
- **想用 `deepseek-v4-pro`？** 编辑 `config.deepseek.toml` 的 `model` 行，再执行一次切换。
- **API Key 失效了？** 删除 `~/.codex/deepseek_api_key.txt`，再切一次会提示重新输入。
- **新设备上第一次点「一键切换」报错？** 新设备还没有配置文件，脚本无法判断方向，请先用「启用DeepSeek.bat」或「切回GPT.bat」指定方向。

## 安全说明

- 仓库内**不含任何 API Key**；Key 只存在于各设备本地的 `~/.codex/deepseek_api_key.txt`（明文保存，与官方脚本方式一致，请勿外传该文件）。
- 脚本不会读取或修改 `auth.json`（ChatGPT 登录信息）。

## License

MIT
