#!/usr/bin/env bash
# Runs the extracted guard against fixture repos. $1 = extracted guard script.
set -u
guard=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
fixtures=$(cd "$(dirname "$0")" && pwd)/fixtures
fail=0
rnd() { LC_ALL=C tr -dc "$1" </dev/urandom | head -c "$2"; }
aws() { echo "AKIA$(rnd 'A-Z2-7' 16)"; }
gcp() { echo "AIza$(rnd 'A-Za-z0-9_-' 35)"; }
mkrepo() { # fresh repo with the known-public fixture tree
  d=$(mktemp -d); cp -R "$fixtures/." "$d/"; cd "$d"
  mkdir -p matching/spec/capture/files/example.com
  printf 'var k="%s";\n' "$(gcp)" > matching/spec/capture/files/example.com/__analytics.js
  git init -q -b main . && git add -A && git -c user.email=t@t -c user.name=t commit -qm base
}
run() { # $1 expected exit, $2 label, $3 value that must not be printed,
        # $4 "| rule | file |" the failure must name (so a crash cannot pass)
  summary=$(mktemp)
  out=$(GITHUB_STEP_SUMMARY="$summary" bash -eo pipefail "$guard" 2>&1); rc=$?  # as Actions runs it
  out="$out
$(cat "$summary")"
  if [ "$rc" -ne "$1" ]; then echo "FAIL $2: exit $rc, wanted $1"; echo "$out" | tail -5; fail=1; return; fi
  if [ -n "${3:-}" ] && printf '%s' "$out" | grep -qF -- "$3"; then echo "FAIL $2: printed the value"; fail=1; return; fi
  if [ -n "${4:-}" ] && ! printf '%s' "$out" | grep -qF -- "$4"; then echo "FAIL $2: did not report $4"; echo "$out" | tail -5; fail=1; return; fi
  echo "ok   $2"
}
shallow() { # replace the cwd with a depth-1 clone of it, as actions/checkout makes
  src=$(pwd); dst=$(mktemp -d); git clone -q --depth 1 "file://$src" "$dst/r"; cd "$dst/r"
}
# 1. Known-public shapes only: passes.
mkrepo; run 0 "known-public keys in allowlisted places pass"
# 2. An AWS key planted in an allowlisted capture fixture: fails, value withheld.
mkrepo; k=$(aws); printf 'var a="%s";\n' "$k" >> matching/spec/capture/files/example.com/__analytics.js
run 1 "AWS key in an allowlisted capture fails" "$k" "| aws-access-token | matching/spec/capture/files/example.com/__analytics.js |"
# 3. The same key in a test fixture: fails.
mkrepo; k=$(aws); printf 'export const AWS = "%s";\n' "$k" > tests/planted.test.ts
run 1 "AWS key in a test file fails" "$k" "| aws-access-token | tests/planted.test.ts |"
# 4. A Google key outside the capture paths: fails.
mkrepo; k=$(gcp); printf 'const maps = "%s";\n' "$k" > src/maps.ts
run 1 "Google key outside captures fails" "$k" "| gcp-api-key | src/maps.ts |"
# 5. A PR whose commits add then delete a key: the tree is clean, the merge
#    commit's second parent carries it, so the commit scan fails.
mkrepo; k=$(aws); git checkout -q -b pr
printf 'const k = "%s";\n' "$k" > src/leak.ts; git add -A; git -c user.email=t@t -c user.name=t commit -qm add
git rm -q src/leak.ts; git -c user.email=t@t -c user.name=t commit -qm remove
git checkout -q main; git -c user.email=t@t -c user.name=t merge -q --no-ff -m merge pr
shallow
run 1 "a key added and removed inside a PR fails, from a depth-1 checkout" "$k" "| aws-access-token | src/leak.ts |"
# 6. Same merge shape with nothing planted: passes (the commit scan runs clean).
mkrepo; git checkout -q -b pr; echo 'export const x = 1;' > src/x.ts; git add -A
git -c user.email=t@t -c user.name=t commit -qm add; git checkout -q main
git -c user.email=t@t -c user.name=t merge -q --no-ff -m merge pr
shallow
run 0 "a clean PR passes, from a depth-1 checkout"
# 7. A field named `key` outside a Prismic mock is not allowlisted.
mkrepo; k=$(rnd 'a-z0-9' 32); printf 'export const cfg = { key: "%s" };\n' "$k" > src/cfg.ts
run 1 "a key field outside Prismic mocks fails" "$k" "| generic-api-key | src/cfg.ts |"
# 8. A folder named matching/ below the root is not a capture.
mkrepo; k=$(gcp); mkdir -p src/lib/matching; printf 'export const g = "%s";\n' "$k" > src/lib/matching/geo.ts
run 1 "a Google key in a nested matching/ folder fails" "$k" "| gcp-api-key | src/lib/matching/geo.ts |"
exit $fail
