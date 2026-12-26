#!/usr/bin/env bash
# Tests that tools/ops/collect.sh waits for a sleeping service (#171), with a fake curl and gh.
# Run from the repo root.
set -uo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
mkdir "${tmp}/bin"
# Answers ${ERRORS} times with 502, then with 200.
cat >"${tmp}/bin/curl" <<'STUB'
#!/usr/bin/env bash
[[ "$*" != *info* ]] || echo "$4" >>"${LIMITS}"
echo x >>"${COUNT}"
if (($(wc -l <"${COUNT}") <= ERRORS)); then printf 'bad gateway\n502 0.1'; else printf '{"status":"UP"}\n200 1.5'; fi
STUB
printf '#!/usr/bin/env bash\nexit 1\n' >"${tmp}/bin/gh"
chmod +x "${tmp}/bin/curl" "${tmp}/bin/gh"
export COUNT="${tmp}/count" LIMITS="${tmp}/limits" ERRORS WAKE_PAUSE=0
run() { # <errors> <wake seconds>
  : >"${COUNT}"
  : >"${LIMITS}"
  ERRORS=$1 WAKE_SECONDS=$2 STAGING_URL=http://x PRODUCTION_URL='' PATH="${tmp}/bin:${PATH}" \
    bash tools/ops/collect.sh o/r "${tmp}/out" >"${tmp}/log" 2>&1 || { cat "${tmp}/log"; fail "collect.sh failed"; }
  got=$(jq -r '"\(.http_status) \(.attempts) \(.first_error)"' "${tmp}/out/staging-info.json")
}
run 3 60
[[ "${got}" == "200 4 502" ]] || fail "a service that wakes must end in 200 and keep its first error, got: ${got}"
[[ "$(jq -r .http_status "${tmp}/out/staging-health.json")" == 200 ]] || fail "health must be read after the wake-up"
grep -q 'first answered 502, now 200 after 4 attempts' "${tmp}/log" || fail "the log must say how long it took"
run 0 60
[[ "${got}" == "200 1 " ]] || fail "an awake service is asked once, got: ${got}"
run 9999 0
[[ "${got}" == "502 1 502" ]] || fail "a service that stays down must end in its error, got: ${got}"
# Stops by the clock, and no attempt may run past the limit.
WAKE_PAUSE=1 run 9999 3
[[ "${got}" =~ ^502\ [234]\ 502$ ]] || fail "it must stop at the limit, got: ${got}"
awk '$1 > 3 {bad = 1} END {exit bad}' "${LIMITS}" || fail "an attempt was allowed past the limit: $(xargs <"${LIMITS}")"
run 0 600
[[ "$(cat "${LIMITS}")" == 240 ]] || fail "one attempt gets at most 240 s, got: $(cat "${LIMITS}")"
jq -e .error "${tmp}/out/main-checks.json" >/dev/null || fail "unreadable checks must be named as an error"
echo "the ops collector waits for a sleeping service"
