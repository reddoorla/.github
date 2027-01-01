#!/usr/bin/env bash
# Runs the browser-install step lifted out of ci.yml against a stand-in `pnpm`.
#   test-install.sh <extracted script>
set -u
script=$1
work=$(mktemp -d)
mkdir "$work/bin"
# sudo fails, as pkill does when no apt-get is left to kill. That must not end the step.
printf '#!/bin/sh\nexit 1\n' > "$work/bin/sudo"
# Attempt N behaves as word N of $PLAN: ok, fail or hang.
cat > "$work/bin/pnpm" <<'STUB'
#!/bin/sh
n=$(($(cat "$COUNT") + 1)); echo "$n" > "$COUNT"
case $(echo "$PLAN" | cut -d' ' -f"$n") in
  ok) exit 0 ;;
  hang) exec sleep 30 ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$work/bin/"*
# The same script with a 1 second limit, so a hang costs the test a second.
sed 's/timeout 300 /timeout 1 /' "$script" > "$work/step.sh"
grep -q 'timeout 1 ' "$work/step.sh" || { echo "FAIL the 300s limit is gone"; exit 1; }

failed=0
check() { # name, plan, wanted exit, wanted attempts
  echo 0 > "$work/count"
  PATH="$work/bin:$PATH" COUNT="$work/count" PLAN="$2" timeout 20 bash -e "$work/step.sh" > "$work/out" 2>&1
  rc=$?
  got=$(cat "$work/count")
  if [ "$rc" -eq "$3" ] && [ "$got" -eq "$4" ]; then echo "ok   $1"
  else echo "FAIL $1: exit $rc (want $3), $got attempts (want $4)"; cat "$work/out"; failed=1; fi
}
check "a good install runs once" "ok" 0 1
check "a failed install is tried again" "fail ok" 0 2
check "a hung install is cut off and tried again" "hang ok" 0 2
check "three failures fail the job" "fail fail fail ok" 1 3
exit $failed
