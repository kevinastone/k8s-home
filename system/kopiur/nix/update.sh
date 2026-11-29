#!/usr/bin/env bash
set -euo pipefail

sources_file="${1:-system/kopiur/nix/sources.json}"
target_version="${2:-}"

if [ ! -f "$sources_file" ]; then
	echo "error: could not find $sources_file" >&2
	exit 1
fi

if [ -n "$target_version" ]; then
	api_url="https://api.github.com/repos/home-operations/kopiur/releases/tags/$target_version"
else
	api_url="https://api.github.com/repos/home-operations/kopiur/releases/latest"
fi

curl_args=(--fail --silent --show-error -H "Accept: application/vnd.github+json")
if [ -n "${GITHUB_TOKEN:-}" ]; then
	curl_args+=(-H "Authorization: Bearer $GITHUB_TOKEN")
fi

release_json="$(curl "${curl_args[@]}" "$api_url")"
new_version="$(jq -er '.tag_name' <<<"$release_json")"

to_sri() {
	local hex="$1"
	printf 'sha256-%s\n' "$(printf '%s' "$hex" | xxd -r -p | base64 | tr -d '\n')"
}

get_hash() {
	local asset_name="kubectl-kopiur_${new_version}_${1}.tar.gz"
	local digest
	digest="$(jq -er --arg name "$asset_name" '.assets[] | select(.name == $name) | .digest' <<<"$release_json")"
	to_sri "${digest#sha256:}"
}

tmp_file="$(mktemp)"
trap 'rm -f "$tmp_file"' EXIT

jq -n \
	--arg version "$new_version" \
	--arg x86_64_linux "$(get_hash linux_amd64)" \
	--arg aarch64_linux "$(get_hash linux_arm64)" \
	--arg x86_64_darwin "$(get_hash darwin_amd64)" \
	--arg aarch64_darwin "$(get_hash darwin_arm64)" \
	'{
    version: $version,
    platforms: {
      "x86_64-linux": { asset: "linux_amd64", hash: $x86_64_linux },
      "aarch64-linux": { asset: "linux_arm64", hash: $aarch64_linux },
      "x86_64-darwin": { asset: "darwin_amd64", hash: $x86_64_darwin },
      "aarch64-darwin": { asset: "darwin_arm64", hash: $aarch64_darwin }
    }
  }' >"$tmp_file"

mv "$tmp_file" "$sources_file"
echo "Updated $sources_file to $new_version"
