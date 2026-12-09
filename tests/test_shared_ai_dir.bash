#!/bin/bash
# shellcheck disable=SC2088,SC2163  # "~/x" is display text in test names; export "$@" takes NAME=VALUE pairs
# Shared AI folder (AI_SANDBOX_SHARED_DIR, on by default; owner-accepted
# exception, docs/owner-accepted-exceptions.md): _apply_post_menu_binds
# binds ~/.ai-shared (or AI_SHARED_DIR) read-write at its resolved path,
# creates it 0700 with retros/ and skill-patches/, and adds AI_SHARED_DIR
# to the sandbox env allowlist; off, it does none of that. Unsafe folders
# (HOME, outside HOME, dotfile dirs, credential / host-executed locations,
# git repositories, symlinks to those) are skipped with a WARN: nothing
# is bound, exported or created, and the launch continues. Also checks the catalog row in every wrapper on both OSes.
#
# Pure logic: builds WRAPPER_FLAGS in a fake HOME, no sandbox is launched
# (the Linux bwrap argv is covered in test_linux_host_binds.bash).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./lib_test_helpers.bash
source "${REPO_ROOT}/tests/lib_test_helpers.bash"

FAKE_HOME="$(_safe_mktemp_d "${HOME}/ai-wrapper-test.XXXXXX")" || exit 1
isolate_test_env "${FAKE_HOME}"
cleanup() { _safe_rm_rf "${FAKE_HOME}"; }
trap cleanup EXIT

H="${FAKE_HOME}"
WORK="${H}/project"
mkdir -p "${WORK}"
NL=$'\n'

# _run OS [NAME=VALUE...]: source the wrapper code with `uname -s` shadowed
# to OS (linux|darwin), run _apply_post_menu_binds from WORK and print
# RC=, one FLAG: line per WRAPPER_FLAGS word, PASS_ENV= and SHARED=, plus
# the log lines.
_run() {
    local os="${1}"; shift
    (
        cd "${WORK}" || exit 9
        if [[ "${os}" == darwin ]]; then
            uname() { if [[ "${1:-}" == "-s" ]]; then echo Darwin; else command uname "$@"; fi; }
        else
            uname() { if [[ "${1:-}" == "-s" ]]; then echo Linux; else command uname "$@"; fi; }
        fi
        [[ $# -gt 0 ]] && export "$@"
        # shellcheck source=../bin/ai_agent_universal_wrapper.bash
        source "${REPO_ROOT}/bin/ai_agent_universal_wrapper.bash"
        # shellcheck source=../bin/ai_wrapper_data/ai_wrapper_lib.bash
        source "${REPO_ROOT}/bin/ai_wrapper_data/ai_wrapper_lib.bash"
        WRAPPER_FLAGS=()
        _apply_post_menu_binds
        echo "RC=$?"
        printf 'FLAG:%s\n' "${WRAPPER_FLAGS[@]+"${WRAPPER_FLAGS[@]}"}"
        echo "PASS_ENV=${AI_SANDBOX_PASS_ENV:-}"
        echo "SHARED=${AI_SHARED_DIR:-}"
        echo "END"
    ) 2>&1
}
_yes() { if "$@"; then echo yes; else echo no; fi; }
_mode() { ls -ld "${1}" | cut -c1-10; }

echo "== shared AI folder ($(uname -s)) =="

echo "-- default: on, ~/.ai-shared created, bound RW, path exported"
out="$(_run linux)"
assert_contains "${out}" "RC=0" "default: post-menu binds succeed"
assert_contains "${out}" "FLAG:--bind${NL}FLAG:${H}/.ai-shared${NL}FLAG:${H}/.ai-shared${NL}" \
    "default (Linux): --bind ~/.ai-shared at the same path"
assert_not_contains "${out}" "FLAG:--ro-bind${NL}FLAG:${H}/.ai-shared" "default: not read-only"
assert_contains "${out}" "PASS_ENV=AI_SHARED_DIR${NL}" "default: AI_SHARED_DIR is on the sandbox env allowlist"
assert_contains "${out}" "SHARED=${H}/.ai-shared${NL}" "default: AI_SHARED_DIR names the bound path"
for d in "" /retros /skill-patches; do
    assert_eq "$(_yes test -d "${H}/.ai-shared${d}" -a ! -L "${H}/.ai-shared${d}")" yes "default: ~/.ai-shared${d} created"
    assert_eq "$(_mode "${H}/.ai-shared${d}")" "drwx------" "default: ~/.ai-shared${d} is 0700"
done
out="$(_run linux)"
assert_contains "${out}" "RC=0" "second launch reuses the existing folder"
out="$(_run darwin)"
assert_contains "${out}" "FLAG:--bind${NL}FLAG:${H}/.ai-shared${NL}PASS_ENV=" \
    "default (macOS): one-arg --bind of ~/.ai-shared"
assert_contains "${out}" "SHARED=${H}/.ai-shared${NL}" "default (macOS): AI_SHARED_DIR exported"
out="$(_run linux AI_SANDBOX_SHARED_DIR=)"
assert_contains "${out}" "FLAG:${H}/.ai-shared" "empty AI_SANDBOX_SHARED_DIR means the default (on)"
out="$(_run linux AI_SANDBOX_PASS_ENV=FOO)"
assert_contains "${out}" "PASS_ENV=FOO,AI_SHARED_DIR${NL}" "existing PASS_ENV list is kept and extended"

echo "-- off: no bind, no env, nothing created"
for val in 0 yes; do
    out="$(_run linux AI_SANDBOX_SHARED_DIR="${val}" AI_SHARED_DIR="${H}/off-${val}")"
    assert_contains "${out}" "RC=0" "AI_SANDBOX_SHARED_DIR=${val}: launch continues"
    assert_not_contains "${out}" "FLAG:--bind" "AI_SANDBOX_SHARED_DIR=${val}: no bind"
    assert_contains "${out}" "PASS_ENV=${NL}" "AI_SANDBOX_SHARED_DIR=${val}: AI_SHARED_DIR not passed"
    assert_eq "$(_yes test -e "${H}/off-${val}")" no "AI_SANDBOX_SHARED_DIR=${val}: folder not created"
done

echo "-- override path (AI_SHARED_DIR)"
out="$(_run linux AI_SHARED_DIR="${H}/data/shared/")"
assert_contains "${out}" "RC=0" "override: accepted"
assert_contains "${out}" "FLAG:--bind${NL}FLAG:${H}/data/shared${NL}FLAG:${H}/data/shared${NL}" "override: bound at its path"
assert_contains "${out}" "SHARED=${H}/data/shared${NL}" "override: exported without the trailing slash"
assert_eq "$(_yes test -d "${H}/data/shared/retros" -a -d "${H}/data/shared/skill-patches")" yes "override: subdirs created"
out="$(_run linux "AI_SHARED_DIR=~/tilde-shared")"
assert_contains "${out}" "SHARED=${H}/tilde-shared${NL}" "override: a leading ~ is expanded"
mkdir -p "${H}/real-shared"
ln -s "${H}/real-shared" "${H}/link-shared"
out="$(_run linux AI_SHARED_DIR="${H}/link-shared")"
assert_contains "${out}" "RC=0" "override: symlink to a plain folder under HOME accepted"
assert_contains "${out}" "FLAG:${H}/real-shared${NL}FLAG:${H}/real-shared${NL}" "... bound at the resolved target"
assert_contains "${out}" "SHARED=${H}/real-shared${NL}" "... and the resolved path is exported"

echo "-- unsafe folders: WARN and skip, nothing bound, exported or created"
mkdir -p "${H}/.ssh" "${H}/.claude" "${H}/bin" "${H}/ai-wrapper/bin" "${H}/repo/.git" "${H}/outer/inner/.git" \
    "${H}/badsub/retros-target"
ln -s "${H}/.ssh" "${H}/ssh-link"
ln -s "${H}/gone" "${H}/dangling-link"
ln -s "${H}/badsub/retros-target" "${H}/badsub/retros"
_refused() {
    local label="${1}" path="${2}" created="${3:-}"
    out="$(_run linux AI_SHARED_DIR="${path}")"
    assert_contains "${out}" "RC=0" "${label}: launch continues"
    assert_contains "${out}" "WARN" "${label}: WARN logged"
    assert_contains "${out}" "Launching without the shared folder" "${label}: WARN says it is skipped"
    assert_contains "${out}" "PASS_ENV=${NL}SHARED=${NL}" "${label}: AI_SHARED_DIR not set or passed"
    assert_not_contains "${out}" "FLAG:--bind" "${label}: nothing bound"
    assert_not_contains "${out}" "AI_SHARED_DIR${NL}SHARED=/" "${label}: nothing exported"
    if [[ -n "${created}" ]]; then
        assert_eq "$(_yes test -e "${created}")" no "${label}: ${created#"${H}"/} not created"
    fi
}
_refused "HOME itself" "${H}"
_refused "HOME with trailing slash" "${H}/"
_refused "outside HOME" "/etc/ai-shared-${RANDOM}"
_refused "relative path" "ai-shared"
_refused "dotfile dir" "${H}/.ssh/shared" "${H}/.ssh/shared"
_refused "client profile" "${H}/.claude"
_refused "dot path via .." "${H}/project/../.ssh"
_refused "symlink into ~/.ssh" "${H}/ssh-link"
_refused "dangling symlink" "${H}/dangling-link" "${H}/gone"
_refused "~/bin (host-executed)" "${H}/bin/shared" "${H}/bin/shared"
_refused "deployed wrapper tree" "${H}/ai-wrapper/shared" "${H}/ai-wrapper/shared"
_refused "a git repository" "${H}/repo"
_refused "inside a git repository" "${H}/repo/sub/shared" "${H}/repo/sub"
_refused "contains a git repository" "${H}/outer"
_refused "subdir is a symlink" "${H}/badsub"
out="$(_run linux AI_SHARED_DIR="${H}/repo")"
assert_contains "${out}" "git repository" "git skip names the reason"
assert_contains "${out}" "AI_SANDBOX_SHARED_DIR=0" "skip WARN names the off switch"
out="$(_run darwin AI_SHARED_DIR="${H}/.ssh/shared")"
assert_contains "${out}" "RC=0" "macOS: dotfile dir skipped too (launch continues)"
assert_not_contains "${out}" "FLAG:--bind" "macOS: ... and not bound"

echo "-- the dot-dir allowance is exactly ~/.ai-shared"
out="$(_run linux "AI_SHARED_DIR=~/.ai-shared")"
assert_contains "${out}" "FLAG:--bind${NL}FLAG:${H}/.ai-shared${NL}FLAG:${H}/.ai-shared${NL}" "explicit ~/.ai-shared accepted"
assert_not_contains "${out}" "WARN" "explicit ~/.ai-shared: no WARN"
_refused "other dot-dir" "${H}/.other-dot" "${H}/.other-dot"
_refused "inside ~/.config" "${H}/.config/ai-shared" "${H}/.config/ai-shared"
_refused "inside ~/.ai-shared" "${H}/.ai-shared/sub" "${H}/.ai-shared/sub"
_refused "dot-dir lookalike" "${H}/.ai-shared-2" "${H}/.ai-shared-2"
mv "${H}/.ai-shared" "${H}/ai-shared-real.XXXXXX"
mkdir -p "${H}/.other-dot-target" "${H}/plain-target"
for target in "${H}/.ssh" "${H}/.other-dot-target" "${H}/.claude"; do
    ln -s "${target}" "${H}/.ai-shared"
    out="$(_run linux)"
    assert_contains "${out}" "RC=0" "default ~/.ai-shared -> ${target#"${H}"/}: launch continues"
    assert_contains "${out}" "Launching without the shared folder" "default ~/.ai-shared -> ${target#"${H}"/}: skipped with a WARN"
    assert_not_contains "${out}" "FLAG:--bind" "default ~/.ai-shared -> ${target#"${H}"/}: nothing bound"
    assert_contains "${out}" "PASS_ENV=${NL}SHARED=${NL}" "default ~/.ai-shared -> ${target#"${H}"/}: no AI_SHARED_DIR"
    rm "${H}/.ai-shared"
done
assert_eq "$(_yes test -e "${H}/.other-dot-target/retros")" no "symlink to a dot-dir: no subdirs created in the target"
ln -s "${H}/plain-target" "${H}/.ai-shared"
out="$(_run linux)"
assert_contains "${out}" "FLAG:--bind${NL}FLAG:${H}/plain-target${NL}FLAG:${H}/plain-target${NL}" \
    "default ~/.ai-shared -> plain folder: bound at the resolved target"
rm "${H}/.ai-shared"
mv "${H}/ai-shared-real.XXXXXX" "${H}/.ai-shared"

echo "-- HOME is or sits in a git repository"
mkdir -p "${H}/.git"
out="$(_run linux AI_SHARED_DIR="${H}/home-repo-shared")"
assert_contains "${out}" "RC=0" "HOME with .git: launch continues"
assert_not_contains "${out}" "FLAG:--bind" "HOME with .git: shared folder not bound"
assert_eq "$(_yes test -e "${H}/home-repo-shared")" no "HOME with .git: folder not created"
rmdir "${H}/.git"

echo "-- every wrapper: catalog row and post-menu call"
_agent_catalog() {
    (
        if [[ "${1}" == "darwin" ]]; then
            uname() { if [[ "${1:-}" == "-s" ]]; then echo Darwin; else command uname "$@"; fi; }
        else
            uname() { if [[ "${1:-}" == "-s" ]]; then echo Linux; else command uname "$@"; fi; }
        fi
        source "${REPO_ROOT}/bin/ai_agent_universal_wrapper.bash" >/dev/null 2>&1
        # shellcheck disable=SC1090
        source "${REPO_ROOT}/bin/ai_wrapper_data/${2}_wrapper_lib.bash" >/dev/null 2>&1
        printf '%s\n' "${_AI_SETTINGS_LIST[@]}"
    )
}
for os in linux darwin; do
    for agent in claude codex agy copilot; do
        row="$(_agent_catalog "${os}" "${agent}" | grep '^AI_SANDBOX_SHARED_DIR|')"
        assert_contains "${row}" "AI_SANDBOX_SHARED_DIR|bool|1|yellow|Shared AI folder (~/.ai-shared, read-write)|" \
            "${os}/${agent}: shared-folder row present, bool, default on"
        assert_eq "${row##*|}" "additional" "${os}/${agent}: row in 'additional', shown on every OS"
    done
done
for agent in claude codex agy copilot; do
    calls="$(grep -c '_apply_post_menu_binds || exit 1' "${REPO_ROOT}/bin/executable_${agent}_wrapper.bash")"
    assert_eq "${calls}" "2" "${agent}: interactive and scripted paths run the post-menu binds"
done

echo "-- preset: restoring the off value of a default-on setting does not WARN"
out="$(
    source "${REPO_ROOT}/bin/ai_agent_universal_wrapper.bash" >/dev/null 2>&1
    source "${REPO_ROOT}/bin/ai_wrapper_data/ai_wrapper_lib.bash" >/dev/null 2>&1
    for e in "${_AI_SETTINGS_LIST[@]}"; do [[ "${e%%|*}" == AI_SANDBOX_SHARED_DIR ]] && _parse_setting_entry "${e}"; done
    _preset_warn_restored AI_SANDBOX_SHARED_DIR 0 2>&1
    echo "DONE"
)"
assert_eq "${out}" "DONE" "restored AI_SANDBOX_SHARED_DIR=0: no relaxed-setting WARN"

tests_summary_and_exit
