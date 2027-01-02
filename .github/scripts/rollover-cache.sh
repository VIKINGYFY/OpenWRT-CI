#!/bin/bash
# SPDX-License-Identifier: MIT

set -euo pipefail

rollover() {
	local current=$1 prefix=$2 suffix=$3 delay caches id ref key seen
	# Listing can lag behind a successful upload. Never prune on a miss.
	for delay in 0 3 7; do
		sleep "$delay"
		caches=$(gh cache list --repo "$GITHUB_REPOSITORY" --ref "$GITHUB_REF" --key "$prefix" \
			--sort created_at --order desc --limit 100 --json id,key,ref \
			--jq '.[] | [.id, .ref, .key] | @tsv')
		seen=false
		while IFS=$'\t' read -r id ref key; do
			[[ $ref == "$GITHUB_REF" && $id =~ ^[0-9]+$ ]] || continue
			# Newest first. Leave any newer concurrent uploads alone.
			if [[ $seen == false ]]; then
				if [[ $key == "$current" ]]; then seen=true; fi
				continue
			fi
			[[ $key == "$prefix"* && ${key#"$prefix"} =~ $suffix ]] || continue
			gh cache delete "$id" --repo "$GITHUB_REPOSITORY" || echo "::warning::Failed to delete cache $id"
		done <<< "$caches"
		if [[ $seen == true ]]; then return; fi
	done
	echo "::warning::Cache not visible, keeping previous generations for $prefix"
}

rollover "$BUILD_KEY" "$WRT_CACHE_PREFIX" '^[0-9a-f]{64}-[0-9a-f]{40}$'
if [[ -n "$RUST_KEY" ]]; then
	rollover "$RUST_KEY" "$WRT_RUST_PREFIX" '^[0-9a-f]{64}$'
fi
