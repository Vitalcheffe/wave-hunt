#!/usr/bin/env python3
"""Wave Hunt — Roblox API type gate.

Runs `luau-lsp analyze` over every .lua under src/ with:
  - the official Roblox global type definitions (globalTypes.d.luau),
  - the Rojo sourcemap (so script.Parent / game:GetService resolve),
and fails the build on RUNTIME-CRITICAL findings only:

  CRITICAL (exit 1):
    - read-only/absent property assignment on a real API type
      (e.g. `params.Exclude = x` -> "Property Exclude of RaycastParams is
      read-only": errors in-game the moment the line runs)
    - members not found on external (Roblox API) types
      (bad enum item names, e.g. ProductPurchaseDecision.NotProcessed)

  NOISE (reported, never fails):
    - `Instance` narrowing after FindFirstChild/Util.Make (analyzer cannot
      know the concrete class; runtime objects are correct)
    - unknown-key families from untyped profile tables ({[string]: any})

This gate exists because these exact bugs shipped once and would have broken
the game in Studio: RaycastParams.Exclude (read-only), SetPriority (no such
ContextActionService member), OccludedOnly (enum item is `Occluded`),
NotProcessed (enum item is `NotProcessedYet`).

Usage:
  python tools/typecheck_gate.py [--analyzer PATH] [--defs PATH] [--sourcemap PATH]
"""

import argparse
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"

READ_ONLY_RE = re.compile(r"Property (\S+) of type '([^']+)' is read-only")
EXT_MEMBER_RE = re.compile(r"Key '([^']+)' not found in external type '([^']+)'")


def find_analyzer(flag_value: str | None) -> str:
    candidates = []
    if flag_value:
        candidates.append(flag_value)
    candidates += [
        str(ROOT / "luau-bin" / "luau-lsp"),
        "/tmp/luau-bin/luau-lsp",
    ]
    on_path = shutil.which("luau-lsp")
    if on_path:
        candidates.append(on_path)
    for c in candidates:
        if c and Path(c).is_file():
            return c
    print("typecheck_gate: luau-lsp binary not found "
          "(pass --analyzer, put it in luau-bin/, or on PATH)")
    sys.exit(2)


def run_analyze(analyzer: str, defs: str, sourcemap: str) -> str:
    files = sorted(str(p) for p in SRC.rglob("*.lua"))
    if not files:
        print("typecheck_gate: no .lua files under src/")
        sys.exit(2)
    proc = subprocess.run(
        [analyzer, "analyze", f"--defs={defs}", f"--sourcemap={sourcemap}",
         "--platform=roblox", *files],
        capture_output=True,
        text=True,
        timeout=300,
    )
    return proc.stdout + proc.stderr


def classify(output: str) -> tuple[list[str], list[str]]:
    critical: list[str] = []
    noise: list[str] = []
    for raw in output.splitlines():
        line = raw.strip()
        if "TypeError" not in line and "TypeError" not in raw:
            continue
        # read-only assignment: fatal unless it is plain Instance narrowing
        # (FindFirstChild -> Instance, runtime object is the right class)
        m = READ_ONLY_RE.search(line)
        if m:
            typ = m.group(2)
            if typ == "Instance" or "error-type" in typ:
                noise.append(line)
            else:
                critical.append(line)
            continue
        m = EXT_MEMBER_RE.search(line)
        if m:
            # external types are real API surface => unknown member is fatal
            critical.append(line)
            continue
        # everything else: inference noise (unknown-key families etc.)
        noise.append(line)
    return critical, noise


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--analyzer", default=None)
    ap.add_argument("--defs", default=str(ROOT / "tools" / "globalTypes.d.luau"))
    ap.add_argument("--sourcemap", default=str(ROOT / "sourcemap.json"))
    args = ap.parse_args()

    defs = Path(args.defs)
    sourcemap = Path(args.sourcemap)
    if not defs.is_file():
        print(f"typecheck_gate: definitions file missing: {defs}")
        return 2
    if not sourcemap.is_file():
        print(f"typecheck_gate: sourcemap missing: {sourcemap} "
              "(generate with `rojo sourcemap default.project.json -o sourcemap.json`)")
        return 2

    analyzer = find_analyzer(args.analyzer)
    output = run_analyze(analyzer, str(defs), str(sourcemap))
    critical, noise = classify(output)

    for line in critical:
        print("CRITICAL " + line)
    for line in noise:
        print("noise    " + line)

    print(f"\napi-critical={len(critical)}  inference-noise={len(noise)}")
    if critical:
        print("TYPE GATE FAILED: real Roblox API errors above would throw at runtime")
        return 1
    print("TYPE GATE PASSED (no runtime-breaking API usage)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
