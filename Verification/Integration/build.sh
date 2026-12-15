#!/bin/bash
# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0
set -euo pipefail
cd "$(dirname "$0")/../.."
xcodebuild -project Verification/Integration/Notebook.xcodeproj -scheme Notebook \
    -configuration Debug -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath "$PWD/.build/NotebookDemo" build
printf 'Built .build/NotebookDemo/Build/Products/Debug/Notebook.app\n'
