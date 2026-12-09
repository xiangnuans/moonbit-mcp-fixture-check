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

coverage_code=0
coverage_output=$(moon run cmd/main --target native -- --require-coverage examples/skipped.json) || coverage_code=$?
test "$coverage_code" -eq 1
printf '%s\n' "$coverage_output" | grep -F 'no passing fixture covers this output schema'

json_code=0
json_output=$(moon run cmd/main --target native -- --json examples/fail.json) || json_code=$?
test "$json_code" -eq 1
printf '%s\n' "$json_output" | python3 -c '
import json, sys
report = json.load(sys.stdin)
assert report["input"] == "examples/fail.json"
assert report["exitCode"] == 1 and report["error"] is None
assert {item["name"] for item in report["findings"]} == {
    "quantity-changed-type", "structured-result-omitted", "unknown-tool"
}
'
json_code=0
json_output=$(moon run cmd/main --target native -- --json examples/does-not-exist.json) || json_code=$?
test "$json_code" -eq 2
printf '%s\n' "$json_output" | python3 -c '
import json, sys
report = json.load(sys.stdin)
assert report["exitCode"] == 2 and report["error"] and report["findings"] == []
'

batch_code=0
batch=$(moon run cmd/main --target native -- --json examples/fail.json examples/does-not-exist.json examples/pass.json) || batch_code=$?
test "$batch_code" -eq 2
printf '%s\n' "$batch" | python3 -c '
import json, sys
data = json.load(sys.stdin)
assert data["exitCode"] == 2
assert [item["exitCode"] for item in data["reports"]] == [1, 2, 0]
assert data["reports"][2]["findings"][0]["status"] == "passed"
'

candidate_code=0
candidate=$(moon run cmd/main --target native -- --json --tools-list=examples/candidate-tools.json examples/pass.json) || candidate_code=$?
test "$candidate_code" -eq 1
printf '%s\n' "$candidate" | python3 -c '
import json, sys
data = json.load(sys.stdin)
assert data["toolsListOverride"] == "examples/candidate-tools.json"
assert data["findings"][0]["detail"] == "/quantity violates type"
'
