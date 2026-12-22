# 配置与运行环境

## 原生 App

`HappyPianist.xcodeproj` 提供 Vision Pro 与 Mac 两个宿主。工程使用 Xcode 27.2 和 Swift 6，共享包以 SwiftPM 6.2 为基线。
运行 `make doctor` 检查命令行工具；App 操作见[欣赏演奏](recital.md)。

### Vision Pro

日常验收只在 [Mac App](#mac-recital) 进行。下述流程只在明确恢复 Vision Pro 验收后使用，基线为 visionOS 27.2。
Vision Pro App 与共享包的最低部署目标仍是 visionOS 26.0，这只是构建配置，不代表已验证或承诺旧系统兼容。
不为兼容验收下载、安装、创建或启动旧版本 runtime／Simulator，也不将旧系统列为待补测试。
变更验收基线或最低部署目标须由用户明确决定。
App target 当前默认 actor 隔离为 nonisolated，需按实际类型及调用边界判断隔离，
不能假设整个 target 都在 MainActor。具体 SDK、签名和依赖以 Xcode 与 SwiftPM 配置为准。

```sh
make destinations
xcrun simctl list devices available
make run:simulator SIMULATOR_ID='<27.2 Simulator UDID>'
```

从 visionOS 27.2 分组选择现有 Apple Vision Pro 设备的 UDID，替换上述占位符。
Makefile 默认按可用设备顺序选择，不能保证选中目标 runtime；
模拟器构建、运行、测试及日志命令须显式传入已核对的 SIMULATOR_ID。
缺少目标设备时报告，不为本项目安装或启动旧系统。
使用 `make help` 查看构建、运行、日志及配置覆盖选项；
真机须已配对并具备相应签名与权限，使用 `make run:device DEVICE_ID=<udid>`。
测试命令和证据要求见[测试](testing.md)。

Makefile 与 Xcode 共用默认 DerivedData，测试报告默认位于 `.build/TestResults`。
并行任务不要争用同一构建产物和结果目录。

<a id="mac-recital"></a>
### Mac 构建与本机安装

需要 macOS 27.2 或以上和[本机资源](#资源与权限)。在仓库根目录构建签名的 `HappyPianistMac` Release 产品，
不启动模拟器。默认只装配主模型；要加入备选模型，先[生成 Mac 模型清单的输入文件](#mac-models)。

```sh
build="$PWD/.build/mac-local-release"
app="$build/Build/Products/Release/HappyPianistMac.app"
xcodebuild -project HappyPianist.xcodeproj -scheme HappyPianistMac -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$build" build &&
  codesign --verify --strict --deep "$app"
```

构建及签名检查都成功后，在同一终端安装：

```sh
bash Tools/Build/replace-mac-app.sh "$app"
```

替换脚本只退出正式安装实例。核对签名与 App 标识后，它完整替换 `/Applications/HappyPianistMac.app`、重开新版并打印旧包备份路径，
不重置设置，也不混用新旧资源。安装后按[测试入口](testing.md#运行入口)验证行为。

## 资源与权限

构建前准备私有 `Resources/`：图标、音源、钢琴、模型、舞台配置及绑定。Git 不跟踪这些资源，也不会下载或恢复它们。
Mac 编译 `Resources/App/MacAppIcon.icon`；Vision Pro 使用 `Assets.xcassets` 中的 `AppIcon`。

人物与钢琴只装配[舞台清单引用的文件](#选择研发舞台)，不打包源 Blend、曲谱或动作。曲目文件从[用户授权的曲库](recital.md#曲谱资源库)读取。
私有资源缺失造成的构建失败、测试跳过或降级不算验收通过。
手部建模素材见[导入验证](testing.md#手部建模素材)；记谱字体由 [PianoNotation](../Packages/PianoNotation/README.md) 管理。

## 舞台与模型

### 选择研发舞台

Mac 和 visionOS 默认都读 `Resources/Performer/LinQiu/stage.json`。
研发构建可用 `R1_STAGE_CONFIGURATION` 以绝对路径选择另一份舞台；不必修改项目的默认值。
清单中的资源路径相对于 `R1_STAGE_ASSET_ROOT`，默认为仓库根目录。
选定舞台或更改资源引用后，在清单旁生成 `.inputs.xcfilelist`，供 Xcode 沙箱读入：

```sh
profile="$PWD/Resources/Performer/LinQiu/stage.json"
python3 Tools/Build/install-recital-stage.py --source-root "$PWD" \
  --stage-configuration "$profile" --write-xcode-inputs
```

自选舞台在 `xcodebuild` 末尾的 `build` 前加 `R1_STAGE_CONFIGURATION="$profile"`。
用外部资产根时，生成输入表用 `--asset-root`，构建时传同一路径给 `R1_STAGE_ASSET_ROOT`。
构建产物的舞台位于 `Contents/Resources/R1Stage.bundle`。

| 配置内容 | 行为与边界 |
| --- | --- |
| `performer` | 引用原生模型、源身份、实际骨数、许可及独立原生导入合同。有 `rig` 才能求解腕臂和手指；`calibration` 引用的文件含 `sustainFoot` 才驱动足部。两项可分别配置；静态模型不发布骨骼动作。 |
| `performer.seating` | 可选的角色坐姿标定。用整数毫米指定 `depthOffsetMM`（−250 至 250，负值向琴）和 `seatHeightMM`（350 至 600，琴底坐标中的座面高度）。省略时保持资产制作时的凳位和座高。 |
| `piano` | 引用原生模型与同版键盘／键程／踏板／琴凳几何；音乐规划、琴键与踏板回放核对同一几何身份。 |
| `presentation.scale` | `(0, 1]` 的预览目标比例，同时缩放人物和钢琴。默认舞台填 `1`；系统若限制真实大小，界面报告最终比例。 |
| `presentation.yawRadians` | `[-π, π]` 的整体朝向，默认舞台填 `0`；窗口居中与尺寸适配不覆盖它。 |

<a id="performer-import"></a>
### 内部替换演奏模型

用同版 USDZ、[原生导入合同与标定](../Tools/Performer/README.md)生成舞台清单，再按上节构建。
坐姿按实际髋位、大小腿与足底标定，落座点应从坐垫前缘量起约 1/3–1/2；不按总身高套凳位。
改座高保留凳脚基面、凳面前后尺寸以及键盘与踏板位置。
用[宿主测试](testing.md#mac-motion-host)验证实际导入、静姿和相应动作。更改物理输入时按[动作合同](architecture.md#native-motion-contract)重验，不能只改动作身份。

<a id="mac-models"></a>
### 配置 Mac 曲库模型

要在曲库下拉中加入备选模型，创建本机清单 `Resources/Performer/mac-models.json`。
例如已准备好[林秋双手](../Tools/Performer/README.md#林秋双手)时：

```json
{
  "version": 1,
  "configurations": [
    "Resources/Performer/LinQiuHands/stage.json"
  ]
}
```

各路径相对于 `R1_STAGE_ASSET_ROOT`；模型 ID 不重复，主模型与各备选必须使用同版钢琴和几何。

```sh
models="$PWD/Resources/Performer/mac-models.json"
python3 Tools/Build/install-recital-stage.py --source-root "$PWD" --model-list "$models" --write-xcode-inputs
```

然后在同一终端的 Mac 构建命令中，在 `build` 前加 `R1_MAC_MODEL_LIST="$models"`。
仅装配主模型时不指定该参数，或使用 `configurations` 为空数组的清单。
如果下拉里仍只有主模型，先确认构建用了该参数、输入表已更新，且打开的是这次构建安装的 App。

## 钢琴音源

Xcode 打包本机 `Resources/Audio/` 中的 YDP Grand Piano 及随附许可，不下载音源。
来源与许可见[第三方资源署名](third-party-assets.md)，采样和时钟见[音频数据流](architecture.md#r1-欣赏归档与播放)。
