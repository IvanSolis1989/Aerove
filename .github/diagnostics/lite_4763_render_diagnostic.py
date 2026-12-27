"""Read-back, GPU comparison, and old Theme12 replay for the original Lite API33 APKs."""

import argparse
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import threading
import time
import zipfile
from pathlib import Path, PurePosixPath
from uuid import uuid4

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "apps/aerove-lite/tool"))
import ci_artifacts
from android_acceptance import Acceptance, TEST_PACKAGE as PLATFORM_PACKAGE, RUNNER as PLATFORM_RUNNER
from android_acceptance_verify import legacy_log
from emulator_bootstrap import wait_ready
from emulator_current import guest_angle_evidence
from emulator_qa79 import (GPU_BACKEND, crash_inventory, emulator_environment, finish_emulator,
                           preserve_owned_crash, renderer_evidence, stop_owned)
from flutter_android_qa import CLASS, renderer as app_renderer, validate_capture
from lite290_surface_probe import inspect_lavapipe_driver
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
APP_APK = "apks/app-release.apk"
TEST_APK = "apks/app-release-androidTest.apk"
PLATFORM_APK = "apks/platform-qa-release.apk"
THEME12 = "consentNavigationTheme12"
SIGNER = "09f9e021ddac36ead015d27e073b673e79fdf4e02605c402a505781963b1a4d8"
APK_PINS = {
    APP_APK: "caa70fa93f111ec0a385ac9e6b478f22a1f000f523a0ec556f91d212725c7b8f",
    TEST_APK: "f9ee4b4baa8eac27d7a40fc8dac18e2b9d6aba39ee697986a57e7b1bd982ddee",
    PLATFORM_APK: "90426ab08bd9f0cd0b9481e72c69c4a7b0dbb314619794112ece2a93afc13a8f",
}
APK_PACKAGES = {APP_APK: PACKAGE, TEST_APK: PACKAGE + ".test", PLATFORM_APK: PLATFORM_PACKAGE}
MODES = {
    "standard-guest-swangle": ("swangle", True),
    "lite-host-swangle": (GPU_BACKEND, False),
    "official-swiftshader": ("swiftshader", False),
    "official-lavapipe": ("lavapipe", False),
    "official-host-mesa": ("host", False),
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
    require(ca["apk_sha256"] == runner["productionApkSha256"] == APK_PINS[APP_APK]
            and runner["testApkSha256"] == APK_PINS[TEST_APK]
            and ca["signer_sha256"] == runner["signerSha256"] == SIGNER
            and runner["source"] == ORIGIN["sourceRevision"] and runner["productionApkUnchanged"] is True,
            "Original APK/test APK receipt mismatch")
    platform = json.loads((directory / "platform-runner-build.json").read_text(encoding="utf-8"))
    expected_platform = dict(schema=1, source=ORIGIN["sourceRevision"], tree=ORIGIN["sourceTree"],
                             productionApkSha256=APK_PINS[APP_APK], testApkSha256=APK_PINS[PLATFORM_APK],
                             signerSha256=SIGNER, targetPackage=PACKAGE, testPackage=PLATFORM_PACKAGE,
                             runner=PLATFORM_RUNNER.split("/", 1)[1], productionBuildCount=1, androidExecuted=False)
    require(all(platform.get(key) == value for key, value in expected_platform.items()),
            "Sealed platform instrumentation does not bind the original APK")
    sums = dict()
    for line in (directory / "SHA256SUMS").read_text(encoding="utf-8").splitlines():
        value, name = line.split("  ", 1)
        require(name not in sums, "Repeated checksum entry")
        sums[name] = value
    for name, expected in APK_PINS.items():
        require(ci_artifacts.digest(directory / name) == sums.get(name) == expected,
                f"Original APK hash mismatch: {name}")
    verify_bundled_script_apk(directory / APP_APK)
    return dict(origin=ORIGIN, githubArtifact=ARTIFACT, githubArchiveSha256=ARCHIVE_DIGEST,
                manifestSha256=ci_artifacts.digest(directory / "source-manifest.json"), apks=APK_PINS,
                apkInspectorOutcome=manifest["apkInspectorOutcome"], version=ca["version"],
                versionCode=str(ca["version_code"]), signerSha256=SIGNER,
                buildInfoSha256=ci_artifacts.digest(directory / "BUILD_INFO.json"), platform=expected_platform)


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


def apk_identity(input_dir, directory, identity, apks):
    tools = Path(os.environ["ANDROID_HOME"]) / "build-tools/37.0.0"
    for index, name in enumerate(apks):
        package = APK_PACKAGES[name]
        source = input_dir / name
        require(ci_artifacts.digest(source) == APK_PINS[name], "APK changed before inspection")
        badging = checked([str(tools / "aapt"), "dump", "badging", str(source)]).decode()
        (directory / f"apk-{index}-badging.txt").write_text(badging, encoding="utf-8")
        expected = f"package: name='{package}' "
        if name != PLATFORM_APK:
            expected += f"versionCode='{identity['versionCode']}' versionName='{identity['version']}'"
        require(badging.startswith(expected), "Wrong APK package/version")
        if name == APP_APK:
            require("native-code: 'x86_64'" in [line.strip() for line in badging.splitlines()], "Wrong main APK ABI")
        else:
            manifest = checked([str(tools / "aapt"), "dump", "xmltree", str(source), "AndroidManifest.xml"]).decode()
            require(re.search(r'android:targetPackage[^\n]+="dev\.aerove\.lite"', manifest) is not None,
                    "Wrong test APK instrumentation target")
            if name == PLATFORM_APK:
                runner = re.escape(PLATFORM_RUNNER.split("/", 1)[1])
                require(re.search(rf'android:name[^\n]+="{runner}"', manifest) is not None,
                        "Wrong platform instrumentation runner")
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


def mirror_theme12(remote, directory, stop):
    mirror = directory / "theme12-live"
    mirror.mkdir()
    with (mirror / "observations.jsonl").open("w", encoding="utf-8", buffering=1) as journal:
        while not stop.is_set():
            try:
                names = text("shell", "ls", "-1", remote, timeout=2).splitlines()
            except (OSError, subprocess.SubprocessError):
                stop.wait(2)
                continue
            for name in names:
                if stop.is_set():
                    break
                if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,159}\.(?:png|json|txt)", name):
                    continue
                target = mirror / name
                if target.exists():
                    continue
                try:
                    raw = adb("exec-out", "cat", f"{remote}/{name}", timeout=3)
                    if name.endswith(".png") and not raw.endswith(b"IEND\xaeB`\x82"):
                        continue
                    if name.endswith(".json"):
                        json.loads(raw)
                except (OSError, UnicodeError, ValueError, subprocess.SubprocessError):
                    continue
                target.write_bytes(raw)
                journal.write(json.dumps(dict(file=name, hostUnixNs=time.time_ns(), size=len(raw))) + "\n")
            stop.wait(2)


def observe_theme12(command, directory, remote, emulator, proof):
    # Keep the emulator's existing rendering path. Read files already produced by
    # UiAutomation instead of asking SurfaceFlinger for additional screenshots.
    stop = threading.Event()
    mirror = threading.Thread(target=mirror_theme12, args=(remote, directory, stop), daemon=True)
    stdout = directory / (THEME12 + ".out")
    with stdout.open("wb") as out, (directory / (THEME12 + ".err")).open("wb") as err, \
            (directory / "theme12-live-logcat.out").open("wb") as log, (directory / "theme12-live-logcat.err").open("wb") as log_err:
        with subprocess.Popen(["adb", "-s", SERIAL, "logcat", "-b", "all", "-v", "threadtime"],
                              stdout=log, stderr=log_err) as logcat:
            try:
                mirror.start()
                proof["instrumentStartedUnixNs"] = time.time_ns()
                deadline = time.monotonic() + 600
                host_exit = None
                with subprocess.Popen(command, stdout=out, stderr=err) as instrument:
                    while True:
                        emulator_code = emulator.poll()
                        if emulator_code is not None and host_exit is None:
                            host_exit = time.monotonic()
                            proof["hostExitBeforeCleanup"] = dict(observerUnixNs=time.time_ns(), returnCode=emulator_code)
                        if instrument.poll() is not None:
                            break
                        now = time.monotonic()
                        if now >= deadline or (host_exit is not None and now >= host_exit + 5):
                            proof["timedOut"] = now >= deadline
                            proof["stoppedWatcherAfterHostExit"] = host_exit is not None
                            instrument.kill()
                            break
                        try:
                            instrument.wait(timeout=0.25)
                        except subprocess.TimeoutExpired:
                            pass
                    proof["adbReturnCode"] = instrument.wait()
                    proof["instrumentEndedUnixNs"] = time.time_ns()
            finally:
                stop.set()
                if mirror.ident is not None:
                    mirror.join(timeout=6)
                if logcat.poll() is None:
                    logcat.terminate()
                    try:
                        logcat.wait(timeout=3)
                    except subprocess.TimeoutExpired:
                        logcat.kill()
    return stdout


def run_theme12(source, directory, identity, report, emulator):
    report["phase"], report["result"] = "theme12", "theme12-error"
    build_info = source / "BUILD_INFO.json"
    require(ci_artifacts.digest(build_info) == identity["buildInfoSha256"], "Theme12 build metadata changed")
    info = json.loads(build_info.read_text(encoding="utf-8"))
    token = "qa-" + uuid4().hex
    acceptance = Acceptance(argparse.Namespace(adb="adb", serial=SERIAL, phase="flutter-ui"))
    command = acceptance.adb + acceptance.base_args(THEME12, token, info)
    proof = report["theme12"] = dict(selector=CLASS + "#" + THEME12, command=command, qaToken=token, timeoutSeconds=600)
    save_read(directory / "theme12-locale-set.txt", "shell", "cmd", "locale", "set-app-locales",
              PACKAGE, "--user", "0", "--locales", "en-US")
    locale = save_read(directory / "theme12-locale-read.txt", "shell", "cmd", "locale", "get-app-locales", PACKAGE, "--user", "0")
    require("en-US" in locale, "Could not verify the scenario locale")
    remote = acceptance.remote(token)
    stdout = observe_theme12(command, directory, remote, emulator, proof)
    with (directory / "theme12-live-logcat.out").open(encoding="utf-8", errors="replace") as logcat:
        proof["flutterRenderer"] = sorted({line.strip() for line in logcat if "Using the Impeller rendering backend" in line})
    if "hostExitBeforeCleanup" in proof:
        report["result"] = "theme12-emulator-crashed"
    capture = directory / THEME12
    save_read(directory / "theme12-pull.txt", "pull", remote, str(capture), timeout=90)
    receipt_path = capture / "receipt.json"
    receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
    expected = dict(schema=1, producer=CLASS, qaToken=token, apkSha256=APK_PINS[APP_APK],
                    source=info["source"], tree=info["tree"], workflow=info["workflow"],
                    runAttempt=str(info["run_attempt"]), sdk=33)
    require(all(receipt.get(key) == value for key, value in expected.items()), "Theme12 receipt lost original identity")
    proof.update(receipt=str(receipt_path.relative_to(directory)), receiptSha256=ci_artifacts.digest(receipt_path),
                 scenarioPassed=receipt.get("scenarioPassed"), lastStage=receipt.get("stage"),
                 actionCount=len(receipt.get("actions", [])),
                 firstDockError=(receipt.get("opticalCollectionError") or "").split("\n", 1)[0] or None)
    proof["matrix"] = []
    for frame in receipt["frames"] + receipt.get("opticalSystemSettingsEvidence", []):
        name = frame["file"]
        matrix = (frame.get("configuration") or {}).get("matrix") is True
        if matrix or name in ("optical-collection-failure.png", "first-consent.png"):
            require(Path(name).name == name and not (capture / name).is_symlink(), "Invalid original screenshot path")
            picture = dict(file=f"{THEME12}/{name}", **frame_stats(capture / name))
            require(picture["pngSha256"] == frame["sha256"], "Pulled screenshot lost Android evidence binding")
            if matrix:
                proof["matrix"].append(picture)
            else:
                key = "firstDockFailureFrame" if name == "optical-collection-failure.png" else "firstConsentFrame"
                proof[key] = picture
    for path in (APP_APK, PLATFORM_APK):
        require(installed_digest(APK_PACKAGES[path]) == APK_PINS[path], "Installed APK changed during Theme12")
    if receipt.get("scenarioPassed") is False and receipt.get("status") == "failed":
        report["result"] = "theme12-dock-failed" if proof["firstDockError"] else "theme12-failed"
        print(proof["firstDockError"] or receipt.get("error", "Old scenario failed"), file=sys.stderr)
        return 1
    require(proof.get("adbReturnCode") == 0 and not proof.get("timedOut"), "Theme12 instrumentation failed to finish")
    legacy_log(stdout, proof["selector"])
    validate_capture(capture, info, token)
    if report["mode"] == "official-host-mesa":
        app_log = (directory / "theme12-live-logcat.out").read_text(encoding="utf-8", errors="replace")
        proof["appRenderer"] = app_renderer(app_log, receipt["pid"])
        require(any("(OpenGLES)" in line for line in proof["appRenderer"]["lines"]), "Guest Impeller OpenGLES not observed")
        require(all(frame["nonzero"] > 0 for frame in proof["matrix"]), "Mesa host replay contains an all-black matrix frame")
    report["result"] = "theme12-passed"
    return 0


def startup_app(directory, report):
    activities = text("shell", "cmd", "package", "resolve-activity", "--brief", "-a", "android.intent.action.MAIN",
                      "-c", "android.intent.category.LAUNCHER", PACKAGE).splitlines()
    require(bool(activities) and re.fullmatch(re.escape(PACKAGE) + r"/[.\w$]+", activities[-1]) is not None,
            "Wrong Lite launcher")
    report["phase"], report["result"] = "lite-start", "startup-error"
    launch = save_read(directory / "lite-launch.txt", "shell", "am", "start", "-W", "-n", activities[-1])
    require("Status: ok" in launch and "Error:" not in launch, "Lite launcher failed")
    report["frames"] = inspect_frames(directory, PACKAGE, "lite", [3, 8, 15])
    final = report["frames"][1:]
    if not all(frame["foreground"] for frame in final):
        return 1
    if all(frame["nonzero"] == 0 for frame in final):
        report["result"] = "foreground-black-center"
    elif all(frame["above8"] * 100 >= frame["pixels"] for frame in final):
        report["result"] = "foreground-nonblack-center"
    else:
        report["result"] = "foreground-mixed-center"
    return 0


def avd_ram_settings(path):
    return re.findall(r"^hw\.ramSize[ \t]*=[ \t]*([^\n]+)$", path.read_text(), re.M)


def preflight_ram(directory, report):
    ram = int(os.environ["AVD_RAM_MIB"])
    avd = Path(os.environ["ANDROID_AVD_HOME"]) / "probe.avd"
    config = avd / "config.ini"
    require(ram in (2048, 4096) and [v.strip() for v in avd_ram_settings(config)] == [str(ram)],
            "Wrong configured AVD RAM before emulator launch")
    require(config.read_bytes() == (directory / "avd-config.ini").read_bytes(), "Preserved AVD configuration differs")
    report["guestRam"] = dict(configuredMiB=ram, configSha256=ci_artifacts.digest(config))
    return avd


def read_guest_ram(directory, avd, report):
    report["phase"] = "guest-ram-readback"
    meminfo = save_read(directory / "guest-meminfo.txt", "shell", "cat", "/proc/meminfo")
    match = re.search(r"^MemTotal:\s+(\d+) kB", meminfo, re.M)
    require(match is not None and int(match[1]) > 0, "Guest memory read-back is missing")
    devices = {}
    for name in ("config.ini", "hardware-qemu.ini"):
        path = avd / name
        devices[name] = [v.strip() for v in avd_ram_settings(path)] if path.is_file() else None
    report["guestRam"].update(memTotalKiB=int(match[1]), ramSettingsAfterBoot=devices)


def attach_host_trace(emulator, directory, report):
    proc_path = Path("/proc") / str(emulator.pid)
    executable = (proc_path / "exe").resolve(strict=True)
    emulator_root = (Path(os.environ["ANDROID_HOME"]) / "emulator").resolve(strict=True)
    require(emulator.poll() is None and executable.is_relative_to(emulator_root), "Debugger target is not the owned SDK emulator")
    command = ["sudo", "-n", "gdb", "--nx", "--batch", "--quiet",
               "-iex", "set auto-load off", "-iex", "set debuginfod enabled off",
               f"--pid={emulator.pid}", "-x", str(Path(__file__).with_name("lite_4763_host_trace.py").resolve())]
    log = directory / "host-gdb.out"
    proof = report["hostTrace"] = dict(emulatorPid=emulator.pid, executable=str(executable),
                                       host=list(os.uname()), file=log.name, startedUnixNs=time.time_ns(), attached=False)
    (directory / "host-maps-before-instrument.txt").write_bytes((proc_path / "maps").read_bytes())
    with log.open("wb") as out, (directory / "host-gdb.err").open("wb") as err:
        debugger = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=out, stderr=err,
                                    env=emulator_environment(os.environ), start_new_session=True)
    deadline = time.monotonic() + 25
    while time.monotonic() < deadline:
        rows = gdb_records(log, "AEROVE_HOST_TRACE_READY ")
        if rows:
            proof["attached"] = len(rows) == 1 and rows[0].get("pid") == emulator.pid
            break
        if debugger.poll() is not None:
            break
        time.sleep(0.25)
    if not proof["attached"] and debugger.poll() is None:
        proof["attachCleanup"] = stop_owned(debugger)
    return debugger


def gdb_records(log, prefix):
    records = []
    for line in log.read_text(errors="replace").splitlines():
        if line.startswith(prefix):
            try:
                record = json.loads(line[len(prefix):])
            except ValueError:
                continue
            records.append(record)
    return records


def mesa_host_environment(directory, environment, report):
    require(environment.get("DISPLAY"), "A local Xvfb display is required by the Mesa host diagnostic")
    environment.update(LIBGL_ALWAYS_SOFTWARE="true", GALLIUM_DRIVER="llvmpipe")
    result = subprocess.run(["glxinfo", "-B"], capture_output=True, env=environment, timeout=25)
    (directory / "host-glxinfo.out").write_bytes(result.stdout)
    (directory / "host-glxinfo.err").write_bytes(result.stderr)
    result.check_returncode()
    driver = re.findall(r"^OpenGL renderer string:\s*(.*)$", result.stdout.decode(errors="replace"), re.M)
    require(len(driver) == 1 and "llvmpipe" in driver[0].lower(), "Xvfb host GL did not select Mesa llvmpipe")
    report["mesaHost"] = dict(display=environment["DISPLAY"], hostGlxRenderer=driver[0])


def verify_mesa_host_renderer(startup, surfaceflinger, report):
    gles = [line.strip() for line in surfaceflinger.splitlines() if re.match(r"\s*GLES:", line)]
    report["mesaHost"]["surfaceFlingerGles"] = gles
    require(re.search(r"\bgles_mode_selected:host\b", startup), "Emulator did not select host GLES")
    require(bool(gles) and any("llvmpipe" in line.lower() for line in gles)
            and not any(re.search(r"\b(?:ANGLE|SwiftShader)\b", line, re.I) for line in gles),
            "Guest GLES did not read back Mesa llvmpipe as its actual translator backend")


def compare(mode, source, directory, theme12=False, host_trace=False):
    require(not theme12 or mode in ("official-swiftshader", "official-lavapipe", "official-host-mesa"),
            "Theme12 replay requires a supported diagnostic route without Guest ANGLE")
    identity = json.loads((directory / "input-identity.json").read_text(encoding="utf-8"))
    require(identity["origin"] == ORIGIN and identity["apks"] == APK_PINS, "Wrong diagnostic input receipt")
    report = dict(kind="theme12-diagnostic" if theme12 else "startup-render-diagnostic",
                  releaseAccepted=False, productionBuild=False,
                  mode=mode, origin=identity, ownerPid=os.getpid(), phase="input", result="diagnostic-error")
    emulator = None
    debugger = None
    gpu, guest = MODES[mode]
    command = [str(Path(os.environ["ANDROID_HOME"]) / "emulator/emulator"), "-avd", "probe",
               "-port", "5554", "-accel", "on", "-no-window", "-gpu", gpu,
               "-no-snapshot", "-noaudio", "-no-boot-anim"]
    if guest:
        command += ["-feature", "GuestAngle,Vulkan"]
    if mode == "official-host-mesa":
        command += ["-feature", "-Vulkan"]
    report["emulatorCommand"] = command
    apks = (APP_APK, PLATFORM_APK if theme12 else TEST_APK)
    result = 1
    try:
        if theme12:
            avd = preflight_ram(directory, report)
        apk_identity(source, directory, identity, apks)
        version = os.environ.get("EMULATOR_VERSION", "37.2.13")
        build = os.environ.get("EMULATOR_BUILD", "16740729")
        version_log = directory / "emulator-version.txt"
        version_log.write_bytes(checked([command[0], "-no-window", "-version"]))
        require(re.search(rf"\bversion {re.escape(version)}(?:\.0)?\s+\(build_id {re.escape(build)}\)", version_log.read_text()),
                "Wrong pinned emulator version/build")
        report["emulatorVersion"] = dict(version=version, build=build)
        if host_trace:
            crash_before = crash_inventory()
        if mode == "official-lavapipe":
            inventory = inspect_lavapipe_driver(os.environ["ANDROID_HOME"])
            write_json(directory / "lavapipe-driver-before-launch.json", inventory)
            require(inventory["passed"], "Pinned emulator did not provide a usable Lavapipe ICD")
        environment = emulator_environment(os.environ)
        if mode == "official-host-mesa":
            report["phase"] = "host-mesa-preflight"
            mesa_host_environment(directory, environment, report)
        report["phase"] = "emulator-boot"
        with (directory / "emulator.stdout.log").open("wb") as out, (directory / "emulator.stderr.log").open("wb") as err:
            emulator = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=out, stderr=err,
                                        env=environment, start_new_session=True)
        wait_ready(emulator, directory, report, lambda _: None, capture_guest_logcat=True,
                   disable_guest_host_query_reset=guest)
        require(text("shell", "getprop", "ro.build.version.sdk").strip() == "33"
                and text("shell", "getprop", "ro.product.cpu.abi").strip() == "x86_64", "Wrong guest API/ABI")
        report["fingerprint"] = text("shell", "getprop", "ro.build.fingerprint").strip()
        require(report["fingerprint"].startswith("google/sdk_gphone64_x86_64/emu64x:13/"),
                "Wrong pinned Google APIs guest")
        if theme12:
            read_guest_ram(directory, avd, report)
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
                            if re.search(r"Graphics Adapter|Graphics API Version|Selecting Vulkan device|ICD set|GLES:|mode_selected:", line)]
                report["renderer"] = observed
                if mode == "official-lavapipe":
                    require(any(re.search(r"Selecting Vulkan device.*(?:llvmpipe|lavapipe)", line, re.I) for line in observed),
                            "Mesa Lavapipe was not selected by the host emulator")
                elif mode == "official-host-mesa":
                    verify_mesa_host_renderer(startup, sf, report)
                else:
                    require(any("swiftshader" in line.lower() for line in observed), "SwiftShader route not observed")
        if host_trace:
            report["phase"] = "host-debugger-attach"
            debugger = attach_host_trace(emulator, directory, report)
        text("shell", "svc", "wifi", "disable")
        text("shell", "svc", "data", "disable")
        report["phase"] = "install"
        for index, path in enumerate(apks):
            package = APK_PACKAGES[path]
            flags = ["-t"] if index else ["--abi", "x86_64"]
            result_path = directory / f"install-{index}.txt"
            require("Success" in save_read(result_path, "install", *flags, str(source / path), timeout=120),
                    "adb did not install the original APK")
            require(installed_digest(package) == APK_PINS[path], "Installed guest APK hash differs")
        report["phase"] = "system-control"
        save_read(directory / "settings-launch.txt", "shell", "am", "start", "-W", "-a", "android.settings.SETTINGS")
        report["settingsControl"] = inspect_frames(directory, "com.android.settings", "settings", [2])[0]
        result = run_theme12(source, directory, identity, report, emulator) if theme12 else startup_app(directory, report)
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
            if debugger is not None:
                try:
                    report["hostTrace"]["debuggerReturnCode"] = debugger.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    report["hostTrace"]["cleanup"] = stop_owned(debugger)
                report["hostTrace"]["signalStops"] = gdb_records(directory / "host-gdb.out", "AEROVE_HOST_SIGNAL ")
            if theme12 and report.get("unexpectedEmulatorExit") and "theme12" in report:
                report["result"] = "theme12-emulator-crashed"
            if host_trace and report.get("unexpectedEmulatorExit"):
                try:
                    report["crashpad"] = preserve_owned_crash(directory, emulator.pid, crash_before)
                except (ValueError, OSError) as error:
                    report["crashpad"] = dict(error=str(error))
        write_json(directory / "RESULT.json", report)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("prepare", "compare"))
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--evidence", type=Path, required=True)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--mode", choices=MODES)
    parser.add_argument("--theme12", action="store_true")
    parser.add_argument("--host-trace", action="store_true")
    args = parser.parse_args()
    args.evidence.mkdir(parents=True, exist_ok=True)
    if args.operation == "compare":
        require(args.mode is not None, "Diagnostic renderer mode is required")
        return compare(args.mode, args.input, args.evidence, args.theme12, args.host_trace)
    archive = args.archive or args.input.with_suffix(".zip")
    if args.archive is None:
        download_archive(archive)
    write_json(args.evidence / "input-identity.json", verify_input(archive, args.input))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
