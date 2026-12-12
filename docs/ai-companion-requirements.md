# AI 陪伴

现有 AI 对弹由音乐生成和实时陪伴决策两个独立能力组成。
其新增研发暂缓至 [R3](roadmap.md)，不阻塞演奏与教学。
以下记录当前运行契约和恢复研究所需的证据，不把实验结果当作已交付的专业能力。

## 产品方向

| 关系 | 需要的能力 |
| --- | --- |
| 陪你弹 | 监听、加入、让位、控制演奏重叠和密度。 |
| 和你对话 | 判断乐句结束并回应，用户重新进入时及时让位。 |
| 跟着你变 | 跟随速度、力度、节拍和乐谱位置。 |
| 替你补全 | 按手别、声部、小节和约束补全音乐。 |

练习指导与确定性曲谱示范分别属于 R2 与 R1，不依赖音乐生成后端。
上述陪伴关系复用实际演奏与控制链，不为每种关系复制运行时。

## 运行契约

```text
用户演奏观察 → 实时演奏状态 → CompanionDecisionBackend → CompanionAction
→ DuetPhrasePolicy → 所选生成后端 → DuetAIPlaybackQueue
```

音乐生成与陪伴决策由用户分别选择；失败、busy 或超时显式结束本次请求，不自动切换后端。
未保存选择时使用各自默认值，未知或已废弃的历史保存值按无效选择处理，不自动迁移为其他后端。
`DuetPhrasePolicy` 控制生成窗口、请求节奏、token 数及播放调度，模型不拥有这些状态。
决策 identity 绑定 activation、phrase generation、playback phase、post-start note-on 和 backend selection；
迟到决策不能修改已失效的演奏状态。

播放队列是 `idle / preparing / playing` 的唯一 owner。
只有实际 `service.play()` 成功才进入 playing；preparing 可表示处理中，但不算 Companion 的真实播放。
每次开始播放重置 re-entry，只有其后的用户 note-on 能再次置位。
系统播放和 note-off 不构成用户重新进入。

AI 使用独立的 MIDI 通道（从 0 计为 1），本地序列、外部输出和复位保持一致。
三角琴只按实际播放序列及其时钟显示 AI 按键和踏板，不预演待播乐句。
两人同按一键，最后一方松手才抬键；让位只释放 AI 持有的键。显示合并结果不参与用户输入、评分或录制。

| 决策 | 行为 |
| --- | --- |
| listen | 清除未开始的未来窗口，不打断当前声音。 |
| support / sparse / respond | 保留当前声音，可继续生成。 |
| yield | 停止当前播放并清除未来窗口；只在真实 playing 且本轮开始后有新的用户 note-on 时有效。 |

新用户输入使旧 generation、pending window 与未开始的 preparation 失效，
但不得直接停止已经开始的声音；是否立即让位由上述决策决定。
AI 演奏不进入用户 observation、评分或谱面真值。

## 后端

生成和决策的本地配置、启动和自检见[后端说明](../python_backend/README.md)。

网络服务通过 Bonjour `_lpduet._tcp` 发现；两类服务按专用身份区分，只在用户选中相应网络后端时使用。

- 音乐生成：已有本地规则、CoreML 及 Aria 网络实现；网络只采用 Bonjour + HTTP `POST /generate`，
  protocol version 3，请求包含 note、真实 CC64 与 `max_tokens`。
  discovery 与完整 HTTP response 共用 350ms deadline；
  服务 single-flight，忙时拒绝请求而不是排队。未知字段、非法 MIDI 与旧协议显式失败；
  输出 CC7/CC11 只来自显式 `DefaultCCPolicy`，不伪造输入 CC64。旧 WebSocket 分块协议已被替代。
- 陪伴决策：`RuleBasedCompanionDecisionBackend` 为默认基线；
  Qwen 是实验型网络实现，使用 Windows + NVIDIA CUDA 上的
  `Qwen3.5-0.8B-NF4-4bit` 本地 checkpoint，不提供 BF16、CPU 或规则 fallback。
  Bonjour discovery 匹配专用 path、protocol version 2、engine 与精确模型 identity。
  `POST /v1/companion-decision` 只使用产品 100ms decision deadline 剩余时间；
  未解析 endpoint 时不轮询，服务 single-flight，重叠请求返回 503 busy。

Qwen 不生成文本，也不直接做五分类。
它从按住音符数、踏板、IOI、近期密度、距末次 note-on 的时间、
真实播放状态与 post-start note-on 等 compact state 判断四个语义：

- continuing：用户仍在延续乐句。
- finished：乐句明确结束。
- space：当前有轻量陪奏空间。
- reasserted：用户在 AI 播放中重新取得主导。

每个语义交换 A/B 对应的真假位置各判断一次，再平均 true probability，
按 `semantic-v1` mapping 得到最终动作。
语义、阈值、消偏及 mapping 由 Python Qwen 服务唯一维护；
Swift、benchmark 与 E2E 消费该服务结果，不复制规则。
RuleBased 或生成 policy 专用字段及逐音 recent_notes 不发给 Qwen。

## 研究证据与未决问题

历史记录截至 2026-09-30，仅证明当时的版本、数据与环境。

| 验证 | 结果与限制 |
| --- | --- |
| 控制链与模型接口 | P0 identity/generation 收敛；Swift 定向回归 13/13（hard-deadline 用例 0.115s），Python Qwen server + semantic benchmark 17/17，Qwen/Stage A/service-E2E 定向回归 26/26；Swift/Python state-projection golden parity 通过。 |
| Qwen Stage A | 固定 120 cases 完成，但 settled_end.finished 低于 0.55，未触发 respond；延迟不作为模型 Gate。 |
| 服务级 Qwen → Aria → MIDI | Windows RTX 4060 上固定 60 cases 双跑，动作一致且与 Stage A 0 mismatch，每轮 11/11 生成成功，MIDI 重解析及 note-on/off 配平通过；不证明 AVP 真机实时性。 |
| Aria true-streaming | No-Go。11 个 generating cases 中 incremental decoder 与最终 tokenizer 11/11 一致，首个完整 event 中位 75.9ms；仅 8/11 在完成前出现安全 `<T>` segment commit boundary，安全 commit 中位 820.9ms，350ms 内 2/11、含 note 1/11。保留 full-response HTTP。 |

Stage A corpus 由 `python_backend/tests/fixtures/companion_stage_a_manifest.json` 固定；
benchmark 使用 `companion_semantic_benchmark.py`，服务 E2E 使用 `companion_service_e2e.py`。
MAESTRO / POP909 × 6 states × 每状态 10 个不同文件；projection 为 4s history、2.4s IOI、1.2s density，
保持原始 CC64 和 held-note 顺序，阈值 0.55。
各 source 分别检查可观测语义，不拿两个 corpus 的 median 互作真值。
数据集没有人工 turn-taking 标签，不能把语义边界检查包装成准确率。

恢复 R3 时先重新验证基线，再处理 Qwen 的 settled_end / respond 语义缺口；不为通过实验临时调整样本或阈值。
固定协议仍无法达到目标时才评估任务微调（LoRA）或专用分类模型；全双工音乐模型不属于当前阶段。
只有 sampler/tokenizer 能保证可提前提交的 onset/order 且音乐质量达标，
才重新评估流式生成；不要通过再次修改网络分块绕过已知根因。
局域网端到端、真实 playback timing 与音乐协作效果仍须在 Vision Pro 验证。
软件测试及真机证据边界见[测试](testing.md)。

研究参考：[ACCompanion](https://github.com/CPJKU/accompanion)、
[Somax2](https://github.com/DYCI2/Somax2)、[Aria](https://github.com/EleutherAI/aria)、
[Anticipatory Music Transformer](https://github.com/jthickstun/anticipation)、
[Qwen3.5-0.8B](https://huggingface.co/Qwen/Qwen3.5-0.8B)。
