#!/bin/sh
# Measures one Whisper model on this machine: load time, time per clip, real-time factor and peak
# memory. The WAV files are 16-bit mono at 16 kHz.
# Usage: sh native/sherpa/bench.sh MODEL_DIR SIZE WAV...
#   SIZE is the prefix of the model files: tiny, small or turbo.
#   CRASTU_BENCH_THREADS=N and CRASTU_BENCH_PROVIDER=coreml change the defaults.
# Models: https://github.com/k2-fsa/sherpa-onnx/releases/tag/asr-models (sherpa-onnx-whisper-SIZE)
set -eu
[ $# -ge 3 ] || { sed -n '4,7s/^# //p' "$0" >&2; exit 2; }
absolute() { case "$1" in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
CRASTU_BENCH_MODEL=$(absolute "$1")
CRASTU_BENCH_SIZE=$2
shift 2
CRASTU_BENCH_WAVS=""
for wav in "$@"; do CRASTU_BENCH_WAVS="$CRASTU_BENCH_WAVS$(absolute "$wav")
"; done
export CRASTU_BENCH_MODEL CRASTU_BENCH_SIZE CRASTU_BENCH_WAVS
cd "$(dirname "$0")/../.."
sh scripts/fetch-native.sh
BLOOD_NO_VERDICT_CACHE=1 blood test native/sherpa --tag bench --show-output
