#!/usr/bin/env python3
"""Send a demo from the Mac through the existing Telegram bot on Ubuntu."""

import argparse
from pathlib import Path
import shlex
import subprocess


REMOTE_SENDER = r"""
import json
from pathlib import Path
import re
import runpy
import subprocess
import sys
import tempfile

mode, caption = sys.argv[1:]
home = Path.home()
bot = runpy.run_path(str(home / "Projects/current/telegram_bot/telegram_codex_bot.py"))
config = bot["load_env_file"](home / ".config/codex-telegram.env")
token = config.get("TELEGRAM_BOT_TOKEN", "")
chat_id = config.get("TELEGRAM_CHAT_ID", "")
if not re.fullmatch(r"[0-9]+:[A-Za-z0-9_-]+", token) or not re.fullmatch(r"[0-9]+", chat_id):
    raise SystemExit("The bot configuration needs a token and a private chat ID.")

def telegram(method, *fields):
    # Pass the token through curl's standard input so it stays out of process arguments.
    url = f"https://api.telegram.org/bot{token}/{method}"
    command = ["curl", "-q", "--silent", "--max-time", "120", "--config", "-", *fields]
    result = subprocess.run(command, input=f'url = "{url}"\n', text=True, capture_output=True)
    if result.returncode:
        raise SystemExit(f"Telegram {method} request failed (curl exit {result.returncode}).")
    try:
        response = json.loads(result.stdout)
    except json.JSONDecodeError:
        raise SystemExit(f"Telegram {method} returned invalid JSON.") from None
    if not response.get("ok"):
        error = response.get("error_code", "unknown")
        raise SystemExit(f"Telegram {method} was rejected (API error {error}).")
    return response["result"]

destination = telegram("getChat", "--data-urlencode", "chat_id=" + chat_id)
if destination.get("type") != "private" or str(destination.get("id")) != chat_id:
    raise SystemExit("The configured destination is not the bot's private chat.")
bot_info = telegram("getMe")
if bot_info.get("username", "").casefold() != "prometheoxbot":
    raise SystemExit("The configured Telegram bot is not @prometheoxbot.")

if mode == "check":
    print(f'@{bot_info["username"]} has access to its configured private chat.')
    raise SystemExit(0)

max_bytes = 49_000_000
with tempfile.TemporaryDirectory(prefix="boardgpt-review-") as directory:
    video = Path(directory) / "BoardGPT-review.mp4"
    total = 0
    with video.open("wb") as output:
        header = sys.stdin.buffer.read(12)
        if header[4:8] != b"ftyp":
            raise SystemExit("Expected an MP4 video.")
        output.write(header)
        total += len(header)
        while chunk := sys.stdin.buffer.read(1024 * 1024):
            total += len(chunk)
            if total > max_bytes:
                raise SystemExit("The demo exceeds the 49 MB upload budget.")
            output.write(chunk)
    message = telegram(
        "sendVideo",
        "--form-string", "chat_id=" + chat_id,
        "--form-string", "caption=" + caption,
        "--form-string", "supports_streaming=true",
        "--form", f"video=@{video};type=video/mp4",
    )
    print(f'Telegram accepted the video (message {message["message_id"]}).')
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--check", action="store_true", help="Verify the bot and private chat without posting.")
    action.add_argument("--send", type=Path, metavar="VIDEO.mp4", help="Post this video to the configured private chat.")
    parser.add_argument("--caption", default="BoardGPT review")
    args = parser.parse_args()

    if len(args.caption) > 500:
        parser.error("Use a caption of at most 500 characters.")
    mode = "check" if args.check else "send"
    remote_command = shlex.join(["python3", "-c", REMOTE_SENDER, mode, args.caption])
    ssh = ["ssh", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes", "resos-ubuntu", remote_command]
    if args.check:
        return subprocess.run(ssh, stdin=subprocess.DEVNULL).returncode

    video = args.send
    if video.suffix.lower() != ".mp4" or not video.is_file() or video.stat().st_size > 49_000_000:
        parser.error("Choose an existing MP4 video of at most 49 MB.")
    with video.open("rb") as stream:
        return subprocess.run(ssh, stdin=stream).returncode


if __name__ == "__main__":
    raise SystemExit(main())
