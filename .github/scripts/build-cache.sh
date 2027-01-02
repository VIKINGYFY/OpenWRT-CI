#!/bin/bash
# SPDX-License-Identifier: MIT

set -euo pipefail

# Keep the snapshot on the build filesystem. Hard links preserve timestamps
# without making another copy of the toolchain and host builds.
snapshot() {
	local dir=".build-cache/$1"
	shift
	(( $# )) || return 0
	mkdir -p "$dir"
	cp -al --parents -- "$@" "$dir/"
}

if [[ $1 == save ]]; then
	shopt -s nullglob
	snapshot "$CACHE_TOOLS" staging_dir/host
	snapshot "$CACHE_TOOLCHAIN" staging_dir/toolchain-*
	if [[ -n "$CACHE_HOST" ]]; then
		# Fresh downloads are newer than .prepared and would force a rebuild.
		snapshot "$CACHE_HOST" build_dir/hostpkg/go-1.* build_dir/hostpkg/perl/perl-5.* \
			dl/go1.*.src.tar.gz dl/perl-5.*.tar.gz
	fi
	exit 0
fi

[[ $1 == restore ]] || exit 1
tools=false toolchain=false host=false
if [[ -n "$BUILD_MATCH" ]]; then
	if [[ $BUILD_MATCH != "$WRT_CACHE_PREFIX"* || ! ${BUILD_MATCH#"$WRT_CACHE_PREFIX"} =~ ^[0-9a-f]{64}-[0-9a-f]{40}$ ]]; then
		echo "::error::Unexpected build cache key: $BUILD_MATCH"
		exit 1
	fi
	# A prefix hit may contain incompatible components. Only install matching trees.
	if [[ -d .build-cache/$CACHE_TOOLS ]]; then
		cp -al ".build-cache/$CACHE_TOOLS/." .
		touch -c staging_dir/host/stamp/.tools_compile*
		tools=true
	fi
	if [[ -d .build-cache/$CACHE_TOOLCHAIN ]]; then
		cp -al ".build-cache/$CACHE_TOOLCHAIN/." .
		touch -c staging_dir/toolchain-*/stamp/.toolchain_compile
		toolchain=true
	fi
	if [[ -n "$CACHE_HOST" && -d .build-cache/$CACHE_HOST ]]; then
		cp -al ".build-cache/$CACHE_HOST/." .
		host=true
	fi
	rm -rf -- .build-cache
	if [[ -d .ccache ]]; then
		CCACHE_DIR="$PWD/.ccache" PATH="$PWD/staging_dir/host/bin:$PATH" ccache -z
	fi
fi

report="$GITHUB_WORKSPACE/build-reports"
mkdir -p "$report"
{
	echo "Build cache restored from: ${BUILD_MATCH:-none}"
	echo "Host tools cache hit: $tools"
	echo "Cross toolchain cache hit: $toolchain"
	echo "Go and Perl cache hit: $host"
	if [[ -n "$RUST_KEY" ]]; then echo "Rust downloads cache hit: ${RUST_HIT:-false}"; fi
} | tee "$report/cache.txt"
sed 's/^/- /' "$report/cache.txt" >> "$GITHUB_STEP_SUMMARY"
