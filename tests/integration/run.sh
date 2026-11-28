#!/usr/bin/env bash
# Integration test of the module against a real Scaleway project (terraform-testing).
#
#   MODE=owner    tests/integration/run.sh   fixture with IAM pull/push identities, owner key
#   MODE=least    tests/integration/run.sh   same fixture without IAM, least-privilege key; prints
#                                            SKIPPED when SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are unset
#   MODE=complete tests/integration/run.sh   examples/complete (two namespaces, IAM) plus a pull/push
#                                            smoke test with podman (when it works) and a destroy with an image
#
# Environment:
#   SCW_ACCESS_KEY, SCW_SECRET_KEY   key of the mode (never printed, never in an argument list)
#   SCW_DEFAULT_PROJECT_ID           sandbox project
#   SCW_DEFAULT_ORGANIZATION_ID      organization (IAM objects of owner and complete)
#   RUN_SUFFIX                       optional, default the epoch (the CI workflow passes the run ID)
#
# Flow: plan, apply, server-side assertions with the scw CLI, anonymous access to the private
# namespace refused, (complete) push with the push key, pull with the pull key, push refused with
# the pull key, anonymous pull refused; the REAL API key secrets are read from Secret Manager into
# 0600 files and searched (positive control first) in the plan JSON, every member of the unzipped
# plan files, the state, the outputs and every captured log; empty second plan; destroy (a
# namespace that still holds images is emptied, only from namespace ids of THIS run's state, if
# the API refuses to delete it); leftover listing by this run's name (list only, nothing is deleted
# by name). Everything is destroyed on exit, also on failure and on SIGINT/SIGTERM. podman never
# touches ${XDG_RUNTIME_DIR}/containers/auth.json: every call uses --authfile under $work.
set -euo pipefail
set +x
umask 077

mode=${MODE:?set MODE to owner, least or complete}
if [ "$mode" = least ]; then
  if [ -z "${SCW_ACCESS_KEY_LEAST:-}" ] || [ -z "${SCW_SECRET_KEY_LEAST:-}" ]; then
    echo "integration[least]: SKIPPED, SCW_ACCESS_KEY_LEAST / SCW_SECRET_KEY_LEAST are not set (TESTING.md)"
    exit 0
  fi
  export SCW_ACCESS_KEY=$SCW_ACCESS_KEY_LEAST SCW_SECRET_KEY=$SCW_SECRET_KEY_LEAST
fi
: "${SCW_ACCESS_KEY:?set SCW_ACCESS_KEY (see TESTING.md)}"
: "${SCW_SECRET_KEY:?set SCW_SECRET_KEY}"
project_id=${SCW_DEFAULT_PROJECT_ID:?set SCW_DEFAULT_PROJECT_ID}
export SCW_DEFAULT_REGION=fr-par

prefix=tfmod-container-registry-it
raw_suffix=$(printf '%s' "${RUN_SUFFIX:-${CI_PIPELINE_ID:-$(date +%s)}}" | tr -c 'a-z0-9-' '-')
name="$prefix-${raw_suffix%-}"
[ "$mode" = owner ] || name="$name-$mode"

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
case $mode in
  owner | least) dir=$root/tests/integration ;;
  complete) dir=$root/examples/complete ;;
  *)
    echo "integration: MODE must be owner, least or complete" >&2
    exit 1
    ;;
esac
has_iam=true
[ "$mode" != least ] || has_iam=false
work=$(mktemp -d)
state=$work/terraform.tfstate
mkdir "$work/logs"
printf '%s\n' "-no-secret-yet-" >"$work/redact"
: >"$work/stderr.txt"
export TF_IN_AUTOMATION=1 TF_INPUT=0 TF_DATA_DIR=$work/.terraform
expires_at=$(date -u -d '+2 days' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+2d +%Y-%m-%dT%H:%M:%SZ)
export TF_VAR_project_id=$project_id TF_VAR_expires_at=$expires_at
if [ "$mode" = complete ]; then
  export TF_VAR_name_prefix=$name
else
  export TF_VAR_name=$name TF_VAR_iam=$has_iam
fi

# podman: every call uses this auth file (never the default under XDG_RUNTIME_DIR).
authfile=$work/auth.json
export REGISTRY_AUTH_FILE=$authfile
default_auth=${XDG_RUNTIME_DIR:-/nonexistent}/containers/auth.json
smoke_image=localhost/tfmod-smoke-${name#"$prefix"-}:1
smoke_remote=""

log() { echo "integration[$mode]: $*"; }
fail() {
  echo "integration[$mode]: FAIL: $*" >&2
  exit 1
}

# tofu with stderr captured: on failure it is printed with every known secret removed, never
# raw to the job log; every stderr is kept under $work/logs for the secret search.
tf() {
  local rc=0
  tofu -chdir="$dir" "$@" 2>>"$work/stderr.txt" || rc=$?
  if [ "$rc" -ne 0 ] && [ -s "$work/stderr.txt" ]; then
    grep -avF -f "$work/redact" "$work/stderr.txt" | tail -40 >&2 || true
  fi
  cat "$work/stderr.txt" >>"$work/logs/stderr.log"
  : >"$work/stderr.txt"
  return "$rc"
}
tfs() { tf "$1" -no-color -state="$state" "${@:2}"; }
json() { python3 -I -c "$1" "${@:2}"; }

# Prints the resources whose name (or description) starts with this run's name. Only lists.
# Returns 0 when nothing is left, 1 when something is, 2 when a listing failed (fail closed:
# a failing scw call, an unparsable answer or an unusable podman means "unknown", never "clean").
list_leftovers() {
  local c out found=0
  for c in "registry namespace list" "iam application list" "iam policy list" "iam api-key list" "secret secret list"; do
    # shellcheck disable=SC2086 # $c is a fixed multi-word command
    if ! out=$(set -o pipefail && scw $c -o json 2>"$work/list.err" | PREFIX=$name python3 -I -c '
import json, os, sys
p = os.environ["PREFIX"]
items = json.load(sys.stdin) or []
for i in items:
    label = i.get("name") or i.get("description") or ""
    if label.startswith(p):
        print("  %s  %s" % (i.get("id") or i.get("access_key"), label))'); then
      echo "listing failed, leftovers unknown [$c]: $(tail -3 "$work/list.err" 2>/dev/null)"
      return 2
    fi
    if [ -n "$out" ]; then
      echo "leftover [$c]:"
      echo "$out"
      found=1
    fi
  done
  if podman info >/dev/null 2>&1; then
    local images
    if ! images=$(podman images --format '{{.Repository}}:{{.Tag}}' 2>"$work/list.err"); then
      echo "listing failed, leftovers unknown [podman images]: $(tail -3 "$work/list.err" 2>/dev/null)"
      return 2
    fi
    if printf '%s\n' "$images" | grep -qF "tfmod-smoke-${name#"$prefix"-}"; then
      echo "leftover [podman image]: tfmod-smoke-${name#"$prefix"-}"
      found=1
    fi
  fi
  return $found
}

# Deletes the images of the namespaces of THIS run's state (ids from the state file only).
empty_namespaces_of_state() {
  local ids id img
  ids=$(tfs output -json 2>/dev/null | json '
import json, sys
try:
    v = json.load(sys.stdin).get("namespace_ids", {}).get("value", {})
except ValueError:
    v = {}
print("\n".join(i.split("/")[-1] for i in v.values()))') || return 1
  for id in $ids; do
    for img in $(scw registry image list "namespace-id=$id" -o json | json 'import json,sys; print("\n".join(i["id"] for i in json.load(sys.stdin) or []))'); do
      scw registry image delete "$img" >/dev/null || return 1
    done
  done
}

# Destroys. If the API refuses to delete a namespace that holds images, empties the namespaces of
# this state and retries once. Sets destroy_note to what happened.
destroy_note=""
destroy_all() {
  if tfs destroy -auto-approve >"$work/logs/destroy.log"; then
    destroy_note="destroy accepted by the API without emptying the namespaces"
    return 0
  fi
  log "destroy failed; emptying the namespaces of this run's state and retrying"
  empty_namespaces_of_state || return 1
  tfs destroy -auto-approve >>"$work/logs/destroy.log" || return 1
  destroy_note="destroy needed the namespaces emptied first (images deleted by this run only)"
}

podman_cleanup() {
  [ -f "$authfile" ] && podman logout --authfile "$authfile" --all >/dev/null 2>&1 || true
  podman rmi -f "$smoke_image" >/dev/null 2>&1 || true
  [ -z "$smoke_remote" ] || podman rmi -f "$smoke_remote:1" "$smoke_remote:2" >/dev/null 2>&1 || true
}

destroyed=false
cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  set +x
  podman_cleanup
  if ! $destroyed && [ -f "$state" ]; then
    log "destroying"
    if ! destroy_all; then
      echo "integration[$mode]: destroy FAILED; state kept in $work (TF_DATA_DIR=$work/.terraform); everything else is deleted; listing what is left (nothing is deleted by name):" >&2
      grep -avF -f "$work/redact" "$work/logs/destroy.log" | tail -20 >&2 || true
      list_leftovers >&2 || true
      find "$work" -mindepth 1 -maxdepth 1 ! -name terraform.tfstate ! -name .terraform -exec rm -rf {} +
      exit 1
    fi
    destroyed=true
  fi
  if $destroyed || [ ! -f "$state" ]; then
    # A namespace that held images is deleted asynchronously (status deleting): list again for up to 2 minutes.
    local attempt=0 clean=false lrc
    while [ "$attempt" -lt 12 ]; do
      lrc=0
      list_leftovers >"$work/leftovers.txt" || lrc=$?
      if [ "$lrc" -eq 0 ]; then
        clean=true
        break
      fi
      # 2 = a listing failed: leftovers are unknown, do not retry.
      [ "$lrc" -ne 2 ] || break
      attempt=$((attempt + 1))
      sleep 10
    done
    if ! $clean; then
      cat "$work/leftovers.txt" >&2
      echo "integration[$mode]: FAIL: resources named $name* are left or could not be listed" >&2
      rc=1
    else
      log "no leftover named $name* (after $attempt retries of 10 s: a namespace holding images is deleted asynchronously)"
    fi
    rm -rf "$work"
  fi
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Fails when the secret held in the file $1 appears in the files $2... (grep -f: never in argv).
assert_absent() {
  local needle=$1 file rc
  shift
  for file in "$@"; do
    [ -s "$file" ] || fail "cannot check ${needle##*/}: ${file##*/} is missing or empty"
    rc=0
    grep -aqF -f "$needle" "$file" || rc=$?
    case $rc in
      0) fail "a secret (${needle##*/}) appears in ${file##*/}" ;;
      1) ;;
      *) fail "grep failed on ${file##*/}" ;;
    esac
  done
}

init() { tf init -no-color -input=false >/dev/null; }

plan_json() {
  tfs plan -out="$work/plan.bin" >"$work/logs/plan.txt"
  tf show -no-color -json "$work/plan.bin" >"$work/plan.json"
}

second_plan_empty() {
  local rc=0
  tfs plan -detailed-exitcode >"$work/logs/plan2.txt" || rc=$?
  [ "$rc" -eq 0 ] || {
    sed -n '/will be\|must be\|forces replacement/,+10p' "$work/logs/plan2.txt" | head -60 >&2 || true
    fail "second plan is not empty (exit $rc)"
  }
  log "second plan empty"
}

tf_out() { tf output -no-color -state="$state" -json >"$work/outputs.json"; }
out_val() {
  json '
import json, sys
v = json.load(open(sys.argv[1]))[sys.argv[2]]["value"]
for k in sys.argv[3:]:
    v = v[k]
print(v)' "$work/outputs.json" "$@"
}

# Writes the secret of the Secret Manager secret $2 to the 0600 file $work/key_$1, without trailing newline.
read_key() {
  scw secret version access "$2" revision=latest_enabled raw=true >"$work/key_$1"
  python3 -I -c '
import sys
p = sys.argv[1]
d = open(p, "rb").read().rstrip(b"\r\n")
assert d, "empty secret"
open(p, "wb").write(d)' "$work/key_$1" || fail "no secret key in Secret Manager ($1)"
  {
    cat "$work/key_$1"
    echo
  } >>"$work/redact"
}

check_namespaces() {
  local k ns_id
  for k in $(json 'import json,sys; print(" ".join(json.load(open(sys.argv[1]))["namespace_ids"]["value"]))' "$work/outputs.json"); do
    ns_id=$(out_val namespace_ids "$k")
    scw registry namespace get "${ns_id#*/}" -o json | json '
import json, sys
n = json.load(sys.stdin)
assert n["is_public"] is False, "namespace is public"
assert n["project_id"] == sys.argv[1], "project"
assert n["name"].startswith(sys.argv[2]), n["name"]
assert n["endpoint"] == sys.argv[3], (n["endpoint"], sys.argv[3])' "$project_id" "$name" "$(out_val namespace_endpoints "$k")" ||
      fail "namespace $k is not private, in the project, with the endpoint of the output"
  done
  log "namespaces are private, in the sandbox project, with the endpoints of the outputs"
}

check_iam() {
  local k pol app ak want
  for k in pull push; do
    pol=$(out_val iam_policy_ids "$k")
    ak=$(out_val iam_api_key_access_keys "$k")
    [ "$k" = pull ] && want=ContainerRegistryReadOnly || want=ContainerRegistryFullAccess
    scw iam rule list "policy-id=$pol" -o json | json '
import json, sys
rules = json.load(sys.stdin)
assert len(rules) == 1, rules
r = rules[0]
assert r["project_ids"] == [sys.argv[1]], "rule is not scoped to the project: %s" % r
assert r["permission_set_names"] == [sys.argv[2]], r["permission_set_names"]' "$project_id" "$want" || fail "policy rule of $k"
    app=$(scw iam policy get "$pol" -o json | json 'import json,sys; print(json.load(sys.stdin)["application_id"])')
    scw iam api-key get "$ak" -o json | json '
import json, sys
k = json.load(sys.stdin)["APIKey"]
assert k["application_id"] == sys.argv[1], "key not bound to the application"
assert k["expires_at"], "key has no expiry"' "$app" || fail "API key of $k"
  done
  log "pull (ContainerRegistryReadOnly) and push (ContainerRegistryFullAccess) identities: project-scoped policies, expiring keys"
}

# P2: the REAL key secrets are the needles.
check_secret_leaks() {
  local k rc
  for k in pull push; do read_key "$k" "$(out_val secret_ids "$k" | sed 's#.*/##')"; done
  # Positive controls: the needle search finds a key appended to a copy of the state, and the
  # access key (not secret) is in the state file.
  {
    cat "$state"
    cat "$work/key_pull"
  } >"$work/control.txt"
  rc=0
  grep -aqF -f "$work/key_pull" "$work/control.txt" || rc=$?
  [ "$rc" -eq 0 ] || fail "search control: the needle search does not find a key in a file that holds it"
  grep -aqF -f <(out_val iam_api_key_access_keys pull | tr -d '\n') "$state" || fail "search control: the access key is not in the state file"
  rm -f "$work/control.txt"
  # Everything a leak could reach: state, a fresh plan (JSON, plan file members), outputs, logs.
  tf output -no-color -state="$state" -json >"$work/outputs.json"
  # the state has no -state flag; for the local state file it is the file itself.
  cp "$state" "$work/state-pull.json"
  tfs plan -out="$work/plan-after.bin" >"$work/logs/plan-after.txt"
  tf show -no-color -json "$work/plan-after.bin" >"$work/plan-after.json"
  rm -rf "$work/planx"
  mkdir "$work/planx"
  python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$work/plan-after.bin" "$work/planx"
  local files=("$state" "$work/state-pull.json" "$work/outputs.json" "$work/plan.json" "$work/plan-after.json")
  while IFS= read -r -d '' f; do files+=("$f"); done < <(find "$work/planx" "$work/logs" -type f -size +0 -print0)
  for k in pull push; do
    assert_absent "$work/key_$k" "${files[@]}"
  done
  log "the real API key secrets (read from Secret Manager) are absent from state, plan JSON, ${#files[@]} files incl. plan file members, outputs and logs"
}

# Pull/push smoke test with podman; every call has --authfile under $work.
smoke() {
  if ! podman info >/dev/null 2>&1; then
    log "NOTE: podman is not usable here: the pull/push data path is NOT exercised (API assertions only)"
    return 0
  fi
  local ep host remote
  ep=$(out_val namespace_endpoints app)
  host=${ep%%/*}
  remote=$ep/smoke
  smoke_remote=$remote
  [ ! -e "$default_auth" ] || log "NOTE: $default_auth pre-exists; it is not used (--authfile) and is checked below"
  mkdir "$work/ctx"
  printf 'tfmod smoke\n' >"$work/ctx/f"
  printf 'FROM scratch\nCOPY f /f\n' >"$work/ctx/Containerfile"
  podman build -q -t "$smoke_image" "$work/ctx" >>"$work/logs/podman.log" 2>&1 || fail "podman build"
  podman tag "$smoke_image" "$remote:1" "$remote:2"
  printf '{}' >"$work/anon.json"
  # needle of the auth file: base64("nologin:<key>")
  python3 -I -c '
import base64, sys
k = open(sys.argv[1], "rb").read()
open(sys.argv[2], "wb").write(base64.b64encode(b"nologin:" + k))' "$work/key_push" "$work/auth_push.needle"
  python3 -I -c '
import base64, sys
k = open(sys.argv[1], "rb").read()
open(sys.argv[2], "wb").write(base64.b64encode(b"nologin:" + k))' "$work/key_pull" "$work/auth_pull.needle"

  podman login --authfile "$authfile" -u nologin --password-stdin "$host" <"$work/key_push" >>"$work/logs/podman.log" 2>&1 || fail "podman login with the push key"
  grep -aqF -f "$work/auth_push.needle" "$authfile" || fail "search control: the auth file does not hold the push credential"
  podman push --authfile "$authfile" "$remote:1" >>"$work/logs/podman.log" 2>&1 || fail "push with the push key failed"
  log "push key: push OK"
  podman logout --authfile "$authfile" --all >>"$work/logs/podman.log" 2>&1 || true
  ! grep -aqF -f "$work/auth_push.needle" "$authfile" || fail "the push credential is still in the auth file after logout"

  podman rmi -f "$remote:1" "$remote:2" >/dev/null 2>&1 || true
  if podman pull --authfile "$work/anon.json" "$remote:1" >>"$work/logs/podman.log" 2>&1; then
    fail "anonymous pull of a PRIVATE namespace succeeded"
  fi
  log "anonymous pull of the private namespace refused"

  podman login --authfile "$authfile" -u nologin --password-stdin "$host" <"$work/key_pull" >>"$work/logs/podman.log" 2>&1 || fail "podman login with the pull key"
  podman pull --authfile "$authfile" "$remote:1" >>"$work/logs/podman.log" 2>&1 || fail "pull with the pull key failed"
  log "pull key: pull OK"
  podman tag "$smoke_image" "$remote:2"
  if podman push --authfile "$authfile" "$remote:2" >>"$work/logs/podman.log" 2>&1; then
    fail "push with the READ-ONLY pull key succeeded"
  fi
  log "pull key: push refused"
  podman logout --authfile "$authfile" --all >>"$work/logs/podman.log" 2>&1 || true
  ! grep -aqF -f "$work/auth_pull.needle" "$authfile" || fail "the pull credential is still in the auth file after logout"
  if [ -e "$default_auth" ]; then
    if grep -aqF -f "$work/auth_pull.needle" "$default_auth" || grep -aqF -f "$work/auth_push.needle" "$default_auth"; then
      fail "a credential reached $default_auth"
    fi
  fi
  assert_absent "$work/key_pull" "$work/logs/podman.log" "$authfile"
  assert_absent "$work/key_push" "$work/logs/podman.log" "$authfile"
  log "credentials never left $work: logout emptied the auth file; podman log and auth file hold no key"

  scw registry image list "namespace-id=$(out_val namespace_ids app | sed 's#.*/##')" -o json | json '
import json, sys
imgs = {i["name"]: i for i in json.load(sys.stdin) or []}
assert "smoke" in imgs and imgs["smoke"]["visibility"] in ("private", "inherit"), imgs' || fail "the pushed image is not listed as private"
  log "pushed image listed by the API in the private namespace"
}

run_all() {
  init
  plan_json
  tfs apply -auto-approve "$work/plan.bin" >"$work/logs/apply.txt"
  log "applied"
  tf_out
  check_namespaces

  # An anonymous request to the private namespace must not be served.
  local ep host path code
  ep=$(out_val namespace_endpoints app)
  host=${ep%%/*}
  path=${ep#*/}
  code=$(curl -sS -o /dev/null -w '%{http_code}' "https://$host/v2/$path/smoke/tags/list" || true)
  case $code in 401 | 403 | 404) log "anonymous registry API call refused: HTTP $code" ;; *) fail "anonymous registry API call returned HTTP $code" ;; esac

  if $has_iam; then
    check_iam
    check_secret_leaks
  fi
  [ "$mode" != complete ] || smoke
  second_plan_empty
}

run_all

destroy_all || fail "destroy failed"
destroyed=true
if $has_iam; then
  assert_absent "$work/key_pull" "$work/logs/destroy.log"
  assert_absent "$work/key_push" "$work/logs/destroy.log"
  log "the key secrets are absent from the destroy log"
fi
log "destroyed: $destroy_note"
log "PASS"
