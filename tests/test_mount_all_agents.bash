#!/bin/bash
# shellcheck disable=SC2088  # "~/x" is display text in test names
# AI_SANDBOX_MOUNT_ALL_AGENTS: the shared post-menu hook
# (_apply_post_menu_binds) mounts the default profiles of the OTHER
# installed agents. Covers, through each wrapper's real binder followed by
# _apply_post_menu_binds (flag generation only, nothing is launched):
#   - the catalog row is in every wrapper's settings list and persists;
#   - flag off: no other agent is mounted;
#   - flag on from Claude: Codex and AGY profiles bound RW, their controls
#     read-only, ~/.local/bin read-only for a CLI there, Claude's own
#     binds unchanged;
#   - the current agent is never mounted twice, ~/.local/bin bound once;
#   - an agent with neither CLI nor profile is skipped, nothing is created,
#     named accounts are not mounted, a refused symlink refuses the launch;
#   - macOS shape (single-arg flags) and AI_SANDBOX_ALLOW_SETTINGS=1.
# Native write denial of client controls is covered per client in
# tests/test_client_persistent_controls.bash (same helper, same lists).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./lib_test_helpers.bash
source "${REPO_ROOT}/tests/lib_test_helpers.bash"

FAKE_HOME="$(_safe_mktemp_d "${HOME}/ai-wrapper-test.XXXXXX")" || exit 1
FAKE_HOME="$(cd "${FAKE_HOME}" && pwd -P)"
isolate_test_env "${FAKE_HOME}"
cleanup() { _safe_rm_rf "${FAKE_HOME}"; }
trap cleanup EXIT

NL=$'\n'
WORK="${FAKE_HOME}/work-${RANDOM}${RANDOM}"
mkdir -p "${WORK}"

echo "== mount all agents tests ($(uname -s)) =="

_mk() { mkdir -p "$(dirname "${1}")" && printf '%s\n' "${2:-x}" >"${1}"; }
_stub_bin() {
    mkdir -p "${HOME}/.local/bin"
    printf '#!/bin/sh\nexit 0\n' >"${HOME}/.local/bin/${1}"
    chmod +x "${HOME}/.local/bin/${1}"
}

_fixture_all() {
    _mk "${HOME}/.claude/settings.json" '{}'
    _mk "${HOME}/.claude/.credentials.json" '{}'
    _mk "${HOME}/.claude.json" '{}'
    _mk "${HOME}/.codex/config.toml" 'model = "x"'
    _mk "${HOME}/.codex/skills/s1/SKILL.md"
    _mk "${HOME}/.codex/auth.json" '{}'
    _mk "${HOME}/.gemini/antigravity-cli/settings.json" '{}'
    _mk "${HOME}/.gemini/antigravity-cli/antigravity-oauth-token" 'tok'
    _mk "${HOME}/.gemini/config/mcp_config.json" '{}'
    _mk "${HOME}/.copilot/config.json" '{}'
    _mk "${HOME}/.copilot/session-state/s.json"
    _mk "${HOME}/.config/github-copilot/config.json" '{}'
    _mk "${HOME}/.config/github-copilot/hosts.json" '{}'
    _mk "${HOME}/.local/share/copilot/logs/l.log"
    _stub_bin agy
}

_reset_home() {
    rm -rf "${HOME}/.claude" "${HOME}/.claude.json" "${HOME}/.codex" "${HOME}/.codex-alt" \
        "${HOME}/.gemini" "${HOME}/.copilot" "${HOME}/.config/github-copilot" \
        "${HOME}/.local/share/copilot" "${HOME}/.local/bin" "${HOME}/elsewhere"
    unset CLAUDE_ACCOUNT CODEX_ACCOUNT AGY_ACCOUNT AI_SANDBOX_ALLOW_SETTINGS AI_SANDBOX_MOUNT_ALL_AGENTS
}

_binder_of() {
    case "${1}" in
        claude) echo _bind_claude_account ;;
        codex) echo _bind_codex_account ;;
        copilot) echo _copilot_bind_config_dirs ;;
        agy) echo _bind_agy_account ;;
    esac
}

# _run CLIENT [OS] [real] — source CLIENT's lib, mirror its wrapper's
# pre-menu binds (agy: ~/.local/bin RO), run its binder and
# _apply_post_menu_binds from WORK; print WRAPPER_FLAGS one word per line,
# "rc=N", then stderr (kept apart so the flag prefix compares cleanly). CLI lookup sees only stubs in ~/.local/bin unless
# the third argument is "real" (then the shared PATH lookup is used).
_run() {
    local client="${1}" os="${2:-}" lookup="${3:-}"
    (
        cd "${WORK}" || exit 99
        # shellcheck source=../bin/ai_agent_universal_wrapper.bash
        source "${REPO_ROOT}/bin/ai_agent_universal_wrapper.bash"
        # shellcheck source=/dev/null
        source "${REPO_ROOT}/bin/ai_wrapper_data/${client}_wrapper_lib.bash"
        [[ -n "${os}" ]] && _wrapper_os="${os}"
        if [[ "${lookup}" != "real" ]]; then
            _wrapper_agent_binary() {
                [[ -x "${HOME}/.local/bin/${1}" ]] && printf '%s' "${HOME}/.local/bin/${1}"
            }
        fi
        WRAPPER_FLAGS=()
        [[ "${client}" == "agy" && -d "${HOME}/.local/bin" ]] && _wrapper_add_ro_bind "${HOME}/.local/bin"
        rc=0
        trap 'rc=$?; printf "%s\n" "${WRAPPER_FLAGS[@]+"${WRAPPER_FLAGS[@]}"}" "rc=${rc}"' EXIT
        "$(_binder_of "${client}")" || exit 1
        _apply_post_menu_binds || exit 1
    ) 2>"${FAKE_HOME}/stderr.log"
    cat "${FAKE_HOME}/stderr.log"
}
_count_line() { printf '%s\n' "${1}" | grep -c -x -e "${2}"; }
_rw3() { printf -- '--bind\n%s\n%s' "${1}" "${2:-${1}}"; }
_ro3() { printf -- '--ro-bind\n%s\n%s' "${1}" "${2:-${1}}"; }

# ---------------------------------------------------------------------------
echo "-- catalog row in every wrapper"
for client in claude codex agy copilot; do
    row="$(
        source "${REPO_ROOT}/bin/ai_agent_universal_wrapper.bash" >/dev/null 2>&1
        # shellcheck source=/dev/null
        source "${REPO_ROOT}/bin/ai_wrapper_data/${client}_wrapper_lib.bash" >/dev/null 2>&1
        for e in "${_AI_SETTINGS_LIST[@]}"; do [[ "${e%%|*}" == AI_SANDBOX_MOUNT_ALL_AGENTS ]] && printf '%s' "${e}"; done
    )"
    assert_contains "${row}" "AI_SANDBOX_MOUNT_ALL_AGENTS|bool|0|red|" "${client}: catalog row present, bool, default 0"
    assert_contains "${row}" "|credentials" "${client}: row grouped under Credentials"
    assert_not_contains "${row}" "|linux" "${client}: row not OS-scoped"
done

echo "-- preset persists the setting"
out="$(
    cd "${WORK}" || exit 1
    source "${REPO_ROOT}/bin/ai_agent_universal_wrapper.bash" >/dev/null 2>&1
    source "${REPO_ROOT}/bin/ai_wrapper_data/claude_wrapper_lib.bash" >/dev/null 2>&1
    export AI_SANDBOX_MOUNT_ALL_AGENTS=1
    _preset_autosave >/dev/null 2>&1
    p="$(_preset_autosave_path)" && cat "${p}"
)"
assert_contains "${out}" "AI_SANDBOX_MOUNT_ALL_AGENTS=1" "autosave writes AI_SANDBOX_MOUNT_ALL_AGENTS"
rm -rf "${XDG_CONFIG_HOME:-${HOME}/.config}/ai-wrapper"

# ---------------------------------------------------------------------------
echo "-- flag off: no other agent mounted"
for client in claude codex agy copilot; do
    for value in unset 0; do
        _reset_home
        _fixture_all
        [[ "${value}" == "0" ]] && export AI_SANDBOX_MOUNT_ALL_AGENTS=0
        out="$(_run "${client}" Linux)"
        assert_contains "${out}" "rc=0" "${client} (${value}): launch flags built"
        for other in .claude .codex .gemini .copilot; do
            case "${client}:${other}" in claude:.claude|codex:.codex|agy:.gemini|copilot:.copilot) continue ;; esac
            assert_not_contains "${out}" "${HOME}/${other}${NL}" "${client} (${value}): ~/${other} not mounted"
        done
        assert_not_contains "${out}" "MOUNT_ALL_AGENTS" "${client} (${value}): no mount-all notice"
    done
done

# ---------------------------------------------------------------------------
echo "-- flag on from Claude (Linux shape)"
_reset_home
_fixture_all
rm -rf "${HOME}/.copilot" "${HOME}/.config/github-copilot" "${HOME}/.local/share/copilot"
baseline="$(_run claude Linux)"
export AI_SANDBOX_MOUNT_ALL_AGENTS=1
out="$(_run claude Linux)"
assert_contains "${out}" "rc=0" "claude: launch flags built"
assert_contains "${out}" "$(_rw3 "${HOME}/.codex")" "claude: ~/.codex bound RW"
assert_contains "${out}" "$(_rw3 "${HOME}/.gemini")" "claude: ~/.gemini bound RW"
assert_contains "${out}" "$(_ro3 "${HOME}/.codex/config.toml")" "claude: codex config.toml read-only"
assert_contains "${out}" "$(_ro3 "${HOME}/.codex/skills")" "claude: codex skills read-only"
assert_contains "${out}" "$(_ro3 "${HOME}/.gemini/antigravity-cli/settings.json")" "claude: agy settings.json read-only"
assert_contains "${out}" "$(_ro3 "${HOME}/.gemini/config/mcp_config.json")" "claude: agy mcp_config.json read-only"
assert_not_contains "${out}" "--ro-bind${NL}${HOME}/.codex/auth.json${NL}" "claude: codex auth.json stays writable"
assert_not_contains "${out}" "--ro-bind${NL}${HOME}/.gemini/antigravity-cli/antigravity-oauth-token${NL}" "claude: agy OAuth token stays writable"
assert_contains "${out}" "$(_ro3 "${HOME}/.local/bin")" "claude: ~/.local/bin (agy CLI) read-only"
assert_not_contains "${out}" "${HOME}/.copilot${NL}" "claude: copilot (no CLI, no profile) skipped"
assert_eq "$([[ -e "${HOME}/.copilot" || -e "${HOME}/.config/github-copilot" ]] && echo created || echo absent)" "absent" "claude: no copilot dir created on the host"
assert_eq "$([[ -e "${HOME}/.codex/skills/.setup_skills_managed" ]] && echo synced || echo untouched)" "untouched" "claude: other profiles get no skill sync"
assert_contains "${out}" "mounted the profiles of: codex agy." "claude: launch notice names the mounted agents"
# Claude's own binds come first and are identical to the flag-off run.
own="${baseline%%rc=*}"
assert_eq "${out:0:${#own}}" "${own}" "claude: own binds unchanged by the flag"
assert_eq "$(_count_line "${out}" "${HOME}/.claude")" "$(_count_line "${baseline}" "${HOME}/.claude")" "claude: ~/.claude not bound a second time"

echo "-- flag on from Claude (macOS shape)"
out="$(_run claude Darwin)"
assert_contains "${out}" "rc=0" "claude (Darwin): launch flags built"
assert_contains "${out}" "--bind${NL}${HOME}/.codex${NL}--pin" "claude (Darwin): ~/.codex granted RW, then pinned"
assert_contains "${out}" "--ro-bind${NL}${HOME}/.codex/config.toml${NL}" "claude (Darwin): codex config.toml read-only"
assert_contains "${out}" "--bind${NL}${HOME}/.gemini${NL}" "claude (Darwin): ~/.gemini granted RW"
assert_contains "${out}" "--ro-bind${NL}${HOME}/.local/bin${NL}" "claude (Darwin): ~/.local/bin read-only"

echo "-- AI_SANDBOX_ALLOW_SETTINGS=1 leaves the other controls writable"
out="$(AI_SANDBOX_ALLOW_SETTINGS=1 _run claude Linux)"
assert_contains "${out}" "rc=0" "allow-settings: launch flags built"
assert_contains "${out}" "$(_rw3 "${HOME}/.codex")" "allow-settings: ~/.codex bound RW"
assert_not_contains "${out}" "--ro-bind${NL}${HOME}/.codex/config.toml${NL}" "allow-settings: codex config.toml writable"

# ---------------------------------------------------------------------------
echo "-- flag on from each wrapper: own agent not mounted twice"
for client in codex agy copilot; do
    _reset_home
    _fixture_all
    _stub_bin codex
    baseline="$(_run "${client}" Linux)"
    out="$(AI_SANDBOX_MOUNT_ALL_AGENTS=1 _run "${client}" Linux)"
    assert_contains "${out}" "rc=0" "${client}: launch flags built"
    case "${client}" in
        codex) own=.codex ;;
        agy) own=.gemini ;;
        copilot) own=.copilot ;;
    esac
    assert_eq "$(_count_line "${out}" "${HOME}/${own}")" "$(_count_line "${baseline}" "${HOME}/${own}")" "${client}: ~/${own} bound only by its own binder"
    assert_contains "${out}" "$(_rw3 "${HOME}/.claude")" "${client}: ~/.claude bound RW"
    assert_contains "${out}" "$(_rw3 "${HOME}/.claude.json")" "${client}: ~/.claude.json bound RW"
    assert_contains "${out}" "$(_ro3 "${HOME}/.claude/settings.json")" "${client}: claude settings.json read-only"
    assert_eq "$(_count_line "${out}" "${HOME}/.local/bin")" "2" "${client}: ~/.local/bin bound once (read-only)"
    if [[ "${client}" != "copilot" ]]; then
        assert_contains "${out}" "$(_rw3 "${HOME}/.copilot")" "${client}: ~/.copilot bound RW"
        assert_contains "${out}" "$(_rw3 "${HOME}/.config/github-copilot")" "${client}: ~/.config/github-copilot bound RW"
        assert_contains "${out}" "$(_rw3 "${HOME}/.local/share/copilot")" "${client}: ~/.local/share/copilot bound RW"
        assert_contains "${out}" "$(_ro3 "${HOME}/.copilot/config.json")" "${client}: copilot config.json read-only"
        assert_contains "${out}" "$(_ro3 "${HOME}/.config/github-copilot/config.json")" "${client}: github-copilot config.json read-only"
        assert_not_contains "${out}" "--ro-bind${NL}${HOME}/.config/github-copilot/hosts.json${NL}" "${client}: github-copilot hosts.json stays writable"
    fi
done

# ---------------------------------------------------------------------------
echo "-- CLI only on PATH (real lookup), no profile"
_reset_home
mkdir -p "${HOME}/.claude"
_stub_bin agy
out="$(PATH="${HOME}/.local/bin:${PATH}" AI_SANDBOX_MOUNT_ALL_AGENTS=1 _run claude Linux real)"
assert_contains "${out}" "rc=0" "agy CLI only: launch flags built"
assert_contains "${out}" "$(_ro3 "${HOME}/.local/bin")" "agy CLI only: ~/.local/bin read-only"
assert_not_contains "${out}" "${HOME}/.gemini${NL}" "agy CLI only: no ~/.gemini mounted"
assert_eq "$([[ -e "${HOME}/.gemini" ]] && echo created || echo absent)" "absent" "agy CLI only: ~/.gemini not created"

echo "-- CLI elsewhere under \$HOME warns"
_reset_home
mkdir -p "${HOME}/.codex" "${HOME}/elsewhere"
printf '#!/bin/sh\n' >"${HOME}/elsewhere/codex"; chmod +x "${HOME}/elsewhere/codex"
out="$(PATH="${HOME}/elsewhere:${PATH}" AI_SANDBOX_MOUNT_ALL_AGENTS=1 _run claude Linux real)"
assert_contains "${out}" "rc=0" "codex in ~/elsewhere: launch flags built"
assert_contains "${out}" "codex is installed at ${HOME}/elsewhere/codex" "codex in ~/elsewhere: WARN names the CLI path"
assert_contains "${out}" "$(_rw3 "${HOME}/.codex")" "codex in ~/elsewhere: profile still mounted"

# ---------------------------------------------------------------------------
echo "-- named accounts are not mounted"
_reset_home
_mk "${HOME}/.codex/config.toml"
_mk "${HOME}/.codex-alt/config.toml"
out="$(CODEX_ACCOUNT=alt AI_SANDBOX_MOUNT_ALL_AGENTS=1 _run claude Linux)"
assert_contains "${out}" "$(_rw3 "${HOME}/.codex")" "CODEX_ACCOUNT=alt: default ~/.codex mounted"
assert_not_contains "${out}" "${HOME}/.codex-alt" "CODEX_ACCOUNT=alt: ~/.codex-alt not mounted"

echo "-- refused paths refuse the launch"
_reset_home
mkdir -p "${HOME}/.claude"
outside="$(_safe_mktemp_d "${TMPDIR:-/tmp}/ai-wrapper-mount-all.XXXXXX")" || exit 1
ln -s "${outside}" "${HOME}/.codex"
out="$(AI_SANDBOX_MOUNT_ALL_AGENTS=1 _run claude Linux)"
assert_not_contains "${out}" "rc=0" "~/.codex symlinked outside \$HOME: launch refused"
assert_contains "${out}" "pointing outside" "~/.codex symlinked outside \$HOME: guard message"
assert_contains "${out}" "AI_SANDBOX_MOUNT_ALL_AGENTS: refusing to mount codex" "~/.codex symlinked outside \$HOME: names the setting"
assert_not_contains "${out}" "--bind${NL}${outside}" "~/.codex symlinked outside \$HOME: target never bound"
rm -f "${HOME}/.codex"
_safe_rm_rf "${outside}"

_reset_home
mkdir -p "${HOME}/.claude"
_mk "${HOME}/.gemini/config/skills/s1/SKILL.md"
mkdir -p "${HOME}/elsewhere/skills"
rm -rf "${HOME}/.gemini/config/skills"
ln -s "${HOME}/elsewhere/skills" "${HOME}/.gemini/config/skills"
out="$(AI_SANDBOX_MOUNT_ALL_AGENTS=1 _run claude Linux)"
assert_not_contains "${out}" "rc=0" "symlinked agy control: launch refused"
assert_contains "${out}" "is a symlink or behind one" "symlinked agy control: control guard message"

_reset_home
mkdir -p "${HOME}/.claude"
printf 'x\n' >"${HOME}/.codex"
out="$(AI_SANDBOX_MOUNT_ALL_AGENTS=1 _run claude Linux)"
assert_not_contains "${out}" "rc=0" "~/.codex is a file: launch refused"
rm -f "${HOME}/.codex"

_reset_home
assert_no_live_client_reached
tests_summary_and_exit
