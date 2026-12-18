# Rain：按角色标定的直立坐姿

[同机位原生对照](comparison.png)左为现有发布资产，右为重新标定的静态候选。
旧姿势靠前大腿与凳缘接近来满足坐垫间隙，背部依然前倾。
前移琴凳 8 cm 的中间候选虽已直立，左右后坐区仍在坐垫前缘约 2–3% 处，因此没有采用。

## 同版实测

固定 Rain 原始 1.623 m 身高、实际钢琴、键面和踏板。
在作者 rig 上移动骨盆、调整骨盆俯仰并把肩部中心回到髋上方，
分别对照腿部、鞋底、踏板、手与琴键。没有缩放人体骨架。
最终网格中，大腿和小腿两段约为 388 和 391 mm；
身高相近的不同人物也须使用自身腿长与实际静坐几何，不照搬 Rain 数值。

| 量 | 原位 | 静态候选 |
| --- | ---: | ---: |
| 琴凳沿琴深位移，负值向琴 | 0 mm | −170 mm |
| 座面高度 | 480 mm | 440 mm |
| 骨盆至双肩连线的前倾 | 19.77° | 接近 0° |
| 左／右后坐代理点距凳面前缘 | — | 38.5%／38.3% |
| 左／右后坐裤面的最近垂直间隙 | 34.1／36.7 mm | 1.4／7.3 mm |
| 裤面与实际坐垫相交三角对 | 14 | 0 |
| 双手离键面、鞋底离地、右鞋离踏板 | 约 4／1／1 mm | 约 4／1／1 mm |

后坐代理点来自髋头后、低于髋头的真实外裤面，在坐垫有限三角面上垂直测量。
不是裸臀接触、受力分布或运动中的滑移证明；右侧仍有约 7 mm 分离。
扫描 7,200 组目标座高、凳位及人物摆位；18 组进入全读回，15 组通过本次静态筛选。
所选 USDZ 在 RealityKit 读回 393 个骨骼；Mac 与 visionOS 27.2 模拟器的实际 App 均可载入候选舞台。
原样数值、基线和冻结资产身份见 [receipt.json](receipt.json)。

## 复现

在仓库根目录用 Blender 5.1.1 和同版源运行，不覆盖默认资产或已存在的构建输出：

```sh
probe="$PWD/.github/features/r1-recital-performer/research/2026-12-18/rain-seating/fit-seat.py"
mkdir -p "$PWD/.build"
trial="$(mktemp -d "$PWD/.build/rain-seat.XXXXXX")"
blender=/Applications/Blender.app/Contents/MacOS/Blender
"$blender" -b --threads 5 --disable-autoexec Resources/Performer/Rain/rain-v3.4.blend \
  --python-exit-code 1 --python "$probe" -- "$trial/measures.json" --forward-bench
"$blender" -b --threads 5 --disable-autoexec Resources/Performer/Rain/rain-v3.4.blend \
  --python-exit-code 1 --python "$probe" -- "$trial/candidate" --export-static "$trial/measures.json"
```

用生成的 `candidate/stage.json` 作为 Debug 的 `R1_STAGE_CONFIGURATION`；
先按[舞台配置](../../../../../../docs/configuration.md#选择研发舞台)生成输入文件清单。
配置绑定该次生成物的 SHA-256，不应操作正式版或把不同导出的哈希混用。

## 尚未替换正式人物

候选改变了坐姿、绑定位和琴凳物理身份，未沿用已有动画。
模拟器显示「人物动作尚未完成」是正确行为。完整本机包保留既有舞台和研究动作。
要替换演出资产，须用新角色标定重新计算并对照连续触键、踏板、远端触达和身体运动；
当前未取得真机、其他角色或整曲动作验收。
