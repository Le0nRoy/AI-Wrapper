#!/bin/bash
# Copilot-specific wrapper library. Sourced by executable_copilot_wrapper.bash.
#
# The globals below are consumed by ai_wrapper_lib.bash, not this file.
# shellcheck disable=SC2034

AI_WRAPPER_AGENT_NAME="GitHub Copilot CLI"
AI_AGENT_COMMAND="copilot"
AI_WRAPPER_AGENT_ID="copilot"
AI_SYSTEM_PROMPT_FLAG=""
# --prompt (below) sends a user message, not a system prompt: plain sessions
# never carry plugin prompt text.
AI_SYSTEM_PROMPT_PLAIN=0
AI_RESUME_ARGS=(--resume)

WRAPPER_DATA_DIR="${WRAPPER_DATA_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)}"
WRAPPER_HELP="${WRAPPER_HELP:-${WRAPPER_DATA_DIR}/copilot-help.md}"

source "${WRAPPER_DATA_DIR}/ai_wrapper_lib.bash"

# Copilot CLI accepts inline prompts via --prompt.
_agent_system_prompt_args() {
    AI_SYSTEM_PROMPT_ARGS=(--prompt "${1}")
}

# The CLI's assisted-approval judge takes precedence over --allow-all-tools.
# Disable it explicitly, then pass the no-prompt workspace-trust setting
# through the sandbox's scrubbed environment using its explicit env allowlist.
_copilot_enable_unrestricted_mode() {
    _sandbox_pass_env_add COPILOT_ALLOW_ALL
    _sandbox_pass_env_add COPILOT_ASSISTED_APPROVAL
    export COPILOT_ALLOW_ALL=true
    export COPILOT_ASSISTED_APPROVAL=false
}

# ===== PERSISTENT CONTROLS (#48 / #87) =====
# _COPILOT_CLIENT_CONTROLS (~/.copilot) and _COPILOT_GH_CLIENT_CONTROLS
# (~/.config/github-copilot) are defined in ai_wrapper_lib.bash, shared
# with AI_SANDBOX_MOUNT_ALL_AGENTS; the ones present at launch stay
# read-only. The config dirs are bound by the shared
# _wrapper_bind_config_dir (symlink guard, resolved source; ~/.copilot is
# created, the optional dirs are skipped when missing).

# Keep Copilot runtime state in its standard home paths, with the persistent
# controls read-only. Must run after the menu (AI_SANDBOX_ALLOW_SETTINGS is
# a menu setting). Returns 1 when any path is refused.
_copilot_bind_config_dirs() {
    _wrapper_bind_config_dir "${HOME}/.copilot" required || return 1
    _wrapper_bind_config_dir "${HOME}/.config/github-copilot" || return 1
    _wrapper_bind_config_dir "${HOME}/.local/share/copilot" || return 1
    local copilot_dir
    copilot_dir="$(_realpath "${HOME}/.copilot" 2>/dev/null)" || copilot_dir="${HOME}/.copilot"
    _wrapper_sync_client_skills "${copilot_dir}/skills"
    _wrapper_protect_client_controls "copilot" "${HOME}/.copilot" "${HOME}/.copilot" \
        "${_COPILOT_CLIENT_CONTROLS[@]}" || return 1
    _wrapper_protect_client_controls "copilot" "${HOME}/.config/github-copilot" \
        "${HOME}/.config/github-copilot" "${_COPILOT_GH_CLIENT_CONTROLS[@]}" || return 1
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "This script is meant to be sourced, not executed directly." >&2
    exit 1
fi
