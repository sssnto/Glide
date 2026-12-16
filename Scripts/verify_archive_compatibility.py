"""Check the signed app and embedded iOS binaries, independent of the build SDK."""
import plistlib
import re
import subprocess

from verify_archive_symbols import application


def os_version(value):
    if not re.fullmatch(r"\d+(?:\.\d+){0,2}", value):
        raise ValueError(f"无法识别系统版本 {value!r}")
    parts = tuple(map(int, value.split(".")))
    return parts + (0,) * (3 - len(parts))


def binary_minimum(output):
    # New toolchains emit LC_BUILD_VERSION, older third-party frameworks
    # (including MobileVLCKit) may use LC_VERSION_MIN_IPHONEOS.
    versions = []
    for block in re.split(r"(?m)^\s*Load command \d+\s*$", output)[1:]:
        if "LC_BUILD_VERSION" in block:
            if not re.search(r"(?m)^\s*platform\s+IOS\s*$", block):
                raise ValueError("发现非 iOS 真机二进制文件")
            field = "minos"
        elif "LC_VERSION_MIN_IPHONEOS" in block:
            field = "version"
        else:
            raise ValueError("不支持的系统平台")
        match = re.search(rf"(?m)^\s*{field}\s+([\d.]+)\s*$", block)
        if not match:
            raise ValueError("二进制文件未声明最低系统版本")
        versions.append(os_version(match.group(1)))
    if not versions:
        raise ValueError("未找到最低系统版本")
    return max(versions)


def verify(archive, version, build, minimum):
    app = application(archive)
    expected = os_version(minimum)
    for bundle in [app, *sorted((app / "Frameworks").glob("*.framework"))]:
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        binary = bundle / info["CFBundleExecutable"]
        metadata = os_version(info["MinimumOSVersion"])
        output = subprocess.check_output(["xcrun", "vtool", "-show-build", str(binary)], text=True)
        actual = binary_minimum(output)
        if bundle == app:
            if (info["CFBundleShortVersionString"], info["CFBundleVersion"]) != (version, build):
                raise ValueError("归档版本或构建号与工程不一致")
            if actual != expected or metadata != expected:
                raise ValueError("归档应用的最低系统版本与工程不一致")
        elif max(actual, metadata) > expected:
            raise ValueError(f"{bundle.name} 无法支持 iOS {minimum}")
