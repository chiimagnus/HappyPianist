# Python 后端工作区

Aria 提供网络音乐生成，Qwen 提供实验型陪伴决策。两者都是可选的电脑端服务，
不是原生 App 的启动或普通练习依赖。新增研发暂缓至 R3。
产品行为、协议、质量预算及研究证据见 [AI 陪伴](../docs/ai-companion-requirements.md)。

需要 Python 3.11+、`uv` 和对应模型资源。下面的命令均在仓库的 `python_backend/` 目录执行：

```sh
cd python_backend
```

启动服务、自检与实验使用各自终端，但工作目录相同。
连接 Vision Pro 时使用可信局域网；服务使用 HTTP，不应暴露到公网。

## Aria 音乐生成

权重不随仓库分发。将
[model-demo.safetensors](https://huggingface.co/loubb/aria-medium-base/resolve/main/model-demo.safetensors)
保存到 `aria/hf/model-demo.safetensors`。
已验证的历史权重 SHA-256 为
`e747f107204e47d91f06d87c1830cfc90293be5bd7cd154e2ba1c7b4ef232d8b`。

网络受限时可选择 HF Mirror 断点续传：

```sh
mkdir -p aria/hf
curl -L -C - -o aria/hf/model-demo.safetensors \
  https://hf-mirror.com/loubb/aria-medium-base/resolve/main/model-demo.safetensors
```

安装依赖：

```sh
uv sync --project aria_server
```

按实际硬件选择一种推理引擎，不自动回退：

```sh
# Apple Silicon
uv run --project aria_server python scripts/aria_server.py --engine mlx --host 0.0.0.0 --port 8766
# NVIDIA CUDA
uv run --project aria_server python scripts/aria_server.py --engine cuda --host 0.0.0.0 --port 8766
```

在另一终端进行本机自检：

```sh
uv run --project aria_server python scripts/aria_server_smoketest.py --host 127.0.0.1 --port 8766
```

自检成功后，在 AVP 练习设置的即兴对弹中选择 Aria 网络后端并允许 Local Network 权限。
服务协议及失败行为见 [AI 陪伴](../docs/ai-companion-requirements.md#后端)。

## Qwen 陪伴决策

当前固定使用 Windows + NVIDIA CUDA 和本地 `Qwen3.5-0.8B-NF4-4bit` checkpoint。
安装依赖：

```sh
uv sync --project qwen_server
```

首次准备模型：先将官方 `Qwen/Qwen3.5-0.8B` 下载到 Hugging Face 本机缓存，再执行：

```sh
uv run --project qwen_server python scripts/prepare_qwen_4bit.py
```

成功后服务只读取 `.models/qwen3.5-0.8b-bnb-4bit/`，不会加载 BF16 原模型；
已有目标目录时准备脚本拒绝覆盖。未完成的量化结果须先确认实际状态，不反复覆盖有效权重。

启动服务：

```sh
uv run --project qwen_server python scripts/qwen_server.py --host 0.0.0.0 --port 8767
```

在另一终端进行本机自检：

```sh
uv run --project qwen_server python scripts/qwen_server_smoketest.py --host 127.0.0.1 --port 8767
```

在 AVP 的「即兴对弹」设置中选择 Qwen3.5-0.8B 实验型陪伴决策后端。
它与音乐生成后端独立选择，CUDA、checkpoint 或协议不满足时显式失败，不切换其他模型。
本机自检仅验证服务接口，不证明产品时限或真实音画同步。

## 陪伴决策实验

恢复 R3 研究时，使用已授权的 MAESTRO、POP909 MIDI 语料和版本化 Stage A manifest
（`tests/fixtures/companion_stage_a_manifest.json`）。
默认语料位于 `.datasets/maestro-v3/extracted/maestro-v3.0.0` 与
`.datasets/pop909/extracted/POP909`；实际位置通过脚本参数指定。

语料索引、Stage A 与服务级 E2E 的客户端需要 `mido` 等 MIDI 依赖，
使用 `aria_server` 的 Python 环境，而非只安装模型依赖的 `qwen_server` 环境。

```sh
uv run --project aria_server python scripts/companion_acceptance_corpus.py --help
uv run --project aria_server python scripts/companion_semantic_benchmark.py --help
uv run --project aria_server python scripts/companion_service_e2e.py --help
```

先准备或核对现有语料索引，再连接已启动的 Qwen 服务运行固定 Stage A；
E2E 还需 Aria 服务与 Stage A 结果。默认输出位于 `.outputs/`。
若服务在另一台电脑，使用各脚本的 host/port 参数指定其局域网地址。
不要为通过 Gate 临时调整固定 corpus、样本或阈值。
研究条件、历史结果及未决问题见[研究证据](../docs/ai-companion-requirements.md#研究证据与未决问题)。

## 故障排查

| 现象 | 检查 |
| --- | --- |
| 找不到服务 | 同一局域网、监听地址、端口、防火墙、Bonjour `_lpduet._tcp` 和服务身份。 |
| Aria checkpoint missing | 提供权重文件，或通过 `--checkpoint` 指定实际路径。 |
| Aria CUDA 不可用 | NVIDIA 驱动与 PyTorch CUDA 构建是否匹配。 |
| Qwen checkpoint 缺失 | 按上述步骤准备本地 4-bit 模型。 |
| Qwen CUDA 不可用 | NVIDIA 驱动与 qwen_server 的 PyTorch CUDA 构建是否匹配。 |
| 实验脚本缺少 mido | 使用已安装依赖的 aria_server 环境。 |

`aria/` 下的 [README](aria/README.md) 为第三方上游项目说明，不是 HappyPianist 的服务启动指南。
