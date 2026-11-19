#!/bin/bash
# Compiles FreeHub/Core with the logic checks for macOS and runs them. Needs only
# the Command Line Tools (no Xcode). Mirrors the app's MainActor default isolation.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d)/logic-tests"
swiftc -swift-version 6 -default-isolation MainActor -o "$out" FreeHub/Core/*.swift LogicTests/main.swift
"$out"
