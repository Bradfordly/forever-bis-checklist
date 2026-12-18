#!/usr/bin/env bash
# The factory gate's local checks, run from the job's worktree. Paths are relative to the working directory.
#
# Runs locally: the install script's test suite, on Windows PowerShell 5.1 as in CI's install-script job.
# Runs in CI only (the factory waits for CI, ci=required): luacheck and busted on Lua 5.1, gitleaks and
# actionlint. This machine has no Lua toolchain, so those are left to .github/workflows/test.yml.
set -euo pipefail

powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File scripts/test-install.ps1
