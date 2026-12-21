#!/usr/bin/env bash
# Deploys an exact image (by digest) to a Render web service and waits until it is live.
# Usage: RENDER_API_KEY=... deploy/render-deploy.sh <service-id> <image@sha256:digest>
set -euo pipefail

service_id="${1:?service id required}"
image_ref="${2:?image reference with digest required}"
: "${RENDER_API_KEY:?RENDER_API_KEY must be set}"
api="https://api.render.com/v1"
timeout_seconds="${DEPLOY_TIMEOUT_SECONDS:-900}"

if [[ "${image_ref}" != *@sha256:* ]]; then
  echo "Refusing to deploy '${image_ref}': deploy by digest, never by mutable tag." >&2
  exit 2
fi

render() {
  curl -fsS -H "Authorization: Bearer ${RENDER_API_KEY}" -H "Accept: application/json" "$@"
}

digest="${image_ref##*@}"
body=$(jq -n --arg image "${image_ref}" '{imageUrl: $image, clearCache: "do_not_clear"}')
deploy_id=$(render -X POST -H "Content-Type: application/json" -d "${body}" \
  "${api}/services/${service_id}/deploys" | jq -r '.id? // empty')

# 201 returns the new deploy. When another deploy is still running (for example the first deploy
# of a newly created service), Render queues ours and answers 202 with no body: find it in the
# service's deploy list by image digest.
if [[ -z "${deploy_id}" ]]; then
  echo "Render queued the deploy behind one in progress; looking it up by digest."
  for _ in $(seq 1 24); do
    deploy_id=$(render "${api}/services/${service_id}/deploys?limit=20" | jq -r --arg ref "${image_ref}" \
      --arg sha "${digest}" '[.[].deploy | select(.image.ref == $ref or .image.sha == $sha)][0].id // empty')
    [[ -n "${deploy_id}" ]] && break
    sleep 5
  done
  if [[ -z "${deploy_id}" ]]; then
    echo "Could not find the deploy of ${image_ref} on service ${service_id}." >&2
    exit 1
  fi
fi
echo "Render deploy ${deploy_id} started for ${image_ref}"

deadline=$((SECONDS + timeout_seconds))
while ((SECONDS < deadline)); do
  status=$(render "${api}/services/${service_id}/deploys/${deploy_id}" | jq -r '.status // "unknown"')
  case "${status}" in
    live)
      echo "Deploy ${deploy_id} is live."
      exit 0
      ;;
    build_failed | update_failed | pre_deploy_failed | canceled | deactivated)
      echo "Deploy ${deploy_id} ended with status '${status}'." >&2
      exit 1
      ;;
    *)
      echo "  status: ${status}"
      sleep 15
      ;;
  esac
done
echo "Timed out after ${timeout_seconds}s waiting for deploy ${deploy_id}." >&2
exit 1
