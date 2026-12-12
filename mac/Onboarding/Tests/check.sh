#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
src=mac/Onboarding
flags=(-swift-version 6 -warnings-as-errors -target "$(uname -m)-apple-macosx26.0")
for test in Example AtlasRead Suggestion Matching; do
    case "$test" in
        Example|AtlasRead) files=("$src/$test.swift") ;;
        Suggestion) files=("$src/Example.swift" "$src/CategoryLanguage.swift" "$src/LocalSuggestions.swift") ;;
        Matching) files=("$src/Example.swift" "$src/CategoryLanguage.swift" "$src/LocalSuggestions.swift" "$src/Matching.swift") ;;
    esac
    xcrun --sdk macosx swiftc "${flags[@]}" "${files[@]}" "$src/Tests/${test}Checks.swift" -o "$out/$test"
    "$out/$test"
done
xcrun --sdk macosx swiftc "${flags[@]}" -parse-as-library -typecheck "$src"/*.swift
