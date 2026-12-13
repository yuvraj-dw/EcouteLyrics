#!/usr/bin/env bash
# Host-side tests for ECLyricsParser.
# Run from anywhere; on macOS, or Linux with GNUstep/clang + -framework Foundation.
#
#   bash tests/run_tests.sh
#
set -euo pipefail

cd "$(dirname "$0")"

clang -fobjc-arc -framework Foundation parser_tests.m ../tweak/ECLyricsParser.m -o /tmp/parser_tests

/tmp/parser_tests
