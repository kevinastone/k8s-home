#!/bin/bash
set -euo pipefail

FILEPATH="${1:-}"
if [ -z "$FILEPATH" ]; then
	echo "Usage: $0 <filepath>" >&2
	exit 1
fi

INPUT_FILE="/media/${FILEPATH#/}"

if [ ! -f "$INPUT_FILE" ]; then
	echo "Error: File $INPUT_FILE not found on PVC." >&2
	exit 1
fi

echo "Probing file: $INPUT_FILE"
if ! ffprobe -v error -print_format json -show_format -show_streams "$INPUT_FILE" >/tmp/media-info.json; then
	echo "Error: ffprobe failed for $INPUT_FILE." >&2
	exit 1
fi
