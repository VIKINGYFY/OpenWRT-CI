#!/bin/bash
# SPDX-License-Identifier: MIT

set -euo pipefail
shopt -s inherit_errexit
export LC_ALL=C

cache_inputs() {
	tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -cf - -- "$@" | sha256sum | cut -d' ' -f1
}

# Use the options referenced by these recipes plus settings inherited from rules.mk.
build_key() {
	local name=$1 extra=$2 files digest
	shift 2
	files=$(cache_inputs "$@")
	digest=$({
		echo "${ImageOS:-linux} $(uname -m) $files"
		grep -rhoE --include=Makefile --include='*.mk' 'CONFIG_[[:alnum:]_-]+' "$@" |
			awk -F= -v extra="^CONFIG_($extra)" '
				NR == FNR { used[$1] = 1; next }
				$1 in used || $1 ~ extra
			' - .config | sort
	} | sha256sum)
	echo "$name-${digest%% *}"
}

# CONFIG_LINUX_x_y tracks the series used for kernel headers.
toolchain=$(build_key toolchain 'ARCH$|CPU_|TARGET_SUFFIX$|EXTRA_OPTIMIZATION$|LINUX_[0-9]|LIBC$|DEBUG$' \
	toolchain include/toolchain-build.mk include/hardening.mk)

tools=(tools include/host-build.mk)
if grep -Fxq 'CONFIG_USE_RUST_TOOLCHAIN=y' .config; then
	tools+=(include/rust-values.mk include/rust-host-build.mk)
fi
host_tools=$(build_key tools 'HOST_|OPTIMIZE_HOST_TOOLS|BPF_TOOLCHAIN|RUST_' "${tools[@]}")

# OpenWrt hashes recipe mtimes into .prepared. Normalize them after hashing the contents.
host=
recipes=(feeds/packages/lang/golang feeds/packages/lang/perl)
if [[ -d ${recipes[0]} && -d ${recipes[1]} ]]; then
	host=$(build_key host 'HOST_|OPTIMIZE_HOST_TOOLS|CCACHE|BUILD_SUFFIX' include/host-build.mk "${recipes[@]}")
	find "${recipes[@]}" -type f -exec touch -d @946684800 {} +
fi

# One generation per target, with separate input hashes for the trees inside it.
{
	echo "CACHE_TOOLS=$host_tools"
	echo "CACHE_TOOLCHAIN=$toolchain"
	echo "CACHE_HOST=$host"
} >> "$GITHUB_ENV"

inputs=$({
	printf '%s\n' "$host_tools" "$toolchain" "$host"
	sha256sum .config
	./scripts/feeds list -fs
} | sha256sum)
echo "build_key=$WRT_CACHE_PREFIX${inputs%% *}-$WRT_HASH" >> "$GITHUB_OUTPUT"

if grep -Fxq 'CONFIG_USE_RUST_PREBUILT=y' .config; then
	rust=$(cache_inputs tools/rust include/rust-values.mk package/libs/libstd-rust)
	echo "rust_key=$WRT_RUST_PREFIX$rust" >> "$GITHUB_OUTPUT"
fi
