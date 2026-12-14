# P5｜独立阶段审计

本报告给出 architecture-refactoring 的 P5 最终独立阶段验收结论。相对证据链接以本 Feature 目录为基准。

## Gate

**2026-12-14 交付后续审：核心两配置全绿，F-90/F-91 已核销；完整交付复验仍未结束。** 见末尾初审及续审证据。以下 Go 保留原签署时点的结论，不替代现行双端原生及历史迁移矩阵复验。

**Go。P5-T1、P5-T2、P5-T3 已按既定范围完成，实现→验证→独立审查闭环成立，无未解决的新增阻塞。** 运行验收、五文档接续、必要证据归档和本轮 owned 清理均已有实际原件及独立核验；原严格 Red、未知 outer、有限接受和未验边界按下文保留，不表示所有严格套件零失败。

签署时已直接读取 [Todo](todo.toml)：14／14任务均completed，T2绑定真实e01、T3绑定真实f7；[阶段工具原终态](research/p5-final-validation/p5-phase-complete-01.terminal.json)（SHA `b336c415…`）记录phase-complete p5及todo validate实际为0。生产源码重新逐文件核为source04，无差异。当前功能／接续提交HEAD为f7，index为空；工作树唯一差异是已核完成态Todo元数据，SHA `61d424bdb06f3c555a1534b33788b206603fbf1c416ba2450307fd059a812d16`。本Gate支持按既有授权正式落盘审计／验证结论并原子封存该完成态，不虚称这笔最后元数据已提交或当前工作树已clean。

本审对照 idea、P1–P5 plan、实际源码、原始回执与独立运行审查结果；核对了同输入失败归属、控制差分、产品身份和暂停 Feature 接续。未执行构建、测试、GUI、trace、生产修改或 Git 写入。除本稿与专门授权的有限 Golden 分类封件外，其余文件只读。详细执行过程、控制修正和证据入口由 [verification](research/p5-final-validation/verification-01.md) 及下列原件承接。

## 验收身份与历史适用性

- 受验生产源码为 source04：692 个键／691 个实际文件，manifest SHA `de6d3e506a0938bf3af4283370ebe0651bc32ffa01a86efabae46a0c42e94b44`；[应用身份](research/p5-final-validation/performance-repair-applied-04.json) SHA `f96b4e2f…`。
- 当前包与性能回执保留当时 `cd1788…`＋六个已审候选的真实身份。源码随后分两笔原子提交：Style 四路径 `ca85794ca9bea24e55ce39775b2c138795d73080`；source-reference 两路径 `cfbc104060c33064a7da53a0913f233665c2e8ff`。父链、4／2 成员、六 blob 与已验证 source04 精确一致，共 60 增／2 删。
- 稳定 `43cef489bcf1c5ab33fd3dcaef4b295cf3dc3b9d` 仅再含 Todo／testing 文档提交；Tools03、Host02、三个 build、native02 与 Roamer02 均绑定该 HEAD／clean 状态。没有将旧回执追溯改写为新提交。
- [P1](audit-p1.md) 至 [P4](audit-p4.md) 的冻结／模块／会话／音频验收仍按实际 owner 和输入适用。P2 独立能力、限额与取消合同，P3 唯一时钟／代次／关闭边界，P4 未变音频 owner 均有当前源码及本轮受影响验证承接；不以旧 source8905 结果冒称 source04 已验。

## P5 任务核销

| 任务 | 审计结论 | 核销与收尾 |
| --- | --- | --- |
| P5-T1 清理与验证入口 | 既有实现、退役边界及 Tools／Roamer 入口已验；真实 main exit 与 provenance exit 分列，旧控制失败未覆盖。 | 已完成最小归档及64目录／79临时文件／6空父目录的固定清理，留存产品、测量binary与源身份后验不变。 |
| P5-T2 全链路验收 | 下表全部运行范围及本次 fresh before 的恢复已闭合；保留原严格 Red、不可恢复 outer、成本残差和有限接受边界。 | 已以真实e01完成任务登记；原运行边界闭合，不追加产品试验。 |
| P5-T3 两条暂停 Feature 接续 | 五份正式文档已应用并逐文件等于已审候选；F-01 的正式 ownership 已修正，未推进暂停研究。 | 原子提交f7及真实任务核销均已完成；冻结现场原21项已实核，不新增运行。 |

## P5-T2 的实际证据

| 验收范围 | 实际结果与关键边界 | 主要原件 |
| --- | --- | --- |
| 当前完整 Debug 包 | MC 62／63、XML 216／500、HPC observed04 401／1248、PN 148／689，合 827 定义／2500 实例通过。PN durable 主进程为 0，outer 因会话丢失为 null／unavailable，不能写成 0。HPC 原观察点保留全部断言，本轮 0 issue／0 capture；历史03 Red不改。 | [MC04](research/p5-final-validation/package-musiccore-debug-04-summary.json)、[XML04](research/p5-final-validation/package-musicxml-debug-04-summary.json)、[HPC04](research/p5-final-validation/package-happypianistcore-debug-observed-04-summary.json)、[PN04](research/p5-final-validation/package-pianonotation-debug-04-summary.json) |
| 未受可达改动影响的三包复用 | PP／SP 346／633、MIDIFile 5／12、MIDIIO 23／23，复用 374／668；与上述共 1201／3168，并非新 HEAD 七包重跑。MIDIFile01 durable 0、outer unavailable 保留。MIDIIO 本轮原01确实执行两个虚拟 endpoint，无 skip；不套旧 21＋2 权限跳过。 | verification 所列三包01原 log／receipt／summary及可达性依据 |
| 完整 Notation Release observed04 | 原 202 定义／792 实例；201／788 Pass，tie／glissando × partwise／timewise 的四个 paper 严格断言失败。main／wrapper／outer 都为 1，11 个恢复门为真。四样本已按同 Release、同真实 XML、flags 与完整有序 raw 建立有限不新增／不恶化关系。 | [Release04](research/p5-final-validation/package-notation-release-observed-04-summary.json)、[原比较](research/p5-final-validation/strict-release-raster-comparison-04.json)、[唯一补件](research/p5-final-validation/strict-release-raster-comparison-04-supplement-01.json) |
| 两配置性能与完整等价 | 原十阶段自然 0／0、七门、owned PID 消失；八臂 complete projection 与 preparation、完整 plan／wire 等价均真。解析成本与 peak 残差见下节，不被 prepare 收益抵消。 | [Debug05](research/p5-final-validation/projection-comparison-05.json)、[Release02](research/p5-final-validation/projection-release-comparison-02.json) |
| Tools03／五曲 | 原六阶段实际 0／0；新 exporter＋contracts／recital-plan／stage-selection及五曲对照完成，15 JSON 对 Tools02 全 bytes exact。1951 逻辑／物理音符；对 Resources／P1 的 11 exact＋4 项仅原 plannerSourceSHA 差异保留。12 个未受可达改动影响的入口范围复用原证据；MIDI02 的 4059 事件／16702B完整SMF及其五个输入 plan SHA 复用，没有新跑 MIDI。 | [Tools03](research/p5-final-validation/tools-results-03.json)、[Tools02](research/p5-final-validation/tools-results-02.json) |
| Host02 原五段 | 默认 main／outer 2、原 Make Error65；451 定义＝443 Pass／1 Fail／7 skip，实际执行444定义／683实例。唯一 Standard Golden 与 P1 完整 actual／expected descriptor 相同。Corpus 1 方法／5 实例、baseline 1 方法、research BFT及原 replay 2／2均实际完成；恢复后21门真。警告、skip和采集失败保留。 | [默认终态](research/p5-final-validation/host-default-main-02-summary.json)、[baseline原log](research/p5-final-validation/host-notation-baseline-02.log)、[research原回执](research/p5-final-validation/host-research-replay-02.json)、[Host恢复](research/p5-final-validation/host-after-restored-02.json) |
| 三个新构建／产品 | Mac Debug、Mac Release、AVP Release 的 build main／outer 均0；App成员52／39／41。编译输入分别27／27／35，AVP的35＝34正式源＋1生成文件。三个原 product collector 均exit1，唯一false为sameNonBinaryContent；各自真实 lighting 补件exit0、未分类offset为空。两个Release的原 nm／全链接对象／依赖／distribution五资源门均成立。 | [三个构建及产品](research/p5-final-validation/final-build-results-02.json)（SHA `551f0127…`） |
| 两端 Release 默认 Satie 短链 | Mac实际播放／暂停后正常关窗，PID与本次CAF自然消失。AVP实际播放／暂停／正常返库，同PID仍存活时CAF自然消失且句柄关闭。各自新增CAF均77,041,664B；资源验收观察内signals空，未用强制清理冒充自然释放。 | [Mac关闭](research/p5-final-validation/native-02/mac-closed-resources-02.json)（`ab882978…`）、[AVP返库](research/p5-final-validation/native-02/avp-returned-resources-02.json)（`30a6f239…`） |
| 原 Roamer 单项 | `testScoreFollowsPlaybackAndCanBeClosedDuringPlayback` 1／1 Pass、59.381秒；主／外0，工作流160.304秒，三份exit原件均0。三suite／两session不累算用例。14件归档与原件一致；实际App54／Runner8，xctestruns=[]，errors=[]。这是其原Debug工作流，不是Release UI自动化。 | [Roamer02](research/p5-final-validation/roamer-notation-02.json)（`deb68337…`）、[原provenance](research/p5-final-validation/roamer-notation-evidence-02/build-provenance.json)、[原run.log](research/p5-final-validation/roamer-notation-evidence-02/run.log) |
| 本次 native fresh before→恢复 | 新before16门真；最终after实际0／24门。独立实物复核live＋backup AVP122、保护Mac55、用户14、tmp7＋0＋0及21备份全部相同；三个Mac根／两偏好保持缺席，source04／43cef clean，无目标PID，Booted同。按新实际容器相对路径核验，无未知内容回写，userFilesWritten=[]。 | [新before](research/p5-final-validation/native-02/before-02.json)（`27741f28…`）、[最终after](research/p5-final-validation/native-02/after-restored-02.json)（`cb9830d3…`） |

### 性能结论的准确范围

| 当前相对P1 | parse | 完整projection | peak-through 首projection |
| --- | ---: | ---: | ---: |
| Debug 1k | +13.81% | +5.86% | −5.67% |
| Debug 10k | +10.45% | +0.19% | −22.43% |
| Release 1k | +13.84% | −18.24% | +1.85% |
| Release 10k | +11.88% | −22.60% | −15.23% |

表内百分数四舍五入到两位，精确值保留在上述两份comparison JSON。依原 P2 能力、限额、取消、复杂度及输出合同，可接受本轮有界成本；没有新增百分比阈值或发现合同违约。当前projection计时包含written＋association，后续prepare／等价核对不用于抵消parse。Release1k峰值增加540,672B，为含前置读取至首projection的进程ru_maxrss，不是增量分配或帧内存。八臂是本轮固定输入单次对照；两个规模点不证明复杂度阶数、上限或所有场景不退化。原数值不改写。

### 原非零结果和差异的有限接受

1. **Release严格paper。** 原comparison04的三匹配／一未分类历史不覆盖。唯一一次原P1同Release补证仍exit1；glissando timewise当前6个offset及有序lhs／rhs是该P1的288项严格子集，0新增／冲突／旧域外变化，删去的282项当前两边等于共同full。另三组各按其真实整对或严格子集核定；不得一概称整图exact。原P1其它失败、观察写出时序／全局调度差异与renderer根因未知保留；不能称修复了Golden或确定性。
2. **Host Standard Golden。** 当前与两份P1原log的完整actual／expected descriptor一致；真实XML、TPQ3840、helper、golden、SDK／flags逐项核实。唯一[分类封件](research/p5-final-validation/host-standard-golden-classification-02.json)已从仓库根的 `.build/p5-final-validation/`原字节归档到 `research/p5-final-validation/`，SHA `48881eeb806d9aef1a184ff87650598d007ff9e726ed9b9b9d2a32b41cd7fa45` 已冻结。只允许产品采集，testSuitePassed=false；本轮无raw像素落盘，不能声称逐byte重建整图。默认main的7skip、QoS RuntimeWarning及AppIntents警告保留；QoS没有已确认的P1同触发证据。
3. **Host baseline。** 五seed十组的六音乐字段与30视觉descriptor对P1逐字相同，十个timeline hash确实不同。旧advanceStep／advanceGuide及派生非归档ordinal的退役，是[P2已验合同](research/p2-score-facts/current-schedule-independent-a02-reviewed-comparison.json)（`ef4647b3…`）允许的差集：360组／6116边界／2772计划／1106音乐行／576锚点，824 ordinal变化及240旧范围外step-only storedBoundary→nil均明确。原未归并240差异不删。本十组未保存两端完整timeline序列，不能声称其全部bytes／hash等价；另一五曲1951／4059证据不能移作这五seed。
4. **生成lighting。** 三个collector原false／exit1不变。Mac Debug／Mac Release／AVP Release各自旧／新实物比较的273／273／274字节差，完整落在六个关联GUID字段、相应CRC／SHA extra及opaque末32B；四压缩payload和header全同、引用自洽、分类域外无差异。当前HDR另核等于HEAD，但不在source691；旧HDR／旧工具身份及无旧重编译命中的限制保留，opaque算法不推断。三个pair的补件分别为[Mac Debug](research/p5-final-validation/mac-debug-lighting-semantic-02.json)、[Mac Release](research/p5-final-validation/mac-release-lighting-semantic-02.json)、[AVP Release](research/p5-final-validation/avp-release-lighting-semantic-02.json)，不跨配置套用。
5. **AVP安装名称。** 原installed与member-identity两次false／exit1保留。[NFC补件](research/p5-final-validation/native-02/avp-installed-nfc-02.json)（`c586a7d5…`）实际0：两目录41文件完整内容／SHA／大小相同，无映射碰撞；只Gymnopédie／Prélude两名的NFC／NFD物理拼写不同。未重装、重测或替换产品，不称物理路径逐字相同。

## 发现与解决

| 项目 | 严重级别／状态 | 处理与验收依据 |
| --- | --- | --- |
| F-01：T3的P3-T5候选将ScorePerformancePlanBuilder归入ScorePerformance | Low；正式应用已解决 | CodeGraph实际owner是ScorePreparation；同一句更正Builder归属，Plan／schedule仍在ScorePerformance。正式plan-p3 SHA `9686a0f8…`与已审候选精确相同；207行diff `0390fb60…`及其它四候选范围不变。此修正不改变运行行为。 |
| 验证控制与实际产物不一致 | 已按原范围解决；全部首次失败保留 | fresh direct test无xctestrun时，原两default续行改用官方scheme／同DD／实际BuildSettings＋产品；研究产品仅精确补两项已注册Motion／Touches资源；native补精确Mac容器／偏好／Darwin CAF库存并使用新的before。未新增测试、放宽其它门或重造框架。具体最小diff与失败回执见verification。 |
| 原P1 Release同输入glissando timewise证据缺口 | 已有限闭合 | 只执行一次原P1 binary／原方法／原22参数补证；未改原352snapshot／16观察组／断言。由上述完整ordered子集核定，原非零与初次未分类记录保留。 |

native最终metadata的[34输入绑定](research/p5-final-validation/native-runtime-binding-02.json)（`208c60a2…`）已独核：真实两端diff精确，实际产品／二进制、原journal／Roamer／helper和owner输入全部吻合，identity为43cef，原操作scope／argv／limits不变。恢复没有借旧snapshot作当前authority，也没有把后来清理进程当作正常资源释放。

## 两条暂停 Feature 的接续边界

已审[五文档候选manifest](research/p5-final-validation/handoff-docs-candidate-01.json) SHA `d337be4563e4bfb34584eff2f6418e76c9fcb517ae19d021f689e63039383432`，仅含 `piano-notation-engine` 的 idea／plan-p1／plan-p3／plan-p4与 `r1-recital-performer/plan-p1`。应用前已复核五base与五候选全部SHA；原207行diff和F-01纠正精确。[实际应用回执](research/p5-final-validation/t3-handoff-applied-01.json) SHA `a23b3fd069d10196216dbccde03f9ae8954221f63f48f50e68fc9c99bc002945` 已读，本审另对五个正式文件全字节重算，全部等于对应candidateSHA，F-01已进入正式plan-p3。[实际T3提交回执](research/p5-final-validation/t3-handoff-commit-01.json)（`fde0e648…`）确认 `f7b5d15e5488c0eb74ad7e31f77c12990b784dec` 的parent为T2提交 `e01c262c8181211aadd520d592c20eb3d45c713b`，精确六成员＝这五文档＋架构Todo。独审逐核五正式／候选／commit blob一致、父版base一致、21保护件全同；两个暂停Todo还与原c49 blob逐字相同。T3提交时T2 completed已绑定e01、T3仍in_progress／空commit，随后已以真实f7核销，原提交当时状态不追溯改写。新增18相对链接与9anchor、Todo与diff检查最终均0；首轮fragment-only链接被检查脚本误当目录的exit1保留，纠正脚本后0，正式文档未因此改写。没有产品执行或暂停研究推进。

R1 T22的pause manifest `01154d82…`及13件候选仍匹配，约束源码等于冻结原件，PairSupportTests只有import迁移；原1679文件Red、9定义／12实例中5行为失败、未执行Green、Attempt79→Record80次序保留。notation83四原件不变，原exit65／2定义／8参数实例／700issues保留，草稿未进入正式测试。T22、LaCandeur新准备／规划及notation83继续暂停；只使当前结构下的接续入口明确，不自行执行原CRH／UDID或未来功能。

## 继续保留的限制

- 所有历史严格Red、未知outer、上列有限差异与原警告均保留；阶段接受不等于全测试零失败、renderer根因已修复或所有输出逐字节相同。
- 本轮短链图像与AX分时采集。Mac的七组、AVP的八组操作原件均已独审；只证明默认Satie的有限功能和资源关闭，不证明声学、专业音乐／动作质量或长时性能。AVP返库时App仍活，后续所属进程收尾不改自然CAF释放的观察时点。
- Roamer原Debug工作流的App为-Onone／-DDEBUG，UI target原为-O／-DROAMER_AUTOMATION；实际35个App编译输入＝34 source04＋1生成文件，原UI方法与五Automation源身份已核。post-workflow观察、xctestruns缺席和原compiler／Backlight XPC告警不改写。
- research replay的rotationFrames为5989，独立frames字段为0；Touches6814帧／5113非空／11830点，96.8秒7点＝7markers。31-buffer／32–33管线及Simulator AX／XPC／Graphics警告保留，数据／实体断言Pass不等于GPU全绿；不加trace或空间研究。
- 真机、第二物理输出、物理MIDI、真实系统通知送达和专业听评等原未验项仍未验；不可用硬件不变成本阶段新增门。原native01性能／GPU诊断按已记录范围复用，没有重开测量。

## 证据归档

[evidence-archive-01.json](research/p5-final-validation/evidence-archive-01.json) SHA `9ed0a41da124bd384b4c8a7a98d4660cf6128eaf2ed402d3e8f5238ea95c81fd` 已实际完成：67脚本540,167B＋12小原件230,287B；22个原proof的157字段对应62个小编译输入映射，11项已有durable映射复用，新增20个唯一小文件57,614B。独审344个实际身份零差异；99个新归档路径唯一，均位于 `research/p5-final-validation/`；来源均在仓库根 `.build/p5-final-validation/`。本审另核冻结Golden分类的归档与原件28,208B逐字同、SHA仍48881eeb。原回执未改，没有复制用户内容、整依赖／派生图，也未新造xctestrun。该归档步骤本身未删除文件。

随后固定[清理回执](research/p5-final-validation/owned-cleanup-01.json) SHA `2defe9a4be31bfa03c2ae59ad4c736523ceff6b425ff0a2b265108e536bd1b45` 与[工具终态](research/p5-final-validation/owned-cleanup-01.terminal.json) SHA `8e769cc3d111f326a04294d3e27e65b0ce8345fcffd415fed6b6f678bda0c3db` 记录实际exit0：64目录、79已归档单文件精确对应预检并全部缺席，6个空父目录仅在仓库根 `.build/p5-final-validation/` 内以rmdir移除，errors为空。独立终态实核107唯一归档文件＋五产品194成员＋八测量binary，共309保留身份的bytes／SHA不变，五产品成员集合无增减；P1、并行研究、用户资产及未知目录不在删除范围。source04仍为691实际文件＋1缺席项，零差异。清理时f7 clean是该时点原观察；之后唯一执行者才写回完成态Todo，两个时态分列，不改原回执。

## 交付封存边界

T3五文档、F-01、原子提交f7及真实任务核销均已验；两条暂停Feature的状态／原件继续保持。必要证据与owned清理已闭合，当前没有产品验收待办。最后封存只涉及本报告、现行验证结论及已核完成态元数据；不得引入生产或暂停研究改动，不重绑已执行的43cef及更早回执。执行者完成最后本地元数据提交后，再读回准确成员、父链与clean状态；这不新增运行或审计矩阵。

## 2026-12-14 交付后复审

以下为基线 `b26ec7b8` 及修复提交 `4c6dd2ba` 的追加复审，不改写此前签署时的事实与 Go。旧 research 原件已按后续清理授权删除，不能将历史记录当成本次独立实测。初次复审 No-Go：纸面回归仍有实际 Red，历史全量证据及暂停现场完整恢复能力未重新核实，双端原生交付未重验。此次由单一审查者执行，不冒称独立多代理全量盲审。

### 任务及提交核对范围

TOML 的 14 个 completed 任务所绑定提交均为现行 HEAD 的祖先；原实施区间 `a23fd613..c347117b` 共 49 笔提交，已逐笔核对标识、路径范围和变更目的，重点追查现行真实入口和关键源码差分。该核对不是对所有历史改动逐行重新审查的声明，特别是 `e9f693cf`（407 文件）及 `c4de190c`（209 路径）的完整迁移等价矩阵仍须补验。

| 任务 | 原绑定提交 | 本轮核对及未验边界 |
| --- | --- | --- |
| P1-T1 | `29df13b7` | 冻结报告与恢复映射原件已缺失；无法逐一复验全部历史冻结身份。 |
| P1-T2 | `fc30597a` | 现行 SPM 依赖门禁及 59 项正反例通过；原冻结编译图原件未复验。 |
| P2-T1 | `e9f693cf` | MusicXML 独立 target 与格式关联职责、MusicCore 中立模型分离已查；独立 MusicXML 216 项、MusicCore 62 项通过；原 43 条 oracle、248 条 guard 等价未重验。 |
| P2-T2 | `04b5a4fd` | 中立计划及调度由现行准备和正式播放消费，旧练习导引入口未见回流；未重跑全部历史调度矩阵。 |
| P2-T3 | `c4a41608` | 专业引擎实际由欣赏与 PerformanceExport 使用，旧离线事实改写路径已退役；本轮不核销完整求解及原生触键质量。 |
| P2-T4 | `c4de190c` | 实际准备 target 与正式消费者已接通；新增 F-90 经 Red→Green 修复 `4c6dd2ba`，准备套件 154 项通过。 |
| P3-T1 | `cdd1abdc` | 现行独立装配及舞台配置/资产 owner 已追查；双端真实画面和生命周期未重验。 |
| P3-T2 | `a8ed6989` | 研究生成迁入 Host 测试、正式播放不直接承担研究生成；本轮不执行人物研发。 |
| P3-T3 | `2e9ea217` | RecitalSession、舞台交接、窗口及实际消费者静态追查；原生关闭、返回及取消矩阵未重跑。 |
| P4-T1 | `0416e314` | 音频 owner、取消/代次、停图及资源释放路径静态追查；真实设备及原生生命周期未重验。 |
| P4-T3 | `3b5db899` | 双宿主目录归位、现行依赖门禁核对；未重新核验完整原生构建。 |
| P5-T1 | `9ddf8771` | 已核逐帧无消费者统计移除及现行活跃 Swift 源中无旧 Practice import、导引、旧物理改写入口；旧名测试夹具仍有 manifest 消费，非盲删对象。 |
| P5-T2 | `e01c262c` | 同输入核心回归有实际纸面 Red（F-91），旧 Release 及双端交付原件缺失；No-Go。 |
| P5-T3 | `f7b5d15e` | 暂停候选 13/13 重新验 SHA，现行求解源码与原件相同、测试仅 import 迁移；旧完整恢复映射缺失（F-90）。 |

### 当前实测

原件位于 `research/post-delivery-review/`，均为本轮实际执行结果；未混用旧原件。

- `make check:dependencies` exit 0，11 packages / 36 targets。依赖反例全量首轮在 300 秒超时前 32 项明确 ok，余 27 项分三组各 9 项 exit 0；按唯一名称核对 59/59，无遗漏，不伪称首轮全量命令 exit 0。
- MusicXML 独立套件 216 项、MusicCore 独立套件 62 项均 exit 0。核心完整 Debug 执行 `swift test --package-path Packages/HappyPianistCore --scratch-path .build/architecture-post-audit/core -j 3`，154 项准备、7 项资产、39 项曲库均通过；202 项记谱集成套件有 1 issue，整体 exit 1。修复前同源反例 exit 1，修复后通过，合法专业规划测试亦通过。
- 纸面专项两次独立复测均 exit 1，22 个参数实例各 2 issues：首次 tie/partwise、slur/partwise；第二次 slur/timewise、glissando/partwise，均在第 227 行的 `hiddenStyled.paper == hidden.paper`。全量 Red 为 tie/partwise。夹具直接构造书写投影及 `associatingPerformance` 后调用纸面渲染，不经过本轮 `project(performancePlan:)` 修改；未证明原版同运行条件的失败分类，亦未定位差异的像素/几何根因。原断言保持。
- 用户要求清理后旧研究原件不再存在，故未重新核验全部旧冻结 oracle、原生真机、双端完整构建、Release 纸面严格断言及实际音频/舞台生命周期。原历史限制不能代替新结果。必要验收未完成，不能签新 Go。

### 续审实测

- P5 F-90：恢复映射、原 Red 1679/1679、候选 13/13 与运行输入 1151/1157 已重新核实；六项退役资产不恢复（`c7f4ab15`）。
- P2 F-92：独立 SDK 时基进入固定时基准备层的缺口经 Red→Green 修复，移除无消费者的解析协议及注入（`d648aa2a`）。
- P5 F-91：同输入直接复现 279 个有效 RGB 字节差异；统一原生位图输出，恢复完整严格像素断言。完整 Core Debug/Release 各 404 定义通过；两配置各三次独立新进程四专项均通过。独立 MC 62、XML 216、PN 148、SP 64、PP 282、MIDIFile 5、MIDIIO 23 定义通过（各自运行时源身份）。原件均在 `research/post-delivery-review/`。
- P1 F-01 的原字体继承严格纸面测试 `wordTypographyInheritsByWrittenRoleWithoutRestylingMusic` 未改原断言；Debug/Release 各三次新进程 38 参数实例均 exit 0，合计 228 实例。原 P1 失败与冷/热历史仍保留；此处核的是当前修复后的实际结果，不推测框架内部实现。旧 F-07 无消费者路径清单及测试已由 `e9f693cf` 退役，当前 Git 跟踪树无这两个文件；F-11 当前 Roamer notation 仅选择实际编入的谱面方法，静态修正已核，当前原生执行由并行审查负责。
- [P2 消费者复验](audit-p2.md#2026-12-14-交付后消费者复验) 补齐独立外部 32 定义、实际工具三套合同与五曲现行归档对照。并行曲库修复 `b1821839` 后，合并状态 LibraryTests Debug/Release 各 39 定义重新通过；分别见 `combined-library-{debug,release}.{head,log,exit}`。其他代理未提交审计及运行结果不纳入本提交。
- 以上核销本审已定位的缺陷，不冒称已逐行重审全部历史差分；旧标准图 Golden 的视觉差异仍需独立前后判定，双端最终合并态原生及完整历史等价矩阵不能以包级 Green 替代。Todo 原交付事实保留。

## 发现项

## 发现 F-91

- 任务：`P5-T2`
- 严重级别：`High`
- 状态：`Resolved`
- 位置：`Packages/HappyPianistCore/Tests/NotationIntegrationTests/GrandStaffEditorialSpanIntegrationTests.swift:227`
- 摘要：`当前 Debug 全量回归的隐藏连线样式纸面一致性断言失败`
- 风险：`当前 202 项 NotationIntegrationTests 运行记录出现 1 issue；可见数量与滚动墨迹相同不能替代纸面原始数据一致性。`
- 预期修复：`针对隐藏连线纸面输出定位真实几何／像素／栅格化差异，保留原严格断言，不更新 Golden 或将未知差异直接视为可接受。`
- 验证：`core-green.exit=1；editorialSpanHiddenAndCrossStaffInk(family: .tie,timewise: false) 的 hiddenStyled.paper == hidden.paper 失败。该夹具直接构造书写投影、调用 associatingPerformance 与纸面渲染，不调用本轮修改的 ScorePerformancePreparation.project。专项复测另记真实退出。`
- 解决证据：`同一 XML 冷进程对照实际 Red：279 个 RGB 字节各差 1、第四字节 0 差异，滚动墨迹哈希相同。改为 ImageRenderer.render 直接绘入固定 2x opaque sRGB 8-bit RGBX CGContext；同输入重复及隐藏 tie/slur/glissando 原始 buffer 精确一致，生产纸面 TextureResource 仍消费同一 renderer。删除显示文字与小节编号临时 ±1 RGB 容差，恢复完整 data/format/ICC 精确相等。原 22 参数实例断言保持。Debug、Release 完整核心各 404 定义 exit 0（155 preparation/7 assets/203 notation/39 library）；两配置独立 --no-parallel 新进程各 3 次四专项定义均 exit 0。原件 research/post-delivery-review/paper-control-red.log、paper-direct-bitmap-candidate.log、continue-core-{debug,release}.{log,exit}、paper-cold-{debug,release}-{1,2,3}.{log,exit}。未改旧 Golden、不以重试取绿、未声称旧前后全部历史像素等价。`


## 发现 F-90

- 任务：`P5-T3`
- 严重级别：`Medium`
- 状态：`Resolved`
- 位置：`.github/features/r1-recital-performer/plan-p1.md:87`
- 摘要：`历史研究临时原件清理后，暂停研发接续说明仍引用缺失的恢复映射`
- 风险：`候选原件仍在，但全量冻结输入与过去执行原件无法由该链接重新定位；不能据历史完成态宣告全量可复现。`
- 预期修复：`接续说明改为实际保留候选与现行源码位置，明确缺失的恢复映射与复验要求，不虚构旧回执或重做已暂停研发。`
- 验证：`已实际重算 13/13 SHA-256；求解源逐字节相同，测试源仅 Practice import 改为 PianoPerformance；完整旧恢复映射缺失，尚无法复验原 1151/1157 输入。`
- 解决证据：`现行 R1 原 Red 归档 1679/1679、候选 13/13、原运行输入 1151/1157 已重新逐 SHA/大小核对。恢复映射位于 r1-recital-performer/research/2026-12-12/native-rain-generation/pair-reference-anchor/recovery-map.json，SHA ded8875c10f587cbc23a0a7bf32a9a7ff88efb8a872f746e86b269e3e7d61ae2；262 个当前路径再绑定可验证 Git blob。余六项为退役小城及旧 AI 陪练模型资产，正式源、测试与构建清单无消费者，不恢复。原 Red/未执行 Green 不改变，当前 R1 接续及 P1 恢复说明已改为实际存在入口。完整证据 research/post-delivery-review/r1-recovery-verify-final.log。`
