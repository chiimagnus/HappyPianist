# 存储与隐私

每个 App host 只读写自己的 sandbox。曲谱、练习进度、演奏录音和诊断是不同用途的数据，
不能因为都使用 JSON 或文件存储就合并它们的生命周期与权限。

## 数据归属

| 数据 | 位置 | 保留内容 |
| --- | --- | --- |
| 曲库 | `Documents/SongLibrary/` | 导入的 MusicXML/MXL 副本、相对文件名、fingerprint、索引及导入事务。 |
| 练习进度 | `Documents/PracticeProgress/` | 曲目及曲谱版本、当前轮配置、恢复位置、小节聚合事实、曲谱元数据、会话记录。 |
| 演奏录音（Take） | `Documents/TakeLibrary/` | 可重放的演奏事件与 observation、capability、时钟和校准元数据。 |
| 诊断 | `Documents/Diagnostics/` | 明确允许导出的低频结构化事件，默认七个日历日。 |
| 空间校准 | `Documents/piano-worldanchor-calibration.json` | 校准与 anchor 身份。 |
| 设置 | 现有 settings provider／UserDefaults | 练习默认值、声音路由、音量、显示及所选后端等偏好。 |

具体 schema、版本、默认值和文件名以各 store、model 与 provider 为准。
新增设置复用已有设置所有者和集中 key/default 定义；已由 `@AppStorage` 持有的显示偏好不另建一套存储。

## 导入、保存与恢复

- 导入在外部文件授权范围内完成校验、同卷暂存、冲突确认和 index 提交；未完成事务保留必要恢复证据，
  不把未提交文件当作成功导入。只保存 sandbox 副本，不持久化外部 URL、security-scoped bookmark 或绝对路径。
  内置曲目不可作为用户文件删除。曲库不再导入或播放独立音频；旧索引中的可选音频文件名和已保存的文件保留，不再创建或读取音频目录。
- 使用现有 store 的串行所有权和原子替换；不能把损坏或版本未知的非空存档解释为空库并覆盖。
  区分首次创建、暂时不可读与确认损坏；按各 store 的校验、隔离和恢复契约处理。
  用户明确确认重置损坏进度时，先备份原文件再安装新文档；不为便于迁移抹掉仍可恢复的数据。
- progress、metadata 和 session facts 各自更新磁盘最新文档的对应 concern，避免整份覆盖；
  checkpoint 使用 song identity、round generation 与 progress generation 阻止迟到回写。
- 会话退出前 flush 并 finalize；失败保留待保存增量，支持重试或用户明确放弃。
  reset 仅影响对应用户 Documents 数据，不触及 bundle 资源与测试夹具。
- Take 停止时关闭未结束音符再原子写入；回放或用户导出 MIDI 时生成投影。
  导出目的 URL 不回写 store。

## 隐私与诊断

曲库保存用户明确导入的谱面；Take 保存用户录制的可重放 MIDI 或触键事件及必要的结构化观察。
这些业务数据不等于允许将原始内容写入进度、日志或诊断归档。

- 练习进度不保存 cue、summary、恢复地图、键面／手部渲染、alignment、逐音 assessment、
  target profile 或 coaching 运行期证据（包括 `MusicalIssue`、指导决策与复测关联）。
  已批准的小节级问题摘要与会话事实可持久化，不等于保存完整运行期对象。
- 原始摄像头、手部追踪帧及未授权原始音频不采集到持久存储。
  设备序列号、route 显示名、外部路径、凭据及 AI prompt/正文不得写入可导出数据。
- 业务诊断统一通过 `DiagnosticsReporting`，系统日志与文件日志由该入口管理；
  文件只接收显式 exportable 的低频事件，禁止原谱、原始 MIDI／音频／手部数据和绝对路径。
- 曲库「诊断」菜单提供日志概况、导出和确认清除；导出通过系统文件选择器保存 ZIP，清除仅影响诊断日志。
- 诊断导出与 AI 网络请求必须按对应契约最小化字段；授权和网络边界见[配置](configuration.md)
  与[AI 陪伴](ai-companion-requirements.md)。

验证恢复、失败和隐私边界见[测试](testing.md)。
