# 独立钢琴骨架

不依赖林秋、旧人物、外部模型或 App。Blender 文件里只有可编辑的骨架、骨段标记、参考键盘和一段原创有声示范，没有人体蒙皮。

打开 `PianoSkeleton.blend` 后按空格播放；青色是左侧，橙色是右侧。
时间线标记可定位双手和弦、黑键以及右脚的两次踩放。
隐藏 `Keyboard · bench · sustain (reference)` 集合可独看骨架。
编辑时选 `PianoSkeleton`，打开视图叠加并切到 Pose Mode。

键盘按 MIDI 21–108 排列；白键和黑键绕各自枢轴下压，右脚以前掌贴实际踏板、后跟留在地上。
`rig.json` 记录米制坐标、层级、键位和示范采样，动画存在 `.blend` 中。
`Demo.wav` 是同一示范的合成音，`.blend` 已内嵌一份，不需要另找音源。
这不是通用曲谱求解器；验证范围限于随包示范、采样骨长、指尖、键床及脚踏板，不等同于整段手掌或骨段连续碰撞证明。

## 重新生成

从脚本所在目录，用 Blender 5.1.1 输出到一个不存在的新目录，不覆盖旧文件。

```sh
blender -b --factory-startup --python-exit-code 1 --python build.py -- OUTPUT
blender -b --factory-startup OUTPUT/PianoSkeleton.blend --python-exit-code 1 \
  --python verify.py -- --render
```

第二条命令从保存的文件重新加载，写出 `Verification.json` 和舞台、双手、踏板的截图。
生成的模型和音频不提交到源码仓库。

Mac App 的骨架是[林秋关节的实时显示](../../../docs/configuration.md#mac-recital)，不从这个 Blender 示范导入。
