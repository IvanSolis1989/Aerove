"""Read-back and startup-only GPU comparison for the original Lite API33 APKs."""

import argparse
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import time
import zipfile
from pathlib import Path, PurePosixPath

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "apps/aerove-lite/tool"))
import ci_artifacts
from emulator_bootstrap import wait_ready
from emulator_current import guest_angle_evidence
from emulator_qa79 import GPU_BACKEND, emulator_environment, finish_emulator, renderer_evidence
from verify_apk import verify_bundled_script_apk

REPOSITORY = "IvanSolis1989/Aerove"
ORIGIN = dict(
    sourceRevision="4763f3b490d27147efd0a11d8c91119939fa72d0",
    sourceTree="13e56a2b6bc5ff0392eef04aa7563d842f0218a1",
    workflowRun="52059338813", runAttempt=1, runNumber=423,
)
ARTIFACT = 17957642258
ARCHIVE_BYTES = 66773608
ARCHIVE_DIGEST = "733ac3e5ac5be74f89c86817bbead3be1f3fe802242af2bea148aa03823f6a7c"
PACKAGE = "dev.aerove.lite"
SIGNER = "09f9e021ddac36ead015d27e073b673e79fdf4e02605c402a505781963b1a4d8"
APK_PINS = {
    "apks/app-release.apk": "caa70fa93f111ec0a385ac9e6b478f22a1f000f523a0ec556f91d212725c7b8f",
    "apks/app-release-androidTest.apk": "f9ee4b4baa8eac27d7a40fc8dac18e2b9d6aba39ee697986a57e7b1bd982ddee",
}
MODES = {
    "standard-guest-swangle": ("swangle", True),
    "lite-host-swangle": (GPU_BACKEND, False),
    "official-swiftshader": ("swiftshader", False),
}
SERIAL = "emulator-5554"


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def gh_json(endpoint):
    result = subprocess.run(["gh", "api", endpoint], stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL, timeout=45)
    require(result.returncode == 0, "GitHub provenance metadata request failed")
    return json.loads(result.stdout)


def download_archive(archive):
    root = f"repos/{REPOSITORY}/actions"
    run = gh_json(f"{root}/runs/{ORIGIN['workflowRun']}")
    require((run["id"], run["run_attempt"], run["run_number"], run["head_sha"], run["status"])
            == (int(ORIGIN["workflowRun"]), ORIGIN["runAttempt"], ORIGIN["runNumber"],
                ORIGIN["sourceRevision"], "completed"), "Unexpected original workflow identity")
    endpoint = f"{root}/artifacts/{ARTIFACT}"
    row = gh_json(endpoint)
    require((row["id"], row["name"], row["expired"], row["digest"], row["size_in_bytes"])
            == (ARTIFACT, "AEROVE-Lite-runtime-contract-attempt-1", False,
                "sha256:" + ARCHIVE_DIGEST, ARCHIVE_BYTES), "Unexpected original GitHub artifact")
    require((row["workflow_run"]["id"], row["workflow_run"]["head_sha"])
            == (run["id"], run["head_sha"]), "Runtime artifact does not belong to the original run")
    # Keep errors private because the download endpoint may redirect to a temporary bearer URL.
    for _ in range(2):
        try:
            with archive.open("wb") as output:
                result = subprocess.run(["gh", "api", endpoint + "/zip"], stdout=output,
                                        stderr=subprocess.DEVNULL, timeout=180)
            if result.returncode == 0 and archive.stat().st_size == ARCHIVE_BYTES:
                return
        except subprocess.TimeoutExpired:
            pass
    raise ValueError("Original GitHub artifact download failed after metadata verification")


def verify_input(archive, directory):
    require(archive.stat().st_size == ARCHIVE_BYTES and ci_artifacts.digest(archive) == ARCHIVE_DIGEST,
            "Original GitHub archive size/digest mismatch")
    directory.mkdir(exist_ok=False, parents=True)
    with zipfile.ZipFile(archive) as package:
        names = set()
        for entry in package.infolist():
            name = entry.filename
            path = PurePosixPath(name)
            mode = stat.S_IFMT(entry.external_attr >> 16)
            require(not path.is_absolute() and ".." not in path.parts and "\\" not in name
                    and ":" not in name and str(path) == name and name not in names
                    and mode in (0, stat.S_IFREG) and not entry.is_dir(), "Unsafe artifact member")
            names.add(name)
            target = directory / name
            target.parent.mkdir(exist_ok=True, parents=True)
            with package.open(entry) as source, target.open("xb") as output:
                shutil.copyfileobj(source, output)
    manifest = ci_artifacts.verify(directory, ORIGIN, runtime=True)
    ca = json.loads((directory / "BUILD_INFO.json").read_text(encoding="utf-8"))
    runner = json.loads((directory / "lite-flutter-runner-build.json").read_text(encoding="utf-8"))
    require(ca["candidate_identity"] == dict(schema=1, product="aerove-lite", abi="x86_64",
                source=ORIGIN["sourceRevision"], tree=ORIGIN["sourceTree"], runId=ORIGIN["workflowRun"],
                runNumber="423", attempt="1"), "Original APK packaging identity mismatch")
    require(ca["apk_sha256"] == runner["productionApkSha256"] == APK_PINS["apks/app-release.apk"]
            and runner["testApkSha256"] == APK_PINS["apks/app-release-androidTest.apk"]
            and ca["signer_sha256"] == runner["signerSha256"] == SIGNER
            and runner["source"] == ORIGIN["sourceRevision"] and runner["productionApkUnchanged"] is True,
            "Original APK/test APK receipt mismatch")
    sums = dict()
    for line in (directory / "SHA256SUMS").read_text(encoding="utf-8").splitlines():
        value, name = line.split("  ", 1)
        require(name not in sums, "Repeated checksum entry")
        sums[name] = value
    for name, expected in APK_PINS.items():
        require(ci_artifacts.digest(directory / name) == sums.get(name) == expected,
                f"Original APK hash mismatch: {name}")
    verify_bundled_script_apk(directory / "apks/app-release.apk")
    return dict(origin=ORIGIN, githubArtifact=ARTIFACT, githubArchiveSha256=ARCHIVE_DIGEST,
                manifestSha256=ci_artifacts.digest(directory / "source-manifest.json"), apks=APK_PINS,
                apkInspectorOutcome=manifest["apkInspectorOutcome"], version=ca["version"],
                versionCode=str(ca["version_code"]), signerSha256=SIGNER)


def checked(args, *, timeout=35):
    return subprocess.check_output(args, stderr=subprocess.PIPE, timeout=timeout)


def adb(*args, timeout=35):
    return checked(["adb", "-s", SERIAL, *args], timeout=timeout)


def text(*args, timeout=35):
    return adb(*args, timeout=timeout).decode("utf-8", errors="replace")


def save_read(path, *args, timeout=35):
    result = subprocess.run(["adb", "-s", SERIAL, *args], capture_output=True, timeout=timeout)
    path.write_bytes(result.stdout)
    if result.stderr:
        path.with_suffix(path.suffix + ".stderr.txt").write_bytes(result.stderr)
    result.check_returncode()
    return result.stdout.decode("utf-8", errors="replace")


def installed_digest(package):
    location = text("shell", "pm", "path", package).strip()
    match = re.fullmatch(r"package:(/data/app/[A-Za-z0-9_./=~+@-]+/base\.apk)", location)
    require(match is not None, f"Unexpected installed APK location: {package}")
    return text("shell", "sha256sum", match[1]).split()[0]


def frame_stats(path):
    from PIL import Image, ImageChops
    with Image.open(path) as frame:
        require(frame.format == "PNG", "adb did not return a PNG")
        width, height = frame.size
        roi = (width // 5, height // 5, width * 4 // 5, height * 4 // 5)
        r, g, b = frame.convert("RGB").crop(roi).split()
        histogram = ImageChops.lighter(ImageChops.lighter(r, g), b).histogram()
    return dict(size=[width, height], roi=roi, pixels=sum(histogram), nonzero=sum(histogram[1:]),
                above8=sum(histogram[9:]), pngSha256=ci_artifacts.digest(path))


def foreground(dump, package):
    top = [line for line in dump.splitlines() if re.search(r"\b(?:topResumedActivity|mResumedActivity)\b", line)]
    return any(re.search(r"(?<![\w.])" + re.escape(package) + r"/", line) for line in top)


def apk_identity(input_dir, directory, identity):
    tools = Path(os.environ["ANDROID_HOME"]) / "build-tools/37.0.0"
    for index, (name, digest) in enumerate(APK_PINS.items()):
        package = PACKAGE + (".test" if index else "")
        source = input_dir / name
        require(ci_artifacts.digest(source) == digest, "APK changed before inspection")
        badging = checked([str(tools / "aapt"), "dump", "badging", str(source)]).decode()
        (directory / f"apk-{index}-badging.txt").write_text(badging, encoding="utf-8")
        require(f"name='{package}' versionCode='{identity['versionCode']}' versionName='{identity['version']}'"
                in badging.splitlines()[0], "Wrong APK package/version")
        if index == 0:
            require("native-code: 'x86_64'" in [line.strip() for line in badging.splitlines()], "Wrong main APK ABI")
        else:
            manifest = checked([str(tools / "aapt"), "dump", "xmltree", str(source), "AndroidManifest.xml"]).decode()
            require(re.search(r'android:targetPackage[^\n]+="dev\.aerove\.lite"', manifest) is not None,
                    "Wrong test APK instrumentation target")
            (directory / "test-manifest.txt").write_text(manifest, encoding="utf-8")
        cert = checked([str(tools / "apksigner"), "verify", "--print-certs", str(source)]).decode()
        require(re.findall(r"certificate SHA-256 digest: ([0-9a-f]{64})", cert) == [SIGNER],
                "Wrong APK signer")


def inspect_frames(directory, package, label, offsets):
    result = []
    started = time.monotonic()
    for offset in offsets:
        time.sleep(max(0, started + offset - time.monotonic()))
        before = save_read(directory / f"{label}-{offset}-before.txt", "shell", "dumpsys", "activity", "activities")
        picture = directory / f"{label}-{offset}.png"
        save_read(picture, "exec-out", "screencap", "-p")
        after = save_read(directory / f"{label}-{offset}-after.txt", "shell", "dumpsys", "activity", "activities")
        result.append(dict(afterSeconds=offset, foreground=foreground(before, package) and foreground(after, package),
                           **frame_stats(picture)))
    return result


def compare(mode, source, directory):
    identity = json.loads((directory / "input-identity.json").read_text(encoding="utf-8"))
    require(identity["origin"] == ORIGIN and identity["apks"] == APK_PINS, "Wrong diagnostic input receipt")
    report = dict(kind="startup-render-diagnostic", releaseAccepted=False, productionBuild=False,
                  mode=mode, origin=identity, ownerPid=os.getpid(), phase="input", result="diagnostic-error")
    emulator = None
    gpu, guest = MODES[mode]
    command = [str(Path(os.environ["ANDROID_HOME"]) / "emulator/emulator"), "-avd", "probe",
               "-port", "5554", "-accel", "on", "-no-window", "-gpu", gpu,
               "-no-snapshot", "-noaudio", "-no-boot-anim"]
    if guest:
        command += ["-feature", "GuestAngle,Vulkan"]
    report["emulatorCommand"] = command
    result = 1
    try:
        apk_identity(source, directory, identity)
        (directory / "emulator-version.txt").write_bytes(checked([command[0], "-no-window", "-version"]))
        require(re.search(r"37\.2\.13\.0.*16740729", (directory / "emulator-version.txt").read_text()),
                "Wrong emulator version")
        report["phase"] = "emulator-boot"
        with (directory / "emulator.stdout.log").open("wb") as out, (directory / "emulator.stderr.log").open("wb") as err:
            emulator = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=out, stderr=err,
                                        env=emulator_environment(os.environ), start_new_session=True)
        wait_ready(emulator, directory, report, lambda _: None, capture_guest_logcat=True,
                   disable_guest_host_query_reset=guest)
        require(text("shell", "getprop", "ro.build.version.sdk").strip() == "33"
                and text("shell", "getprop", "ro.product.cpu.abi").strip() == "x86_64", "Wrong guest API/ABI")
        report["fingerprint"] = text("shell", "getprop", "ro.build.fingerprint").strip()
        require(report["fingerprint"].startswith("google/sdk_gphone64_x86_64/emu64x:13/"),
                "Wrong pinned Google APIs guest")
        size = save_read(directory / "display-size.txt", "shell", "wm", "size")
        density = save_read(directory / "display-density.txt", "shell", "wm", "density")
        require("Physical size: 1080x2400" in size and "Physical density: 420" in density, "Unexpected guest display")
        startup = "\n".join((directory / name).read_text(errors="replace")
                            for name in ("emulator.stdout.log", "emulator.stderr.log"))
        if guest:
            report["renderer"] = guest_angle_evidence(directory, report, startup)
        else:
            report["eglDriver"] = {key: text("shell", "getprop", key).strip()
                                   for key in ("ro.boot.hardwareegl", "ro.hardware.egl")}
            drivers = list(filter(None, report["eglDriver"].values()))
            require(bool(drivers) and all(value.lower() != "angle" for value in drivers),
                    "Guest EGL route does not confirm the non-Guest control")
            if mode == "lite-host-swangle":
                report["renderer"] = renderer_evidence(startup)
            else:
                sf = save_read(directory / "surfaceflinger-before-install.txt", "shell", "dumpsys", "SurfaceFlinger")
                observed = [line for line in (startup + "\n" + sf).splitlines()
                            if re.search(r"Graphics Adapter|Graphics API Version|Selecting Vulkan device|ICD set|GLES:", line)]
                require(any("swiftshader" in line.lower() for line in observed), "SwiftShader route not observed")
                report["renderer"] = observed
        text("shell", "svc", "wifi", "disable")
        text("shell", "svc", "data", "disable")
        report["phase"] = "install"
        for index, (path, digest) in enumerate(APK_PINS.items()):
            package = PACKAGE + (".test" if index else "")
            flags = ["-t"] if index else ["--abi", "x86_64"]
            result_path = directory / f"install-{index}.txt"
            require("Success" in save_read(result_path, "install", *flags, str(source / path), timeout=120),
                    "adb did not install the original APK")
            require(installed_digest(package) == digest, "Installed guest APK hash differs")
        report["phase"] = "system-control"
        save_read(directory / "settings-launch.txt", "shell", "am", "start", "-W", "-a", "android.settings.SETTINGS")
        report["settingsControl"] = inspect_frames(directory, "com.android.settings", "settings", [2])[0]
        activities = text("shell", "cmd", "package", "resolve-activity", "--brief", "-a", "android.intent.action.MAIN",
                          "-c", "android.intent.category.LAUNCHER", PACKAGE).splitlines()
        require(bool(activities) and re.fullmatch(re.escape(PACKAGE) + r"/[.\w$]+", activities[-1]) is not None,
                "Wrong Lite launcher")
        activity = activities[-1]
        report["phase"], report["result"] = "lite-start", "startup-error"
        launch = save_read(directory / "lite-launch.txt", "shell", "am", "start", "-W", "-n", activity)
        require("Status: ok" in launch and "Error:" not in launch, "Lite launcher failed")
        report["frames"] = inspect_frames(directory, PACKAGE, "lite", [3, 8, 15])
        final = report["frames"][1:]
        if not all(frame["foreground"] for frame in final):
            report["result"] = "startup-error"
        elif all(frame["nonzero"] == 0 for frame in final):
            report["result"], result = "foreground-black-center", 0
        elif all(frame["above8"] * 100 >= frame["pixels"] for frame in final):
            report["result"], result = "foreground-nonblack-center", 0
        else:
            report["result"], result = "foreground-mixed-center", 0
    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError) as error:
        report["error"] = str(error)
        print(report["error"], file=sys.stderr)
    finally:
        if emulator is not None:
            for filename, args in (
                ("surfaceflinger-after-launch.txt", ("shell", "dumpsys", "-t", "30", "SurfaceFlinger")),
                ("window-after-launch.txt", ("shell", "dumpsys", "window", "windows")),
                ("app-crashes.txt", ("logcat", "-b", "crash", "-d", "-v", "threadtime")),
                ("logcat-after-launch.txt", ("logcat", "-d", "-t", "2500", "-v", "threadtime")),
            ):
                try:
                    observed = save_read(directory / filename, *args, timeout=35 if filename.startswith("surfaceflinger") else 12)
                    if filename == "app-crashes.txt" and re.search(
                        rf"Process:\s*{re.escape(PACKAGE)}(?:[:,\s]|$)|>>>\s*{re.escape(PACKAGE)}\s*<<<", observed
                    ):
                        report["appCrashObserved"] = True
                        report["result"], result = "startup-error", 1
                except (OSError, subprocess.SubprocessError):
                    pass
            result = finish_emulator(emulator, report, result)
        write_json(directory / "RESULT.json", report)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("prepare", "compare"))
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--evidence", type=Path, required=True)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--mode", choices=MODES)
    args = parser.parse_args()
    args.evidence.mkdir(parents=True, exist_ok=True)
    if args.operation == "compare":
        require(args.mode is not None, "Diagnostic renderer mode is required")
        return compare(args.mode, args.input, args.evidence)
    archive = args.archive or args.input.with_suffix(".zip")
    if args.archive is None:
        download_archive(archive)
    write_json(args.evidence / "input-identity.json", verify_input(archive, args.input))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
