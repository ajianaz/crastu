#!/usr/bin/env python3
"""Cora with an agent as the reviewer: no API key, no model call from Cora.

  python3 -I scripts/cora-review.py prepare  [--base REF] --out DIR   writes DIR/prompt.md
  python3 -I scripts/cora-review.py finalize [--base REF] --issues FILE   prints the verdict

Between the two, a fresh agent that did not write the change reads prompt.md and the real files,
and writes the issues array. finalize exits 1 when a major or critical issue is left.
"""
import argparse
import json
import pathlib
import subprocess
import sys


def call(tool, arguments):
    messages = [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-06-18", "capabilities": {},
            "clientInfo": {"name": "cora-review", "version": "1"}}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/call",
         "params": {"name": tool, "arguments": arguments}},
    ]
    server = subprocess.Popen(["cora", "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, text=True)
    try:
        server.stdin.write("".join(json.dumps(m) + "\n" for m in messages))
        server.stdin.flush()
        for line in server.stdout:
            reply = json.loads(line)
            if reply.get("id") == 2:
                if "error" in reply or reply["result"].get("isError"):
                    sys.exit(f"cora-review: {tool} failed: {json.dumps(reply)[:2000]}")
                return json.loads(reply["result"]["content"][0]["text"])
        sys.exit("cora-review: cora mcp ended without an answer")
    finally:
        server.kill()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("step", choices=["prepare", "finalize"])
    parser.add_argument("--base", default="origin/develop")
    parser.add_argument("--out")
    parser.add_argument("--issues")
    args = parser.parse_args()
    git = lambda *a: subprocess.run(["git", *a], check=True, capture_output=True, text=True).stdout
    diff = git("diff", f"{args.base}...HEAD")
    head = git("rev-parse", "--short=8", "HEAD").strip()
    if not diff.strip():
        sys.exit("cora-review: the diff is empty")
    if args.step == "prepare":
        if not args.out:
            parser.error("prepare needs --out")
        result = call("cora.review_prepare", {"diff": diff})
        out = pathlib.Path(args.out)
        out.mkdir(parents=True, exist_ok=True)
        text = "\n\n".join(f"# {key}\n\n{value if isinstance(value, str) else json.dumps(value, indent=1)}"
                           for key, value in result.items())
        (out / "prompt.md").write_text(text)
        print(f"{out / 'prompt.md'} (head {head})")
        return
    if not args.issues:
        parser.error("finalize needs --issues")
    issues = json.loads(pathlib.Path(args.issues).read_text())
    result = call("cora.review_finalize", {"diff": diff, "issues": issues, "min_severity": "major"})
    print(json.dumps(result, indent=1))
    blocked = result.get("should_block")
    if not isinstance(blocked, bool):
        sys.exit("cora-review: no verdict in the answer")
    print(f"Cora (agent, local): {'major or critical issues left' if blocked else 'clean at major'}, head {head}")
    sys.exit(1 if blocked else 0)


if __name__ == "__main__":
    main()
