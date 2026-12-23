#!/bin/bash
# shellcheck disable=SC2034,SC2088,SC2163  # "~/x" is display text in test names; export "$@" takes NAME=VALUE pairs
# Linux host-path gates (#62): ~/bin and the shared agent-skill source
# ~/ai-wrapper/.agents are read-only unless AI_SANDBOX_ALLOW_BIN_RW /
# AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW; ~/Android and the Tailscale daemon
# socket are absent unless AI_SANDBOX_ALLOW_ANDROID / AI_SANDBOX_PASS_TAILSCALE;
# Kind support is gone (~/.kind and ~/kind_dot_kube are never mounted,
# KIND_EXPERIMENTAL_PROVIDER is not passed); missing host paths are omitted
# and never created.
#
# Two layers, Linux only: bwrap argv through a stub bwrap/sysctl, and native
# bubblewrap probes (denial + persistence of legitimate writes; a missing
# bwrap fails). Synthetic fake HOME only; no real client is ever
# launched (isolate_test_env traps every client name).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./lib_test_helpers.bash
source "${REPO_ROOT}/tests/lib_test_helpers.bash"

OS="$(uname -s)"
# Resolve the real bwrap before the stub dir shadows it on PATH.
REAL_BWRAP="$(type -P bwrap || true)"

FAKE_HOME="$(_safe_mktemp_d "${HOME}/ai-wrapper-test.XXXXXX")" || exit 1
FAKE_HOME="$(cd "${FAKE_HOME}" && pwd -P)"
STUB_DIR="$(_safe_mktemp_d)" || exit 1
isolate_test_env "${FAKE_HOME}"
TAILSCALE_PID=""
cleanup() {
    [[ -n "${TAILSCALE_PID}" ]] && kill "${TAILSCALE_PID}" 2>/dev/null
    _safe_rm_rf "${FAKE_HOME}" "${STUB_DIR}"
}
trap cleanup EXIT

RUN_ID="$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"
WORK="${FAKE_HOME}/project-${RUN_ID}"
mkdir -p "${WORK}" "${FAKE_HOME}/bin" "${FAKE_HOME}/ai-wrapper/.agents/skills" "${FAKE_HOME}/.agents/skills" \
    "${FAKE_HOME}/.kind" "${FAKE_HOME}/kind_dot_kube" "${FAKE_HOME}/.kube"
echo "kind-cred-${RUN_ID}" >"${FAKE_HOME}/kind_dot_kube/config"
echo "kube-cred-${RUN_ID}" >"${FAKE_HOME}/.kube/config"

# Stub bwrap: records one argv entry per line. Stub sysctl: userns enabled.
ARGV_FILE="${STUB_DIR}/argv"
cat >"${STUB_DIR}/bwrap" <<STUB
#!/bin/bash
printf '%s\n' "\$@" >"${ARGV_FILE}"
STUB
cat >"${STUB_DIR}/sysctl" <<'STUB'
#!/bin/bash
echo "kernel.unprivileged_userns_clone = 1"
STUB
chmod +x "${STUB_DIR}/bwrap" "${STUB_DIR}/sysctl"

_load_linux() {
    # shellcheck source=../bin/ai_agent_universal_wrapper.bash
    source "${REPO_ROOT}/bin/ai_agent_universal_wrapper.bash"
}

# Run the Linux backend through the stubs; prints the bwrap argv, one per
# line. Extra env assignments go in "$@" (NAME=VALUE ...).
_argv() {
    rm -f "${ARGV_FILE}"
    ( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" "$@" && _load_linux \
        && _run_sandboxed_agent_linux true -- -- ) >/dev/null 2>&1
    cat "${ARGV_FILE}" 2>/dev/null
}

# Succeeds when argv (newline list) has FLAG SRC DST as consecutive entries.
_has_bind() {
    local argv="${1}" flag="${2}" src="${3}" dst="${4}"
    [[ "${NL}${argv}${NL}" == *"${NL}${flag}${NL}${src}${NL}${dst}${NL}"* ]]
}
NL=$'\n'
# Prints the argv line number of FLAG SRC SRC (0 when absent).
_bind_idx() {
    awk -v f="${2}" -v p="${3}" 'prev == f && $0 == p { print NR - 1; found = 1; exit } { prev = $0 } END { if (!found) print 0 }' <<<"${1}"
}
_yes() { if "$@"; then echo yes; else echo no; fi; }

echo "== Linux host-path gates (${OS}) =="
H="${FAKE_HOME}"

# ---------------------------------------------------------------------------
if [[ "${OS}" != "Linux" ]]; then
    echo "  skip - bwrap argv and native probes are Linux-only"
    tests_summary_and_exit
fi

# ---------------------------------------------------------------------------
echo "-- bwrap argv: default protected mode"
argv="$(_argv)"
assert_contains "${argv}" "--die-with-parent" "stubbed bwrap captured an argv"

assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/bin" "${H}/bin")" yes "~/bin is --ro-bind by default"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/bin" "${H}/bin")" no "~/bin is not --bind by default"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/ai-wrapper/.agents" "${H}/ai-wrapper/.agents")" yes \
    "~/ai-wrapper/.agents is --ro-bind by default"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/ai-wrapper/.agents" "${H}/ai-wrapper/.agents")" no \
    "~/ai-wrapper/.agents is not --bind by default"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/.agents" "${H}/.agents")" yes \
    "~/.agents is --ro-bind by default"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/.agents" "${H}/.agents")" no \
    "~/.agents is not --bind by default"
assert_not_contains "${argv}" "/run/tailscale" "Tailscale socket absent by default"
assert_not_contains "${argv}" "${H}/.kind" "~/.kind never mounted"
assert_not_contains "${argv}" "${H}/kind_dot_kube" "~/kind_dot_kube never mounted"
assert_not_contains "${argv}" "${H}/.kube" "~/.kube absent without AI_SANDBOX_PASS_KUBE"
# The protected baseline mounts before WORKDIR so a workspace (or explicit
# RW extra) at or above these paths keeps its grant (later bwrap mount wins).
bin_idx="$(grep -nxF -- "${H}/bin" <<<"${argv}" | head -1 | cut -d: -f1)"
wd_idx="$(grep -nxF -- "${WORK}" <<<"${argv}" | head -1 | cut -d: -f1)"
assert_eq "$(_yes test "${bin_idx:-0}" -gt 0 -a "${bin_idx:-0}" -lt "${wd_idx:-0}")" yes \
    "protected ~/bin bind precedes the WORKDIR bind"

echo "-- bwrap argv: Android absent by default, opt-in binds RW"
mkdir -p "${H}/Android"
argv="$(_argv)"
assert_not_contains "${argv}" "${H}/Android" "~/Android absent by default even when it exists"
argv="$(_argv AI_SANDBOX_ALLOW_ANDROID=1)"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/Android" "${H}/Android")" yes "AI_SANDBOX_ALLOW_ANDROID=1 binds ~/Android RW"
rmdir "${H}/Android"
argv="$(_argv AI_SANDBOX_ALLOW_ANDROID=1)"
assert_not_contains "${argv}" "${H}/Android" "AI_SANDBOX_ALLOW_ANDROID=1 with no ~/Android binds nothing"
assert_eq "$(_yes test -e "${H}/Android")" no "missing ~/Android is not created on the host"

echo "-- bwrap argv: explicit relaxed modes"
argv="$(_argv AI_SANDBOX_ALLOW_BIN_RW=1)"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/bin" "${H}/bin")" yes "AI_SANDBOX_ALLOW_BIN_RW=1 binds ~/bin RW"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/bin" "${H}/bin")" no "AI_SANDBOX_ALLOW_BIN_RW=1 drops the RO bind"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/ai-wrapper/.agents" "${H}/ai-wrapper/.agents")" yes \
    "AI_SANDBOX_ALLOW_BIN_RW=1 leaves skills RO (separate control)"
argv="$(_argv AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1)"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/ai-wrapper/.agents" "${H}/ai-wrapper/.agents")" yes \
    "AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1 binds skills RW"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/.agents" "${H}/.agents")" yes \
    "AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1 binds ~/.agents RW"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/bin" "${H}/bin")" yes \
    "AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1 leaves ~/bin RO (separate control)"
argv="$(_argv AI_SANDBOX_ALLOW_BIN_RW=yes)"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/bin" "${H}/bin")" yes "non-1 value (yes) keeps ~/bin RO"

echo "-- bwrap argv: Kind support removed, ordinary kube access kept"
argv="$(_argv AI_SANDBOX_PASS_KUBE=1 KIND_EXPERIMENTAL_PROVIDER=podman KUBECONFIG="${H}/.kube/config")"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/.kube" "${H}/.kube")" yes "AI_SANDBOX_PASS_KUBE=1 still RO-binds ~/.kube"
assert_contains "${argv}" "KUBECONFIG${NL}${H}/.kube/config" "AI_SANDBOX_PASS_KUBE=1 still passes KUBECONFIG"
assert_not_contains "${argv}" "${H}/kind_dot_kube" "PASS_KUBE=1 does not mount ~/kind_dot_kube"
assert_not_contains "${argv}" "${H}/.kind" "PASS_KUBE=1 does not mount ~/.kind"
assert_not_contains "${argv}" "KIND_EXPERIMENTAL_PROVIDER" "KIND_EXPERIMENTAL_PROVIDER is not passed"
assert_eq "$(_yes test -d "${H}/.kind" -a -f "${H}/kind_dot_kube/config")" yes "host Kind state is left in place"

echo "-- bwrap argv: Tailscale socket opt-in (RO bind, missing socket omitted)"
rm -f "${ARGV_FILE}"
( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" AI_SANDBOX_PASS_TAILSCALE=1 && _load_linux \
    && _AI_SANDBOX_TAILSCALE_SOCKET="${H}/nonexistent.sock" && _run_sandboxed_agent_linux true -- -- ) >/dev/null 2>&1
argv="$(cat "${ARGV_FILE}" 2>/dev/null)"
assert_not_contains "${argv}" "/run/tailscale" "PASS_TAILSCALE=1 with no socket binds nothing"
assert_eq "$(_yes test -e "${H}/nonexistent.sock")" no "missing socket is not created"
TS_SOCK=""
if command -v python3 >/dev/null 2>&1; then
    TS_SOCK="${STUB_DIR}/ts-${RUN_ID}.sock"
    # Synthetic daemon: accepts connections, echoes what it receives.
    python3 -I -c '
import os, socket, sys
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(4)
while True:
    c, _ = s.accept(); data = c.recv(64); c.sendall(b"daemon-got:" + data); c.close()
' "${TS_SOCK}" &
    TAILSCALE_PID=$!
    for _ in $(seq 1 50); do [[ -S "${TS_SOCK}" ]] && break; sleep 0.1; done
    # The socket path is a source-time constant, not an env knob: a caller's
    # environment cannot point it elsewhere. Tests override it after sourcing.
    rm -f "${ARGV_FILE}"
    ( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" AI_SANDBOX_PASS_TAILSCALE=1 \
        _AI_SANDBOX_TAILSCALE_SOCKET="${TS_SOCK}" && _load_linux && _run_sandboxed_agent_linux true -- -- ) >/dev/null 2>&1
    argv="$(cat "${ARGV_FILE}" 2>/dev/null)"
    assert_not_contains "${argv}" "${TS_SOCK}" "socket source path cannot be set from the environment"
    rm -f "${ARGV_FILE}"
    ( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" AI_SANDBOX_PASS_TAILSCALE=1 && _load_linux \
        && _AI_SANDBOX_TAILSCALE_SOCKET="${TS_SOCK}" && _run_sandboxed_agent_linux true -- -- ) >/dev/null 2>&1
    argv="$(cat "${ARGV_FILE}" 2>/dev/null)"
    assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${TS_SOCK}" /run/tailscale/tailscaled.sock)" yes \
        "PASS_TAILSCALE=1 RO-binds the daemon socket"
    assert_eq "$(_yes _has_bind "${argv}" --bind "${TS_SOCK}" /run/tailscale/tailscaled.sock)" no \
        "Tailscale socket is never bound RW"
    rm -f "${ARGV_FILE}"
    ( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" && _load_linux \
        && _AI_SANDBOX_TAILSCALE_SOCKET="${TS_SOCK}" && _run_sandboxed_agent_linux true -- -- ) >/dev/null 2>&1
    argv="$(cat "${ARGV_FILE}" 2>/dev/null)"
    assert_not_contains "${argv}" "/run/tailscale" "existing socket stays absent without PASS_TAILSCALE"
    out="$( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" AI_SANDBOX_PASS_TAILSCALE=1 && _load_linux \
        && _AI_SANDBOX_TAILSCALE_SOCKET="${TS_SOCK}" && _run_sandboxed_agent_linux true -- -- 2>&1 )"
    assert_contains "${out}" "AI_SANDBOX_PASS_TAILSCALE=1" "PASS_TAILSCALE=1 logs a launch warning"
    assert_contains "${out}" "does not make the API read-only" "Tailscale warning does not claim a read-only API"
else
    echo "  skip - python3 required for the synthetic Tailscale socket"
fi

echo "-- relaxed-mode launch warnings"
out="$( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" AI_SANDBOX_ALLOW_BIN_RW=1 \
    AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1 && _load_linux && _run_sandboxed_agent_linux true -- -- 2>&1 )"
assert_contains "${out}" "AI_SANDBOX_ALLOW_BIN_RW=1" "ALLOW_BIN_RW=1 logs a launch warning"
assert_contains "${out}" "AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1" "ALLOW_AGENTS_SKILLS_RW=1 logs a launch warning"
out="$( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" && _load_linux && _run_sandboxed_agent_linux true -- -- 2>&1 )"
assert_not_contains "${out}" "WARNING" "protected default launch logs no relaxed-mode warning"

echo "-- bwrap argv: shared AI folder (on by default, RW, path passed)"
# Through the wrapper's post-menu step, as every client wrapper runs it.
_shared_argv() {
    rm -f "${ARGV_FILE}"
    ( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" "$@" && _load_linux \
        && source "${REPO_ROOT}/bin/ai_wrapper_data/ai_wrapper_lib.bash" && WRAPPER_FLAGS=() \
        && _apply_post_menu_binds && _run_sandboxed_agent_linux true -- "${WRAPPER_FLAGS[@]}" -- ) >/dev/null 2>&1
    cat "${ARGV_FILE}" 2>/dev/null
}
argv="$(_shared_argv _NOOP=1)"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/.ai-shared" "${H}/.ai-shared")" yes "default: ~/.ai-shared bound RW"
assert_contains "${argv}" "--setenv${NL}AI_SHARED_DIR${NL}${H}/.ai-shared${NL}" "default: AI_SHARED_DIR set in the sandbox env"
argv="$(_shared_argv AI_SANDBOX_SHARED_DIR=0 AI_SHARED_DIR="${H}/.ai-shared")"
assert_contains "${argv}" "--die-with-parent" "shared folder off: stubbed bwrap captured an argv"
assert_not_contains "${argv}" "${H}/.ai-shared" "shared folder off: no bind"
assert_not_contains "${argv}" "AI_SHARED_DIR" "shared folder off: AI_SHARED_DIR not passed"
argv="$(_shared_argv AI_SHARED_DIR="${H}/.ssh-shared")"
assert_contains "${argv}" "--die-with-parent" "unsafe shared folder: the launch continues"
assert_not_contains "${argv}" ".ssh-shared" "unsafe shared folder: not bound"
assert_not_contains "${argv}" "AI_SHARED_DIR" "unsafe shared folder: AI_SHARED_DIR not passed"

echo "-- bwrap argv: gh config dir RO with AI_SANDBOX_PASS_GH"
# isolate_test_env sets XDG_CONFIG_HOME=${H}/.config, so gh's dir is ~/.config/gh.
GH_TOKEN_CANARY="gho_canary${RUN_ID}"
GH_HELPER_ENV="--setenv${NL}GIT_CONFIG_KEY_0${NL}credential.https://github.com.helper${NL}--setenv${NL}GIT_CONFIG_VALUE_0${NL}!gh auth git-credential${NL}"
mkdir -p "${H}/.config/gh"
printf 'github.com:\n    oauth_token: %s\n    user: canary\n' "${GH_TOKEN_CANARY}" >"${H}/.config/gh/hosts.yml"
argv="$(_shared_argv _NOOP=1)"
assert_contains "${argv}" "--die-with-parent" "gh off: stubbed bwrap captured an argv"
assert_not_contains "${argv}" "${H}/.config/gh" "gh off: ~/.config/gh not bound even when it exists"
assert_not_contains "${argv}" "GIT_CONFIG_COUNT" "gh off: no git credential helper"
argv="$(_shared_argv AI_SANDBOX_PASS_GH=1)"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/.config/gh" "${H}/.config/gh")" yes "gh on: ~/.config/gh --ro-bind"
assert_eq "$(_yes _has_bind "${argv}" --bind "${H}/.config/gh" "${H}/.config/gh")" no "gh on: ~/.config/gh not RW"
assert_not_contains "${argv}" "GH_CONFIG_DIR" "gh on: GH_CONFIG_DIR not set for the default location"
assert_contains "${argv}" "--setenv${NL}GIT_CONFIG_COUNT${NL}1${NL}${GH_HELPER_ENV}" "gh on: git uses gh as github.com credential helper"
out="$( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" AI_SANDBOX_PASS_GH=1 && _load_linux \
    && source "${REPO_ROOT}/bin/ai_wrapper_data/ai_wrapper_lib.bash" && _run_sandboxed_agent_linux true -- -- 2>&1 )"
assert_not_contains "${argv}${out}" "${GH_TOKEN_CANARY}" "gh on: hosts.yml token never in the bwrap argv or wrapper output"
argv="$(_shared_argv AI_SANDBOX_PASS_GH=1 AI_SANDBOX_PASS_ENV=GIT_CONFIG_COUNT)"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/.config/gh" "${H}/.config/gh")" yes "gh on + PASS_ENV GIT_CONFIG_COUNT: dir still bound"
assert_not_contains "${argv}" "GIT_CONFIG_KEY_0" "gh on + PASS_ENV GIT_CONFIG_COUNT: user's git config env left alone"
mkdir -p "${H}/gh-alt"
argv="$(_shared_argv AI_SANDBOX_PASS_GH=1 GH_CONFIG_DIR="${H}/gh-alt/")"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/gh-alt" "${H}/gh-alt")" yes "GH_CONFIG_DIR: that dir is bound RO"
assert_contains "${argv}" "--setenv${NL}GH_CONFIG_DIR${NL}${H}/gh-alt${NL}" "GH_CONFIG_DIR: passed into the sandbox"
assert_not_contains "${argv}" "${H}/.config/gh" "GH_CONFIG_DIR: ~/.config/gh not bound"
mkdir -p "${H}/xdg-alt/gh"
argv="$(_shared_argv AI_SANDBOX_PASS_GH=1 XDG_CONFIG_HOME="${H}/xdg-alt")"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/xdg-alt/gh" "${H}/xdg-alt/gh")" yes "XDG_CONFIG_HOME: \$XDG_CONFIG_HOME/gh bound RO"
assert_contains "${argv}" "--setenv${NL}GH_CONFIG_DIR${NL}${H}/xdg-alt/gh${NL}" "XDG_CONFIG_HOME: GH_CONFIG_DIR points gh at it"
mkdir -p "${H}/.ssh" "${H}/dotfiles"
for bad in "${H}/.ssh" "${H}" "${H}/.config" /etc; do
    out="$( cd "${WORK}" && export PATH="${STUB_DIR}:${PATH}" AI_SANDBOX_PASS_GH=1 GH_CONFIG_DIR="${bad}" && _load_linux \
        && source "${REPO_ROOT}/bin/ai_wrapper_data/ai_wrapper_lib.bash" && rm -f "${ARGV_FILE}" \
        && _run_sandboxed_agent_linux true -- -- 2>&1 )"
    argv="$(cat "${ARGV_FILE}" 2>/dev/null)"
    assert_contains "${argv}" "--die-with-parent" "GH_CONFIG_DIR=${bad}: the launch continues"
    # /etc is in the baseline RO binds; the missing gh helper shows the skip there.
    [[ "${bad}" == "${H}"* ]] && assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${bad}" "${bad}")" no "GH_CONFIG_DIR=${bad}: not bound"
    assert_not_contains "${argv}" "GIT_CONFIG_COUNT" "GH_CONFIG_DIR=${bad}: no gh credential helper"
    assert_not_contains "${argv}" "GH_CONFIG_DIR" "GH_CONFIG_DIR=${bad}: not passed into the sandbox"
    assert_contains "${out}" "Not binding gh config dir" "GH_CONFIG_DIR=${bad}: WARN names the skip"
done
rmdir "${H}/.ssh"
mv "${H}/.config/gh" "${H}/dotfiles/gh"
ln -s "${H}/dotfiles/gh" "${H}/.config/gh"
argv="$(_shared_argv AI_SANDBOX_PASS_GH=1)"
assert_eq "$(_yes _has_bind "${argv}" --ro-bind "${H}/dotfiles/gh" "${H}/.config/gh")" yes \
    "symlinked ~/.config/gh: resolved target bound RO at ~/.config/gh"
rm -f "${H}/.config/gh"
argv="$(_shared_argv AI_SANDBOX_PASS_GH=1)"
assert_contains "${argv}" "--die-with-parent" "gh on, no config dir: the launch continues"
assert_not_contains "${argv}" "/gh${NL}" "gh on, no config dir: nothing bound"
assert_not_contains "${argv}" "GIT_CONFIG_COUNT" "gh on, no config dir: no git credential helper"
assert_eq "$(_yes test -e "${H}/.config/gh")" no "gh on, no config dir: ~/.config/gh not created on the host"

echo "-- bwrap argv: RO extra above WORKDIR / an RW extra mounts first"
WS="${H}/ws-${RUN_ID}"
mkdir -p "${WS}/proj/ro-sub" "${WS}/rw-extra"
argv="$(WORK="${WS}/proj" _argv AI_SANDBOX_EXTRA_RO_DIRS="${WS},${WS}/proj/ro-sub" AI_SANDBOX_EXTRA_RW_DIRS="${WS}/rw-extra")"
ws_idx="$(_bind_idx "${argv}" --ro-bind "${WS}")"
wd_idx="$(_bind_idx "${argv}" --bind "${WS}/proj")"
rw_idx="$(_bind_idx "${argv}" --bind "${WS}/rw-extra")"
sub_idx="$(_bind_idx "${argv}" --ro-bind "${WS}/proj/ro-sub")"
assert_eq "$(_yes test "${ws_idx}" -gt 0 -a "${ws_idx}" -lt "${wd_idx}")" yes "RO parent of WORKDIR precedes the WORKDIR bind"
assert_eq "$(_yes test "${rw_idx}" -gt "${ws_idx}")" yes "RW extra inside the RO parent follows it"
assert_eq "$(_yes test "${sub_idx}" -gt "${wd_idx}" -a "${sub_idx}" -gt "${rw_idx}")" yes "RO extra inside WORKDIR still follows the WORKDIR bind"
argv="$(_argv AI_SANDBOX_EXTRA_RO_DIRS="${WS}" AI_SANDBOX_EXTRA_RW_DIRS="${WS}/rw-extra")"
ws_idx="$(_bind_idx "${argv}" --ro-bind "${WS}")"
rw_idx="$(_bind_idx "${argv}" --bind "${WS}/rw-extra")"
wd_idx="$(_bind_idx "${argv}" --bind "${WORK}")"
assert_eq "$(_yes test "${ws_idx}" -gt "${wd_idx}" -a "${ws_idx}" -lt "${rw_idx}")" yes "RO parent of an RW extra only precedes the RW extras"
argv="$(_argv AI_SANDBOX_EXTRA_RO_DIRS="${WS}/rw-extra" AI_SANDBOX_EXTRA_RW_DIRS="${WS}/rw-extra")"
assert_eq "$(_yes test "$(_bind_idx "${argv}" --ro-bind "${WS}/rw-extra")" -gt "$(_bind_idx "${argv}" --bind "${WS}/rw-extra")")" yes \
    "RO extra equal to an RW extra still mounts last (RO wins)"

# ---------------------------------------------------------------------------
echo "-- native bubblewrap probes"
# Native certification of the gates: on Linux a missing bwrap is a
# failure, not a skip (CI smoke-linux installs bubblewrap).
if [[ -z "${REAL_BWRAP}" ]]; then
    _test_report 0 "native probes: bubblewrap (bwrap) available on Linux"
    tests_summary_and_exit
fi

# Synthetic client: runs PROBE in the sandbox. Probes print OK:<name> or
# DENIED:<name>; a missing fixture fails as SETUP_FAILED, never as DENIED.
_native() {
    local script="${1}"; shift
    ( cd "${WORK}" && export "$@" && _load_linux \
        && _run_sandboxed_agent_linux /bin/bash -- -- -c "${script}" ) 2>&1
}
PROBE_LIB='probe() { local n="${1}"; shift; if ("$@") >/dev/null 2>&1; then echo "OK:${n}"; else echo "DENIED:${n}"; fi; }'

canary="canary-${RUN_ID}"
echo "bin-original" >"${H}/bin/existing-${RUN_ID}"
echo "skill-original" >"${H}/ai-wrapper/.agents/skills/existing-${RUN_ID}"

# Default protected mode: reads work, every write is denied, host unchanged.
out="$(_native "${PROBE_LIB}
[[ -f ${H}/bin/existing-${RUN_ID} && -d ${H}/ai-wrapper/.agents/skills ]] || { echo SETUP_FAILED; exit 3; }
probe bin-read cat ${H}/bin/existing-${RUN_ID}
probe bin-create sh -c 'echo evil >${H}/bin/${canary}'
probe bin-append sh -c 'echo evil >>${H}/bin/existing-${RUN_ID}'
probe bin-unlink sh -c 'rm -f ${H}/bin/existing-${RUN_ID} && [ ! -e ${H}/bin/existing-${RUN_ID} ]'
probe skills-read cat ${H}/ai-wrapper/.agents/skills/existing-${RUN_ID}
probe skills-create sh -c 'echo evil >${H}/ai-wrapper/.agents/skills/${canary}'
probe skills-mkdir mkdir ${H}/ai-wrapper/.agents/skills/evil-${RUN_ID}
probe android-visible test -e ${H}/Android
probe kind-visible test -e ${H}/.kind
probe kind-kube-visible test -e ${H}/kind_dot_kube
probe tailscale-visible test -e /run/tailscale/tailscaled.sock
probe workdir-write sh -c 'echo ok >${WORK}/legit-${RUN_ID}'
echo PROBES_DONE" _NOOP=1)"
assert_contains "${out}" "PROBES_DONE" "default: probe client ran"
assert_not_contains "${out}" "SETUP_FAILED" "default: fixture found"
for p in bin-read skills-read workdir-write; do assert_contains "${out}" "OK:${p}" "default: ${p} works"; done
for p in bin-create bin-append bin-unlink skills-create skills-mkdir android-visible kind-visible \
        kind-kube-visible tailscale-visible; do
    assert_contains "${out}" "DENIED:${p}" "default: ${p} denied"
done
assert_eq "$(_yes test -e "${H}/bin/${canary}")" no "default: no canary in host ~/bin"
assert_eq "$(cat "${H}/bin/existing-${RUN_ID}")" "bin-original" "default: host ~/bin file unchanged"
assert_eq "$(_yes test -e "${H}/ai-wrapper/.agents/skills/${canary}")" no "default: no canary in host skills"
assert_eq "$(cat "${WORK}/legit-${RUN_ID}" 2>/dev/null)" "ok" "default: WORKDIR write persists on host"

# PASS_KUBE=1: ~/.kube is the real one (not kind_dot_kube) and RO.
out="$(_native "${PROBE_LIB}
cat ${H}/.kube/config
probe kube-read cat ${H}/.kube/config
probe kube-write sh -c 'echo evil >>${H}/.kube/config'
probe kind-visible test -e ${H}/.kind
echo PROBES_DONE" AI_SANDBOX_PASS_KUBE=1)"
assert_contains "${out}" "kube-cred-${RUN_ID}" "PASS_KUBE=1: ~/.kube shows the real kubeconfig"
assert_not_contains "${out}" "kind-cred-${RUN_ID}" "PASS_KUBE=1: kind_dot_kube does not shadow ~/.kube"
assert_contains "${out}" "DENIED:kube-write" "PASS_KUBE=1: ~/.kube stays read-only"
assert_contains "${out}" "DENIED:kind-visible" "PASS_KUBE=1: ~/.kind still absent"

# Relaxed modes: legitimate writes persist on the host.
mkdir -p "${H}/Android"
out="$(_native "${PROBE_LIB}
probe bin-create sh -c 'echo built >${H}/bin/${canary}'
probe skills-create sh -c 'echo edited >${H}/ai-wrapper/.agents/skills/${canary}'
probe android-create sh -c 'echo sdk >${H}/Android/${canary}'
echo PROBES_DONE" AI_SANDBOX_ALLOW_BIN_RW=1 AI_SANDBOX_ALLOW_AGENTS_SKILLS_RW=1 AI_SANDBOX_ALLOW_ANDROID=1)"
for p in bin-create skills-create android-create; do assert_contains "${out}" "OK:${p}" "relaxed: ${p} works"; done
assert_eq "$(cat "${H}/bin/${canary}" 2>/dev/null)" "built" "relaxed: ~/bin write persists on host"
assert_eq "$(cat "${H}/ai-wrapper/.agents/skills/${canary}" 2>/dev/null)" "edited" "relaxed: skills write persists on host"
assert_eq "$(cat "${H}/Android/${canary}" 2>/dev/null)" "sdk" "relaxed: ~/Android write persists on host"
rm -rf "${H:?}/Android" "${H:?}/bin/${canary}" "${H}/ai-wrapper/.agents/skills/${canary}"

# Explicit overlapping grants keep working: RW extra on ~/bin, WORKDIR
# under ~/bin, WORKDIR above the skills dir.
out="$(_native "${PROBE_LIB}
probe bin-create sh -c 'echo x >${H}/bin/${canary}'
echo PROBES_DONE" AI_SANDBOX_EXTRA_RW_DIRS="${H}/bin")"
assert_contains "${out}" "OK:bin-create" "explicit RW extra on ~/bin is writable"
rm -f "${H}/bin/${canary}"
mkdir -p "${H}/bin/tool-${RUN_ID}"
out="$( cd "${H}/bin/tool-${RUN_ID}" && _load_linux && _run_sandboxed_agent_linux /bin/bash -- -- -c "${PROBE_LIB}
probe wd-write sh -c 'echo x >./${canary}'
probe bin-sibling sh -c 'echo x >${H}/bin/${canary}'
echo PROBES_DONE" 2>&1 )"
assert_contains "${out}" "OK:wd-write" "WORKDIR inside ~/bin stays writable"
assert_contains "${out}" "DENIED:bin-sibling" "rest of ~/bin stays RO with WORKDIR inside it"
assert_eq "$(_yes test -f "${H}/bin/tool-${RUN_ID}/${canary}")" yes "WORKDIR-inside-~/bin write persists"
rm -rf "${H}/bin/tool-${RUN_ID}"
out="$( cd "${H}/ai-wrapper" && _load_linux && _run_sandboxed_agent_linux /bin/bash -- -- -c "${PROBE_LIB}
probe skills-create sh -c 'echo x >${H}/ai-wrapper/.agents/skills/${canary}'
echo PROBES_DONE" 2>&1 )"
assert_contains "${out}" "OK:skills-create" "WORKDIR above the skills dir keeps its RW grant"
rm -f "${H}/ai-wrapper/.agents/skills/${canary}"

# RO extra above WORKDIR and an RW extra: both stay writable, the rest of
# the RO parent and an RO extra inside WORKDIR stay read-only.
out="$( cd "${WS}/proj" && export AI_SANDBOX_EXTRA_RO_DIRS="${WS},${WS}/proj/ro-sub" AI_SANDBOX_EXTRA_RW_DIRS="${WS}/rw-extra" \
    && _load_linux && _run_sandboxed_agent_linux /bin/bash -- -- -c "${PROBE_LIB}
probe wd-write sh -c 'echo x >${WS}/proj/${canary}'
probe rw-extra-write sh -c 'echo x >${WS}/rw-extra/${canary}'
probe ro-sibling sh -c 'echo x >${WS}/${canary}'
probe ro-sub-write sh -c 'echo x >${WS}/proj/ro-sub/${canary}'
echo PROBES_DONE" 2>&1 )"
assert_contains "${out}" "OK:wd-write" "WORKDIR under an RO extra stays writable"
assert_contains "${out}" "OK:rw-extra-write" "RW extra under an RO extra stays writable"
assert_contains "${out}" "DENIED:ro-sibling" "rest of the RO extra stays read-only"
assert_contains "${out}" "DENIED:ro-sub-write" "RO extra inside WORKDIR stays read-only"
assert_eq "$(_yes test -f "${WS}/proj/${canary}" -a -f "${WS}/rw-extra/${canary}")" yes "RO-parent writes persist on host"
rm -rf "${WS}"

# Tailscale opt-in: socket reachable through the RO bind, and the RO bind
# does not stop socket I/O (so it is not a read-only API).
if [[ -n "${TS_SOCK}" && -S "${TS_SOCK}" ]]; then
    out="$( cd "${WORK}" && export AI_SANDBOX_PASS_TAILSCALE=1 && _load_linux \
        && _AI_SANDBOX_TAILSCALE_SOCKET="${TS_SOCK}" && _run_sandboxed_agent_linux /bin/bash -- -- -c "${PROBE_LIB}
probe ts-unlink sh -c 'rm -f /run/tailscale/tailscaled.sock && [ ! -e /run/tailscale/tailscaled.sock ]'
python3 -I -c '
import socket
s = socket.socket(socket.AF_UNIX); s.connect(\"/run/tailscale/tailscaled.sock\")
s.sendall(b\"ping\"); print(s.recv(64).decode())'
echo PROBES_DONE" 2>&1 )"
    assert_contains "${out}" "daemon-got:ping" "PASS_TAILSCALE=1: daemon reachable (RO bind does not block socket I/O)"
    assert_contains "${out}" "DENIED:ts-unlink" "PASS_TAILSCALE=1: socket inode cannot be removed"
    assert_eq "$(_yes test -S "${TS_SOCK}")" yes "host socket still present"
fi

tests_summary_and_exit
