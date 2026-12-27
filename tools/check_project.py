#!/usr/bin/env python3
"""Wave Hunt static checker.

Checks every .lua file under src/:
  1. lexical block balance (function/if/for/while/do.. vs end/until, parens, braces, brackets)
  2. banned patterns (legacy scheduling, globals, raw getgenv...)
  3. --!strict pragma present on the first non-empty line of every module file
  4. Config member sanity (duplicates, ids)
  5. default.project.json + aftman.toml validity
  6. WARN (non-blocking): value-position and/or conditionals (x = c and a or b)
Exits 1 on any failure. Same checker runs in CI (.github/workflows/ci.yml).
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"

BANNED = [
    (r"getgenv", "getgenv"),
    (r"(?<![\w.])_G\.", "_G access"),
    (r"\bloadstring\s*\(", "loadstring"),
    (r"HttpService", "HttpService (not allowed in this game)"),
]

# value-position and/or conditional (x = c and a or b) -> WARN only, see warn_if_expr
IF_EXPR_RE = re.compile(r"=\s*[^\"=\n]*\band\b[^\"=\n]*\bor\b")

def strip_strings_comments(src: str) -> str:
    """Replace string/char literals and comments with spaces (keeps newlines)."""
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("--", i):  # comment (line or long)
            longm = re.match(r"--\[(=*)\[", src[i:])
            if longm:
                closer = "]" + longm.group(1) + "]"
                j = src.find(closer, i)
                j = n if j == -1 else j + len(closer)
                out.append(" " * (j - i))
                i = j
            else:
                j = src.find("\n", i)
                j = n if j == -1 else j
                out.append(" " * (j - i))
                i = j
        elif c in "\"'":
            quote = c
            j = i + 1
            while j < n:
                if src[j] == "\\":
                    j += 2
                    continue
                if src[j] == quote:
                    break
                j += 1
            j = min(j + 1, n)
            out.append(" " * (j - i))
            i = j
        elif src.startswith("[[", i):
            j = src.find("]]", i)
            j = n if j == -1 else j + 2
            out.append(" " * (j - i))
            i = j
        else:
            out.append(c)
            i += 1
    return "".join(out)

OPEN_KW = re.compile(r"\b(function|if|for|while|do|repeat)\b")
KEYWORDS_BLOCK = re.compile(r"\b(function|if|for|while|do|repeat)\b")

def check_balance(path: Path, stripped: str) -> list:
    errors = []
    stack = []
    pairs = {")": "(", "]": "[", "}": "{"}
    depth_stack = []  # (kind, line) where kind in {block, paren-ish}
    # We track: keyword blocks via counters per scope is unreliable; use a simple stack:
    tokens = re.finditer(r"\bfunction\b|\bif\b|\bfor\b|\bwhile\b|\bdo\b|\brepeat\b|\bend\b|\bthen\b|\buntil\b|[(){}\[\]]", stripped)
    # 'end' closes: do/function/if-then/for/while (+their do), repeat closed by until
    for m in tokens:
        t = m.group(0)
        line = stripped.count("\n", 0, m.start()) + 1
        if t in ("function", "repeat"):
            stack.append((t, line))
        elif t in ("if", "for", "while"):
            stack.append((t, line))
        elif t == "do":
            # 'for/while' come with a 'do' — only push when not directly consumed
            if stack and stack[-1][0] in ("for", "while"):
                stack[-1] = ("for-do" if stack[-1][0] == "for" else "while-do", stack[-1][1])
            else:
                stack.append(("do", line))
        elif t == "then":
            if stack and stack[-1][0] == "if":
                stack[-1] = ("if-then", stack[-1][1])
        elif t == "end":
            if not stack:
                errors.append(f"{path.name}:{line}: 'end' with no opener")
            else:
                kind = stack.pop()[0]
                if kind in ("repeat",):
                    errors.append(f"{path.name}:{line}: 'end' closes 'repeat' (need until)")
        elif t == "until":
            if not stack or stack.pop()[0] != "repeat":
                errors.append(f"{path.name}:{line}: 'until' with no matching repeat")
        elif t in ("(", "[", "{"):
            stack.append((t, line))
        elif t in (")", "]", "}"):
            if not stack:
                errors.append(f"{path.name}:{line}: '{t}' with no opener")
            else:
                kind = stack.pop()[0]
                if kind != pairs[t]:
                    errors.append(f"{path.name}:{line}: '{t}' mismatches '{kind}'")
    for kind, line in stack:
        errors.append(f"{path.name}:{line}: unclosed '{kind}'")
    return errors

def check_file(path: Path, raw: str, stripped: str) -> list:
    errors = []
    # --!strict pragma must be the first non-empty line of every module file
    first_non_empty = next((ln for ln in raw.splitlines() if ln.strip()), "")
    if first_non_empty.strip() != "--!strict":
        errors.append(f"{path.name}: missing '--!strict' on first non-empty line")
    # banned patterns (every pattern is checked; no silent skips)
    for pat, msg in BANNED:
        if re.search(pat, raw):
            errors.append(f"{path.name}: banned pattern: {msg}")
    if re.search(r"(?<![\w.])wait\s*\(", raw):
        errors.append(f"{path.name}: banned pattern: legacy wait(")
    if re.search(r"(?<![\w.])spawn\s*\(", raw):
        errors.append(f"{path.name}: banned pattern: legacy spawn(")
    if re.search(r"(?<![\w.])delay\s*\(", raw):
        errors.append(f"{path.name}: banned pattern: legacy delay(")
    errors += check_balance(path, stripped)
    return errors

def warn_if_expr(path: Path, stripped: str) -> list:
    """Value-position and/or conditionals (x = c and a or b) -> WARN only.

    Runs on the stripped source, so string literals and comments are already
    blanked: string-heavy GUI lines cannot false-positive, and `--` comment
    text never reaches the regex. Only lines whose actual code matches
    `= ... and ... or ...` are reported; the heuristic is deliberately
    conservative (a plain `=` followed by both `and` and `or`), so findings
    are reported as WARN, not FAIL.
    """
    warns = []
    for lineno, line in enumerate(stripped.splitlines(), 1):
        if "--" in line:  # comment remnant: impossible after strip, kept for safety
            continue
        if IF_EXPR_RE.search(line):
            warns.append(f"{path.name}:{lineno}: value-position and/or conditional")
    return warns

def check_config() -> list:
    errors = []
    cfg = (SRC / "ReplicatedStorage" / "Shared" / "Config.lua").read_text(encoding="utf-8")
    ids = [int(m) for m in re.findall(r"Id = (\d+)", cfg)]
    if len(ids) != len(set(ids)):
        errors.append("Config: duplicate species Id")
    if len(ids) != 24:
        errors.append(f"Config: expected 24 species, found {len(ids)}")
    weapons = re.findall(r"\[(\d+)\] = \{ Name = \"([^\"]+)\", Cost = (\d+)", cfg)
    if len(weapons) != 8:
        errors.append(f"Config: expected 8 weapons, found {len(weapons)}")
    if not re.search(r"rojo\s*=\s*\"7\.4\.4\"", (ROOT / "aftman.toml").read_text()):
        errors.append("aftman.toml: rojo not pinned to 7.4.4")
    try:
        json.loads((ROOT / "default.project.json").read_text(encoding="utf-8"))
    except Exception as e:
        errors.append(f"default.project.json invalid: {e}")
    return errors

def main() -> int:
    all_errors = []
    all_warns = []
    lua_files = sorted(SRC.rglob("*.lua"))
    if not lua_files:
        print("checker: no lua files found")
        return 1
    for f in lua_files:
        raw = f.read_text(encoding="utf-8")
        stripped = strip_strings_comments(raw)
        errs = check_file(f, raw, stripped)
        all_errors += errs
        status = "FAIL" if errs else "OK  "
        print(f"{status} {f.relative_to(ROOT)}")
        all_warns += warn_if_expr(f, stripped)
    for e in check_config():
        all_errors.append("CONFIG " + e)
    if all_warns:
        print("\n--- warnings (non-blocking) ---")
        for w in all_warns:
            print("WARN " + w)
    if all_errors:
        print("\n--- errors ---")
        for e in all_errors:
            print(e)
        return 1
    print(f"\n{len(lua_files)} files clean.")
    return 0

if __name__ == "__main__":
    sys.exit(main())
