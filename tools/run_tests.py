"""Runs every automated test in tests/ and prints a pass/fail summary.

    python tools/run_tests.py                 # all tests
    python tools/run_tests.py knife tokyo      # only tests whose name contains a word

The Godot executable comes from the GODOT environment variable, or `godot` on
PATH. Tests run headless, except the few that need a real window (listed in
WINDOWED). Two-process multiplayer tests are started as a host + client pair.
Screenshot tools live in tests/previews/ and benchmarks in tests/perf/; they
are not part of this run.
"""
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = os.environ.get("GODOT") or shutil.which("godot") or "godot"
TIMEOUT = 300

# tests that need a window (rendering) and the user args they take
WINDOWED = {
    "touch_test": ["--resolution", "1688x780", "--", "--touch"],
    "touch_signin_test": ["--resolution", "1688x780", "--", "--touch"],
    # fixed 60 fps: the limits are per-frame steps, so a busy PC (slow frames) must not fail it
    "locomotion_stability_test": ["--resolution", "960x540", "--fixed-fps", "60"],
    "camera_motion_test": ["--resolution", "960x540"],
    "aim_stability_test": ["--resolution", "960x540", "--max-fps", "144"],
    "shop_ui_test": ["--resolution", "1280x720"],
}
# headless tests that need engine options (simulation tests run physics as fast as it computes) and their time limit
ENGINE_ARGS = {
    "collision_audit_test": (["--fixed-fps", "120"], 900),
    "bot_cover_test": (["--fixed-fps", "120"], 600),
    "vault_audit_test": (["--fixed-fps", "120"], 900),
    "training_test": (["--fixed-fps", "60"], 600),
    "audio_checks": (["--fixed-fps", "60"], 300),
    "fp_hand_pose_test": ([], 900),
}
# headless tests run once per argument list; they pass only if every run passes
VARIANTS = {
    "mp_spawn_test": [[mode, m] for mode in ("zombie", "pvp") for m in ("forest", "warehouse", "backrooms", "tokyo")],
}
# host + client pairs: [host args, client args]
PAIRS = {
    "multiplayer_test": [["host", "coop"], ["client", "coop"]],
    "join_code_e2e": [["host"], ["client"]],
    "audio_sync_test": [["host", "coop"], ["client", "coop"]],
    "mp_zombie_maps_test": [["host", "warehouse"], ["client", "warehouse"]],
}


def run(name: str, extra: list) -> tuple:
    headless = name not in WINDOWED
    engine, limit = ENGINE_ARGS.get(name, ([], TIMEOUT))
    cmd = [GODOT] + (["--headless"] if headless else []) + engine + ["--path", str(ROOT), "-s", f"res://tests/{name}.gd"]
    cmd += WINDOWED.get(name, []) if not headless else (["--"] + extra if extra else [])
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=limit, encoding="utf-8", errors="replace")
        text = out.stdout + out.stderr
        bad = out.returncode != 0 or "SCRIPT ERROR" in text or "Parse Error" in text
        return (not bad, text)
    except subprocess.TimeoutExpired:
        return (False, "timed out")


def run_pair(name: str) -> tuple:
    host_args, client_args = PAIRS[name]
    base = [GODOT, "--headless", "--path", str(ROOT), "-s", f"res://tests/{name}.gd", "--"]
    # the host's output goes to a file: an unread pipe fills up and stalls it
    log = open(ROOT / ".godot" / f"{name}_host.log", "w", encoding="utf-8", errors="replace")
    host = subprocess.Popen(base + host_args, stdout=log, stderr=subprocess.STDOUT)
    time.sleep(7)
    try:
        client = subprocess.run(base + client_args, capture_output=True, text=True, timeout=90, encoding="utf-8", errors="replace")
        text = client.stdout + client.stderr
    except subprocess.TimeoutExpired:
        text = "client timed out"
    finally:
        time.sleep(3)
        host.kill()
        host.wait()
        log.close()
    ok = "FAIL" not in text and ("PASS" in text or "final hp=" in text) and "SCRIPT ERROR" not in text
    return (ok, text)


def run_variants(name: str) -> tuple:
    texts = []
    for args in VARIANTS[name]:
        ok, text = run(name, args)
        texts.append(f"[{' '.join(args)}] " + ("ok" if ok else "FAIL\n" + text))
        if not ok:
            return (False, "\n".join(texts))
    return (True, "\n".join(texts))


def main() -> int:
    words = sys.argv[1:]
    tests = sorted(p.stem for p in (ROOT / "tests").glob("*.gd"))
    if words:
        tests = [t for t in tests if any(w in t for w in words)]
    failed = []
    t0 = time.time()
    for name in tests:
        start = time.time()
        ok, text = run_pair(name) if name in PAIRS else (run_variants(name) if name in VARIANTS else run(name, []))
        print(f"  {'ok  ' if ok else 'FAIL'}  {name:32s} {time.time() - start:5.1f} s", flush=True)
        if not ok:
            failed.append(name)
            for line in text.splitlines():
                if "FAIL" in line or "ERROR" in line:
                    print("        " + line.strip()[:160])
    print(f"\n{len(tests) - len(failed)} / {len(tests)} passed in {time.time() - t0:.0f} s")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
