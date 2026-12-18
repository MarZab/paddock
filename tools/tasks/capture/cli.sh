#!/bin/bash
#MISE description="Capture sbx and llmman CLI output on the operator's Mac, for fixtures (the M0 capture)"
#USAGE arg "<phase>" help="readonly first, then lifecycle, models; v3 for sbx >= 0.51 kits and sbx env (PAD-73.1), kits for Paddock's own kits (PAD-73.2)" {
#USAGE   choices "readonly" "lifecycle" "models" "v3" "kits" "mounts" "sessions-hostmount" "sessions-env" "ports" "volumes" "volume-changes"
#USAGE }
#USAGE arg "[parts]" help="kits only: a comma-separated choice of status, voice, browser, gateway, claude, opencode (all when left out)"
# M0 CLI contract spike. Run on the operator's Mac, from the repo root.
#
#   mise run capture:cli readonly    # safe: versions, status, lists, --help texts, llmman GETs
#   mise run capture:cli lifecycle   # creates throwaway sbx sandboxes (claude, builder), then removes them
#   mise run capture:cli mounts      # can a folder be added to an existing sandbox without a recreate? (throwaway sandboxes)
#   mise run capture:cli sessions-hostmount  # does a kit's host-mount@1 with --mount keep them in a folder on this Mac?
#   mise run capture:cli sessions-env    # the same through sbx env: an overlay's kits and mounts: (PAD-130)
#   mise run capture:cli ports       # sbx port publish, ls, unpublish, and a stopped sandbox's inactive ports (throwaway sandbox; PAD-163)
#   mise run capture:cli volumes     # a kit's volume@1 (sbx 0.56): listed, kept after sbx rm, reattached, removed (throwaway sandbox; PAD-172)
#   mise run capture:cli volume-changes  # one kit edited between recreates: size and mode, path, dropped, back (throwaway sandbox; PAD-173)
#   mise run capture:cli models      # enables sbx --model (asks), runs a tiny local model, probes llmman from inside
#
# Output goes to .tmp/captures/ (gitignored, outside the Swift package); throwaway projects to .tmp/capture-projects/.
# Run mise run capture:fixtures afterwards to refresh the committed, sanitized fixtures.
# Each capture writes <name>.json or <name>.txt (stdout), <name>.stderr (if any),
# and a line in _index.tsv with the exit code and command.
# Never captures secret values: only names, status codes, and public metadata.
#
# Compatible with the stock macOS bash 3.2.

set -u

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
# raw captures stay local (gitignored); mise run capture:fixtures writes the committed copies
FIX="$ROOT/.tmp/captures"
LLMMAN_BASE="${M0_LLMMAN_BASE:-http://127.0.0.1:17434}"
RUN_ID="m0$(date +%s)"
TESTDIR="$ROOT/.tmp/capture-projects/$RUN_ID"

mkdir -p "$FIX"
INDEX="$FIX/_index.tsv"
[ -f "$INDEX" ] || printf 'name\texit\tseconds\tcommand\n' > "$INDEX"

log() { printf '\033[1m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[33m!!  %s\033[0m\n' "$*"; }

# cap <name> <ext> <cmd...>: run a command, keep stdout/stderr/exit code.
cap() {
  local name="$1" ext="$2"; shift 2
  local out="$FIX/$name.$ext" err="$FIX/$name.stderr" start end rc
  start=$(date +%s)
  # stdin from /dev/null: a confirmation prompt fails fast instead of waiting invisibly
  "$@" > "$out" 2> "$err" < /dev/null
  rc=$?
  end=$(date +%s)
  [ -s "$err" ] || rm -f "$err"
  [ -s "$out" ] || rm -f "$out"
  printf '%s\t%s\t%s\t%s\n' "$name" "$rc" "$((end - start))" "$*" >> "$INDEX"
  printf '  %-40s exit=%s\n' "$name" "$rc"
  return $rc
}

# capture an NDJSON stream for N seconds
cap_stream() {
  local name="$1" secs="$2"; shift 2
  "$@" > "$FIX/$name.ndjson" 2> "$FIX/$name.stderr" &
  local pid=$!
  sleep "$secs"
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  [ -s "$FIX/$name.stderr" ] || rm -f "$FIX/$name.stderr"
  printf '%s\t%s\t%s\t%s\n' "$name" "stream" "$secs" "$*" >> "$INDEX"
  printf '  %-40s streamed %ss\n' "$name" "$secs"
}

confirm() {
  printf '%s [y/N] ' "$1"
  local a; read -r a
  [ "$a" = "y" ] || [ "$a" = "Y" ]
}

# GET only. Prints the body, then a trailing line "http=<code>".
http_get() {
  curl -sS -m 10 -w '\nhttp=%{http_code}\n' "$1"
}

# Print small files under a directory with key/token/secret/password values replaced.
# Character classes instead of sed's /I flag, which BSD sed (macOS) lacks.
redact() {
  sed -E 's/(([Kk][Ee][Yy]|[Tt][Oo][Kk][Ee][Nn]|[Ss][Ee][Cc][Rr][Ee][Tt]|[Pp][Aa][Ss][Ss][Ww][Oo][Rr][Dd])[A-Za-z_]*"?[[:space:]]*[:=][[:space:]]*)[^[:space:],}]+/\1<hidden>/g' "$1"
}
dump_redacted() {
  find "$1" -type f -size -64k | while read -r f; do echo "## $f"; redact "$f"; done
}

# ---------------------------------------------------------------- readonly

phase_readonly() {
  log "host"
  cap host-sw_vers txt sw_vers
  cap host-arch txt uname -m
  cap host-hw txt sysctl -n machdep.cpu.brand_string hw.memsize
  cap host-xcodebuild-version txt xcodebuild -version
  cap host-xcodegen-version txt xcodegen --version
  cap host-swift-version txt swift --version
  # shellcheck disable=SC2016  # expanded by zsh, not here
  cap host-login-path txt /bin/zsh -lc 'echo $PATH'
  cap host-which txt /bin/zsh -lc 'which -a sbx llmman curl jq'
  # where sbx came from, for the example install command
  cap brew-version txt brew --version
  # shellcheck disable=SC2016  # expanded by the inner shell
  cap sbx-binary txt /bin/sh -c 'ls -la "$(command -v sbx)"; realpath "$(command -v sbx)"'
  # shellcheck disable=SC2016
  cap brew-search txt /bin/zsh -lc 'for q in sbx docker-sandboxes llmman; do echo "## $q"; brew search "$q"; done'

  log "sbx"
  cap sbx-version json sbx version --json
  cap sbx-daemon-status json sbx daemon status --format json
  cap sbx-ls json sbx ls --json
  cap sbx-policy-ls json sbx policy ls --json
  cap sbx-settings-providers json sbx settings get model.providers --json
  cap sbx-settings-experimental json sbx settings get platform.allowExperimentalFeatures --json
  cap sbx-settings-feature-model json sbx settings get feature.model --json
  cap sbx-settings-ls json sbx settings ls --json
  cap sbx-template-ls json sbx template ls --json
  cap sbx-policy-profile-ls json sbx policy profile ls --json
  cap sbx-policy-log json sbx policy log --json
  cap sbx-policy-approval-ls json sbx policy approval ls --json
  cap_stream sbx-events-idle 5 sbx events --json

  log "sbx help texts"
  cap help-sbx txt sbx --help
  for sub in version daemon ls events policy run create exec ports stop rm settings secret template kit env cp; do
    cap "help-sbx-$sub" txt sbx "$sub" --help
  done
  cap help-sbx-daemon-status txt sbx daemon status --help
  cap help-sbx-daemon-restart txt sbx daemon restart --help
  cap help-sbx-policy-allow-network txt sbx policy allow network --help
  cap help-sbx-policy-deny-network txt sbx policy deny network --help
  cap help-sbx-policy-check txt sbx policy check --help
  cap help-sbx-policy-ls txt sbx policy ls --help
  cap help-sbx-policy-log txt sbx policy log --help
  cap help-sbx-policy-approval txt sbx policy approval --help
  cap help-sbx-policy-approval-ls txt sbx policy approval ls --help
  cap help-sbx-policy-approval-inspect txt sbx policy approval inspect --help
  cap help-sbx-policy-approval-respond txt sbx policy approval respond --help
  cap help-sbx-policy-profile txt sbx policy profile --help
  cap help-sbx-policy-rm txt sbx policy rm --help
  cap help-sbx-secret-set txt sbx secret set --help
  cap help-sbx-secret-set-custom txt sbx secret set-custom --help
  cap help-sbx-secret-ls txt sbx secret ls --help
  cap help-sbx-settings-get txt sbx settings get --help
  cap help-sbx-settings-set txt sbx settings set --help
  cap help-sbx-settings-unset txt sbx settings unset --help
  cap help-sbx-template-load txt sbx template load --help
  cap help-sbx-template-ls txt sbx template ls --help
  cap help-sbx-template-save txt sbx template save --help
  cap help-sbx-template-rm txt sbx template rm --help
  cap help-sbx-kit-builder txt sbx kit builder --help

  log "sbx 0.53 to 0.55: new commands (PAD-164; read-only, a command sbx does not know just fails)"
  for sub in df inspect port prune diagnose; do
    cap "help-sbx-$sub" txt sbx "$sub" --help
  done
  for sub in ls publish unpublish; do cap "help-sbx-port-$sub" txt sbx port "$sub" --help; done
  cap help-sbx-template-prune txt sbx template prune --help
  cap help-sbx-template-inspect txt sbx template inspect --help
  cap help-sbx-daemon-logs txt sbx daemon logs --help
  cap help-sbx-policy-check-network txt sbx policy check network --help
  cap help-sbx-policy-check-http txt sbx policy check http --help
  # which flag gives JSON is not known yet: both are tried
  cap sbx-df json sbx df --json
  cap sbx-df-format json sbx df --format json
  cap sbx-df-verbose json sbx df --verbose --json
  cap sbx-df-plain txt sbx df
  cap sbx-template-ls-all json sbx template ls --all --digests --no-trunc --json
  # --dry-run only lists what a prune would remove
  cap sbx-template-prune-dry txt sbx template prune --dry-run
  cap sbx-template-prune-dry-json json sbx template prune --dry-run --json
  cap sbx-template-prune-dry-all txt sbx template prune --dry-run --all
  cap sbx-daemon-logs txt sbx daemon logs --tail 50
  cap sbx-diagnose json sbx diagnose --format json
  cap sbx-policy-check-network json sbx policy check network example.com:443 --json
  cap sbx-policy-check-network-plain txt sbx policy check network example.com:443
  # an allowed host names the rule that allowed it (sbx 0.54); with -v the action and resource too
  cap sbx-policy-check-network-allowed json sbx policy check network api.anthropic.com:443 --json
  cap sbx-policy-check-network-allowed-verbose json sbx policy check network api.anthropic.com:443 --json --verbose

  log "sbx 0.56: kit volumes outlive sbx rm, listed and removed with sbx volume (PAD-172; read-only here)"
  cap help-sbx-volume txt sbx volume --help
  for sub in ls rm inspect; do cap "help-sbx-volume-$sub" txt sbx volume "$sub" --help; done
  # which flag gives JSON is not known yet: both are tried
  cap sbx-volume-ls json sbx volume ls --json
  cap sbx-volume-ls-format json sbx volume ls --format json
  cap sbx-volume-ls-plain txt sbx volume ls
  cap sbx-df-volumes json sbx df --verbose --json
  cap sbx-policy-check-network-allowed-plain txt sbx policy check network api.anthropic.com:443 --verbose
  cap sbx-policy-check-network-url json sbx policy check network --json https://api.anthropic.com/v1/messages
  cap sbx-policy-check-network-bad json sbx policy check network --json 'not a host'
  # per sandbox: the first running one, and the first stopped one (inactive port mappings)
  local box state
  for state in running stopped; do
    box=$(sbx ls --json 2>/dev/null | /usr/bin/python3 -c 'import json,sys; s=[x["name"] for x in json.load(sys.stdin) if x["status"]==sys.argv[1] and x.get("workspaces")]; print(s[0] if s else "")' "$state")
    [ -n "$box" ] || continue
    cap "sbx-inspect-$state" json sbx inspect "$box" --json
    cap "sbx-inspect-$state-format" json sbx inspect "$box" --format json
    cap "sbx-port-ls-$state" json sbx port ls "$box" --json
    cap "sbx-port-ls-$state-plain" txt sbx port ls "$box"
    cap "sbx-policy-check-network-$state-allowed" json sbx policy check network --sandbox "$box" api.anthropic.com:443 --json
    cap "sbx-policy-check-network-$state-denied" json sbx policy check network --sandbox "$box" example.com:443 --json
  done

  log "llmman: how sandboxd runs it (risk 4, 5)"
  cap llmman-processes txt /bin/sh -c "ps -axo pid,ppid,user,lstart,command | grep -iE '[l]lmman'"
  # walk each llmman's parent chain up to launchd, to see who starts it
  # shellcheck disable=SC2016  # expanded by the inner shell
  cap llmman-parents txt /bin/sh -c 'for p in $(pgrep -i llmman); do echo "## llmman $p"; while [ "$p" -gt 1 ]; do ps -o pid=,ppid=,user=,lstart=,command= -p "$p"; p=$(ps -o ppid= -p "$p" | tr -d " "); [ -n "$p" ] || break; done; done'
  cap llmman-all-listeners txt /bin/sh -c "lsof -nP -iTCP -sTCP:LISTEN | grep -iE 'llmman|17434'"
  cap launchd-sbx txt /bin/sh -c "launchctl list | grep -iE 'docker|sandbox|llmman'; ls -la \"$HOME/Library/LaunchAgents\" 2>/dev/null | grep -iE 'docker|sandbox|llmman'"
  # shellcheck disable=SC2016  # expanded by the inner shell
  cap llmman-listen txt /bin/sh -c 'for p in $(pgrep -i llmman); do lsof -nP -a -p "$p" -iTCP -sTCP:LISTEN; done'
  cap llmman-version-cli txt llmman --version
  cap help-llmman txt llmman --help

  log "sbx's model kits (to see what --model sets up for claude; key/token values hidden)"
  local kits="$HOME/Library/Application Support/com.docker.sandboxes/sandboxes/sandboxd/model-kits"
  cap sbx-model-kits-layout txt /usr/bin/find "$kits" -maxdepth 3
  cap sbx-model-kits-files txt dump_redacted "$kits"

  log "llmman files (names and line counts only, never contents)"
  cap llmman-data-layout txt /usr/bin/find "$HOME/.local/share/llmman" -maxdepth 2 -not -path "*/store/blobs/*"
  cap llmman-config-layout txt /bin/ls -la "$HOME/.config/llmman"
  cap llmman-prompts-count txt /bin/sh -c "wc -l < \"$HOME/.local/share/llmman/prompts.jsonl\""

  log "llmman API at $LLMMAN_BASE (GET only; /llmman/shell without upgrade is a status check)"
  cap llmmanapi-version json http_get "$LLMMAN_BASE/api/version"
  cap llmmanapi-tags json http_get "$LLMMAN_BASE/api/tags"
  cap llmmanapi-ps json http_get "$LLMMAN_BASE/api/ps"
  cap llmmanapi-node json http_get "$LLMMAN_BASE/llmman/node"
  cap llmmanapi-shell-status json http_get "$LLMMAN_BASE/llmman/shell"
  cap llmmanapi-providers json http_get "$LLMMAN_BASE/llmman/providers"
  cap llmmanapi-v1-models json http_get "$LLMMAN_BASE/v1/models"
  if grep -q '"enabled": *true' "$FIX/llmmanapi-shell-status.json" 2>/dev/null; then
    warn "llmman's web shell is ENABLED. Paddock will require LLMMAN_SHELL=off (see backlog doc Models)."
  fi
}

# ---------------------------------------------------------------- lifecycle

cleanup_sandboxes() {
  for n in "$RUN_ID-claude" "$RUN_ID-build" "$RUN_ID-model" "$RUN_ID-opencode"; do
    sbx rm --force "$n" >/dev/null 2>&1
  done
}

phase_lifecycle() {
  log "will create sandboxes $RUN_ID-claude and $RUN_ID-build on folder $TESTDIR, then remove them"
  confirm "Proceed?" || return 0
  mkdir -p "$TESTDIR" && echo "m0 test" > "$TESTDIR/README.md"
  trap cleanup_sandboxes EXIT

  "$(command -v sbx)" events --json > "$FIX/sbx-events-lifecycle.ndjson" 2> "$FIX/sbx-events-lifecycle.stderr" &
  local ev=$!

  log "gateway plumbing: a throwaway local HTTP server stands in for Paddock's gateway (risk 4)"
  local gw=17480
  mkdir -p "$TESTDIR/www/v1" && echo "allowed" > "$TESTDIR/www/v1/ok.txt" && echo "should be blocked" > "$TESTDIR/www/other.txt"
  /usr/bin/python3 -m http.server "$gw" --bind 127.0.0.1 --directory "$TESTDIR/www" > "$FIX/gw-test-server.log" 2>&1 &
  local gwpid=$!
  sleep 1

  log "claude sandbox: per-sandbox denies (risk 9), -e variables (risk 5), HTTP rule (risk 4)"
  # the bare -e form takes the value from this process's environment, like the gateway token will
  PADDOCK_M0_SECRET="not-a-real-secret" cap sbx-create-claude txt sbx create --name "$RUN_ID-claude" \
    --deny-network localhost:5432 --deny-network localhost:17434 \
    -e PADDOCK_M0_VAR=hello -e PADDOCK_M0_SECRET claude "$TESTDIR"
  cap sbx-policy-allow-gw txt sbx policy allow network --sandbox "$RUN_ID-claude" "localhost:$gw" --method GET --path '/v1/**'
  cap sbx-policy-ls-claude json sbx policy ls "$RUN_ID-claude" --json
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap sbx-exec-claude-env txt sbx exec "$RUN_ID-claude" /bin/sh -c 'echo "VAR=${PADDOCK_M0_VAR:-unset} SECRET=${PADDOCK_M0_SECRET:+set}"'
  cap sbx-exec-claude-denied-5432 txt sbx exec "$RUN_ID-claude" /bin/sh -c "curl -sS -m 5 http://host.docker.internal:5432/ 2>&1; echo; echo exit=\$?"
  cap sbx-exec-claude-llmman-direct txt sbx exec "$RUN_ID-claude" /bin/sh -c "curl -sS -m 5 http://host.docker.internal:17434/llmman/shell 2>&1; echo; echo exit=\$?"
  cap sbx-exec-claude-gw-allowed txt sbx exec "$RUN_ID-claude" /bin/sh -c "curl -sS -m 5 -w '\nhttp=%{http_code}\n' http://host.docker.internal:$gw/v1/ok.txt 2>&1"
  cap sbx-exec-claude-gw-other-path txt sbx exec "$RUN_ID-claude" /bin/sh -c "curl -sS -m 5 -w '\nhttp=%{http_code}\n' http://host.docker.internal:$gw/other.txt 2>&1"
  cap sbx-exec-claude-gw-post txt sbx exec "$RUN_ID-claude" /bin/sh -c "curl -sS -m 5 -X POST -d x -w '\nhttp=%{http_code}\n' http://host.docker.internal:$gw/v1/ok.txt 2>&1"
  # a host no rule decides: does sbx publish a pending approval for it? (then list and inspect it)
  cap sbx-exec-claude-unknown-host txt sbx exec "$RUN_ID-claude" /bin/sh -c "curl -sS -m 10 -o /dev/null -w 'http=%{http_code}\n' https://example.org/ 2>&1"
  cap sbx-policy-approval-ls-claude json sbx policy approval ls --json
  # shellcheck disable=SC2016  # expanded by the inner shell
  cap sbx-policy-approval-inspect-claude json /bin/sh -c 'id=$(sbx policy approval ls -q 2>/dev/null | head -n1); [ -n "$id" ] && sbx policy approval inspect "$id" --json'
  kill "$gwpid" 2>/dev/null; wait "$gwpid" 2>/dev/null
  # after the allowed and denied requests above, so the log has both
  cap sbx-policy-log-claude json sbx policy log "$RUN_ID-claude" --json
  cap sbx-ls-with-claude json sbx ls --json
  cap sbx-exec-claude-pwd txt sbx exec "$RUN_ID-claude" /bin/sh -c 'pwd; ls -la; id'
  cap sbx-stop-claude txt sbx stop "$RUN_ID-claude"
  cap sbx-ls-claude-stopped json sbx ls --json
  # do -e variables survive a stop and start?
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap sbx-exec-claude-env-after-restart txt sbx exec "$RUN_ID-claude" /bin/sh -c 'echo "VAR=${PADDOCK_M0_VAR:-unset} SECRET=${PADDOCK_M0_SECRET:+set}"'
  cap sbx-stop-claude-again txt sbx stop "$RUN_ID-claude"

  log "builder: build a Dockerfile inside a sandbox, no host Docker"
  mkdir -p "$TESTDIR/build" && printf 'FROM scratch\nCOPY README.md /README.md\n' > "$TESTDIR/build/Dockerfile.sandbox"
  cp "$TESTDIR/README.md" "$TESTDIR/build/"
  # sbx requires a read/write primary workspace, so the builder mounts nothing and the
  # build context is copied in; the builder cannot write to the project at all
  cap sbx-create-builder txt sbx create --name "$RUN_ID-build" shell
  cap sbx-cp-context-in txt sbx cp "$TESTDIR/build" "$RUN_ID-build:/tmp/ctx"
  cap sbx-exec-builder-build txt sbx exec "$RUN_ID-build" /bin/sh -c \
    "cd /tmp/ctx && ls -la && docker build -t paddock/m0:test -f Dockerfile.sandbox . && docker save -o /tmp/image.tar paddock/m0:test && ls -la /tmp/image.tar"
  cap sbx-cp-builder txt sbx cp "$RUN_ID-build:/tmp/image.tar" "$ROOT/.tmp/capture-projects/image.tar"
  cap sbx-template-load txt sbx template load "$ROOT/.tmp/capture-projects/image.tar"
  cap sbx-template-ls-after-load json sbx template ls --json
  cap sbx-rm-builder json sbx rm --force --json "$RUN_ID-build"
  cap sbx-template-rm txt sbx template rm --force paddock/m0:test
  rm -f "$ROOT/.tmp/capture-projects/image.tar"

  log "remove"
  cap sbx-rm-claude json sbx rm --force --json "$RUN_ID-claude"
  sleep 3
  kill "$ev" 2>/dev/null; wait "$ev" 2>/dev/null
  [ -s "$FIX/sbx-events-lifecycle.stderr" ] || rm -f "$FIX/sbx-events-lifecycle.stderr"
  cap sbx-ls-after-rm json sbx ls --json
}

# ---------------------------------------------------------------- mounts

# Whether a folder can be added to a sandbox that exists (sbx 0.51's secret help speaks of "mounts
# added to a running sandbox later"; no command says how). Each try is followed by sbx ls and a
# look from inside, so the captures show what each did. Throwaway sandboxes, removed at the end.
# sbx port (0.54): what publish and unpublish take and print, and how a stopped sandbox's kept
# ports are listed (inactive), by `sbx port ls`, the deprecated `sbx ports`, and `sbx ls` (PAD-163).
phase_ports() {
  local dir="$TESTDIR/ports" box="$RUN_ID-ports"
  log "will create sandbox $box in $dir, publish ports 18471 to 18473 on loopback, stop it, and remove it"
  confirm "Proceed?" || return 0
  mkdir -p "$dir"
  echo "ports" > "$dir/README.md"
  trap 'sbx rm --force "$RUN_ID-ports" >/dev/null 2>&1' EXIT
  cap ports-sbx-version json sbx version --json
  cap ports-create txt sbx create --name "$box" --no-progress shell "$dir"
  cap ports-run txt sbx run --detach --name "$box"

  look() {
    cap "ports-$1-port-ls" json sbx port ls "$box" --json
    cap "ports-$1-port-ls-plain" txt sbx port ls "$box"
    cap "ports-$1-ports-old" json sbx ports "$box" --json
    cap "ports-$1-ls" json sbx ls --json
  }

  log "1. publish: Paddock's spec (loopback IPv4), both families, and an ephemeral host port"
  cap ports-publish json sbx port publish "$box" 127.0.0.1:18471:8001 --json
  cap ports-publish-plain txt sbx port publish "$box" 127.0.0.1:18472:8002
  cap ports-publish-tcp json sbx port publish "$box" 18473:8003/tcp --json
  cap ports-publish-ephemeral json sbx port publish "$box" 8004 --json
  cap ports-publish-again json sbx port publish "$box" 127.0.0.1:18471:8001 --json
  cap ports-publish-overlap json sbx port publish "$box" 0.0.0.0:18471:8005 --json
  look published

  log "2. stopped: the kept ports are inactive"
  cap ports-stop txt sbx stop "$box"
  look stopped

  log "3. started again, then unpublish: with the host IP as Paddock passes it, IPv6, host:sandbox, and the sandbox port alone"
  cap ports-run-again txt sbx run --detach --name "$box"
  look restarted
  cap ports-unpublish-ip json sbx port unpublish "$box" 127.0.0.1:18471:8001 --json
  cap ports-unpublish-ipv6 json sbx port unpublish "$box" '[::1]:18473:8003' --json
  cap ports-unpublish-ipv6-bare json sbx port unpublish "$box" ::1:18473:8003 --json
  look after-ip
  cap ports-unpublish-hostport json sbx port unpublish "$box" 18472:8002 --json
  cap ports-unpublish-port json sbx port unpublish "$box" 8003 --json
  cap ports-unpublish-gone json sbx port unpublish "$box" 18472:8002 --json
  look after-all

  log "remove"
  cap ports-rm json sbx rm --force --json "$box"
  trap - EXIT
}

phase_mounts() {
  local dir="$TESTDIR/mounts" cli="$RUN_ID-mnt" env="$RUN_ID-mntenv"
  log "will create sandboxes $cli and $env in $dir, try to add a folder to each, then remove them"
  confirm "Proceed?" || return 0
  mkdir -p "$dir/project" "$dir/extra-a" "$dir/extra-b" "$dir/env/project" "$dir/env/extra"
  echo "project" > "$dir/project/README.md"
  echo "extra a" > "$dir/extra-a/marker.txt"
  echo "extra b" > "$dir/extra-b/marker.txt"
  echo "env extra" > "$dir/env/extra/marker.txt"
  trap 'sbx rm --force "$RUN_ID-mnt" >/dev/null 2>&1; sbx rm --force "$RUN_ID-mntenv" >/dev/null 2>&1' EXIT
  cap mounts-sbx-version json sbx version --json

  # what the sandbox sees of both extra folders
  look() {
    cap "mounts-$1-ls" json sbx ls --json
    cap "mounts-$1-inside" txt sbx exec "$2" /bin/sh -c \
      "for f in '$dir/extra-a' '$dir/extra-b' '$dir/env/extra'; do echo \"## \$f\"; ls -la \"\$f\" 2>&1; cat \"\$f/marker.txt\" 2>&1; done"
  }

  log "1. the CLI: create with one extra folder, then name the sandbox again with two"
  cap mounts-create txt sbx create --name "$cli" shell "$dir/project" "$dir/extra-a:ro"
  look created "$cli"
  cap mounts-run-again txt sbx run --name "$cli" --detach shell "$dir/project" "$dir/extra-a:ro" "$dir/extra-b:ro"
  look after-run "$cli"
  cap mounts-create-again txt sbx create --name "$cli" shell "$dir/project" "$dir/extra-a:ro" "$dir/extra-b:ro"
  look after-create "$cli"

  log "2. sbx env: create from a file, add a workspace to it, plan, and apply"
  cat > "$dir/env/project/sbxenv.yaml" <<YAML
schemaVersion: "1"
name: $env
agent: shell
workspace: .
YAML
  cap mounts-env-create txt sbx env create "$dir/env/project/sbxenv.yaml" --skip-host-commands --force
  look env-created "$env"
  cat >> "$dir/env/project/sbxenv.yaml" <<YAML
additionalWorkspaces:
  - { path: ../extra, readOnly: true }
YAML
  cap mounts-env-plan txt sbx env plan "$dir/env/project/sbxenv.yaml"
  cap mounts-env-plan-json json sbx env plan "$dir/env/project/sbxenv.yaml" --json
  cap mounts-env-apply txt sbx env create "$dir/env/project/sbxenv.yaml" --skip-host-commands --force
  look env-applied "$env"

  log "remove"
  cap mounts-rm json sbx rm --force --json "$cli" "$env"
  trap - EXIT
}

# ---------------------------------------------------------------- sessions-hostmount

# A mixin kit declaring host-mount@1 at ~/.claude/projects, given a folder on this Mac with
# sbx create --mount: owner and writability inside, whether a session shows on the Mac and survives
# Paddock's recreate, what a link made inside looks like on the Mac, and what sbx does without
# --mount (PAD-127).
phase_sessions_hostmount() {
  local dir="$TESTDIR/sessions-hostmount" name="$RUN_ID-sessh" bare="$RUN_ID-sessh0" kit host
  kit="$dir/kit/paddock-sessions-probe"
  host="$dir/claude-sessions"
  log "will create sandboxes $name and $bare (claude) with a probe kit mounting $host at ~/.claude/projects, recreate $name twice, then remove both"
  confirm "Proceed?" || return 0
  mkdir -p "$dir/project" "$dir/extra" "$kit" "$host"
  chmod 700 "$host"
  echo "project" > "$dir/project/README.md"
  cat > "$kit/paddock-sessions-probe.yaml" <<'YAML'
# syntax=docker/sandbox-kit:3
schemaVersion: "3"
kind: mixin
version: "0.0.1"
displayName: Paddock sessions probe
description: Keeps Claude Code's sessions in a folder on the Mac.
provides: [paddock-sessions-probe]

capabilities:
  - type: com.docker.sandbox/host-mount@1
    config:
      path: /home/agent/.claude/projects
YAML
  trap 'sbx rm --force "$RUN_ID-sessh" >/dev/null 2>&1; sbx rm --force "$RUN_ID-sessh0" >/dev/null 2>&1' EXIT
  cap sessions-hostmount-sbx-version json sbx version --json
  cap sessions-hostmount-kit-validate txt sbx kit validate "$kit"

  look() {
    # shellcheck disable=SC2016  # expanded inside the sandbox
    cap "sessions-hostmount-$1-inside" txt sbx exec "$2" /bin/sh -c \
      'id; echo "## projects"; ls -lad "$HOME/.claude/projects" 2>&1; ls -la "$HOME/.claude/projects" 2>&1 | head; echo "## mounts"; grep -E "claude" /proc/mounts 2>&1; echo "## marker"; cat "$HOME/.claude/projects/paddock-probe/probe.jsonl" 2>&1'
    cap "sessions-hostmount-$1-host" txt /bin/sh -c "ls -laR '$host' 2>&1 | head -30"
  }

  log "1. create with the kit and --mount; can the agent write, and does it show on the Mac?"
  if ! cap sessions-hostmount-create txt sbx create --name "$name" --kit "$kit" --mount "$host:/home/agent/.claude/projects" claude "$dir/project"; then
    warn "create failed; see sessions-hostmount-create"
    return 1
  fi
  look created "$name"
  # a session, and a link pointing out of the folder (how it looks on the Mac)
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap sessions-hostmount-write txt sbx exec "$name" /bin/sh -c \
    'mkdir -p "$HOME/.claude/projects/paddock-probe" && echo "{\"probe\":\"kept\"}" > "$HOME/.claude/projects/paddock-probe/probe.jsonl" && ln -s /etc/passwd "$HOME/.claude/projects/paddock-probe/link" && echo written'
  look written "$name"
  cap sessions-hostmount-ls json sbx ls --json

  log "2. recreate as Paddock does"
  cap sessions-hostmount-rm-1 json sbx rm --force --json "$name"
  cap sessions-hostmount-recreate txt sbx create --name "$name" --kit "$kit" --mount "$host:/home/agent/.claude/projects" claude "$dir/project"
  look recreated "$name"

  log "3. recreate with an extra folder"
  cap sessions-hostmount-rm-2 json sbx rm --force --json "$name"
  cap sessions-hostmount-recreate-extra txt sbx create --name "$name" --kit "$kit" --mount "$host:/home/agent/.claude/projects" claude "$dir/project" "$dir/extra:ro"
  look recreated-extra "$name"

  log "4. the kit without --mount: what does sbx mount?"
  cap sessions-hostmount-bare-create txt sbx create --name "$bare" --kit "$kit" claude "$dir/project"
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap sessions-hostmount-bare-inside txt sbx exec "$bare" /bin/sh -c 'ls -lad "$HOME/.claude/projects" 2>&1; grep -E "claude" /proc/mounts 2>&1'
  cap sessions-hostmount-bare-ls json sbx ls --json

  log "remove"
  cap sessions-hostmount-rm json sbx rm --force --json "$name" "$bare"
  cap sessions-hostmount-after-rm-host txt /bin/sh -c "ls -laR '$host' 2>&1 | head -30"
  trap - EXIT
}

# ---------------------------------------------------------------- volumes

# A mixin kit declaring volume@1: what sbx volume ls (JSON and table) and sbx df list for it while
# the sandbox runs, after it stopped, after sbx rm (sbx 0.56 keeps a kit's block volume, which
# belongs to the sandbox name), whether a sandbox created again with the same name gets the data
# back, and what sbx volume rm takes and prints (PAD-172).
# A kit's volume changed between recreates, as Paddock's Add Volume will (PAD-173): one kit, its
# file rewritten each step, the sandbox removed and created again by the same name. Is the volume
# made at sbx create or at the first run; what a changed size and mode, a changed path, a dropped
# volume, and one brought back do to the volumes sbx keeps and to their data.
phase_volume_changes() {
  local dir="$TESTDIR/volume-changes" name="$RUN_ID-volc" kit vols vol
  kit="$dir/kit/paddock-volume-change"
  log "will create sandbox $name (shell) five times with one kit whose volume changes, try sbx volume rm while it exists, then remove it and its volumes"
  confirm "Proceed?" || return 0
  mkdir -p "$dir/project" "$kit"
  echo "volume changes" > "$dir/project/README.md"

  # kitfile STEP [PATH SIZE MODE]: the kit with one volume, or none without PATH
  kitfile() {
    {
      printf '%s\n' '# syntax=docker/sandbox-kit:3' 'schemaVersion: "3"' 'kind: mixin' "version: \"0.0.$1\"" \
        'displayName: Paddock volume change probe' 'description: A volume that changes between recreates.' \
        'provides: [paddock-volume-change]' ''
      if [ -n "${2:-}" ]; then
        printf '%s\n' 'capabilities:' '  - type: com.docker.sandbox/volume@1' '    config:' "      path: $2"
        if [ -n "${3:-}" ]; then printf '      size: "%s"\n' "$3"; fi
        if [ -n "${4:-}" ]; then printf '      mode: "%s"\n' "$4"; fi
      else
        printf '%s\n' 'capabilities: []'
      fi
    } > "$kit/paddock-volume-change.yaml"
    cp "$kit/paddock-volume-change.yaml" "$FIX/volc-$1-kit.yaml"
  }
  look() {
    cap "volc-$1-volume-ls" json sbx volume ls --json
    cap "volc-$1-df" json sbx df --verbose --json
  }
  inside() {
    # shellcheck disable=SC2016  # expanded inside the sandbox
    cap "volc-$1-inside" txt sbx exec "$name" /bin/sh -c \
      'for d in /home/agent/vol-a /home/agent/vol-b; do echo "## $d"; ls -lad "$d" 2>&1; df -h "$d" 2>&1 | tail -1; grep " $d " /proc/mounts 2>&1; cat "$d/marker.txt" 2>&1; done'
  }
  # volume_at PATH: the name of this sandbox's volume at PATH (for the probe only: Paddock reads JSON)
  volume_at() {
    sbx volume ls --sandbox "$name" --json 2>/dev/null < /dev/null \
      | /usr/bin/python3 -I -c 'import json,sys; print(next((v["name"] for v in json.load(sys.stdin) if v["path"]==sys.argv[1]), ""))' "$1"
  }
  create() {
    cap "volc-$1-create" txt sbx create --name "$name" --kit "$kit" --no-progress shell "$dir/project"
  }
  again() {
    cap "volc-$1-rm" json sbx rm --force --json "$name"
    create "$1"
  }

  trap 'sbx rm --force "$RUN_ID-volc" >/dev/null 2>&1' EXIT
  cap volc-sbx-version json sbx version --json
  look before

  log "1. created with vol-a (64 MiB), not started: is the volume there yet?"
  kitfile 1 /home/agent/vol-a 67108864
  cap volc-1-kit-validate txt sbx kit validate "$kit"
  create 1 || { warn "create failed; see volc-1-create.stderr"; return 1; }
  look 1-created
  cap volc-1-run txt sbx run --detach --name "$name"
  cap volc-1-write txt sbx exec "$name" /bin/sh -c 'echo a > /home/agent/vol-a/marker.txt && echo written'
  inside 1
  look 1-running

  log "2. same path, 128 MiB and mode 0700: the same volume, resized?"
  kitfile 2 /home/agent/vol-a 134217728 0700
  again 2
  inside 2
  look 2

  log "3. path vol-b instead: is vol-a's volume left over, and a new one made?"
  kitfile 3 /home/agent/vol-b 67108864
  again 3
  cap volc-3-write txt sbx exec "$name" /bin/sh -c 'echo b > /home/agent/vol-b/marker.txt && echo written'
  inside 3
  look 3

  log "4. no volume: are both left over?"
  kitfile 4
  again 4
  inside 4
  look 4

  log "4b. sbx volume rm on vol-b, not in the kit, while the sandbox exists (and runs)"
  cap volc-4b-ls json sbx ls --json
  vol=$(volume_at /home/agent/vol-b)
  if [ -n "$vol" ]; then
    if ! cap volc-4b-volume-rm json sbx volume rm --json "$vol"; then
      cap volc-4b-volume-rm-force json sbx volume rm --force --json "$vol"
    fi
  else
    warn "no volume at /home/agent/vol-b in sbx volume ls"
  fi
  look 4b

  log "5. vol-a again: is its data back?"
  kitfile 5 /home/agent/vol-a 67108864
  again 5
  inside 5
  look 5

  log "5b. sbx volume rm (no --force) on vol-a, mounted in the running sandbox: does sbx refuse?"
  vol=$(volume_at /home/agent/vol-a)
  if [ -n "$vol" ]; then
    cap volc-5b-volume-rm json sbx volume rm --json "$vol"
    inside 5b
    look 5b
  fi

  log "6. removed, then its volumes"
  cap volc-6-rm json sbx rm --force --json "$name"
  vols=$(sbx volume ls -q --sandbox "$name" 2>/dev/null < /dev/null)
  if [ -n "$vols" ]; then
    # shellcheck disable=SC2086  # one argument per name
    cap volc-6-volume-rm json sbx volume rm --force --json $vols
  fi
  look 6
  if [ -n "$(sbx volume ls -q --sandbox "$name" 2>/dev/null < /dev/null)" ]; then
    warn "a volume of $name is left: sbx volume rm --force \$(sbx volume ls -q --sandbox $name)"
  fi
  trap - EXIT
}

phase_volumes() {
  local dir="$TESTDIR/volumes" name="$RUN_ID-vol" kit plain vols
  kit="$dir/kit/paddock-volume-probe"
  plain="$dir/kit/paddock-volume-plain"
  log "will create sandbox $name (shell) with a probe kit that has a 64 MiB volume (mode 0700), remove and recreate it, then remove it and its volume"
  confirm "Proceed?" || return 0
  mkdir -p "$dir/project" "$kit" "$plain"
  echo "volumes" > "$dir/project/README.md"
  cat > "$kit/paddock-volume-probe.yaml" <<'YAML'
# syntax=docker/sandbox-kit:3
schemaVersion: "3"
kind: mixin
version: "0.0.1"
displayName: Paddock volume probe
description: One persistent volume, to see how sbx lists and keeps it.
provides: [paddock-volume-probe]

capabilities:
  - type: com.docker.sandbox/volume@1
    config:
      path: /home/agent/paddock-probe-data
      # 64 MiB in bytes: sbx 0.57 refuses the schema's "64Mi" ("invalid suffix: 'mi'", PAD-172)
      size: "67108864"
      mode: "0700"
YAML
  # the same with path only, as the 0.51 sessions probe that sbx created (tried when the first fails)
  cat > "$plain/paddock-volume-plain.yaml" <<'YAML'
# syntax=docker/sandbox-kit:3
schemaVersion: "3"
kind: mixin
version: "0.0.1"
displayName: Paddock volume probe, path only
description: One persistent volume with sbx's default size and mode.
provides: [paddock-volume-plain]

capabilities:
  - type: com.docker.sandbox/volume@1
    config:
      path: /home/agent/paddock-probe-data
YAML
  trap 'sbx rm --force "$RUN_ID-vol" >/dev/null 2>&1' EXIT
  cap volumes-sbx-version json sbx version --json
  cap volumes-kit-validate txt sbx kit validate "$kit"
  cap help-sbx-volume txt sbx volume --help
  for v in ls rm inspect; do cap "help-sbx-volume-$v" txt sbx volume "$v" --help; done

  look() {
    cap "volumes-$1-volume-ls" json sbx volume ls --json
    cap "volumes-$1-volume-ls-plain" txt sbx volume ls
    cap "volumes-$1-df" json sbx df --verbose --json
  }
  inside() {
    # shellcheck disable=SC2016  # expanded inside the sandbox
    cap "volumes-$1-inside" txt sbx exec "$name" /bin/sh -c \
      'id; ls -lad /home/agent/paddock-probe-data 2>&1; df -h /home/agent/paddock-probe-data 2>&1; grep paddock-probe-data /proc/mounts 2>&1; echo "## marker"; cat /home/agent/paddock-probe-data/marker.txt 2>&1'
  }

  look before
  log "1. create and start with the kit, write into the volume"
  if ! cap volumes-create txt sbx create --name "$name" --kit "$kit" --no-progress shell "$dir/project"; then
    # "failed to run sandbox container" says nothing more: the daemon's log does
    cap volumes-create-daemon-log txt sbx daemon logs --tail 300
    sbx rm --force "$name" >/dev/null 2>&1 < /dev/null
    warn "create with size and mode failed (see volumes-create-daemon-log); trying the kit with path only"
    kit="$plain"
    if ! cap volumes-create-plain txt sbx create --name "$name" --kit "$kit" --no-progress shell "$dir/project"; then
      cap volumes-create-plain-daemon-log txt sbx daemon logs --tail 300
      warn "create failed with both kits; see volumes-create*.stderr and volumes-create*-daemon-log.txt"
      return 1
    fi
  fi
  cap volumes-run txt sbx run --detach --name "$name"
  cap volumes-write txt sbx exec "$name" /bin/sh -c 'echo kept > /home/agent/paddock-probe-data/marker.txt && dd if=/dev/zero of=/home/agent/paddock-probe-data/fill bs=1048576 count=8 2>&1 && echo written'
  inside running
  look running
  cap volumes-running-ls json sbx ls --json
  cap volumes-running-inspect json sbx inspect "$name" --json

  log "2. stopped"
  cap volumes-stop txt sbx stop "$name"
  look stopped

  log "3. removed: is the volume kept?"
  cap volumes-rm-1 json sbx rm --force --json "$name"
  look removed

  log "4. created again with the same name: is the data back?"
  cap volumes-recreate txt sbx create --name "$name" --kit "$kit" --no-progress shell "$dir/project"
  inside recreated
  look recreated

  log "5. removed, then sbx volume rm"
  cap volumes-rm-2 json sbx rm --force --json "$name"
  look before-volume-rm
  cap volumes-volume-ls-sandbox json sbx volume ls --sandbox "$name" --json
  # names as sbx volume rm takes them (its help: sbx volume rm $(sbx volume ls -q --sandbox NAME))
  vols=$(sbx volume ls -q --sandbox "$name" 2>/dev/null < /dev/null)
  if [ -n "$vols" ]; then
    # shellcheck disable=SC2086  # one argument per name
    cap volumes-volume-inspect json sbx volume inspect --json $vols
    # shellcheck disable=SC2086
    cap volumes-volume-rm json sbx volume rm --force --json $vols
  else
    warn "no volume of $name in sbx volume ls"
  fi
  look after-volume-rm
  if [ -n "$(sbx volume ls -q --sandbox "$name" 2>/dev/null < /dev/null)" ]; then
    warn "a volume of $name is left: sbx volume rm --force \$(sbx volume ls -q --sandbox $name)"
  fi
  trap - EXIT
}

# ---------------------------------------------------------------- sessions-env

# What PAD-127 does with sbx create --mount, through sbx env as Paddock creates a project with an
# sbxenv.yaml: Paddock's overlay names the sessions kit and binds its host-mount@1 path with the
# environment file's top-level `mounts:` (docs.docker.com/ai/sandboxes/configuration/environment-files,
# mounts). Is it taken, does sbx ls list it, and does a session survive Paddock's recreate (PAD-130)?
phase_sessions_env() {
  local dir="$TESTDIR/sessions-env" name="$RUN_ID-sesse" kit host
  kit="$dir/kit/paddock-sessions-probe"
  host="$dir/claude-sessions"
  log "will create sandbox $name (claude) with sbx env, an overlay binding $host at ~/.claude/projects, recreate it, then remove it"
  confirm "Proceed?" || return 0
  mkdir -p "$dir/project" "$kit" "$host" "$dir/overlay"
  chmod 700 "$host"
  echo "project" > "$dir/project/README.md"
  cat > "$kit/paddock-sessions-probe.yaml" <<'YAML'
# syntax=docker/sandbox-kit:3
schemaVersion: "3"
kind: mixin
version: "0.0.1"
displayName: Paddock sessions probe
description: Keeps Claude Code's sessions in a folder on the Mac.
provides: [paddock-sessions-probe]

capabilities:
  - type: com.docker.sandbox/host-mount@1
    config:
      path: /home/agent/.claude/projects
YAML
  cat > "$dir/project/sbxenv.yaml" <<YAML
schemaVersion: "1"
name: $name
agent: claude
workspace: .
YAML
  # Paddock's overlay: absolute paths, as Paddock writes them
  cat > "$dir/overlay/sbxenv.yaml" <<YAML
schemaVersion: "1"
agent: "claude"
workspace: "$dir/project"
kits:
  - "$kit"
mounts:
  /home/agent/.claude/projects: "$host"
YAML
  trap 'sbx rm --force "$RUN_ID-sesse" >/dev/null 2>&1' EXIT
  cap sessions-env-sbx-version json sbx version --json
  local files=("$dir/project/sbxenv.yaml" "$dir/overlay/sbxenv.yaml")

  look() {
    # shellcheck disable=SC2016  # expanded inside the sandbox
    cap "sessions-env-$1-inside" txt sbx exec "$name" /bin/sh -c \
      'id; ls -lad "$HOME/.claude/projects" 2>&1; echo "## mounts"; grep -E "claude" /proc/mounts 2>&1; echo "## marker"; cat "$HOME/.claude/projects/paddock-probe/probe.jsonl" 2>&1'
    cap "sessions-env-$1-host" txt /bin/sh -c "ls -laR '$host' 2>&1 | head -20"
  }

  log "plan: does sbx take mounts: from the overlay?"
  cap sessions-env-plan txt sbx env plan "${files[@]}"
  cap sessions-env-plan-json json sbx env plan "${files[@]}" --json

  log "1. create through sbx env, as Paddock does"
  if ! cap sessions-env-create txt sbx env create "${files[@]}" --name "$name" --skip-host-commands --force; then
    warn "create failed; see sessions-env-create"
    return 1
  fi
  cap sessions-env-ls json sbx ls --json
  look created
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap sessions-env-write txt sbx exec "$name" /bin/sh -c \
    'mkdir -p "$HOME/.claude/projects/paddock-probe" && echo "{\"probe\":\"kept\"}" > "$HOME/.claude/projects/paddock-probe/probe.jsonl" && echo written'
  look written

  log "2. recreate as Paddock does: sbx rm, then sbx env create"
  cap sessions-env-rm-1 json sbx rm --force --json "$name"
  cap sessions-env-recreate txt sbx env create "${files[@]}" --name "$name" --skip-host-commands --force
  look recreated

  log "3. the project's own file naming mounts: (Paddock refuses that; does sbx take it?)"
  cap sessions-env-project-mounts-plan txt /bin/sh -c "printf 'mounts:\n  /home/agent/.claude/projects: ../claude-sessions\n' >> '$dir/project/sbxenv.yaml'; sbx env plan '$dir/project/sbxenv.yaml'"

  log "remove"
  cap sessions-env-rm json sbx rm --force --json "$name"
  trap - EXIT
}

# ---------------------------------------------------------------- models

# Runs inside the sandbox. Prints base-URL variables (values) and key variables (names only),
# then probes llmman's non-model routes with GETs. Never sends a WebSocket upgrade.
write_probe() {
  cat > "$1" <<'EOF'
#!/bin/sh
echo "## model env (key values hidden)"
env | grep -iE 'base_url|_host=|model|provider' | grep -viE 'key|token|secret' | sort
env | grep -iE 'key|token|secret' | sed -E 's/=.*/=<hidden>/' | sort
for base in "${ANTHROPIC_BASE_URL:-}" "${OPENAI_BASE_URL:-}" http://host.docker.internal:17434; do
  [ -n "$base" ] || continue
  root=$(printf '%s' "$base" | sed -E 's#(https?://[^/]+).*#\1#')
  echo "## probes against $root"
  for path in /api/version /api/tags /llmman/shell /llmman/providers /llmman/node; do
    printf '%-20s ' "$path"
    curl -sS -m 8 -o /tmp/probe.out -w '%{http_code}' "$root$path" 2>&1
    printf '  %s\n' "$(head -c 160 /tmp/probe.out 2>/dev/null | tr '\n' ' ')"
  done
done
EOF
}

phase_models() {
  cap sbx-settings-experimental-before json sbx settings get platform.allowExperimentalFeatures --json
  cap sbx-settings-feature-model-before json sbx settings get feature.model --json
  log "this enables sbx's experimental model feature, downloads a tiny model (~0.5 GB), and runs one sandbox"
  # feature.model is a JSON setting {enabled, variant, variantPayload}, not a bool;
  # platform.allowExperimentalFeatures already defaults to true
  confirm "Set feature.model to {\"enabled\":true}?" || return 0
  cap sbx-settings-set-feature-model txt sbx settings set feature.model '{"enabled":true,"variant":"","variantPayload":""}'
  cap sbx-settings-feature-model-after json sbx settings get feature.model --json
  sleep 6
  cap help-sbx-run-model-enabled txt sbx run --help
  cap help-sbx-create-model-enabled txt sbx create --help

  local model="${M0_MODEL:-unsloth/Qwen3.5-0.8B-GGUF}"
  confirm "Create a claude sandbox with --model $model (downloads it if needed)?" || return 0
  mkdir -p "$TESTDIR" && echo "m0 test" > "$TESTDIR/README.md"
  trap cleanup_sandboxes EXIT
  if ! cap sbx-create-model txt sbx create --name "$RUN_ID-model" --model "$model" claude "$TESTDIR"; then
    cap sbx-run-model txt sbx run -d --name "$RUN_ID-model" --model "$model" claude "$TESTDIR"
  fi
  cap sbx-policy-ls-model json sbx policy ls "$RUN_ID-model" --json

  log "risk 3: what can a --model sandbox reach on llmman?"
  write_probe "$TESTDIR/probe.sh"
  cap sbx-exec-model-probe txt sbx exec "$RUN_ID-model" /bin/sh "$TESTDIR/probe.sh"
  cap llmmanapi-ps-after-model json http_get "$LLMMAN_BASE/api/ps"
  cap llmmanapi-tags-after-model json http_get "$LLMMAN_BASE/api/tags"
  cap llmmanapi-shell-status-after json http_get "$LLMMAN_BASE/llmman/shell"
  # risk 4: does sbx's llmman keep prompt history?
  cap llmman-prompts-count-after txt /bin/sh -c "wc -l < \"$HOME/.local/share/llmman/prompts.jsonl\""

  cap sbx-rm-model json sbx rm --force --json "$RUN_ID-model"

  log "round 5: how sbx configures opencode for a local model (we copy the approach for the gateway)"
  cap sbx-run-opencode-model txt sbx run -d --name "$RUN_ID-opencode" --model "$model" opencode "$TESTDIR"
  cap sbx-exec-opencode-env txt sbx exec "$RUN_ID-opencode" /bin/sh -c "env | grep -iE 'opencode|base_url|model|provider' | sed -E 's/((KEY|TOKEN|SECRET)[A-Z_]*=).*/\1<hidden>/' | sort"
  cap sbx-exec-opencode-config-files txt sbx exec "$RUN_ID-opencode" /bin/sh -c "ls -la ~/.config/opencode ~/.local/share/opencode 2>&1; for f in ~/.config/opencode/*.json ~/.config/opencode/*.jsonc; do [ -f \"\$f\" ] && { echo \"## \$f\"; sed -E 's/(\"(apiKey|api_key|token|key)\"[[:space:]]*:[[:space:]]*)\"[^\"]*\"/\1\"<hidden>\"/' \"\$f\"; }; done; true"
  local kits="$HOME/Library/Application Support/com.docker.sandboxes/sandboxes/sandboxd/model-kits"
  cap sbx-model-kits-files-after txt dump_redacted "$kits"
  cap sbx-rm-opencode json sbx rm --force --json "$RUN_ID-opencode"
  trap - EXIT
  rm -f "$TESTDIR/probe.sh"
  if confirm "Turn the model feature off again (sbx settings unset feature.model)?"; then
    cap sbx-settings-unset-feature-model txt sbx settings unset feature.model
  fi
}

# ---------------------------------------------------------------- v3 (PAD-73.1)

# A throwaway project for sbx env and v3 kits: sbxenv.yaml with the v3 Claude workload, a local
# mixin that touches every capability Paddock will read, two extra folders, and an overlay
# outside the project. Kept in $TESTDIR so it can be inspected after the run.
write_v3_project() {
  local dir="$1" port="$2"
  mkdir -p "$dir/project/probe" "$dir/extra-ro" "$dir/extra-rw" "$dir/overlay"
  echo "m0 v3 test" > "$dir/project/README.md"
  echo "read-only extra" > "$dir/extra-ro/README.md"
  cat > "$dir/project/sbxenv.yaml" <<EOF
schemaVersion: "1"
name: $RUN_ID-v3
agent: sbx-kit-claude
workspace: .
additionalWorkspaces:
  - { path: ../extra-ro, readOnly: true }
  - { path: ../extra-rw }
kits:
  - ${M0_CLAUDE_KIT:-docker.io/docker/sbx-kit-claude:2.1.316}
  - ./probe
ports:
  - { sandbox: 3000, host: 18998 }
lifecycle:
  initialize:
    - name: host marker
      command: touch "$dir/host-command-ran"
EOF
  cat > "$dir/project/probe/probe.yaml" <<EOF
# syntax=docker/sandbox-kit:3
schemaVersion: "3"
kind: mixin
displayName: Paddock M0 probe
version: "0.1.0"
provides: [paddock-m0-probe]
capabilities:
  - type: com.docker.sandbox/network-policy@2
    config:
      install:
        allow: [example.org]
      runtime:
        allow:
          - example.com
          - { hosts: [httpbin.org], methods: [GET], paths: ["/get"] }
  # sbx 0.51 refuses host-port@1 as required ("unsupported capability type"); optional, to see
  # whether an optional capability sbx lacks is skipped.
  - { type: com.docker.sandbox/host-port@1, optional: true, config: { host: $port } }
  - type: com.docker.sandbox/lifecycle@1
    config:
      files:
        - path: /tmp/paddock-m0/static.txt
          content: "written by lifecycle files"
      install:
        - description: install-phase network
          command: [sh, -c, "date +%s > /tmp/paddock-m0-install; curl -sS -m 8 -o /dev/null -w 'org=%{http_code}\\\\n' https://example.org/ >> /tmp/paddock-m0-install 2>&1; true"]
      startup:
        - description: startup timing
          command: [sh, -c, "mkdir -p /tmp/paddock-m0; date +%s >> /tmp/paddock-m0-startup; env | sort > /tmp/paddock-m0/startup-env.txt"]
  - type: com.docker.sandbox/agent-context@2
    config:
      content: Paddock M0 probe kit.
EOF
  cat > "$dir/project/probe/probe.dockerfile" <<'EOF'
FROM scratch
COPY marker.txt /opt/paddock-m0/marker.txt
ENV PADDOCK_M0_IMAGE_ENV=probe \
    PATH=/opt/paddock-m0/bin
EOF
  echo "from the probe kit" > "$dir/project/probe/marker.txt"
  cat > "$dir/overlay/sbxenv.yaml" <<EOF
schemaVersion: "1"
agent: sbx-kit-claude
env:
  PADDOCK_M0_OVERLAY: "1"
EOF
  # a broken project file, for the error shape
  mkdir -p "$dir/broken"
  printf 'schemaVersion: "1"\nagent: sbx-kit-claude\nnotAField: 1\n' > "$dir/broken/sbxenv.yaml"
}

phase_v3() {
  local name="$RUN_ID-v3" port=19123 dir="$TESTDIR/v3"
  log "will build a v3 test project in $dir, create sandbox $name from it with an overlay, probe it, and remove it"
  confirm "Proceed?" || return 0
  write_v3_project "$dir" "$port"
  local project="$dir/project/sbxenv.yaml" overlay="$dir/overlay/sbxenv.yaml"
  trap 'sbx rm --force "$RUN_ID-v3" >/dev/null 2>&1; sbx rm --force "$RUN_ID-v2mix" >/dev/null 2>&1' EXIT

  log "version and help"
  cap v3-sbx-version json sbx version --json
  if grep -qE '"version": "v0\.(4[0-9]|50)\.' "$FIX/v3-sbx-version.json" 2>/dev/null; then
    warn "sbx is older than 0.51: agent-context@2 in the probe kit may be refused (brew upgrade docker/tap/sbx)"
  fi
  for sub in plan run create exec rm; do cap "help-sbx-env-$sub" txt sbx env "$sub" --help; done
  cap help-sbx-kit txt sbx kit --help
  cap help-sbx-kit-add txt sbx kit add --help

  log "plans (nothing changes)"
  cap v3-env-plan txt sbx env plan "$project"
  cap v3-env-plan-json json sbx env plan "$project" --json
  cap v3-env-plan-format-json json sbx env plan "$project" --format json
  cap v3-env-plan-overlay txt sbx env plan "$project" "$overlay"
  cap v3-env-plan-overlay-json json sbx env plan "$project" "$overlay" --json
  cap v3-env-plan-broken txt sbx env plan "$dir/broken/sbxenv.yaml"
  cap v3-env-plan-broken-json json sbx env plan "$dir/broken/sbxenv.yaml" --json

  log "create with the overlay; host commands skipped (a marker file shows whether they ran)"
  /usr/bin/python3 -m http.server "$port" --bind 127.0.0.1 --directory "$dir/project" > "$FIX/v3-host-port-server.log" 2>&1 &
  local srv=$!
  "$(command -v sbx)" events --json > "$FIX/v3-events-create.ndjson" 2> /dev/null &
  local ev=$!
  cap v3-env-create txt sbx env create "$project" "$overlay" --skip-host-commands --force
  date +%s > "$dir/create-returned"
  [ -e "$dir/host-command-ran" ] && warn "a lifecycle host command ran despite --skip-host-commands"
  cap v3-host-command-ran txt /bin/sh -c "ls -la '$dir/host-command-ran' 2>&1; true"

  log "what sbx reports for a v3 sandbox"
  cap v3-sbx-ls json sbx ls --json
  cap v3-policy-ls json sbx policy ls "$name" --json
  cap v3-ports json sbx ports "$name" --json

  log "inside: env, files, timing, folders"
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap v3-exec-env txt sbx exec "$name" /bin/sh -c 'echo "IMAGE_ENV=${PADDOCK_M0_IMAGE_ENV:-unset} OVERLAY=${PADDOCK_M0_OVERLAY:-unset} WORKSPACE_DIR=${WORKSPACE_DIR:-unset}"; echo "PATH=$PATH"; ls -la /opt/paddock-m0 2>&1'
  # shellcheck disable=SC2016
  cap v3-exec-bash-env txt sbx exec "$name" bash -lc 'echo "login IMAGE_ENV=${PADDOCK_M0_IMAGE_ENV:-unset} PATH=$PATH"; echo "BASH_ENV=${BASH_ENV:-unset}"; ls -la /etc/sandbox-persistent.sh 2>&1'
  cap v3-exec-files txt sbx exec "$name" /bin/sh -c 'cat /tmp/paddock-m0/static.txt; echo; echo startup-env:; cat /tmp/paddock-m0/startup-env.txt; echo install:; cat /tmp/paddock-m0-install; echo startup:; cat /tmp/paddock-m0-startup; true'
  cap v3-create-returned txt cat "$dir/create-returned"
  cap v3-exec-mounts txt sbx exec "$name" /bin/sh -c "pwd; mount | grep -E 'extra|project' ; ls -la '$dir/extra-ro' '$dir/extra-rw' 2>&1; touch '$dir/extra-ro/w' 2>&1 && echo ro-writable || echo ro-refused; touch '$dir/extra-rw/w' 2>&1 && echo rw-writable || echo rw-refused"
  cap v3-exec-claude-settings txt sbx exec "$name" /bin/sh -c "command -v claude; ls -la ~/.claude 2>&1; sed -E 's/((key|token|secret)[A-Za-z_]*\"?[[:space:]]*:[[:space:]]*)\"[^\"]*\"/\1\"<hidden>\"/' ~/.claude/settings.json 2>&1; true"
  cap v3-exec-kit-files txt sbx exec "$name" /bin/sh -c 'ls -laR /usr/share/sandbox/kit 2>&1 | head -60'

  log "network: kit allow, bounded allow, unlisted host, host port, then a sandbox deny over the kit allow"
  local probe="curl -sS -m 8 -o /dev/null -w '%{http_code}\n'"
  cap v3-net-kit-allowed txt sbx exec "$name" /bin/sh -c "$probe https://example.com/ 2>&1; true"
  cap v3-net-bounded-get txt sbx exec "$name" /bin/sh -c "$probe https://httpbin.org/get 2>&1; true"
  cap v3-net-bounded-other txt sbx exec "$name" /bin/sh -c "$probe https://httpbin.org/anything 2>&1; true"
  cap v3-net-unlisted txt sbx exec "$name" /bin/sh -c "$probe https://example.net/ 2>&1; true"
  cap v3-net-install-only txt sbx exec "$name" /bin/sh -c "$probe https://example.org/ 2>&1; true"
  cap v3-net-host-port txt sbx exec "$name" /bin/sh -c "curl -sS -m 5 http://127.0.0.1:$port/README.md 2>&1; curl -sS -m 5 http://localhost:$port/README.md 2>&1; true"
  cap v3-policy-deny-kit-host txt sbx policy deny network --sandbox "$name" example.com
  cap v3-net-kit-allowed-after-deny txt sbx exec "$name" /bin/sh -c "$probe https://example.com/ 2>&1; true"
  cap v3-policy-ls-after-deny json sbx policy ls "$name" --json
  kill "$srv" 2>/dev/null; wait "$srv" 2>/dev/null

  log "the project file alone against the sandbox the overlay made (plan only)"
  cap v3-env-plan-without-overlay txt sbx env plan "$project"
  cap v3-env-plan-without-overlay-json json sbx env plan "$project" --json

  log "stop and start: do startup hooks run again?"
  cap v3-stop txt sbx stop "$name"
  cap v3-exec-after-start txt sbx exec "$name" /bin/sh -c 'cat /tmp/paddock-m0-startup; true'

  log "a v3 mixin on the built-in claude agent (expected to fail; the error is the capture)"
  cap v3-create-v2-mix txt sbx create --name "$RUN_ID-v2mix" --kit "$dir/project/probe" claude "$dir/project"

  log "remove"
  cap v3-rm-v2mix json sbx rm --force --json "$RUN_ID-v2mix"
  cap v3-env-rm txt sbx env rm "$project" "$overlay" --force
  sleep 2
  kill "$ev" 2>/dev/null; wait "$ev" 2>/dev/null
  cap v3-sbx-ls-after-rm json sbx ls --json
  trap - EXIT
  log "the test project stays in $dir for a look; remove it with rm -rf"
}

# ---------------------------------------------------------------- kits (PAD-73.2)

# Paddock's own kits in their v3 form (written by PaddockCore's tests), on the built-in claude
# and opencode agents of sbx >= 0.51: does sbx take them, and does each do its job?
# kits [PARTS]: PARTS is a comma-separated choice of status, voice, browser (each kit alone),
# gateway (no kit, environment only), claude (every kit together), opencode; all when empty.
wanted() {
  [ -z "${M0_ONLY:-}" ] && return 0
  case ",$M0_ONLY," in *",$1,"*) return 0 ;; *) return 1 ;; esac
}

# After a create failed: the end of sbx's daemon log (key and token values hidden), and stop.
kits_failed() {
  local name="$1"
  # shellcheck disable=SC2016  # expanded by the inner shell
  cap "$name-daemon-log" txt /bin/sh -c 'log=$(sbx daemon status --format json | sed -n "s/.*\"logs\": *\"\([^\"]*\)\".*/\1/p"); [ -f "$log" ] && tail -n 150 "$log"'
  redact "$FIX/$name-daemon-log.txt" > "$FIX/$name-daemon-log.redacted.txt" 2>/dev/null
  rm -f "$FIX/$name-daemon-log.txt"
  warn "$name failed; stopping (see $FIX/$name.stderr and $name.txt)"
}

phase_kits() {
  # Stops at the first sandbox that is not created; the EXIT trap removes what was.
  local dir="$TESTDIR/kits" claude="$RUN_ID-kits" opencode="$RUN_ID-kits-oc"
  local playwright="docker.io/sbx/playwright:1.61.1@sha256:d60c965e2ee124128e611f9ea95ea36e240c1db8dd3017f890622c5091492287"
  log "will write Paddock's kits to $dir, create $claude (claude) and $opencode (opencode) with them, probe, and remove both"
  confirm "Proceed?" || return 0
  mkdir -p "$dir/project" && echo "m0 kits test" > "$dir/project/README.md"
  trap 'for n in kits kits-oc k-status k-voice k-browser k-gwenv; do sbx rm --force "$RUN_ID-$n" >/dev/null 2>&1; done' EXIT
  log "writing the kits (swift test, PaddockCore)"
  # A build folder of its own: the package's .build may come from another checkout's path
  # (its module cache then refuses to load), and this run should not touch it.
  PADDOCK_DUMP_KITS="$dir/config" cap kits-dump txt swift test --package-path "$ROOT/Packages/PaddockCore" \
    --scratch-path "$ROOT/.tmp/capture-projects/swift-build" --filter dumpTheKitsWhenAsked
  local kits="$dir/config/kits"
  if [ ! -f "$kits/paddock-status/paddock-status.yaml" ]; then
    warn "the kits were not written (see $FIX/kits-dump.stderr); stopping"
    trap - EXIT
    return 1
  fi
  cap kits-files txt /bin/sh -c "ls -la '$kits'/*"
  cap kits-sbx-version json sbx version --json

  log "each kit alone on claude, with sbx's progress (the failing one names itself)"
  local set label
  local node="$kits/paddock-node"
  for set in "status:$node $kits/paddock-status" "voice:$node $kits/paddock-status $kits/paddock-voice" \
             "browser:$node $playwright $kits/paddock-browser"; do
    label="${set%%:*}"
    wanted "$label" || continue
    local args=()
    for kit in ${set#*:}; do args+=(--kit "$kit"); done
    if ! cap "kits-alone-$label" txt sbx create --name "$RUN_ID-k-$label" "${args[@]}" claude "$dir/project"; then
      kits_failed "kits-alone-$label"
      return 1
    fi
    # shellcheck disable=SC2016  # expanded inside the sandbox
    cap "kits-alone-$label-logs" txt sbx exec "$RUN_ID-k-$label" /bin/sh -c 'find /var/log/sbx-kits -type f | while read -r f; do echo "## $f"; tail -n 30 "$f"; done; echo "## startup"; tail -n 30 /var/log/sbx-kit-startup.log 2>&1; echo "## hooks"; grep -c paddock /home/agent/.claude/settings.json'
    sbx rm --force "$RUN_ID-k-$label" >/dev/null 2>&1
  done

  if wanted gateway; then
  log "the gateway without a kit: environment only, against a fake gateway on this Mac"
  local fake=17478 gwenv="$RUN_ID-k-gwenv"
  /usr/bin/python3 -I "$ROOT/tools/tasks/lib/fake-anthropic.py" "$fake" "$FIX/kits-fake-gateway.ndjson" > /dev/null 2>&1 &
  local fakepid=$!
  "$(command -v sbx)" events --json > "$FIX/kits-gwenv-events.ndjson" 2> /dev/null &
  local evpid=$!
  rm -f "$FIX/kits-fake-gateway.ndjson"
  if ! cap kits-gwenv-create txt sbx create --name "$gwenv" \
    -e ANTHROPIC_BASE_URL="http://host.docker.internal:$fake" -e ANTHROPIC_AUTH_TOKEN=paddock \
    -e ANTHROPIC_MODEL=m0-model -e ANTHROPIC_SMALL_FAST_MODEL=m0-model -e SBX_CRED_ANTHROPIC_MODE=none \
    -e CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 -e CLAUDE_CODE_AUTO_MODE_SERVER=0 -e CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1 \
    claude "$dir/project"; then
    kill "$evpid" "$fakepid" 2>/dev/null
    kits_failed kits-gwenv-create
    return 1
  fi
  cap kits-gwenv-allow txt sbx policy allow network --sandbox "$gwenv" "localhost:$fake" --method GET,POST --path '/v1/**'
  cap kits-gwenv-claude txt sbx exec "$gwenv" bash -lc 'timeout 120 claude -p "Reply with the word pong." 2>&1; echo "exit=$?"'
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap kits-gwenv-claude-files txt sbx exec "$gwenv" /bin/sh -c 'grep -o "customApiKeyResponses[^]]*]" /home/agent/.claude.json /home/agent/.claude/.config.json 2>&1; echo; grep -o "\"hasCompletedOnboarding\": *[a-z]*" /home/agent/.claude.json /home/agent/.claude/.config.json 2>&1; true'
  cap kits-sbx-claude-hook txt sbx exec "$gwenv" /bin/sh -c 'ls -la /usr/local/bin/sbx-claude-hook; head -n 400 /usr/local/bin/sbx-claude-hook'
  sleep 2
  kill "$evpid" "$fakepid" 2>/dev/null; wait "$evpid" "$fakepid" 2>/dev/null
  sbx rm --force "$gwenv" >/dev/null 2>&1
  fi

  if wanted claude; then
  log "claude with node, playwright, browser, status, and voice (the gateway as environment)"
  if ! cap kits-create-claude txt sbx create --name "$claude" \
    --kit "$node" --kit "$playwright" --kit "$kits/paddock-browser" --kit "$kits/paddock-status" --kit "$kits/paddock-voice" \
    -e ANTHROPIC_BASE_URL=http://host.docker.internal:17480 -e ANTHROPIC_AUTH_TOKEN=paddock -e SBX_CRED_ANTHROPIC_MODE=none \
    claude "$dir/project"; then
    kits_failed kits-create-claude
    return 1
  fi
  cap kits-ls json sbx ls --json
  cap kits-ports-claude json sbx ports "$claude" --json
  cap kits-policy-claude json sbx policy ls "$claude" --json
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap kits-claude-bins txt sbx exec "$claude" /bin/sh -c 'node --version; npm --version; for b in paddock paddock-browser-watch paddock-agent-state paddock-agent-watch paddock-voice paddock-voice-watch playwright-cli; do printf "%s: " "$b"; command -v "$b" || echo missing; done; grep -c paddock-agent-state /home/agent/.claude/settings.json'
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap kits-claude-env txt sbx exec "$claude" /bin/sh -c 'env | grep -E "^(PLAYWRIGHT_MCP_|PWTEST_|ANTHROPIC_BASE_URL|SBX_CRED_ANTHROPIC_MODE|CLAUDE_CODE_|ANTHROPIC_API_KEY)" | sed -E "s/(API_KEY=).*/\1<set>/" | sort'
  cap kits-claude-settings txt sbx exec "$claude" /bin/sh -c 'cat /home/agent/.claude/settings.json; echo; echo "config:"; cat /home/agent/.claude/.config.json 2>&1'
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap kits-claude-logs txt sbx exec "$claude" /bin/sh -c 'find /var/log/sbx-kits -type f | while read -r f; do echo "## $f"; tail -n 20 "$f"; done; echo "## startup"; tail -n 40 /var/log/sbx-kit-startup.log 2>&1'
  cap kits-claude-dashboard txt sbx exec "$claude" /bin/sh -c 'sleep 3; curl -sS -m 5 -o /dev/null -w "%{http_code} %{redirect_url}\n" http://127.0.0.1:38323/ 2>&1; true'
  cap kits-claude-state txt sbx exec "$claude" /bin/sh -c 'paddock-agent-state working claude m0-session; ls -la /tmp/paddock-agent/sessions 2>&1; cat /tmp/paddock-agent/sessions/*.json 2>&1'
  fi

  if wanted opencode; then
  log "opencode (sbx's own kit, OpenCode 2) with the status kit"
  if ! cap kits-create-opencode txt sbx create --name "$opencode" --kit "$kits/paddock-node" --kit "$kits/paddock-status" opencode "$dir/project"; then
    kits_failed kits-create-opencode
    return 1
  fi
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap kits-opencode-logs txt sbx exec "$opencode" /bin/sh -c 'find /var/log/sbx-kits -type f | while read -r f; do echo "## $f"; tail -n 40 "$f"; done'
  # shellcheck disable=SC2016  # expanded inside the sandbox
  cap kits-opencode-version txt sbx exec "$opencode" /bin/sh -c 'opencode --version 2>&1; echo "OPENCODE_DISABLE_AUTOUPDATE=${OPENCODE_DISABLE_AUTOUPDATE:-unset}"; ls -la /home/agent/.config/opencode/plugins 2>&1'
  fi

  log "remove"
  wanted claude && cap kits-rm-claude json sbx rm --force --json "$claude"
  wanted opencode && cap kits-rm-opencode json sbx rm --force --json "$opencode"
  trap - EXIT
}

case "${1:-}" in
  readonly) phase_readonly ;;
  lifecycle) phase_lifecycle ;;
  models) phase_models ;;
  v3) phase_v3 ;;
  kits) M0_ONLY="${2:-}" phase_kits || exit 1 ;;
  mounts) phase_mounts ;;
  ports) phase_ports ;;
  sessions-hostmount) phase_sessions_hostmount ;;
  sessions-env) phase_sessions_env ;;
  volumes) phase_volumes ;;
  volume-changes) phase_volume_changes ;;
  *) echo "usage: $0 readonly|lifecycle|models|v3|kits [status,voice,browser,gateway,claude,opencode]|mounts|sessions-hostmount|sessions-env|ports|volumes|volume-changes"; exit 2 ;;
esac
log "done. Fixtures in $FIX"
