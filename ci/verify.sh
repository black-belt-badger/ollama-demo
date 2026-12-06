#!/usr/bin/env bash
set -euo pipefail
stack test "$@"
git diff --exit-code -- ollama-demo.cabal
