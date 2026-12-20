#!/usr/bin/env bash
# The factory gate's local checks, run from the job's worktree. Paths are relative to the working directory.
#
# Runs what this machine can, with the same commands as CI (.github/workflows/test.yml):
#   - the install script's test suite, on Windows PowerShell 5.1 (Windows only);
#   - luacheck and busted on Lua 5.1 (required off Windows; on Windows, when both are installed).
# CI runs everything on every PR and the factory waits for it (ci=required); gitleaks and actionlint run only there.
set -euo pipefail

has() { command -v "$1" >/dev/null 2>&1; }

windows=no
if has powershell.exe; then windows=yes; fi

if [ "$windows" = yes ]; then
  echo "== install script tests"
  powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File scripts/test-install.ps1
else
  echo "== install script tests: left to CI (no Windows PowerShell here)"
fi

if has luacheck && has busted; then
  echo "== luacheck"
  luacheck BisChecklist spec
  echo "== busted"
  busted --verbose spec
elif [ "$windows" = yes ]; then
  echo "== luacheck and busted: left to CI (not installed here)"
else
  echo "luacheck and busted are needed here; the README's test section has the install commands." >&2
  exit 1
fi
