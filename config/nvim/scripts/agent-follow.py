"""Forward a completed file tool to the Neovim instance hosting this session."""
import base64
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys


def events(event):
    args = event.get("tool_input") or {}
    if isinstance(args, str):
        args = {"input": args}
    name = event.get("tool_name", "")
    cwd = Path(args.get("workdir") or event["cwd"])
    path = args.get("file_path") or args.get("path")
    if path and name in {"Read", "Write", "Edit", "MultiEdit"}:
        yield cwd / path, name, args.get("offset", 1), args.get("new_string", "")[:200]
        return
    patch = args.get("patch") or args.get("input") or args.get("command", "")
    if "*** Begin Patch" in patch:
        for action, path in re.findall(r"^\*\*\* (Update File|Add File|Move to): (.+)$", patch, re.M):
            yield cwd / path, action, 1, ""
    elif name in {"Bash", "exec_command"}:
        # Recognize simple file viewers. Never execute text from an agent command.
        words = shlex.split(args.get("command") or args.get("cmd", ""))
        if words and words[0] in {"cat", "head", "tail", "sed", "nl", "bat"}:
            for word in words[1:]:
                path = cwd / word
                if not word.startswith("-") and path.is_file():
                    yield path, "Read", 1, ""


def main():
    server = os.environ.get("NVIM")
    if not server:
        return
    event = json.load(sys.stdin)
    root = Path(event["cwd"]).resolve()
    for path, action, line, anchor in events(event):
        path = path.resolve()
        if root not in path.parents or not path.is_file() or path.stat().st_size > 1024 * 1024:
            continue
        payload = json.dumps([str(path), action, line, anchor, sys.argv[1]]).encode()
        data = base64.b64encode(payload).decode()
        expr = f"""luaeval("require('config.agent_follow').receive(_A)", '{data}')"""
        subprocess.run(["nvim", "--server", server, "--remote-expr", expr],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, subprocess.TimeoutExpired):
        pass
