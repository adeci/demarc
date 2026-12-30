#!/usr/bin/env python3
"""Makes each mistake in mistakes.json to the test site it names and checks how the site is rejected.

A mistake passes when evaluation fails with a message that names the field the mistake is in and has
the words a person needs to fix it. The message must name the file the field is written in, unless
the field was left out and no file writes it, and a line it gives must be a line about the field.
"""

import argparse
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

here = Path(__file__).parent

parser = argparse.ArgumentParser()
parser.add_argument("--nixpkgs-lib", required=True, type=Path)
parser.add_argument("--json", type=Path, help="write every result here")
parser.add_argument("--messages", action="store_true", help="print every message")
args = parser.parse_args()


def nix(file: str, *more: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["nix-instantiate", "--eval", "--strict", "--json", str(here / file), "--arg", "lib", f"import {args.nixpkgs_lib}", *more],
        capture_output=True,
        text=True,
    )


def has_word(message: str, word: str) -> bool:
    return re.search(r"(?<![A-Za-z0-9])" + re.escape(word) + r"(?![A-Za-z0-9])", message, re.I) is not None


def written_at(message: str, location: str, work: Path) -> str:
    """How the message says where the location is written: exact or enclosing line, file, nowhere, or wrong."""
    found = re.search(r"(?<![A-Za-z0-9.])" + re.escape(location) + r"[^\s(]* \(([^():]+):(\d+)\)", message)
    if found is None:
        if "has no value defined" in message:
            return "nowhere"
        return "file" if any(str(file) in message for file in work.iterdir()) else "wrong"
    file, line = Path(found.group(1)), int(found.group(2))
    if not file.is_relative_to(work):
        return "wrong"
    text = file.read_text().splitlines()[line - 1]
    names = location.split(".")
    if re.search(r"(?<![A-Za-z0-9-])" + re.escape(names[-1]) + r'"? =', text):
        return "exact"
    if any(re.search(r"(?<![A-Za-z0-9-])" + re.escape(name) + r'"? =', text) for name in names[:-1]):
        return "enclosing"
    return "wrong"


made = nix("materialize.nix")
if made.returncode != 0:
    sys.exit(made.stderr)
expected = {mistake["id"]: mistake for mistake in json.loads((here / "mistakes.json").read_text())}

results = []
with tempfile.TemporaryDirectory() as tmp:
    for mistake in json.loads(made.stdout):
        work = Path(tmp) / mistake["id"]
        work.mkdir()
        for name, text in mistake["files"].items():
            (work / name).write_text(text)
        outcome = nix("eval.nix", "--arg", "dir", str(work), "--argstr", "site", mistake["site"])
        message = outcome.stderr
        want = expected[mistake["id"]]
        result = {
            "id": mistake["id"],
            "rejected": outcome.returncode != 0,
            "namesLocation": re.search(r"(?<![A-Za-z0-9.])" + re.escape(want["expectLocation"]) + r"(?![A-Za-z0-9])", message) is not None,
            "missingWords": [word for word in want["expectWords"] if not has_word(message, word)],
            "where": written_at(message, want["expectLocation"], work),
            "message": message.replace(str(work) + "/", ""),
        }
        result["good"] = result["rejected"] and result["namesLocation"] and not result["missingWords"] and result["where"] != "wrong"
        results.append(result)

for result in results:
    if args.messages or not result["good"]:
        flaws = [
            flaw
            for flaw, present in [
                ("not rejected", not result["rejected"]),
                ("location not named", not result["namesLocation"]),
                (f"words missing: {', '.join(result['missingWords'])}", bool(result["missingWords"])),
                ("names no file, or a line that is not about it", result["where"] == "wrong"),
            ]
            if present
        ]
        print(f"--- {result['id']}: {'; '.join(flaws) or 'good'}")
        print(result["message"].strip().split("error:")[-1].strip())

summary = {
    "mistakes": len(results),
    "good": sum(result["good"] for result in results),
    **{where: sum(result["where"] == where for result in results) for where in ["exact", "enclosing", "file", "nowhere"]},
}
print(json.dumps(summary))
if args.json:
    args.json.write_text(json.dumps({"summary": summary, "results": results}, indent=2) + "\n")
sys.exit(0 if summary["good"] == summary["mistakes"] else 1)
