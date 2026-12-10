# 数据流

本页记录曲谱、声音、演奏观察和空间表现如何共享事实，避免不同模块各自解释同一曲目。

<a id="target-music-flow"></a>
## 目标音乐数据流

不同来源应进入统一的音乐语义与演奏体系，而非分别维护完整的看谱、播放、琴键和动作系统。
本节是[长期架构](architecture.md#target-architecture)的数据契约；后续各节描述当前实现。

```text
MusicXML/MXL → MusicXML → 原始文档 → 上层语义适配 → 书写事实
SMF → MIDIFile → 原始演奏事件 → MusicTranscription → 书写事实

书写事实（MusicCore） → PianoNotation → 静态乐谱

书写事实 + 源演奏指示（MusicXML）或原始演奏事件（MIDI）
  → 产品演奏准备
  → 书写事实与实际演奏事件的身份映射 + 唯一演奏计划
  → 按当次权威播放时钟同步声音、琴键、乐谱跟随与人物动作
```

箭头表示数据流向，不是 package 编译依赖；MusicCore 提供语义模型，不是拥有可变播放状态的中心服务。
未来用户制谱、AI 作曲等来源可直接构造通用音乐语义，无须先生成临时 MusicXML；不代表当前已开放对应入口。

| 事实层 | 所有权与不可破坏的边界 |
| --- | --- |
| 原始格式事实 | MusicXML/MIDIFile 忠实解析各自规范；原始文件和事件、书写属性、精度及身份保留，派生结果不能覆盖原始来源 |
| 书写音乐事实 | MusicCore 表达通用音乐语义，由上层转换或记谱推断构造；推断必须注明来源、算法和不确定性，不能冒充原谱 |
| 实际演奏事实 | 产品根据来源建立唯一演奏计划；MusicXML 需要解释书写语义及演奏指示，MIDI 保留原始 note-on/off、力度、控制器和时序，不以视觉量化重新解释原始演奏 |
| 物理执行与呈现 | 指法、键盘接触、动作与谱面几何各按自身职责派生；记谱不决定播放，物理冲突不静默删除音符或改写演奏；实际音频、琴键、乐谱跟随与人物以同版事件映射和当次播放时钟同步 |

书写音符、原始事件、演奏 occurrence、物理击键和绘制几何不是同一种事实。
例如一次 MIDI 演奏事件可能映射多个跨小节书写音符，同一原谱音符也可能因反复出现多次。
用稳定身份与显式映射连接这些事实；独立持有有不同含义的模型并不等于重复维护同一事实。
静态记谱只依赖书写模型与显示约束，可选演奏 overlay 仅用于关联实际播放，不要求构造演奏计划。
导出反向通过各格式的写入边界，分别保留书写或演奏语义，明确无法逆推的信息；不让渲染引擎承担文件转换。

## 曲谱与参考演奏

```text
MusicXML / MXL → Library 导入事务 → PracticePreparationService
→ ScorePerformancePlan + measure spans
→ steps / notation / guide / playback / key contacts
→ fingering plan → hand motion clips → RealityKit
```

- 正式练习目前只接受 `.musicxml`、`.xml`、`.mxl`。
  MIDI 设备事件、录音与 MIDI 导出已存在，但不等价于任意 MIDI 文件导入为正式练习曲谱。
- PDF／扫描文件不直接生成正式演奏计划；网页原型可展示原始 PDF 谱页。
  OMR（光学乐谱识别）目前采用外部本地工具试验，输出须校正声部、节奏、连音线与反复，
  再以新的来源身份进入同一 MusicXML/MXL 准备链及完整演出验收。
  实测差异、工具选择和未覆盖条件见[曲谱说明](../website/prototype/scores/README.md#pdf扫描谱与-omr)；不阻塞已有曲目的演出。
- 外部 MusicXML/MXL 在导入持久化前验证普通文件和大小；MXL 另验证 archive 路径、条目数、
  解压大小和压缩比，读取压缩谱面时重复归档校验。`parse(data:)` 接受已取得的字节，不能替代文件入口校验。
  普通 note/rest 需要标准 written note type，非 grace note 必须有显式 duration；
  整小节休止按谱面语义处理。
- 共享解析器按 XML 编码规则识别真实根元素，支持 UTF-8/UTF-16 的 partwise、timewise 及 MXL；
  长文件头、中文和 CDATA 不通过截取字节猜测。作品名、乐章名与显式 composer 署名保留在运行期谱面模型，
  经分谱筛选和反复展开传递。MXL 容器按展开元素名读取入口，等价的默认命名空间和前缀写法结果一致。
  R1 候选优先显示乐章名、其次作品名，缺失时才用文件名；
  不从声部署名推断整曲作曲者，也不改写曲库或练习进度的持久化元数据。
- 独立 MusicXML parser 不归并或选择钢琴；Practice 显式分类 logical instruments、选择一个乐器并按成员 part 筛选原始谱面，再根据选择传入上下谱表角色与手别建议。原始 `MusicXMLScore` 不持有产品分类结果。
  preparation 保留 song identity、score revision、source/performed order、所选 logical instrument 与手别来源，从同版谱面生成 tempo、pedal、velocity、奏法和 timing，构造唯一 `ScorePerformancePlan`。
  无法完整展开演奏顺序时记录 applied order 和 approximation，不伪装为已完整展开；歧义乐器选择须明确失败。
  没有可演奏 steps 或 measure spans 就返回 typed failure，不能伪造小节或另建 legacy 练习模式。
  拆为两个 part 的钢琴复用规范化阶段的上下角色，分别提供右／左手默认值；初始休止不抹除角色。
  显式指法手别进入同一计划并保留原来源，冲突不由自动分配掩盖；不改写源 staff、voice 或音符身份。
- 符头形状、填充及括号、临时记号和提示／编辑属性随书写音符事实保留，经分谱筛选、反复展开及记谱投影传递；
  PianoNotation 按适用符号和实际字体度量绘制，括号及方括号与字形使用同一几何。微分音显示不意味着可由标准钢琴精确演奏；未支持的符号继续记录明确 fallback。
  延长记号保留源音符、元素序号、八类形状、朝向与可见性；反复后按 occurrence 关联，隐藏记号不绘制，延长时长仍独立由产品解释。
  常用颤音、回音及回旋音以原谱元素和位置确定字形，按 occurrence 附着；隐藏记号保留书写事实，不改变演奏解释，未支持的复合装饰音保留明确诊断。
  休止符的 display-step/display-octave 是独立书写位置，不是演奏音高；布局按有效谱号换算，谱外全、二分及二全休止使用对应加线字形，整小节休止及其附着记号共用横向中心。
  倚音斜杠保留书写属性，按反复后的音符身份附着于实际可见的符干，独立符旗与符杠组共用上下朝向对应的字体字形；斜杠本身不修改倚音演奏时值。
  cue 音符保留书写音高、时值、源身份和出现次数，但不生成演奏事件、不参与发声指法与演奏时序解释。`type/@size` 仅控制书写尺寸，显式值优先于由 grace/cue 决定的缺省值；尺寸不决定是否发声。PianoNotation 共用 full/cue/grace-cue/large 的字形比例（1/0.70/0.50/1.25），混合尺寸和弦共享符干轴；未知尺寸保留源令牌与诊断，采用上下文缺省尺寸。
  连音组分别保留图形 `tuplet` 与发声 `time-modification`；图形数字、时值单位、附点和括号由开始端的源事实决定，反复及视口裁切不重解释发声比例，隐藏数字不从结束端补回。 同侧嵌套层级在完整源区间准备阶段自内向外分配；独立内层组取最大深度，异侧及不可见标记不占层级，视口裁切不重新计算。
  非琶音端点保留原谱编号及可见性，按分谱、小节、书写起点及编号在源谱配对；同编号依文档顺序复用，孤端与非法令牌产生诊断。跨谱表与反复出现由书写身份映射到括号，横向位置预留实际符头和临时记号的左缘，不改变演奏起点。
  指法的书写可见性和属性独立于演奏指法契约；替换指法按同一位置的源顺序连接，备选指法加括号，反复出现拥有独立标记身份，不补造缺失的指号。
  显式符杠按源声部及普通音／倚音／cue 区分分组；羽状符杠的 fan 只改变已有次级符杠的间距，不增加符杠级数或修改演奏事件。按完整组的物理横坐标准备连续间距，支持中途转向与恢复平行，视口裁切保留原间距；非法或相互冲突的声明保留诊断。MusicCore 按实际经过的源和弦及连续书写时序关联显式符杠出现，跨小节不拆组，反复及不连续跳转不串组；隐藏成员仍参与组关联与羽状间距准备，但不生成可见符干。
- 播放、琴键高亮与接触时间线由计划单向投影；记谱同时保留书写谱面的 source facts 与演奏 occurrence 映射，
  不从 MIDI 播放结果反推谱面。渐强／渐弱方向在 MusicCore 保留独立端点身份、书写与播放 tick、范围和源样式；
  源端点按文档顺序、编号与范围统一关联；损坏端点混入正常区间时保留有充分关联证据的区间，歧义单独报告。反复／跳转展开绑定实际经过的区间，同一编号不能把不同原谱区间错误连接。
  内部反复保留仍经过的源发夹，跨端点边界的回跳分离关联；截断区间保留端点并报告缺失，不虚构力度曲线或完整发夹。统一配对后由 Practice 解释力度，由 PianoNotation 独立准备几何并裁剪视口，绘制不依赖目标力度或播放状态。原始样式保留；非法或超出滚动布局范围的几何属性使用合理默认值，逆序或坍缩的横坐标使用节奏锚点。实际 transport 是时间源，pause、seek、变速、范围、代次及 output reset 必须一致。
- 当前 `PianoFingeringPlanner` 已有有界确定性规划，保留可用的谱面指法并按琴键几何与时序计算。
  它对冲突、不可达或证据不足的指法给出未规划结果，不是已验证的专家级指法系统。

练习与欣赏共用的五线谱先按完整记谱投影和小节结构，在主 Actor 之外准备固定的间距、和弦、连线与记号。
当前视图只持有一份对应来源的准备结果；来源变化或退出时清理旧结果。
已取消的任务，以及来源或代次不符的迟到结果不能写回。
播放高亮、当前范围、调号／拍号、手模式、窗口尺寸和 guide tick 继续动态投影，不随每次时钟快照重复准备全谱。

固定谱号、调号和拍号按实际绘制的原生字体测量宽度。
滚动音符、连线和记号只绘制在固定表头右侧；正文在剩余区域内居中，音符间距与演奏时间不变。
极窄窗口没有正文空间时保留固定表头，不把正文压到表头上。

## R1 欣赏归档与播放

`RecitalArchiveLoader` 在非主 actor 校验归档路径、文件大小、SHA-256 与曲目身份，
manifest version 2 必须包含原始键盘几何及 SHA-256。
首次加载用原有 `PracticePreparationService`、同一 MusicXML、几何字节及记录的联合规划配置重建完整计划，
并与归档中的 `ScorePerformancePlan` 精确比较。
再次选曲时，可复用当前演出已成功准备的纯值；歌曲身份、完整源字节 SHA、导入文件、
全部准备选项（包括键盘布局）与完整计划必须相等。
每次仍重新读取并校验归档、音频及空间资源，不保留全局缓存；来源变化就重新准备。
关闭或载入失败后，当前演出清空，后续选择重新准备；取消与迟到结果仍受原有代次和资源交接约束。
物理击键、完整起音组、分段所有者、力度、手别、指法、机械区间、CC64、小节及时间须一致；不一致就拒绝演出。
R1 物理表采用 schema 3 / `r1-piano-physical-ownership-v6`：
同一键、同一演奏 tick 的多个逻辑起音共享一次物理攻击，`attackEventIDs` 完整分区所有逻辑起音。
该次攻击采用组内最大的来源力度，每个声部仍保留独立力度、记谱、解释后的时值和谱面身份。
显式手别或指法相互矛盾时拒绝，不能以合并物理击键抹去源约束。
Core 在准备返回前根据完整机械占位联合选择双手与指法；来源手别和原谱指法保持不变，
实际选择另存于物理表，默认谱表手别只作偏好。候选身份包含键盘哈希和完整规划配置。
浏览器、机械事件工具、MIDI／音频、接触及范围恢复消费这张物理表；
谱面继续消费完整逻辑音符。旧物理 schema 不能只改版本字段后沿用。
归档的音频哈希与实际采样率、声道、帧数也须一致，但这只能证明文件身份，音乐内容仍需独立听评。

`AutoplayTimelineTimeSchedule` 保留原有事件顺序和累计停顿，也支持查询无播放事件的小节、所有者或尾休止边界。
延长记号不再由导出与原生加载各写一套停顿映射。乐谱按实际 guide tick 定位，
调号、拍号和谱号统一经 `GrandStaffNotationContext` 从 MusicCore 的 `ScoreAttributeTimeline` 映射，练习与欣赏复用同一解释。
`ScoreNotationProjection` 持有不可变书写事实及可选 occurrence 关联；Practice 的 MusicXML/演奏计划适配器显式建立这些关联，静态看谱可独立构造书写音符而不生成演奏事件。PianoNotation 仅消费可选 `focusedHand`，不持有练习手别配置或状态。

原生音频以流式 `AVAudioFile` 播放冻结的完整演奏，`AVAudioPlayerNode` 的源样本位置是唯一运行时钟。
欣赏固定原速。谱面读取源样本位置扣除输出时延后的演奏位置；暂停、跳转和重播共用它。
界面只定期读取快照，不累加另一套墙钟。琴键和空间生命周期已有实现；
同版完整人物轨迹、材质与全曲联合演出仍未通过验收。

## 空间表现

```text
真实琴校准 / 虚拟琴几何 + transport/key contacts + fingering
→ 手部 clip builder → motion player → 示范双手 / 逐键引导
```

- 琴键几何与键盘坐标是接触、摆放和显示的共同契约，不维护独立假键盘。
- 示范双手使用 `Packages/RealityKitContent/generate_piano_demonstration_hands.py` 生成的左右手 USD 资产；
  rig 验证 21 关节与 rest pose 后加载。荧光用户手使用独立的固定容量 LowLevelMesh，
  不能与示范手 rig 或真实观测混用。
- 指法与动作规划不在主 Actor 做重计算；结果与曲谱版本、范围、手别、速度、键盘几何和 transport generation 绑定。
  clip 需验证首击前准备、held contact、接触残差、过渡及碰撞；只抑制实际成功呈现的音符，
  缺资产或动作不可靠时保留对应键面引导。
- ARKit 骨骼快照属于真实输入边界。缺失、拒绝或不完整时不得造证据；
  Simulator 合成姿态只可用于渲染。空间点击可直接发声，但不伪造手别、指法或接触。
- AI 虚拟演奏者目前由 AI schedule 驱动，不与示范双手共享完整人体 rig；
  详见[架构](architecture.md)和[AI 陪伴](ai-companion-requirements.md)。

## 用户演奏与指导

```text
platform adapter → typed PerformanceObservation → matcher / alignment
→ capability-aware assessment → MusicalIssue → one CoachingAction → source-measure facts
```

- MIDI、定向麦克风、手部接触保留各自 capability、时钟、置信度和 unknown；系统／AI 播放、
  旧 generation 与后台事件不能成为用户 observation。
- `PracticeStep` 是即时判定单位，source measure 是学习事实的持久化单位；
  alignment、逐音 evidence、target profile、MusicalIssue、coaching decision 与复测关联仅存在于运行期。
- 未观察、低置信度、insufficient 和 degraded capability 不能改写成错误。
  一次指导选择一个具体范围、目标和完成条件，再用新一轮观察复测；评价边界见[质量](piano-performance-quality.md)。
- 结束会话按所有权失效输入、停止输入与输出、关闭录音、flush 业务事实并 finalize；
  保存未成功时不得把返回当成功。保存、恢复与隐私规则见[存储](storage.md)。

AI 创意响应不参与谱面真值或用户评分；其真实播放、让位、代次及失败处理由
[AI 陪伴契约](ai-companion-requirements.md)统一维护。
