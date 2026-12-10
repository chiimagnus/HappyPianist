#!/usr/bin/env python3
"""离线装配已有 visionOS Debug 模拟器 App 的私有骨架预览副本。"""
import argparse
import ctypes
import hashlib
import os
import plistlib
import shutil
import stat
import sys
import tempfile
import zipfile
from pathlib import Path

BUNDLE_ID = "com.chiimagnus.HappyPianistAVP.R1SkeletonPreview"
EXECUTABLE = "HappyPianistAVP"
REFERENCE = Path("R1Recitals.bundle/SeedScores/R1Reference")
PACKAGE = Path(__file__).resolve().parents[1] / "Resources/R1SkeletonPreview/r1-skeleton-preview.zip"
COMMON = {
    "R1Recitals.bundle/catalog.json": "0824bce61923be3e9cdf64186bdedaf1fb0dd7bef5ff2eb765839b33cca6d79a",
    "R1StageAssets.bundle/piano.usdz": "4569e052222ae33db608abe8804759857ddd27b4a8af0a35c9d2882fe4b14a36",
    "R1StageAssets.bundle/performer.usdz": "4b9a6ada82165c6db6ba7554d20f4b221ffd0ba409b0cd690485e0c3bfcb60cb",
    "R1NativeImportContracts.bundle/J8-warm-native-import-contract.json": "a9d38cc9abc25ddb774f2a9232d92ec918fa2a3dd9e5dcb817ba5221b3d5cb72",
    str(REFERENCE / "Gymnopédie n° 1.musicxml"): "9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085",
    str(REFERENCE / "Gymnopédie n° 1.wav"): "8e507b6dff5632fb6734240f625be62eeafefe1494be2c2d1ba56a119f292627",
    str(REFERENCE / "piano-geometry.json"): "0b5ba9383490c5744f547bcb27b5718e248c798d459b2f041839a984cd6d40de",
}
FORMAL = {
    "manifest.json": "93a1affe01c896b491c6c9471375c54a6e321a70b3bac06a44df67d90b851860",
    "plan.json": "23f2e8f49e04d591c530c318fd6f959ea45c3a3507187c54533ffd37f3b0def6",
    "performance.json": "8d7ca1ac5e5502566ffde6e848332d234892e7f21a1803a578b296c636cc93e3",
}
# 83ea07e4 的 COMPOSED 与已冻结 B，不能单独替换其中任何一件。
PREVIEW = {
    "manifest.json": (820, "745972e3858fdc3d6503ada4eed73f58cdbbd51da894af2d7b8ad278d9a69e98"),
    "plan.json": (2553829, "117bbb70f7ea43e097f3c402b2e42e8b009e8c4e2b14dbca02de09b1c76aac61"),
    "performance.json": (1480798, "4f97c56eb43c964c2fabfb58594a5ebc8c1707d2d531319e769ea3895f4e8017"),
    "R1ResearchMotion.json": (10538334, "1a96e2ec32c2cf43d05ef9729a73d1c2dee7cc7206a64ad34337a3fe6a97b830"),
}


def plain_file(app, relative):
    path = app / relative
    # 不沿应用内符号链接读取或改写琴谱、清单、Info.plist 等受控文件。
    for parent in path.parents:
        if parent == app:
            break
        if parent.is_symlink() or not parent.is_dir():
            raise ValueError(f"无效的 App 目录：{parent.relative_to(app)}")
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"缺少普通 App 文件：{relative}")
    return path


def validate(app, reference):
    if app.suffix != ".app" or not app.is_dir():
        raise ValueError("输入须为完整的模拟器 .app")
    with plain_file(app, "Info.plist").open("rb") as file:
        info = plistlib.load(file)
    if not isinstance(info, dict) or any(info.get(key) != value for key, value in {
        "CFBundleIdentifier": BUNDLE_ID,
        "CFBundleSupportedPlatforms": ["XRSimulator"],
        "CFBundlePackageType": "APPL",
        "CFBundleExecutable": EXECUTABLE,
        "DTPlatformName": "xrsimulator",
        "DTPlatformVersion": "27.2",
    }.items()):
        raise ValueError(f"只接受 visionOS 27.2 模拟器的私有 App（{BUNDLE_ID}）")
    if os.path.lexists(app / "_CodeSignature"):
        raise ValueError("为避免破坏 bundle 资源签封，请用 CODE_SIGNING_ALLOWED=NO 构建私有副本")
    for filename in (EXECUTABLE, f"{EXECUTABLE}.debug.dylib"):
        with plain_file(app, filename).open("rb") as file:
            if file.read(4) not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
                raise ValueError("需要包含 Debug dylib 的 visionOS 模拟器构建")
    if "R1ResearchMotion.json" not in reference and os.path.lexists(app / REFERENCE / "R1ResearchMotion.json"):
        raise ValueError("输入 App 已包含研究动作；应从未装配的正式资源副本开始")
    pinned = COMMON | {str(REFERENCE / key): value for key, value in reference.items()}
    for rel, expected in pinned.items():
        with plain_file(app, rel).open("rb") as file:
            if hashlib.file_digest(file, "sha256").hexdigest() != expected:
                raise ValueError(f"App 资源 SHA-256 不符：{rel}")


def payload():
    with zipfile.ZipFile(PACKAGE) as archive:
        if sorted(archive.namelist()) != sorted(PREVIEW):
            raise ValueError("预览 ZIP 必须只包含四份既定原件")
        result = {}
        for filename, (size, expected) in PREVIEW.items():
            if archive.getinfo(filename).file_size != size:
                raise ValueError(f"预览 ZIP 尺寸不符：{filename}")
            data = archive.read(filename)  # ZipFile 同时检查 CRC。
            if hashlib.sha256(data).hexdigest() != expected:
                raise ValueError(f"预览 ZIP SHA-256 不符：{filename}")
            result[filename] = data
        return result


def publish_exclusively(source, destination):
    # macOS 原子且拒绝覆盖，即使另一进程在校验期间创建了目标。
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
    rename.restype = ctypes.c_int
    if rename(os.fsencode(source), os.fsencode(destination), 0x00000004):  # RENAME_EXCL
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), destination)


def stage(source, output):
    if sys.platform != "darwin":
        raise ValueError("请在构建此 App 的 Mac 上运行")
    source = source.resolve(strict=True)
    parent = output.parent.resolve(strict=True)
    destination = parent / output.name
    if destination.suffix != ".app" or destination.is_relative_to(source):
        raise ValueError("输出必须是源 App 之外的全新 .app 路径")
    permission = parent.stat()
    if not parent.is_dir() or permission.st_uid != os.getuid() or stat.S_IMODE(permission.st_mode) != 0o700:
        raise ValueError("请用 mktemp -d 创建权限 0700 的私有输出目录")
    if os.path.lexists(destination):
        raise FileExistsError(f"输出已存在：{destination}")

    validate(source, FORMAL)
    contents = payload()
    with tempfile.TemporaryDirectory(prefix=".r1-skeleton-", dir=parent) as temporary:
        staged = Path(temporary) / destination.name
        shutil.copytree(source, staged, symlinks=True)
        validate(staged, FORMAL)
        for filename, data in contents.items():
            path = staged / REFERENCE / filename
            if filename in FORMAL:
                plain_file(staged, REFERENCE / filename).unlink()
            with path.open("xb") as file:
                file.write(data)
        validate(staged, {name: digest for name, (_, digest) in PREVIEW.items()})
        publish_exclusively(staged, destination)
    return destination


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="保留正式资源的私有 visionOS Debug 模拟器 App")
    parser.add_argument("output", type=Path, help="私有 0700 目录中的新 .app（不得已存在）")
    args = parser.parse_args()
    try:
        print(stage(args.source, args.output))
    except (OSError, ValueError, zipfile.BadZipFile) as error:
        parser.exit(1, f"未装配：{error}\n")


if __name__ == "__main__":
    main()
