#!/usr/bin/env python3
import importlib.machinery
import importlib.util
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time


ROOT = pathlib.Path(__file__).resolve().parent.parent
FETCH = ROOT / "bin" / "mbta-fetch"


def run(command, env=None, stdin=b""):
    return subprocess.run(command, capture_output=True, check=False, timeout=10, env=env,
                          input=stdin)


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def load_fetch_module():
    sys.dont_write_bytecode = True
    loader = importlib.machinery.SourceFileLoader("mbta_fetch_test", str(FETCH))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


def main():
    rejected_urls = [
        "https://user@api-v3.mbta.com/predictions",
        "https://api-v3.mbta.com:4443/predictions",
        "http://api-v3.mbta.com/predictions",
        "https://example.com/predictions",
    ]
    for url in rejected_urls:
        result = run([str(FETCH), "1024", "1"], stdin=url.encode() + b"\n")
        require(result.returncode == 2, f"unsafe URL was not rejected before I/O: {url}")

    url = b"https://api-v3.mbta.com/predictions"
    for line in (b"", url, url + b"?" + b"a" * 4096 + b"\n", b"\xff\n", b"https://[\n"):
        result = run([str(FETCH), "1024", "1"], stdin=line)
        require(result.returncode == 2 and not result.stderr,
                f"a missing, unfinished, oversized or malformed URL must be rejected: {line[:40]}")
    require(run([str(FETCH), "1024", "1", url.decode()]).returncode == 2,
            "a URL on the command line must be refused")

    with tempfile.TemporaryDirectory() as directory:
        (pathlib.Path(directory) / "json.py").write_text("raise SystemExit(9)", encoding="ascii")
        result = run([str(FETCH), "1024", "1"], stdin=b"https://example.com/\n",
                     env=dict(os.environ, PYTHONPATH=directory))
        require(result.returncode == 2, "PYTHONPATH must not reach the helper")

    for argv in (["abc", "1"], ["1024", "abc"]):
        result = run([str(FETCH), *argv], stdin=url + b"\n")
        require(result.returncode == 2,
                f"non-numeric bounds must exit 2 without a traceback: {argv}")

    fetch_module = load_fetch_module()
    with tempfile.TemporaryDirectory() as directory:
        previous_runtime = os.environ.get("XDG_RUNTIME_DIR")
        os.environ["XDG_RUNTIME_DIR"] = directory
        try:
            # One arrivals request plus five newly opened lines (stops + vehicles)
            # is a normal interactive burst and must not trip the local limiter.
            for _ in range(11):
                require(fetch_module.reserve_mbta_request(20),
                        "normal line browsing should fit inside the local MBTA budget")
        finally:
            if previous_runtime is None:
                os.environ.pop("XDG_RUNTIME_DIR", None)
            else:
                os.environ["XDG_RUNTIME_DIR"] = previous_runtime

    with tempfile.TemporaryDirectory() as directory:
        previous_runtime = os.environ.get("XDG_RUNTIME_DIR")
        # A missing runtime directory (containers, sandboxes) must degrade to
        # uncoordinated limiting, not block every MBTA request forever.
        missing_runtime = str(pathlib.Path(directory) / "absent")
        os.environ["XDG_RUNTIME_DIR"] = missing_runtime
        try:
            require(fetch_module.reserve_mbta_request(20),
                    "an unusable runtime dir should degrade instead of blocking")
        finally:
            if previous_runtime is None:
                os.environ.pop("XDG_RUNTIME_DIR", None)
            else:
                os.environ["XDG_RUNTIME_DIR"] = previous_runtime

    with tempfile.TemporaryDirectory() as directory:
        previous_runtime = os.environ.get("XDG_RUNTIME_DIR")
        os.environ["XDG_RUNTIME_DIR"] = directory
        try:
            for _ in range(fetch_module.MBTA_RATE_LIMIT):
                require(fetch_module.reserve_mbta_request(20),
                        "requests inside the local MBTA budget should be admitted")
            require(not fetch_module.reserve_mbta_request(20),
                    "requests beyond the local MBTA budget should be rejected before I/O")
            state = pathlib.Path(directory) / "omarchy-mbta-api-rate.json"
            require(state.stat().st_mode & 0o077 == 0,
                    "MBTA rate state must remain private")
            other = pathlib.Path(directory) / "other"
            other.write_text("keep", encoding="ascii")
            other.chmod(0o600)
            state.unlink()
            for plant in (os.link, os.symlink):
                plant(other, state)
                require(not fetch_module.reserve_mbta_request(20)
                        and other.read_text(encoding="ascii") == "keep",
                        "a linked rate file must not overwrite its target")
                state.unlink()
            fetch_module.reserve_mbta_request(20)
            ahead = time.time() + 7200
            for damaged in ({"timestamps": [ahead] * 12}, {"blockedUntil": ahead}, []):
                state.write_text(json.dumps(damaged), encoding="ascii")
                require(fetch_module.reserve_mbta_request(20),
                        f"a corrected clock or damaged state must not block requests: {damaged}")
            fetch_module.block_mbta_requests({"x-ratelimit-reset": str(time.time() + 30)})
            require(not fetch_module.reserve_mbta_request(20),
                    "a current rate-limit block must still hold")
        finally:
            if previous_runtime is None:
                os.environ.pop("XDG_RUNTIME_DIR", None)
            else:
                os.environ["XDG_RUNTIME_DIR"] = previous_runtime

    with tempfile.TemporaryDirectory() as directory:
        home = pathlib.Path(directory)
        plugins = home / ".config" / "omarchy" / "plugins"
        plugins.mkdir(parents=True)
        env = dict(os.environ, HOME=str(home))
        result = run([str(ROOT / "dev-sync.sh")], env=env)
        require(result.returncode == 0, "sync into a private plugin root should succeed")

        destination = plugins / "io.github.cgaray.omarchy-mbta"
        shutil.rmtree(destination)
        outside = home / "outside"
        outside.mkdir()
        sentinel = outside / "keep"
        sentinel.write_text("keep", encoding="utf-8")
        destination.symlink_to(outside, target_is_directory=True)
        result = run([str(ROOT / "dev-sync.sh")], env=env)
        require(result.returncode == 2, "symlink destination should be rejected")
        require(sentinel.read_text(encoding="utf-8") == "keep",
                "rejected sync must not modify the symlink target")

    print("security helper tests passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
