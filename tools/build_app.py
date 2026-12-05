#!/usr/bin/env python3
"""Build the debug app, optionally injecting only the enabled services' keys."""
import argparse
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile

KEY_NAMES = ("OPENAI_API_KEY", "CONTEXT_DEV_API_KEY")


def read_keys(path):
    keys = {}
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[7:]
        name, separator, value = line.partition("=")
        if not separator or name.strip() not in KEY_NAMES:
            continue
        parts = shlex.split(value, comments=True)
        if len(parts) != 1 or not re.fullmatch(r"[A-Za-z0-9_./:+==-]+", parts[0]):
            raise ValueError("Invalid or unresolved value for " + name.strip())
        keys[name.strip()] = parts[0]
    if any(not keys.get(name) for name in KEY_NAMES):
        raise ValueError("The live debug build needs both OpenAI and Context.dev keys")
    return keys


def redact(text, keys):
    for value in keys.values():
        text = text.replace(value, "[REDACTED]")
    return text


def seed_bytes(data, keys):
    if any(value.encode() in data for value in keys.values()):
        raise ValueError("Debug seed contains a service key")
    lines = data.splitlines()
    complete = []
    for index, line in enumerate(lines):
        if not line.strip():
            continue
        try:
            if not isinstance(json.loads(line), dict):
                raise ValueError("Seed entries must be JSON objects")
        except json.JSONDecodeError:
            if index == len(lines) - 1 and not data.endswith(b"\n"):
                break
            raise ValueError("Debug seed has an invalid complete line") from None
        complete.append(line)
    return b"\n".join(complete) + (b"\n" if complete else b"")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="Include keys in this local debug build only")
    parser.add_argument("--simulator", action="store_true")
    parser.add_argument("--keys-file", type=Path)
    parser.add_argument("--seed-file", type=Path)
    parser.add_argument("--demo-photo", type=Path, help="Bundle a private JPEG in this live debug build")
    args = parser.parse_args()
    if args.demo_photo and not args.live:
        parser.error("--demo-photo requires --live")
    root = Path(__file__).resolve().parents[1]
    environment = os.environ.copy()
    for name in KEY_NAMES:
        environment.pop(name, None)
        environment.pop("PINKTAX_" + name, None)
    keys = {}
    try:
        if args.live:
            keys = read_keys(args.keys_file or root.parent.parent / ".env")
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 2

    command = ["xcodebuild", "-project", "PinkTax.xcodeproj", "-scheme", "PinkTax", "-configuration", "Debug",
               "-sdk", "iphonesimulator" if args.simulator else "iphoneos", "SYMROOT=" + str(root / "build"), "build"]
    if args.simulator:
        command.append("CODE_SIGNING_ALLOWED=NO")
    log_path = root / "build" / ("simulator-build.log" if args.simulator else "device-build.log")
    log_path.parent.mkdir(exist_ok=True)
    seed_source = args.seed_file or root.parent.parent / "_local/pinktax-ctx/walgreens-warm/seed-pages.jsonl"
    seed_destination = root / "PinkTax/DebugSeedPages.jsonl"
    created_seed = False
    photo_destination = root / "PinkTax" / "PrivateDemoShelf.jpg"
    created_photo = False
    try:
        if args.demo_photo:
            image = args.demo_photo.read_bytes()
            if not image.startswith(b"\xff\xd8\xff"):
                raise ValueError("The demo photo must be a JPEG")
            with photo_destination.open("xb") as destination:
                created_photo = True
                destination.write(image)
        if args.live and seed_source.exists():
            if seed_destination.exists():
                raise ValueError("A debug seed already exists in the app source folder")
            data = seed_bytes(seed_source.read_bytes(), keys)
            if data:
                seed_destination.write_bytes(data)
                created_seed = True
        # The ephemeral config stays outside the repo and is removed after the build.
        with tempfile.NamedTemporaryFile(mode="w", prefix="pinktax-debug-", suffix=".xcconfig") as config:
            config.write("PINKTAX_ENABLE_LIVE = " + ("YES" if args.live else "NO") + "\n")
            for name, value in keys.items():
                config.write("PINKTAX_" + name + " = " + value + "\n")
            config.flush()
            command.extend(["-xcconfig", config.name])
            with log_path.open("w") as log:
                process = subprocess.Popen(command, cwd=root, env=environment, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                for line in process.stdout:
                    log.write(redact(line, keys))
                result = process.wait()
    finally:
        if created_photo:
            photo_destination.unlink(missing_ok=True)
        if created_seed:
            seed_destination.unlink(missing_ok=True)
    print("Build " + ("succeeded" if result == 0 else "failed") + "; log: " + str(log_path))
    return result


if __name__ == "__main__":
    raise SystemExit(main())
