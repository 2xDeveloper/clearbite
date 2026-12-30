#!/usr/bin/env bash
# Builds the scoring check from the app's own model code and runs it. Needs a Mac with Xcode.
#   bash tools/scoring/run.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
xcrun swiftc -swift-version 5 -O -o "$BUILD/scoring" \
  App/ServerConfig.swift App/Models/AcneEngine.swift App/Models/Profile.swift App/Models/Survey.swift \
  App/Models/Records.swift App/Services/FoodDatabase.swift App/Services/AIClient.swift tools/scoring/main.swift
"$BUILD/scoring" tools/scoring/data/products.json tools/scoring/data/ai_answers.json
