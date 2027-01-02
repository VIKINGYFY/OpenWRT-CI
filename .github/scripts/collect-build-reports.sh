#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

REPORT_DIR="${GITHUB_WORKSPACE:-$PWD}/build-reports"
mkdir -p "$REPORT_DIR"

git rev-parse HEAD > "$REPORT_DIR/source-commit.txt"
if [ -f "$REPORT_DIR/cache.txt" ]; then
	# The install step touches .built even on a hit. Check the actual host binaries.
	for binary in build_dir/hostpkg/go-1.*/bin/go build_dir/hostpkg/perl/perl-5.*/miniperl; do
		[ -x "$binary" ] || continue
		if [ "$binary" -nt "$REPORT_DIR/cache.txt" ]; then
			stat -c 'Built during this run: %n (%y)' "$binary"
		else
			stat -c 'Restored before compilation: %n (%y)' "$binary"
		fi
	done > "$REPORT_DIR/host-builds.txt"
fi
for libc in staging_dir/toolchain-*/lib/libc.so; do
	[ -f "$libc" ] || continue
	sha256sum "$libc" >> "$REPORT_DIR/toolchain-libc.sha256"
done
if [ -f .config ]; then
	cp .config "$REPORT_DIR/config.txt"
fi
./scripts/feeds list -fs > "$REPORT_DIR/feeds.buildinfo"

REPORT_PATHS=$(make --no-print-directory -s -f - TOPDIR="$PWD" ci-report-paths <<'MAKE'
include $(TOPDIR)/rules.mk
.PHONY: ci-report-paths
ci-report-paths:
	@printf '%s\n' '$(STAGING_DIR_HOST)/bin' '$(if $(call qstrip,$(CONFIG_CCACHE_DIR)),$(call qstrip,$(CONFIG_CCACHE_DIR)),$(TOPDIR)/.ccache)'
MAKE
)
RUST_BIN=${REPORT_PATHS%%$'\n'*}
CCACHE_DIR=${REPORT_PATHS#*$'\n'}
export CCACHE_DIR

for TIME_LOG in "$REPORT_DIR"/*.tsv; do
	[ -f "$TIME_LOG" ] || continue
	if [ -f ./scripts/build-time-report.pl ]; then
		./scripts/build-time-report.pl -n 30 "$TIME_LOG" > "${TIME_LOG%.tsv}-report.txt" ||
			echo "Build time report unavailable for $TIME_LOG; raw events retained"
	fi
done

if [ -x ./staging_dir/host/bin/ccache ]; then
	./staging_dir/host/bin/ccache -s > "$REPORT_DIR/ccache.txt"
fi

if [ -f include/rust-values.mk ] && [ -f tools/rust/Makefile ]; then
	make --no-print-directory -s -f - TOPDIR="$PWD" ci-rust-info > "$REPORT_DIR/rust-toolchain.txt" <<'MAKE'
include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/rust-values.mk
.PHONY: ci-rust-info
ci-rust-info:
	@printf 'Rust version: %s\nRust target: %s\nRust compiler: %s\nCargo: %s\n' '$(RUST_VERSION)' '$(RUSTC_TARGET_ARCH)' '$(RUSTC)' '$(CARGO)'
MAKE
	sha256sum tools/rust/Makefile >> "$REPORT_DIR/rust-toolchain.txt"
fi

if [ -x "$RUST_BIN/rustc" ] && [ -x "$RUST_BIN/cargo" ]; then
	{
		readlink -f "$RUST_BIN/rustc"
		"$RUST_BIN/rustc" -vV
		"$RUST_BIN/cargo" --version
	} > "$REPORT_DIR/rust-after-build.txt"
fi

for GO_BIN in ./staging_dir/hostpkg/bin/go1.*; do
	[ -x "$GO_BIN" ] || continue
	readlink -f "$GO_BIN"
	"$GO_BIN" version
done > "$REPORT_DIR/go-after-build.txt"

if [ -x ./staging_dir/hostpkg/bin/python3 ]; then
	./staging_dir/hostpkg/bin/python3 -c \
		'import sys, sysconfig; print(sys.executable); print(sys.version); print(sysconfig.get_config_var("CONFIG_ARGS"))' \
		> "$REPORT_DIR/python-after-build.txt"
fi
