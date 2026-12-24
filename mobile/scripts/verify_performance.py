"""Offline release size, Android device and frame-budget checks for Zenify.

From mobile/, run python scripts/verify_performance.py --apk path/to/split.apk
To sample a phone, start flutter run --profile --dart-define=ZENIFY_PROFILE=true
and run python scripts/verify_performance.py --device --seconds 60 > result.json
while exercising Home. Use --cold-start only on a test phone. It stops playback.
Compare like-for-like runs with --baseline result.json --tolerance 0.1.
No network requests or device settings changes. Android samples require adb.
"""
import argparse
import json
import re
import subprocess
import sys
import time
import zipfile
from pathlib import Path

APP = "com.zenify.mobile"


def bundle(path):
    with zipfile.ZipFile(path) as package:
        infos = package.infolist()
        clips = [f for f in infos if "flutter_assets/assets/chart_motion/motion/" in f.filename
                 and f.filename.endswith(".mp4")]
        if any("/home_" in f.filename for f in clips) or len(clips) != 20:
            raise ValueError("Expected exactly the 20 active chart videos")
        libs = [f for f in infos if f.filename.endswith(".so")]
        return {"archive_bytes": path.stat().st_size,
                "native_bytes": sum(f.file_size for f in libs),
                "asset_bytes": sum(f.file_size for f in infos if "flutter_assets/" in f.filename),
                "abis": sorted({f.filename.split("/")[-2] for f in libs if "/" in f.filename})}


def adb(*args):
    return subprocess.check_output(["adb", *args], text=True, errors="replace", timeout=60)


def profile(seconds, cold):
    result = {}
    if cold:
        launch = adb("shell", "am", "start", "-S", "-W", "-n", APP + "/.MainActivity")
        duration = re.search(r"TotalTime:\s*(\d+)", launch)
        if not duration:
            raise ValueError("Activity start time unavailable")
        result["activity_start_ms"] = int(duration[1])
    pid = adb("shell", "pidof", "-s", APP).strip()
    if not pid.isdigit():
        raise ValueError("Open the Zenify profile build before sampling")
    start = adb("shell", "date", "+%s").strip()
    samples = []
    until = time.monotonic() + seconds
    while True:
        memory = adb("shell", "dumpsys", "meminfo", pid)
        match = re.search(r"TOTAL PSS:\s*(\d+)|^\s*TOTAL\s+(\d+)\s+", memory, re.M)
        if match:
            samples.append(int(match[1] or match[2]))
        left = until - time.monotonic()
        if left <= 0:
            break
        time.sleep(min(5, left))
    if adb("shell", "pidof", "-s", APP).strip() != pid:
        raise RuntimeError("Zenify restarted. Discard this run.")
    if not samples:
        raise ValueError("No PSS samples available")
    result.update(first_pss_kib=samples[0], peak_pss_kib=max(samples), last_pss_kib=samples[-1])
    # Store only numeric timing samples emitted by our opt-in probe.
    log = adb("logcat", "-d", "--pid=" + pid, "-v", "epoch", "flutter:I", "*:S")
    windows = []
    for line in log.splitlines():
        stamp = re.match(r"^\s*(\d+)\.", line)
        if not stamp or int(stamp[1]) < int(start) or "[ZenPerf] n=240 " not in line:
            continue
        m = re.search(r"budget_us=(\d+) over_stage_budget=(\d+).*build=([\d/]+) raster=([\d/]+) total=([\d/]+)", line)
        if m:
            windows.append([int(m[1]), int(m[2]), *[list(map(int, v.split("/"))) for v in m.groups()[2:]]])
    result["windows"] = len(windows)
    if windows:
        result["budget_us"] = windows[0][0]
        result["over_budget_fraction"] = sum(w[1] for w in windows) / (240 * len(windows))
        for i, stage in enumerate(("build", "raster", "total"), 2):
            for j, p in enumerate((50, 95, 99)):
                result[f"worst_window_{stage}_p{p}_us"] = max(w[i][j] for w in windows)
    else:
        print("No complete timing windows. Check ZENIFY_PROFILE and scroll for 240+ frames.", file=sys.stderr)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apk", type=Path)
    parser.add_argument("--device", action="store_true")
    parser.add_argument("--cold-start", action="store_true")
    parser.add_argument("--seconds", type=int, default=60)
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--tolerance", type=float, default=0.0)
    a = parser.parse_args()
    if not (a.device or a.apk) or a.seconds < 1 or a.tolerance < 0 or (a.cold_start and not a.device):
        parser.error("Specify --apk and/or --device with a positive duration")
    result = bundle(a.apk) if a.apk else {}
    if a.device:
        result.update(profile(a.seconds, a.cold_start))
    print(json.dumps(result, indent=2, sort_keys=True))
    if a.baseline:
        old = json.loads(a.baseline.read_text(encoding="utf-8-sig"))
        if any(old.get(k) != result.get(k) for k in ("abis", "budget_us")):
            raise ValueError("Different ABI or display budget. Use matched runs.")
        regressions = [k for k, v in old.items() if k not in ("windows", "budget_us")
                       and isinstance(v, (int, float)) and (k not in result or result[k] > v * (1 + a.tolerance))]
        if regressions:
            sys.exit("Review regressions in " + ", ".join(regressions))


if __name__ == "__main__":
    main()
