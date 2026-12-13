#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 FixDock contributors
set -eu
cd "$(dirname "$0")"
mkdir -p build
swiftc -O -o build/layoutfix-harness driver.swift \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Carbon
