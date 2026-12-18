# 曲库外整谱拒收：同键复奏与持续声部分开

两份公开开发谱，不是 T23 盲谱。未生成新动作、未改正式计划或声学事件。

- 《致爱丽丝》：14 个写定单音震音，共 77 次精确零 tick 的待复位。66 次在原震音内部；9 次接下一书写震音，2 次接普通同键音；这一段没有踏板覆盖。只根据同一震音 ID 不够，不能把原因写成「少于 80 毫秒」：当前 `PianoMechanicalContactTimeline` 已按比例处理小于 80 毫秒的正间隔。
- 《第一阿拉伯风格曲》V5：46 条旧诊断归至 15 个过渡。10 处相邻负间隔，4 处是无其它持音者的零间隔；另一处虽有相邻正间隔 2.6 秒，更早的另一声部音仍应延续 0.4 秒。全谱未写 CC64。第 34 小节原来的跨谱表圆滑连线错配已另行修复；改后两声部实际仍重叠 0.2 秒，不再用缩短原音回避。同一个键不能仅检查它最近的一次击键。

[Askenfelt 与 Jansson 对真实三角钢琴机芯的观察](https://www.speech.kth.se/music/5_lectures/askenflt/timing.html)说明部分回升可以让击弦重新就绪且不制音；不能把其行程、时间或结果直接套到当前琴。舞台 `GrandPiano.applyMechanics` 已按键深及踏板分别抬制音器；这是视觉几何，未模拟击弦机芯复位，也不是音响证明。若研究这个方案，原谱、各声部、MIDI 的开始／结束和真实踏板均不动；另在同一绝对时钟独立证明键回升、机芯复位、再次下压，以及需要继续响的音确实未被制音。`ScorePerformanceTimeline` 目前用 `physicalReleaseTick` 生成 NoteOff；单改这个值得到的不是「声音不变」。正式门保留，缺真实证据就明确拒绝。已有同谱六音实验中，提前 80 毫秒结束声音的对照能产生 MIDI，但不是等效方案。

本机冻结回执（相对研究根 `.build/r1-t22/`）：
- `release-review/written-rhythm-timing/cli/beethoven-next-gate.json`，SHA-256 `43428c304b1cddbb57d963542b1c1b84eec16f4c2cc9b7f236b313c64717e1a9`。
- `debussy-remaining-key-audit/receipt.json`，SHA-256 `6fd463bfecf8abf786b23d8e76682c891e48c02d344d96d2d913752a15611571`。
- `release-review/slur-timing-root/v5/independent-v5.log`，SHA-256 `300b9a26999615ac9e67f3614089e91e43b5bb1ae3bc1431683cbea8dfdef2e1`。
