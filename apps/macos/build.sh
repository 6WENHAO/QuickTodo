#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/ModuleCache
sources=(Sources/Core.swift Sources/Preferences.swift Sources/RootView.swift Sources/Rows.swift Sources/Settings.swift Sources/SyncManager.swift Sources/ServerGuide.swift Sources/UpdateManager.swift)
swiftc -module-cache-path .build/ModuleCache "${sources[@]}" Tests/main.swift -o .build/check-design
.build/check-design
swiftc -O -module-cache-path .build/ModuleCache "${sources[@]}" Sources/main.swift -o .build/QuickTodo
mkdir -p QuickTodo.app/Contents/MacOS QuickTodo.app/Contents/Resources
cp .build/QuickTodo QuickTodo.app/Contents/MacOS/QuickTodo
cp Info.plist QuickTodo.app/Contents/Info.plist
cp Assets/AppIcon.icns QuickTodo.app/Contents/Resources/AppIcon.icns
codesign --force --sign - QuickTodo.app
codesign --verify --strict QuickTodo.app