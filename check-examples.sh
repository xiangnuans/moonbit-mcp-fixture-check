#!/bin/sh
set -eu
cd "$(dirname "$0")"

check() {
  expected=$1
  fixture=$2
  actual=0
  output=$(moon run cmd/main --target native -- "$fixture") || actual=$?
  printf '%s\n' "$output"
  if [ "$actual" -ne "$expected" ]; then
    printf 'Expected exit %s for %s, got %s\n' "$expected" "$fixture" "$actual" >&2
    exit 1
  fi
}

check 0 examples/pass.json
check 1 examples/fail.json
check 2 examples/skipped.json
