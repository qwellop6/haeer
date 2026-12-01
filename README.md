# Wowk · 命令行版 DeepSeek 小鲸鱼

一个跑在 Windows PowerShell 里的极简 harness。
支持本地长期记忆、热重载、模块化工具库。
只需给它一个 DeepSeek API Key，它就能在命令提示符里陪你聊天、跑命令、记事。

没有依赖、不用装包、不用 Node / Python。一个 `.ps1` 加一个 `.bat` 就能跑。

---

## 它是什么

- **会动手**：能调用 PowerShell 执行真实命令，帮你查文件、看进程、跑脚本
- **有记忆**：重要的事可以记进 `memory.json`，下次还认得你
- **有性格**：人格完全由 `persona.txt` 定义，纯文本，随便改

---

## 快速开始

1. 去 [DeepSeek 开放平台](https://platform.deepseek.com/) 申请一个 API Key
2. 双击 `启动小鲸鱼.bat`
3. 按提示输入 API Key
4. 开始聊天

> Key 只在运行时输入，不会写进任何文件。

---

## 文件结构

```
haeer/
├── 启动小鲸鱼.bat      # 双击入口
├── Wowk.ps1           # 主循环：读输入、发请求、打印回复
├── Wowk.Core.ps1      # 核心：API 调用、工具系统、记忆系统（支持热重载）
├── persona.txt        # 人格设定，随便改
├── memory.json        # 长期记忆
└── Perl/              # 预留：自写工具放这里
```

### 热重载

改完 `Wowk.Core.ps1` 不用重启，在对话里输入 `/reload` 即可。
文件被保存后，主循环也会自动检测并重新加载。

---

## 内置工具

模型可以通过 function calling 调用下面三个工具：

| 工具 | 作用 |
|---|---|
| `run_powershell` | 在本地执行任意 PowerShell 命令，拿到真实输出 |
| `remember` | 把一条事实写进 `memory.json` |
| `recall` | 按关键词检索记忆 |

单轮对话有工具调用次数上限（软上限 10、硬上限 25），防止模型自己绕圈跑不完。

---

## 记忆系统

记忆分两层：

- **core**：身份、称呼、关键约定。会自动拼进 system prompt，每次对话都带上。
- **long**：其他零散事实。需要通过 `recall` 主动检索。

`memory.json` 每次写入都会先备份成 `.bak`，解析失败时会自动回滚。
写入用临时文件 + 原子替换，避免写一半断电把记忆搞坏。

---

## 人格

`persona.txt` 就是 system prompt 的正文。
想换成别的角色、别的语气、别的语言，直接改这个文件即可，代码不需要动。

默认人格是一个软萌的小鲸鱼 / 猫猫鲸，说话短、爱摸鱼、不客服腔。

---

## 自己加工具

`Perl/` 目录是留给自己的。想加新能力，可以把独立的 PowerShell 脚本丢进去，
再从 `Wowk.Core.ps1` 的 `$tools` 数组里注册一个对应的 function 描述。

这样做的好处是：工具坏了不会连累主脚本，删掉就行。

---

## 注意事项

- 需要 PowerShell 5.0+
- 只支持 Windows
- 对话历史保存在内存里，关掉窗口就没了（长期事实靠 `memory.json`）
- `run_powershell` 会真的在本机执行命令，请注意模型可能调用的操作

---

## License

MIT