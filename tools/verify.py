"""Run the Lua regression suites and map audit from the checkout."""

import argparse
import importlib
import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    runner = parser.add_mutually_exclusive_group()
    runner.add_argument("--lua", default="lua", help="standalone Lua executable")
    runner.add_argument("--lupa", choices=("lua54", "luajit21"), help="use the selected Lupa VM")
    parser.add_argument("suite", nargs="*", help="Lua test files (all suites by default)")
    args = parser.parse_args()
    suites = args.suite or sorted(
        path.relative_to(ROOT).as_posix()
        for path in ROOT.glob("tests/test*.lua")
        if path.name != "test_directory.lua"
    )

    lua = importlib.import_module(f"lupa.{args.lupa}") if args.lupa else None
    if lua:
        print(f"VM: {lua.LUA_VERSION}", flush=True)
        os.chdir(ROOT)
    else:
        subprocess.run([args.lua, "-v"], cwd=ROOT, check=True)

    for suite in suites:
        print(f"=== {suite} ===", flush=True)
        if lua:
            runtime = lua.LuaRuntime()
            runtime.eval("function(path) return assert(loadfile(path))() end")(suite)
        else:
            subprocess.run([args.lua, suite], cwd=ROOT, check=True)

    if not args.suite:
        subprocess.run([sys.executable, "tests/check_map_candidates.py"], cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
