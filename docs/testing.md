# 验证与测试

测试以实际用户需求、失效不变量与最终可观察结果为准。
构建、自动化、模拟器、真机、音乐听评和教学研究证明不同的事实，不能相互替代。

当前原生验收范围仅为 visionOS 27.2（Xcode 27.2）。
旧系统的向后兼容性不在本阶段测试范围，不下载、安装或启动旧版 runtime，不把旧版未测列为验收阻塞或补测事项。
在当前基线上仍须完整覆盖适用的用户操作、异常恢复、性能、资源生命周期及真机条件；
不得以缩小 OS 矩阵为由减少其它验收。

## 运行入口

| 范围 | 命令 |
| --- | --- |
| SwiftPM / Xcode 依赖边界 | `make check:dependencies`（隔离正反例：`python3 scripts/test-check-spm-dependencies.py`） |
| 环境与设备 | `make doctor`、`make destinations` |
| 共享 Swift 核心 | `HappyPianistCore-Package` scheme（见下文） |
| 独立音乐事实与格式包 | [`MusicCore`](../Packages/MusicCore/README.md)、[`MusicXML`](../Packages/MusicXML/README.md)、[`MIDIFile`](../Packages/MIDIFile/README.md)、[`MIDIIO`](../Packages/MIDIIO/README.md)、[`PianoNotation`](../Packages/PianoNotation/README.md) 的独立 scheme |
| visionOS 27.2 Simulator | `make build:simulator SIMULATOR_ID=<udid>`、`make test:simulator SIMULATOR_ID=<udid>` |
| 原生 XCUITest | `HappyPianistAVPUITests` scheme（见下文） |
| Roamer 空间 XCUITest | [取景、录制与空间操作](#roamer-取景与录制)（`scripts/test-roamer.sh`） |
| Vision Pro | `make build:device`、`make test:device DEVICE_ID=<udid>` |
| R1 离线工具与资产检查 | [演奏导出](../Tools/PerformanceExport/README.md)、[钢琴资产](../Resources/Piano/README.md)、[人物制作](../Tools/Performer/README.md) |
| 可选后端 | [Python 后端说明](../python_backend/README.md)中的服务、自检与研究验证入口 |

App Host Tests（`HappyPianistAVPTests`）及共享包采用 Swift Testing；独立 `HappyPianistAVPUITests` target 使用 XCTest/XCUIAutomation。
各测试入口分别验证不同层次，不能以 App 测试代替独立 package tests，也不能以 Host Tests 代替真实 UI 导航。各独立 package 的测试不包含在 HappyPianistCore-Package 的测试计数中。PianoNotationTests 覆盖独立几何、字体与渲染；NotationIntegrationTests 覆盖 MusicXML、Practice 与记谱之间的真实交接。

缺省 note type 的回归分别核对 MusicCore 精确时值推断、MusicXML 缺省事实、Practice 导入与反复后的布局；`notationOmittedTypesMatchExplicitRhythmInk()` 在三种视口和两种主题比较实际墨迹与显式时值对照。取整后与标准时值偶合的原始比例不得误判，无法确定的类型须有明确诊断。`notationPrintoutControlsMatchIndependentInkControls()` 验证可见音符与休止的附点、音符加线分别受源打印属性控制，休止的加线字形不受 print-leger 影响；源书写时值与演奏事件保持不变。`notationHiddenPrintoutComponentsDrawOnlyIndependentInk()` 使用实际像素差集验证隐藏主体显式显示的附点和音符加线，不产生符头、符干、休止符或变音符墨迹；反复和混合和弦另由 NotationIntegrationTests 验证。`notationAugmentationDotsUseIndependentWrittenInk()` 核对两附点各自的书写位置、颜色、透明度、字号及隐藏控制；`notationInvisibleSpacingChangesOnlyRhythmicPlacement()` 对比隐藏音符／休止的缺省、显式占位与不占位，检查实际绘制及间距。Core 检查反复后的有序附点源属性及演奏不变性，PianoNotation 独立检查书写位置、字号与实际测量边界。
`notationWrittenStemsUseIndependentColorAndEndpoints()` 检查符干颜色、透明度、相对端点位移、过度缩短、隐藏及连杠的实际绘制；独立 PianoNotation 测试在不同谱距核对绝对／相对端点和符头附着，Core 验证原始属性、反复及演奏不变性。
`notationWrittenBeamStylesUseIndependentLevelAndHookInk()` 核对跨小节与跨谱表、隐藏组首、两次反复、各级颜色、透明度及钩状符杠的原生墨迹；Core 核对源属性、八级符杠、冲突颜色及裁切身份，不改写演奏计划。
`notationDoubleStemsAndRestStemletsUseConnectedNativeInk()` 对比双符干与单符干、颜色／透明度／隐藏控制，并用像素接触验证短干连接真实符杠；Core 验证反复、双向连接身份和演奏不变性。
`notationNoteColorInheritsIntoNativeInkWithIndependentOverrides()` 在三视口、明暗及两谱表比较音符/休止的缺省颜色、显式覆盖、无效值、透明与隐藏附点，检查324次实际绘制；Core 验证共享符干样式优先级、隐藏成员、独立符杠、反复和演奏不变性。
`notationOrdinaryAccidentalsUseIndependentSizeAndPositionInk()` 覆盖四种音符尺寸、两谱表、三视口和明暗主题，48组共720次绘制；Core 验证独立缩放、实际锚点、等价坐标、反复、隐藏、无效值和跨视口墨迹保留，PianoNotation 验证固定位置和自动列的实际墨迹避碰。
`notationArpeggiateGroupsUseWrittenEndpointsAndColors()` 在同谱表／跨谱表、同编号／异编号、三视口及明暗主题核对24组216次原生绘制；测量时包含渲染器实际正文坐标平移。Core 验证源声明身份、反复、方向、编号等价、隐藏及重叠声明的演奏诊断。

`notationNonArpeggiateStylesUseMeasuredBracketInk()` 核对同谱表／跨谱表、三视口及明暗主题的 12 组 192 次实际绘制，覆盖端点坐标、独立 X、颜色优先级、透明度、非法值及隐藏；Core 核对原谱身份、反复、演奏不变性、实际墨迹范围与跨视口保留。

`notationTieAndSlurUseWrittenCurveInk()` 核对两谱表、两种曲线、三视口与明暗主题24组504次实际绘制，包括四类线型、虚线间距、独立端点、曲线方向、控制点、颜色、透明度、隐藏及非法值回退；PianoNotation 核对贝塞尔及波形几何，Core 核对源属性、反复身份及演奏不变性。

`notationCurvePairingPreservesContinuedAndLocalInk()` 核对两谱表、三视口及明暗主题的12组132次绘制；MusicCore 核对编号1–16、等音、跨谱表、重复编号、含歧义及反复截断，Core 核对续接控制点、隐藏与单音延音线的出现身份。
共享核心只声明 visionOS 部署目标；直接运行 `swift test --package-path Packages/HappyPianistCore` 会选择 macOS 宿主，
当前会因系统 API availability 编译失败。不要为了测试方便擅自增加 macOS 支持。

按[配置](configuration.md#原生-app)核对设备 UDID 与实际 runtime。
在仓库根执行以下命令，只选择 `-showdestinations` 列出的 visionOS 27.2 Simulator：

```sh
cd Packages/HappyPianistCore
xcodebuild -showdestinations -scheme HappyPianistCore-Package
xcodebuild test -scheme HappyPianistCore-Package \
  -destination 'platform=visionOS Simulator,name=Apple Vision Pro,OS=27.2' \
  -destination-timeout 60 -parallel-testing-enabled NO \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 120 \
  -maximum-test-execution-time-allowance 300 CODE_SIGNING_ALLOWED=NO
```

测试入口、timeout、日志和资源配置以 Makefile、Package.swift、package.json 和 Xcode scheme 为准。
`make test:simulator` 限制 Simulator boot（180 秒）、destination 查找（60 秒）及整次 action（默认 900 秒）；
`make test:device` 使用相同 destination 查找和单测试 timeout（默认 120 秒、最大 300 秒）。
独立 UI scheme 默认单测试 300 秒、整次 action 1800 秒，以覆盖约 204 秒的完整基准曲目播放及连续真实窗口交互。
Simulator 超时会终止独立进程组并保留诊断；受控异步测试使用有界等待，不用无界 `Task.yield()` 轮询。
需要时覆盖相应 Make 变量，不移除边界掩盖卡死；完整日志使用 `XCODEBUILD_FLAGS=`。
Makefile 的报告默认在 `.build/TestResults`；`make clean` 清理 App scheme 与本地测试报告。

## 依赖门禁

`make check:dependencies` 使用 Python 标准库、SwiftPM manifest 的结构化输出及实际 Xcode 工程引用检查包级、target 级依赖和仓库内模块的源码 import；不构建、不启动模拟器、不下载依赖。检查包含 Roamer 测试工程，需按现有配置将 Roamer 置于同级目录。ZIPFoundation 是已审核的外部依赖边界，实际版本解析与 SDK/Swift 语言检查仍由构建工具负责。

模拟器及真机 Make 测试入口先执行同一检查；独立 package 阶段验收前也执行。当前 MusicXML → MusicCore 是明确记录的过渡边，不代表[长期目标架构](architecture.md#target-package-boundaries)已完成。新增依赖或独立性迁移须同步维护此检查及隔离夹具，不绕过门禁。

书写点方向专项由 `notationWrittenDirectionsRenderMeasuredSourceInkNotPlaybackEvents()` 验证 26 种标准力度、14 种节拍单位及两谱表、三视口、明暗主题的复合控制；MusicXML 核对八种导入组合、源顺序、书写／演奏位置及反复身份，Core 核对点方向与演奏事件隔离、父级 placement 和同方向实际墨迹间距。PianoNotation 独立验证字形边界及内容排列。

方向跨度源配对专项核对编号复用、不同族、文档与音乐顺序、跨谱表、内部反复及废弃起端；踏板控制器专项验证同时存在的 damper 与 sostenuto、视觉断线／续线不生成控制事件、反复后的独立控制器序列和原谱身份，以及 CC64/CC66 进入实际演奏计划。

## 专业记谱对照

曲谱基线、规范核销和待修复的语义断言位于 Feature `piano-notation-engine`。在专用 visionOS 27.2 Simulator 上，以 `HappyPianistAVP` scheme 定向运行 Host Tests：

| 环境变量（传给 xcodebuild 的 TEST_RUNNER_ 前缀） | 测试 |
| --- | --- |
| `TEST_RUNNER_NOTATION_REFERENCE_PROBE=1` | `notationProfessionalReferenceProbe()`：原谱身份、产品准备链与原生画面 |
| 同上，并设 `TEST_RUNNER_NOTATION_REFERENCE_SWEEP=1` | 同一测试：480/800/1200 pt 视口、全部小节起点、三次布局计时及同谱表异起点符头候选重叠 |
| `TEST_RUNNER_NOTATION_BASELINE_PROBE=1` | `notationRealScoreBaseline()`：五首冻结曲目、两种演奏模式的 40 组指纹 |
| `TEST_RUNNER_NOTATION_SEMANTIC_RED=1` | `notationSourceRuleChangesPixels(_:)`、`notationLegalSostenutoFactsAreNotOmitted()`：待修复的规范断言，仍有预期失败，不能算通过；`notationSatieWedgeSpansChangePixels()` 独立核对两版各 12 个发夹区间的身份、几何和实际墨迹 |

常规 App Host 回归覆盖矩形与音簇的实心／空心、括号、透明度和共享播放高亮，在三种视口及明暗主题核对实际墨迹；Core 检查书写和弦内共享边界、混合样式避碰、反复身份和演奏不变性。命名音簇回归核对 40 个规范名称及字体边界、8 类完整片段组、固定音程匹配、源成员和组合高亮。常规 App Host 回归包含 `notationExplicitHeadAndAccidentalColorsPreserveInkAndPlaybackHighlight()`，以三种视口及明暗主题核对符头／临时记号独立 RGB/ARGB 墨迹、透明度、非法值回退及播放高亮；Core 验证反复展开时源样式、演奏和几何不变性。`notationExtendedHeadsAndCanonicalNamesRenderActualInk()`，验证十种扩展标准符头的时值／填充及 158 种独立命名符头的三视口实际墨迹、等价名称、无符头控制和演奏不变性；Core 验证反复及未知名称诊断，PianoNotation 验证全部时值与填充组合映射。常规 App Host 回归还包含 `notationLegalNoteSymbolsAreNotOmitted()`，核对菱形符头、四分之一音临时记号、提示记号括号及填充／括号组合的投影与实际绘制。独立 MusicXML 验证八种格式编码组合、分谱及反复展开的源属性，PianoNotation 验证符号映射和共享包围几何。 延长记号的 `notationFermataSourceRuleChangesPixels(_:)` 与 `notationEveryFermataShapeAndOrientationUsesDistinctInkAndStablePlayback()` 核对两条原 Red、八类形状/两种朝向/三种视口、源附着、隐藏和异常记号及演奏不变性。 `notationCommonOrnamentsRetainWrittenIdentityAndVisibleInkWithoutChangingPlayback()` 核对常用八类局部装饰音的原谱身份、上下位置、三种视口、隐藏、反复与演奏不变性。 `notationRestDisplayPositionChangesVisibleInkWithoutSoundingPitch()` 核对原休止位置 Red、三种视口及演奏不变性；Core 集成覆盖七音级、十个八度与三种谱号的 210 组位置及反复后整小节休止附着。`notationGraceSlashUsesActualStemDirectionWithoutInventingDuration()` 核对倚音斜杠原 Red、上下符干、独立／连杠及三种视口；Core 集成核对反复后的源身份、隐藏音符、无符干及未标记倚音。`notationCueSizeIsIndependentOfCueSilence()` 核对显式／缺省尺寸等价、提示音与发声音的尺寸差异、倚音及休止三种视口的实际墨迹；MusicXML 覆盖八种导入组合与反复，Core 验证 cue 静音、乐器选择、演奏时序和装饰音隔离，PianoNotation 验证混合尺寸和弦共享符干。`notationTupletDisplayIsIndependentOfPerformedRatio()` 核对原比例 Red、隐藏数字、显式比例与单位、附点、直／曲括号的三视口墨迹；Core 验证反复后的原谱身份及演奏比例独立，PianoNotation 核对 9 种数字／时值显示组合和 14 种时值字形。 `notationNestedTupletsPreserveOuterAndInnerLayersAcrossOccurrences()` 核对同侧嵌套、异侧及隐藏外层在两次反复和三种视口的墨迹；Core 验证层级与书写编号、裁切及演奏无关，PianoNotation 核对多层、同端点顺序、交叉区间及无墨迹标记。`notationNonArpeggiateBracketsPreserveWrittenEndpoints()` 核对原非琶音 Red、同谱表及跨谱表三种视口；Core 验证同编号复用、孤端诊断、隐藏、反复身份及演奏不变性。`notationFingeringSubstitutionAndAlternateMarksUseVisibleInk()` 核对替换、备选和隐藏指法的三视口实际墨迹；Core 与 PianoNotation 验证书写属性、源顺序、异侧标记及反复身份。`notationFeatheredBeamsPreserveWrittenFanAndTiming()` 核对多级符杠展开、收拢、转向、恢复平行及单级不虚构墨迹；Core 验证完整组与裁切间距、反复及演奏独立，PianoNotation 核对物理跨度和方向组合。`notationCrossMeasureBeamOccurrencesKeepHiddenFanAndContinuousInk()` 验证跨小节、跨谱表、隐藏首成员与整段反复，三视口分别对比无 fan 及人为断组控制；MusicCore 核对连续、重复、跳转、截断、同一和弦成员及静态谱面。 `notationSingleTremolosRetainStrokeCountAndUnmeasuredGlyphs()` 核对 0–8 道斜杠、上下符干、无定量、隐藏、连杠、无符干与反复的三视口实际墨迹；MusicCore 与 PianoNotation 验证 21 种合法字形、斜杠数量与和弦来源身份。 `notationDoubleTremolosPreserveDetachedStrokesAcrossWrittenOccurrences()` 核对双音震音 0–8 道、五种时值/符干组合、跨谱表/反复及隐藏控制的三视口实际墨迹；MusicCore 验证源端点配对及截断诊断，PianoNotation 验证墨迹间距、坡度、符干延伸与裁剪一致性。

文本符头由 `notationNoteheadTextRendersNativeLetterAndAccidentalInk()` 核对四分／二分音符、三种视口、明暗主题、文字变化、独立颜色、透明度和播放高亮；Core 核对两次反复的短／长标签、实际墨迹边界和演奏不变性，PianoNotation 核对原生字形度量。MusicXML 的八种导入组合保留文字顺序和全部源属性。`notationTextHeadTypographyUsesWrittenLinesAndEnclosures()` 验证 24 种换行、对齐、行距、旋转及包围形状控制，在三种视口、明暗主题下生成 144 张不同条件的实际画面；Core 验证 14 种包围形状跨反复的源属性、墨迹与演奏不变性。PianoNotation 验证实际路径及对齐锚点；`notationNamedAccidentalTextUsesEveryCanonicalGlyph()` 将全部 491 个有效 SMuFL 1.3 命名变音符与实际字体码点逐一进行像素对照，七类代表符号补充三视口及明暗主题，未知名称和四个保留名称明确省略并诊断。细笔画以蓝绿通道差及保持几何的透明对照确认实际墨迹；不把像素非零视为小字号专业可读性通过。MusicCore 校验规范身份，PianoNotation 校验实际轮廓，Core 核对反复、诊断及演奏不变性。`notationTextPositionsUseGlobalTenthsAndWrittenAnchors()` 验证 10 种绝对／相对位置、对齐及远离符头的文字控制，覆盖四种符头尺寸、三种视口及明暗主题；20 张实际 PNG 的有色文字像素边界与测量墨迹一致。Core 校验跨谱表、反复、全局单位、稳定画布高度及演奏不变性；`notationClusterTextKeepsOneBodyAndAllWrittenLabels()` 核对五类共享音簇、单成员／全成员标签、透明度和任一成员高亮，在三种视口和明暗主题实际绘制 210 次；Core 核对反复、共同边界及成员位置，PianoNotation 核对八族组合字形的实际重叠轮廓。`notationTextFontSizesSurviveNativeHeadFitting()` 验证 11 种默认、数值及 CSS 字号控制在四种符头尺寸、三视口、明暗主题中的实际比例与画面（264 次）；Core 核对混合字号、共享音簇与反复后的比例及演奏不变性。全谱物理缩放、其余格式和专业可读性另行核销。

奏法记号由 `writtenArticulationsAndPausesSurviveRepeatsPlacementAndHiddenControl()` 核对书写身份、位置、隐藏与反复；`notationArticulationsAndPausesKeepTheirWrittenShapesAndVisibleInk()` 核对 22 种源声明、上/下位置、上下符干、休止符附着、三种视口的实际墨迹与隐藏对照。MusicCore 独立核对字形语义及合法枚举，MusicXML 核对 partwise/timewise、原始属性、局部源身份及反复。

扩展局部装饰音由 `notationExtendedPointOrnamentsUseExactMeasuredGlyphsAndVisibility()` 核对标准长波音、历史装饰音与显式 SMuFL 声明的 40 种真实字形、上下位置、同侧符干净空、三种视口及隐藏对照；Core 验证源属性、反复身份、未知名称诊断和演奏不变性。普通字形与辅助记号组合复用相同墨迹边界。 `notationCompoundOrnamentsPreserveEveryModifierAndDelayedPositionInActualInk()` 覆盖 36 种波音前后缀／长短／方向组合及 8 种回旋音斜线／延迟／方向组合的三视口墨迹、隐藏对照和延迟位置；MusicCore 验证书写形状与时序，PianoNotation 核对组合笔画实际步进和反射边界，Core 验证反复中的归属和演奏不变性。

跨音连接线由 `noteLinesPreserveEndpointsAndPlaybackAcrossRepeats()` 核对源端点、编号、跨谱表、反复和裁切；`notationNoteLinesRenderExactWrittenStylesAndWiggleGlyphs()` 覆盖三类连接线、四种线型、84 种多段线字形、上下位置、实际墨迹净空及三视口隐藏对照，独立 MusicCore 与 MusicXML 测试验证源属性、端点诊断及导入格式组合。

辅助临时记号由 `writtenAccidentalMarksKeepOrnamentAndStandaloneSourceFacts()` 核对具体装饰音归属、独立声明、隐藏、反复与演奏不变性；`notationWrittenAccidentalMarksUseOwnedGlyphInkAndVisibility()` 验证 40 种标准字形、上下位置、三种视口、显式尺寸、括号组合及音符／休止符墨迹。独立 MusicXML 测试覆盖八种导入组合及跨组孤端，PianoNotation 复用实际字体边界验证组合几何。 `notationNamedAccidentalsUseSharedInkOutsideTheHead()` 覆盖 491 个有效 SMuFL 命名普通及辅助临时记号、显式名称优先、两主题三视口的七类代表字形及包围／透明度／省略对照；独立包逐个核对 Bravura 边界，Core 核对反复中的身份、非法名称诊断与演奏不变性。

`notationPointMarksUseIndependentWrittenColorsAndAlpha()` 覆盖八类点状记号、音符／休止、上下位置、三视口、明暗主题及五种颜色／透明度控制（960 次绘制），另有 18 次装饰音与辅助记号独立颜色绘制。Core 验证反复展开后的源颜色、几何与演奏不变性；MusicCore 保留辅助临时记号的原始颜色值。

`notationPointPositionsUseWrittenOriginsAndActualInk()` 覆盖九类点状记号、双谱表、上下方、音符／休止、三视口、明暗主题及四种定位控制（1,728 次绘制）；Core 核对反复后的源位置、错列和弦成员、四种符头尺寸、远端记号可见性和画布高度稳定。显式 X/Y 使用全局 tenths；附属变音记号以装饰音自身为原点。

`notationPointFontSizesUseMeasuredInk()` 核对九类点状记号的十种数值／CSS 字号、自动与显式定位、三种视口及明暗主题；Core 核对全部双谱表／上下／音符休止组合的缩放、反复身份、绝对锚点及演奏不变性。符头文字沿用同一字号比例解析。

常规 App Host 回归包含 `notationExtremeWedgesRetainSourceIdentityAndVisibleInk()`，核对同号跨声部、continue 端点及实际墨迹；`notationDalSegnoKeepsOrphanEndpointsWithoutInventingInkOrVelocity()` 通过真实准备链验证跳转后孤立端点、力度与三种视口下的绘制；`notationMalformedWedgeAppearanceKeepsSourceFactsButUsesSafeNativeGeometry()` 核对异常源样式、书写／反复展开模式、三种视口的原生几何与不变的演奏事实。使用 `-only-testing:HappyPianistAVPTests/<测试名>` 选择入口。原版萨蒂直接引用已有源文件作为测试资源；专业 MXL 和原创夹具均见 [ReferenceScores](../Packages/HappyPianistCore/Sources/HappyPianistTestFixtures/Resources/Fixtures/NotationFidelity/ReferenceScores/README.md)。独立制谱引擎仅作离线对照。实际退出状态、source/control 画面哈希和 XSD 校验结果存 Feature 的本地 research；不提交私有曲谱、派生画面或外部引擎。候选符头重叠不代表所有记号碰撞，布局计时不代表连续帧率；仍需真实交互与专业视觉核销。

## 独立原生 UI 测试

在 Xcode 选择共享 `HappyPianistAVPUITests` scheme，使用专用 visionOS 27.2 Simulator 执行 Test（⌘U）。
也可在仓库根运行：

```sh
make test:simulator SCHEME=HappyPianistAVPUITests \
  SIMULATOR_ID=<test-device-udid> \
  SIMULATOR_RESULT_BUNDLE=.build/TestResults/HappyPianistAVPUITests.xcresult
```

必须选择测试专用设备，避免改变日常使用的曲库选择、窗口恢复状态。
测试沿真实曲库入口执行，使用稳定 Accessibility Identifier 和系统点击，不设固定屏幕坐标、不注入虚假的演出状态。
内置共同基准为 Gymnopédie n° 1，无需手动复制音频（见[资源配置](configuration.md#r1-欣赏资源)）。另准备至少一首标题不同、相邻可见且没有匹配演出归档的合法本地曲谱，用于无归档与切曲交接测试；私有曲谱不提交到 Git。删除确认用例还需在测试专用设备导入至少一首合法 MusicXML（可使用现有 `HappyPianistTestFixtures` 中的曲谱），仅验证取消，不删除实际数据。
曲谱身份、归档数据、88 键实际材质与连续动作、布局组合仍在 Host／package tests 验证；
欣赏 XCUITest 覆盖曲库诊断菜单、日志概况与取消清除、删除确认及取消后舞台恢复、三维预览入口、练习记录面板默认隐藏与展开／收起／重启恢复、上一首／下一首选曲及边界、删除的黑胶与音频入口及冗余控件不可见、连续进出、快速关闭再进入、重启、尺寸、播放／暂停／继续、进度推进、乐谱、琴键提示、自然结束／重播，以及关闭后返回曲库换曲。
主面板直接提供原生 SwiftUI 控件，尺寸切换后确认实际比例。进度测试核对实际时钟和进度值；visionOS 当前 Slider 的 XCUIAutomation adjust 接口返回无效端点，直接拖动须另用 Roamer 在实际 Simulator 验证。
测试区分音频与乐谱预览和完整人物演出，音频通过不证明手指动作已经通过。
实际三维渲染、真实世界米制尺寸、完整演奏和真机仍须独立验收。

## 最大可行覆盖

实现前先找真实触发条件、失效不变量、调用链和最终副作用。
可自动复现的缺陷先证明 Red，再证明 Green、清除被替代路径并检查其它共享根因入口。

必须尽可能核销受影响功能全部适用且可安全执行的环境、条件、异常和极端情况及组合，
而不是只验证代表性用例。先列出维度和取值，再执行：

| 维度 | 适用条件示例 |
| --- | --- |
| 环境与配置 | 当前 visionOS 27.2、SDK、Simulator/真机、权限拒绝/撤销、设置与输出设备、局域网。 |
| 数据与规模 | 合法/损坏/缺失/冲突谱面、特殊文件名、复调、密集和弦、长曲、资源缺失。 |
| 状态与恢复 | 首次与已有数据、保存失败、暂停/seek/结束、断线/重连、取消/重试、前后台。 |
| 时序与空间 | 并发、乱序、切换曲目、手部丢失、实际帧时间、坐标、遮挡、资源释放。 |

有限组合尽量完整遍历；组合规模过大时先覆盖每一取值及所有边界、已知失败和极端条件，
再尽可能扩大多因素组合。每个未执行的适用场景单独记录原因、影响、替代证据、补验和是否阻塞交付。
使用授权夹具、临时存储与隔离环境，不拿真实用户数据做破坏性测试。
保留完整命令退出状态、实际结果和后置检查，不因 CI 绿或 build-for-testing 成功宣称完成。

## 证据选择与录像

浏览器与原生采用同一原则：选择能证明实际结果、成本最低的证据，而不是按平台默认录屏。
这不减少最大可行测试覆盖，也不以截图代替需要连续观察的行为。

| 验证内容 | 主要证据 |
| --- | --- |
| 人物、材质、灯光与空间外观 | 实际渲染的全景及必要多角度截图、像素比较。 |
| 界面布局与可操作性 | 实际截图、AX、操作前后状态。 |
| 指法、碰撞、触键与动作约束 | 数值测试、真实几何及必要时间区间的测量。 |
| 内存、GPU 与性能 | 同条件性能采样、必要 trace 及其分析结果。 |
| 连续动作、手势、动画和音画同步 | 结构化时序证据，必要时录制足以覆盖目标行为的短片。 |
| R1 完整演出最终验收 | 同版真实曲目的完整音画录像、定量验证及独立观感／听评。 |

使用 Roamer 检查 Simulator 时，先准备实际场景并确定需要观察的操作，再录制必要的时间区间。
欣赏多视角验收使用下方 [Roamer 取景与录制](#roamer-取景与录制)，只改变观察者头部位姿，不旋转 App 舞台。可重复的取景、取证及业务断言维护在测试代码中。
不为静态渲染探针、常规布局检查或每个中间候选反复录制整曲；加载、退出等状态只有本身需要连续验收时才纳入录像。
专项交互式录像使用 `roamer record`，可重复的空间测试使用 `RoamerAutomation`；按实际片段选择采集时长，不能为减小文件漏掉目标行为。
性能测试优先在不录制时采样；若录像与测量必须同时进行，记录采集开销及条件，不能用视频帧率冒充 GPU 帧时间。

完整演出及已发生的关键动态故障保留足够的原始证据；其余历史研究优先长期保存结论、版本、命令、关键截图和数值结果。
按需保留足以复查的媒体与 trace，不重复归档可重建输出、原始视频和同源合成视频。
清理前核对已有证据和当前消费者，不删除活跃实验、冻结输入、尚需诊断或复验的原件。

### Roamer 取景与录制

R1 不增加 App 内相机控件。使用已启动的专用 visionOS 27.2 Simulator，
在同级目录准备包含 `RoamerAutomation` 和 `roamer test` 的 `../Roamer` 源码仓库（v0.4.0 或匹配的开发版本）。
测试启动器需要 Python 3，录制验证还需要 ffmpeg 与 ffprobe。

```sh
UDID="YOUR-SIMULATOR-UDID"
bash scripts/test-roamer.sh "$UDID" viewpoints
bash scripts/test-roamer.sh "$UDID" recording
bash scripts/test-roamer.sh "$UDID" spatial
bash scripts/test-roamer.sh "$UDID" notation
```

[启动器](../scripts/test-roamer.sh)从同一源码构建 CLI 与 Swift Package，并调用 `roamer test` 选择测试、
检查统一退出状态与导出附件。宿主与会话由 Roamer 管理；默认使用同级工作区。
设置环境变量 `ROAMER_TEST_REVISION` 为同级 Roamer 仓库中可解析的 commit，
可在隔离工程验证固定版本依赖与同版宿主，不修改主工程或原有依赖锁。
本地提交不等于已发布版本。

独立 `HappyPianistRoamerTests.xcodeproj` 复用主工程的 App target 与 UI 测试源，
只有该工程的测试 target 依赖 Roamer；普通 XCTest 和正式 App 不引入它。
默认工程共用主工程的 `Package.resolved`。
通用 API、版本选择、会话生命周期及恢复规则见 Roamer 仓库的
`docs/features/automation.md`，不在本项目重复维护。

| 模式 | 实际验证内容 |
| --- | --- |
| `viewpoints`（默认） | Gymnopédie n° 1 的 100% 舞台、全身／双手／俯视／踏板截图、相机恢复及原生播放控制。 |
| `recording` | 四个视角各录制 12 秒，实际音源对齐后共同覆盖曲目 16–24 秒。 |
| `spatial` | 从实际画面定位并拖动进度条，独立核对 XCTest 时钟与 AX，采集舞台／钢琴 Scene，恢复相机后通过 AX Press 播放，再由 XCTest 暂停和退出。 |
| `notation` | 真实曲库打开参考欣赏谱面、播放跟随及关闭；既有 debug capture route 打开同一曲目的实际练习窗口并截图，不替代钢琴设置或实体输入验收。 |

### 取景与证据

[RecitalUITests.swift](../HappyPianistAVPUITests/RecitalUITests.swift) 的 `Viewpoint`
是参考位姿的唯一维护位置。不同设备、窗口位置、重新打开 Volume、尺寸或朝向变化后必须重新校准。
先启动播放，再设置位姿；录制期间不操作相机，切换视角时重新截图，整次操作结束后交还相机。

每次运行的 `.build/TestResults/roamer.*/` 保存版本、日志和退出状态；
`run/test.xcresult` 是 XCTest 报告，`run/attachments/` 是导出的原始附件，
`run/artifacts/<UUID>/` 保存结构化取证及录制文件。
独立 Scheme 使用系统截图而非自动录像，避免同时启动两套硬件编码器。
录制验证由 [verify-roamer-recordings.py](../scripts/verify-roamer-recordings.py) 负责，
从专用模拟器复制本次原生生成并完整发布的 CAF，校验完整解码、原始时间戳、PCM 逐样本一致性、演奏计划及音源 SHA-256，
并在 `alignment.json` 记录各录像对应同一乐段的实际时间范围及相关度。
搜索网格不是物理音画同步误差保证；不裁剪或重编码原始证据。

专项手动研究仍使用 Roamer CLI，并以实际版本帮助选择录制配置。
必须检查实际取景、完整音画、失败回执和恢复后的业务状态。
测试通过不等于视觉或演奏质量通过，踏板取景也不代表脚部轨迹已求解。
活跃证据放在 `.build/`，长期必要原件归入对应 Feature 的 `research/`。

## 重点验证路径

自动化优先放在能够证明真实副作用的最低层；完整 UI 测试只覆盖必须经过 App、系统焦点、权限或设备的行为。
改动性能、空间渲染或资源生命周期时，同一设备、配置和操作下对比响应、帧时间、空闲、峰值与关闭后稳定内存，
确认泄漏和资源回收；不以一次测量冒充长期预算。

- 曲谱导入事务、冲突与恢复，MusicXML parser 到 PreparedPractice、14 种标准 written note type、
  typed failure、source/performed identity、measure spans 与各投影一致性。
- 播放、range/loop/seek、手别、速度、暂停与中断；实际时钟、琴键、高亮、指法和动作一致，
  MIDI/音频 reset、无残留发声。
- 观测 capability、unknown/insufficient、alignment、assessment、单一 coaching action 与复测；
  recording、checkpoint、flush/finalize、保存失败与隐私。
- 3D 资产加载、实体尺度与坐标、空间手势、provider 拒绝与恢复、进入/退出及资源释放。
- 修改既有 AI 路径时，验证取消、乱序、代次、播放边界、协议、所选模型身份与失败不回退；
  具体网络与模型研究契约见[AI 陪伴](ai-companion-requirements.md)。

### 原生 R1 欣赏

当前按 [Roadmap](roadmap.md) 先完成 T18–T20 的可复用研发底座，
只核销所需的 T2 静态资产／标定、T3 音乐事实／时钟与 T6 原生播放依赖；不把这些子集记成完整 R1 或整个旧任务完成。

共享 `PracticeTests.RecitalStageConfigurationTests` 只验证配置值、物理身份、路径、显示参数及研究／分发边界。
`HappyPianistAVPTests.RecitalStageConfigurationTests` 验证实际文件解析、损坏后恢复、原生骨架装配、取消及标定身份失配拒绝；
`RecitalFoundationTests.configuredScaleAndYawKeepActualPreviewAndLifeSizeMeasurementsHonest()` 另外在真实人物和琴实体上核对
0.5／1 配置比例、yaw、普通预览、1:1 和受限尺寸的实际包围范围。它们均不证明像素中的人物或手指可见。
按[配置](configuration.md#r1-欣赏资源)选择构建配置；默认 CC0 与本地 Korsica 均须通过 Roamer 从真实曲库进入欣赏 Volume，
观察完整人物和钢琴、实际缩放标签及关闭恢复。Release 单独检查不含本地研究资产。

多曲目通过同一归档／时钟入口验收。`RecitalCorpusTests` 逐曲核对音乐事实、谱面、完整音频及原生播放器控制；
`RecitalFoundationTests.configuredMusicMovesActualKeysAtTheSampleClockAndReleasesItsStage()` 使用参考曲，在真实原生模型上核对
首击、持音、松键、踏板／制音器与实体释放，不能把它当作五曲全部控制已验证。
没有人物动作时，人物保持静态，琴键、制音器和踏板仍由同一音频样本位置驱动。
每首另从 App 实际操作播放、暂停、进度拖动、重播、关闭后切曲与重开，纯值测试不能替代这些入口。

研究片段须固定曲谱、演奏计划、人物、钢琴、原动作及有证据的标定身份，界面显示实际时间区间。
旧候选没有记录标定来源时保持 `calibration: null`，恢复适配器拒绝关联当前校准；不据回放配置补造原生成证据。
片段自身的文件、物理绑定和所有帧先完整校验。合法片段仅属于另一源谱时，该曲仍播放音乐、琴键与乐谱并提示动作不适用；
同谱的计划／演奏身份不符、任意物理输入错配或损坏仍拒绝加载。
`RecitalAudioPlayerTests` 验证非零起点、48／44.1 kHz 样本边界、自然结束、重播、旧回调与音路重建；
播放器只调度片段范围内的真实源样本，不能仅缩短界面时长而继续播放范围外声音。
`RecitalFoundationTests.researchMotionBindsMusicAndAssetsAndHasNoPoseOutsideItsWindow()` 验证身份、帧覆盖与范围外无姿态。
研究动作复用正式姿态发布与采样，不能作为 `RecitalCompleteMotion` 或解除其完整动作质量门。
最终仍需 Roamer 全景和手键近景实际连续画面、必要音画证据及关闭后重开；
未达到最低可见要求时保留具体失败，不把骨架、静止模型或局部数值成功写成可观看 Demo。

固定工程基线由 `Resources/Stage/cc0-opening-research.json` 选择，最小运行资产保存在
`Resources/ResearchDemo/opening/`，不依赖旧构建目录或未跟踪的完整研究轨迹。
该配置只在 Debug 中使用原候选 0–3.4408333333333334 秒的 111 个原始节点；
人物、旧琴和独立合同的身份见[配置](configuration.md#r1-欣赏资源)，候选替换入口见
[离线导出工具的候选替换入口](../Tools/PerformanceExport/README.md#replace-a-research-motion-candidate)。从仓库根可复现固定样例：

```sh
roamer devices
R1_SIMULATOR_ID="<默认集合中实际的-visionOS-27.2-UDID>"
R1_DEMO_DERIVED=.build/r1-demo-replay
xcodebuild build -project HappyPianist.xcodeproj -scheme HappyPianistAVP \
  -configuration Debug \
  -destination "platform=visionOS Simulator,id=$R1_SIMULATOR_ID" \
  -derivedDataPath "$R1_DEMO_DERIVED" CODE_SIGNING_ALLOWED=NO \
  R1_STAGE_CONFIGURATION="$PWD/Resources/Stage/cc0-opening-research.json"
xcrun simctl install "$R1_SIMULATOR_ID" \
  "$R1_DEMO_DERIVED/Build/Products/Debug-xrsimulator/HappyPianistAVP.app"
roamer --device "$R1_SIMULATOR_ID" launch com.chiimagnus.HappyPianistAVP
```

这些命令面向默认 CoreSimulator 集合；先从 `roamer devices` 选择实际的 visionOS 27.2 设备并替换占位。
本轮私有集合的路径和设备身份以验收回执为准；私有集合须给 `simctl` 与 Roamer 同时传入对应集合，不能直接把其 UDID 代入上述默认集合命令。
在曲库选择萨蒂并进入「欣赏」，界面应显示研究范围；选择其他曲目应显示动作不适用且保持全曲长度，
再切回萨蒂应恢复同一短段。每次使用新观察目录，按当前 AX 或原始截图操作；
查看全景、手键近景后恢复同设备的 `roamer handoff`。完整验收原件与实际构建身份统一归档于
[本轮原生验证索引](../.github/features/r1-recital-performer/research/2026-12-11/foundation-runtime/README.md)。

这个固定样例已通过完整人物与双手短段可见性的最低门；末段左腕短促小幅抬落仍保留。
部分指尖受到遮挡，逐指接触深度、精确 MIDI 对应和毫秒级音画同步没有获得视觉认证。
原轨迹 4.133333–4.166667 秒的已知腕部跳变位于固定范围之外；这不证明原 6818 帧全曲可用。
短段结束时源踏板仍按下，音频按样本边界停止，不补造松踏或尾音，也不把它视为完整音乐收束。

底座验收后停止，后续动作研究由用户另行确定。以下完整 R1 质量门保留：
八度、轮指、跨指、持音时另一指触键、和弦、远距离换位分别覆盖左右手、黑白键、首击／末次释放及支持速度边界；
检查实际皮肤接触、相邻键／指间碰撞、腕臂姿态和帧间连续性，不能以离散指法成立代替可执行动作。
原生 IK、碰撞和物理与既有算法必须使用相同资产、输入、初始姿态和实际片段，
报告可达性、残差、失败分类、运行成本及真实画面；自研约束另核对实际梯度与物理尺度，
不要求原生框架暴露未提供的内部求解信息。平台功能存在不算对照完成。
换路线或资产时复验受影响的全部条件，不继承旧接受标志；不为获得通过而降低合理质量标准。

`RecitalArchiveTests` 覆盖归档路径、大小、文件身份与缺失资源；`RecitalArchiveIntegrationTests`
通过真实 MusicXML 准备链验证计划、物理演奏、谱面属性与延长记号后的尾休止边界，并验证取消换曲和连续关闭。
`RecitalReferenceTests` 使用真实同源计划和 YDP SF2 原生渲染，检查一秒准备段、真实起音与输出格式；`RecitalAudioPlayerTests` 使用实际音频文件及原生 AVAudioEngine 验证常速样本位置、暂停、跳转、尾音、自然结束与关闭。
模拟通知单独验证中断、输出变化和媒体服务重启后的暂停与显式恢复，不替代物理音路切换。
历史 Mac PCM v3 探针与实测数据保存在该功能的本地研究档案 `research/2026-12-06/native-r1/`，不属于产品运行链或额外受支持的 App 宿主。

`RecitalSpatialTests` 核对空间 schema、几何身份、机械窗口、琴键／踏板行为与过时音频时钟请求。
`RecitalCMCSamplingTests` 用同一组合法端点复现旧版形态线性插值与 CMC 场不一致，
并覆盖 v5 的左右镜像、通道重排、四元数符号、关键帧逐位保真、非 CMC 插值、坏绑定、域外中间姿态和取消。
`RecitalCompleteMotionTests` 保留固定 SHA 的原 v4 JSON 与 13／19 帧期望，明确拒绝把历史合同当作 v5。
形状、事件、文件身份、全曲覆盖和质量负控使用显式派生的中性 v5 单元夹具，先确认合法基准能进入所测门；
这些姿态不构成已通过触键或演出质量的正例。
事件选择回归另以真实音符的四个机械时刻构造仅用于单元测试的接触序列，检查精确帧、±5 ns 邻帧、缺帧、
重复／乱序及缺失接触；原始质量失败标记保留，这些重复姿态不构成真实演出或正式全曲正例。

候选接触检查由 `RecitalSkinSurface` 复制导入绑定中的完整手部 primitive、原始面索引、权重与 POSITION 形态，
再由 `RecitalPianoContactSurface` 读取 88 键的真实原始表面和有限键帽。
`RecitalSkinSurfaceTests` 覆盖形态／蒙皮顺序、重排骨态、完整材质分区、测量坐标、非法输入及跨 actor 计算。
安装 IK 时，默认 FK 属性不能作为最终骨态；使用完整实际骨态，或先在新实体中验证 FK 回放再采样。
这些准备与校验适配器尚未接入正式演出循环；CPU 位置、静态表面后验与真实 GPU／连续演出分别验收。

`RecitalSpaceOwnershipTests` 与现有 Practice 测试覆盖打开失败／取消、关闭过程重入、
等待中的打开、旧入口回调、窗口重开及 R1／练习所有权切换，断言实际关闭次数和新会话资源仍有效。
必须另外验证真实空间已打开时切曲：旧模型消失、加载完成后新模型出现并跟随新音频位置，不能只测旧 runtime 停止。

`RecitalNativeProbeTests` 仅在显式设置 `R1_NATIVE_ASSET_PROBE=1` 时执行。
舞台探针直接使用内置人物和钢琴及独立导入合同；检测实际样本时钟、完整模型绑定、加载取消、重进和释放。
原生 USD 关节／形态寻址及材质渲染的其他探针仍需各自的冻结资源；跳过不算通过。
`RecitalNativePoseDiagnosticTests` 独立承载原完整姿态绑定诊断，使用 `-only-testing:HappyPianistAVPTests/RecitalNativePoseDiagnosticTests` 选择整个 Suite，
向 `xcodebuild` 进程传入 `TEST_RUNNER_R1_NATIVE_ASSET_PROBE=1`，并在被测 App 的 `R1CompletePoseDiagnostic.bundle` 放入原 `performer.usdz` 与 `spatial-assets.json`。
来源为本 Feature 研究的 `2026-12-06/native-room-lifecycle-v1/completed-batch-16/source-inputs/` 中
`04-performer.usdz`（SHA-256 `4b9a6ada82165c6db6ba7554d20f4b221ffd0ba409b0cd690485e0c3bfcb60cb`）与
`05-spatial-assets.json`（`3701fa061f37360e0967425201ec1d9aa5ea038cf2c6e6ff3cb785a200012e33`）。
同时从旧提交 `b370b6fb` 提取原独立合同至诊断 bundle 的 `native-import-contract.json`：

```sh
git show b370b6fb:Resources/App/R1NativeImportContracts.bundle/J8-warm-native-import-contract.json > "$DIAGNOSTIC_BUNDLE/native-import-contract.json"
```

`DIAGNOSTIC_BUNDLE` 指向上述诊断资源目录。原合同 SHA-256 为 `a9d38cc9abc25ddb774f2a9232d92ec918fa2a3dd9e5dcb817ba5221b3d5cb72`。
当前 App 合同已绑定新 CC0 钢琴；历史诊断继续使用其冻结合同，不能更换人物或钢琴身份。
准备与安装后分别核对实际 bundle 身份；原七份 `RecitalCompleteMotion.bundle` 测试资源保持原 SHA。
此入口只加载诊断实际消费的人物、空间绑定元数据和独立合同；13／19 帧、61 骨、8 组、118 权重、矩阵、坏形态原子性与弱引用释放门全部保留。
资源从已归档原件恢复，不重复提交生成的人物资产。
资源验证须保留源与 USD 哈希、全部 POSITION／NORMAL 形态、组合权重、蒙皮与非均匀比例的实际结果。
关节或形态属性读回只证明状态，不能代替 GPU 输出；`visualBounds` 也不能证明形态后的可见几何。
历史 USD 控制器探针须实测 `startsPaused`、速率零与往返 seek；当前正式人物路径直接写完整帧，不能用该探针代替验证。
当前路径还须在实际 Scene 中验证暂停／跳转、代次取消和退出后的实体／形态资源释放。
实际导入可能合并重复顶点，应核对展开后的三角面角点和世界矩阵，不能要求导入器保留源顶点数量。
两音合成夹具只用于时钟与生命周期；完整曲目、人物动作、渲染质量和真机预算仍须独立验收。
不得删形态或网格、隐藏 Metal 编译错误、抬高部署版本，或放松几何阈值使探针通过。
当前 J8 PBR 的部分 Metal 管线仍报 31-buffer 限制；整体人物可见不能证明每个 primitive 或 pass 正确。
同一 J8 MeshResource 重复取得 contents 已实测产生持续内存增长。
当前人物加载通过独立固定的完整导入合同和实际公开绑定检查避免这次读取，不能删除资源身份校验。
新增探针覆盖独立合同缺失／损坏／错误 SHA／重复、归档自行改写资源 SHA、
真实绑定改变后的拒绝与恢复，以及原生关节／形态权重的完整写入和多次加载释放。
内存探针记录物理占用及弱引用，不自动证明设备预算；仍须连续 Scene、音频和真机复验。
完整曲目等待超时时保留实际状态与分阶段耗时，区分谱面准备、归档和音频加载，不用增加等待替代修复。
GPU 管线、完整人物演出及长期资源预算仍须在当前系统基线上分别验收。
从实际曲库选定曲目进入唯一欣赏 Volume，检查人物与钢琴完整可见、无建筑布景、无额外控制窗。
移动头部或 Volume，核对实际渲染和 Ornament 操作；检查俯视及尺寸变化时无底板虚线；验证缩略／真实大小、窗口尺寸受限、绘制余量未获准或变化时的完整显示与实际比例。通过 Roamer 改变头部位姿，从全身、双手、脚部观察同一固定舞台；不因观察位置改变而重新加载模型或重置音频。
选曲匹配实际谱面字节，无同版归档时仅显示静态预览；切曲及关闭后不得保留旧人物、乐谱或音频。

钢琴原生资产回归使用 Blender 执行 `Tools/Performer/tests/test_piano_asset.py`，
加 `--python-exit-code 1`；检查真实包、局部动作坐标、坐垫支持面与逐字节装配。
人物 GLB 的原有材质辅助验证见 `Tools/Performer/tests/test_recital_glb_support.py`，
`Tools/Performer/tests/test_recital_performer_assets.py` 检查完整人物与原生钢琴输入的冻结、缺失、中途变化和空间描述发布契约。
真实资产须独立核对材质、原生画面及连续动作，离线生成成功不代替演出验收。

必须从实际曲库入口进入 Recital Volume，验证所选曲目的按钮可见、候选身份、选曲、播放、暂停、进度拖动、重播及关闭。
日常开发按[证据选择与录像](#证据选择与录像)使用 `roamer`；完整演出最终验收必须记录同版人物、钢琴、乐谱、动作与声音的整曲连续音画及资源采样，
核对音视频轨、采集路由和同步证据，并可正常选曲、控制播放、切换观看位置和退出。
原生全曲不能使用旧轨迹、临时补造动作或虚构数据跨过失败区间；局部研究与技术探针必须保持其实际范围。
若使用开发候选，须固定其 score/plan/performance/audio 及人物、rig、钢琴、几何、动作哈希并明确质量限制。
通过实际截图、AX、状态和资源读回核对 Volume 与 Ornament 可见、退出与重新进入、系统关闭／前后台、窗口重开及旧回调不干扰新资源；
只有需要观察连续转场或时序的部分才另录短片。
记录原生空间稳态帧开销、单个在途时钟请求的延迟、切换峰值内存和资源释放；短 SDK 探针不能替代整曲演出。
Simulator 录像不能证明专业音乐质量、完整人物动作、RealityKit 空间体验或真机时延；不能将基础播放链通过写成 R1 完成。
AVAudioEngine 的运行时告警应保留并追查实际调用与响应，不通过隐藏 checker 或修改 QoS 使报告变绿。

### 示范手 Gate

`HandMotionCorpus/manifest.json` 覆盖音阶、琶音、密集和弦、重复音、大跳、跨手和 pause/range。
`PianoHandMotionQualityTests` 使用生产 88 键几何与同一 clip builder，
核对 fixture/occurrence coverage、P95 接触残差 ≤ 5mm、P95 时序误差 ≤ 50ms、
最大时序误差 ≤ 100ms、单位四元数及无 collision 降级。
专项测试另覆盖首击准备、held contact、过渡及 renderer 生命周期。
这些是现有自动化阈值，不代表完整虚拟演奏者、真实网格接触、舒适度或音画同步已达标；
资产失败时仍需验证对应键面引导可见。

## 证据分层

| 层级 | 能证明 | 不能替代 |
| --- | --- | --- |
| 单元/组件测试 | 规则、模型、输入输出、事务、渲染约束 | 完整平台生命周期与真实设备 |
| Simulator 集成 | target、场景生命周期、权限模拟、资源契约、用户路径 | 真机追踪、延迟、音画同步、舒适度 |
| 离线模型与资产检查 | 模型几何、资源身份与显示诊断 | 原生 RealityKit、真实曲谱、手部与音频 |
| Vision Pro 真机 | 真实输入输出、空间尺度、遮挡、稳定性、帧时间、延迟与恢复 | 专家审美及学习效果 |
| 钢琴家盲评/教师研究 | 表演质量、评估一致性、指导前后改善与迁移 | 软件正确性 |

真机按设备、OS、route、score revision、calibration 记录 p50/p95/p99 latency/jitter、
miss/false-positive/stuck-note、断连/中断/route change 恢复，以及实际空间操作与音画同步。
无可靠同步、tracking 或 onset 的样本标 insufficient，不计为 miss。
只保留授权的聚合证据，不导出原始 MIDI、音频、手部帧、序列号或绝对路径。

专家评价在收样前冻结 rubric、随机化 sample；教师标注至少两名独立盲标；
coaching 研究冻结目标、before、action、完成条件、对照和练习剂量，并报告迁移与副作用。
具体专业能力 Gate 见[质量边界](piano-performance-quality.md)。

## 已有证据及缺口

- 2026-09-30：visionOS 27.0 Apple Vision Pro Simulator 1033 项测试，1022 通过、11 失败；
  失败集中在手部/rig、local sampler 与示范手；Companion 相关测试无失败。
- 2026-10-05：同版本 Simulator 记录 1033/1033 通过，包括示范手约束、transport restart 与虚拟琴空间手势。
  这是历史记录，不能当作当前 HEAD 的新一轮测试。
- 2026-12-05：源提交 `b39c0ea7`，Xcode 27.2，visionOS 27.0 Simulator 独立 package scheme 测试通过；
  xcresult 总计 238 项通过、0 失败、0 跳过（含参数化测试的 244 次运行）。同日浏览器原型 17 项测试、类型检查及构建通过；
  构建提示部分 JavaScript chunk 体积较大；这些结果不等于完成浏览器视觉或性能验收。
- AI 服务、语义质量和流式生成实验：见 [AI 陪伴](ai-companion-requirements.md)。
- 专业语料的 `ProfessionalCorpus/manifest.json` 包含四项缺少合法样本的 blocked 记录；
  真机、钢琴家盲评、教师标注和 coaching 研究的证据状态见[质量边界](piano-performance-quality.md)。
  私有资源缺失或跳过的测试不能计为资源集成通过。

每次验证记录 commit、SDK/OS/设备、命令及退出状态、适用条件与覆盖、
fixture/score/calibration revision、失败复现、逐项未测原因与影响、补验方式、证据位置。
