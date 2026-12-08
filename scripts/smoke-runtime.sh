#!/usr/bin/env bash
# Prove the bundled whisper-cli transcribes on Metal with Homebrew unreadable.
# Usage: scripts/smoke-runtime.sh <path to WhisperDictate.app>
set -euo pipefail

APP="${1:?usage: $0 <path to WhisperDictate.app>}"
CLI="${APP}/Contents/Resources/whisper/bin/whisper-cli"
MODELS="${HOME}/.local/share/whisper"

if [[ ! -x "${CLI}" ]]; then
    echo "error: no bundled whisper-cli at ${CLI}" >&2
    exit 1
fi

# Smallest first (ggml-base.bin when present); Silero files are VAD models, not whisper models.
CANDIDATES=()
[[ -f "${MODELS}/ggml-base.bin" ]] && CANDIDATES+=("${MODELS}/ggml-base.bin")
while IFS= read -r m; do
    [[ "${m}" == "${MODELS}/ggml-base.bin" ]] || CANDIDATES+=("${m}")
done < <(find "${MODELS}" -maxdepth 1 -name 'ggml-*.bin' ! -name 'ggml-silero-*' 2>/dev/null | sort)
if [[ "${#CANDIDATES[@]}" -eq 0 ]]; then
    echo "error: no whisper model in ${MODELS}; download one from the app's AI Models page" >&2
    exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

say -o "${TMP}/sample.aiff" "This is a short test of the bundled speech recognition runtime."
afconvert -f WAVE -d LEI16@16000 -c 1 "${TMP}/sample.aiff" "${TMP}/sample.wav"

# A truncated model file fails like a broken runtime, so one working model is enough to pass.
for MODEL in "${CANDIDATES[@]}"; do
    echo "==> transcribing with ${MODEL##*/}, /opt/homebrew unreadable"
    rm -f "${TMP}/out.txt"
    # No -np: the backend log on stderr is what shows Metal came up.
    status=0
    sandbox-exec -p '(version 1)(allow default)(deny file-read* (subpath "/opt/homebrew"))' \
        "${CLI}" -m "${MODEL}" -l en -nt -otxt -of "${TMP}/out" -f "${TMP}/sample.wav" \
        >/dev/null 2>"${TMP}/stderr" || status=$?

    transcript=""
    if [[ -f "${TMP}/out.txt" ]]; then
        transcript="$(tr -s '[:space:]' ' ' < "${TMP}/out.txt" | sed 's/^ //; s/ $//')"
    fi
    fail=0
    if [[ "${status}" -ne 0 ]]; then
        echo "FAIL: whisper-cli exited ${status}" >&2
        fail=1
    fi
    if [[ -z "${transcript}" ]]; then
        echo "FAIL: empty transcript" >&2
        fail=1
    fi
    if ! grep -q 'using MTL0 backend' "${TMP}/stderr"; then
        echo "FAIL: Metal backend did not initialise" >&2
        fail=1
    fi
    if [[ "${fail}" -eq 0 ]]; then
        grep -E 'using MTL0 backend' "${TMP}/stderr" | sed 's/^/    /'
        echo "    transcript: ${transcript}"
        echo "OK: bundled runtime works without Homebrew"
        exit 0
    fi
    echo "--- whisper-cli stderr (last 20 lines) ---" >&2
    tail -20 "${TMP}/stderr" >&2
done
exit 1
