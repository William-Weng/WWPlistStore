[English](./README.md) | [正體中文](./README.zh-TW.md)

# [WWPlistStore](https://swiftpackageindex.com/William-Weng)

[![Swift-5.10](https://img.shields.io/badge/Swift-5.10-orange.svg)](https://developer.apple.com/swift/)
[![iOS-17.0](https://img.shields.io/badge/iOS-17.0-pink.svg?style=flat)](https://developer.apple.com/swift/)
![TAG](https://img.shields.io/github/v/tag/William-Weng/WWPlistStore)
![SPM](https://img.shields.io/badge/SPM-supported-brightgreen.svg)
[![LICENSE](https://img.shields.io/badge/LICENSE-MIT-yellow.svg?style=flat)](https://developer.apple.com/swift/)

A lightweight plist-backed data store. The whole value lives in memory as a `Codable` struct, every change is made directly on that struct, and the entire value is written back to disk atomically. It uses an `actor` to keep reads and writes thread-safe.

<img height="720" alt="Example" src="https://github.com/user-attachments/assets/b290e577-f87e-4f28-a8e9-5e5aae499bb3" />

## Features

- Works with any `Codable & Sendable` type, including nested structures
- `actor`-protected reads and writes, so no data races
- Three save strategies: immediate, debounced, and manual
- Atomic writes (`.atomic`) to prevent corrupted files from interrupted writes
- Supports both `binary` and `xml` plist formats
- All save errors are reported through `onError`, tagged with the strategy that produced them
- No third-party dependencies

## Installation

Using Swift Package Manager:

```swift
dependencies: [
    .package(url: "https://github.com/William-Weng/WWPlistStore.git", from: "1.0.0")
]
```

Or in Xcode, choose **File > Add Package Dependencies...** and enter the package URL.

## Quick Start

### 1. Define your model

```swift
nonisolated struct Level: Codable, Sendable, Equatable {
    var id: Int
    var title: String
}

nonisolated struct AppData: Codable, Sendable {
    var version = 1
    var levels: [Level] = []
    var settings: [String: String] = [:]
}
```

> If your project's **Default Actor Isolation** is set to `MainActor` (the default for new projects in Xcode 26), models must be marked `nonisolated`. Otherwise the `Codable` conformance is inferred as main-actor isolated and cannot satisfy the `Sendable` requirement.

### 2. Create a store

```swift
let url = WWPlistStore<AppData>.defaultURL(fileName: "data.plist")

let store = try WWPlistStore<AppData>(
    url: url,
    defaultValue: AppData(),
    format: .binary,
    strategy: .debounced(.seconds(1))
)

await store.onError { error in
    print("Save failed:", error)
}
```

### 3. Read and modify

```swift
// Read: served directly from memory
let data = await store.value

// Modify: operate on the struct inside the closure;
// the store saves afterwards according to the strategy
await store.update { data in
    data.levels.append(Level(id: 1, title: "Level 1"))
    data.settings["theme"] = "dark"
}

// Replace the whole value
await store.set(AppData())
```

### 4. Save and reload

```swift
// Write to disk immediately
await store.save()

// Discard unsaved changes and reload from disk
try await store.reload()

// Delete the file (the in-memory value is kept)
try await store.deleteFile()
```

## Save Strategies

| Strategy | Description |
|---|---|
| `.immediate` | Writes right after every change (default) |
| `.debounced(Duration)` | Writes once, after no further change has occurred for the given duration |
| `.manual` | Never saves automatically; call `save()` yourself |

When using `.debounced` or `.manual`, save manually before the app goes to the background:

```swift
NotificationCenter.default.addObserver(
    self,
    selector: #selector(appDidEnterBackground),
    name: UIApplication.didEnterBackgroundNotification,
    object: nil
)

@objc func appDidEnterBackground() {
    Task { await store?.save() }
}
```

## File Formats

| Format | Description |
|---|---|
| `.binary` | Compact and fast (recommended default) |
| `.xml` | Human-readable; useful for debugging and manual editing |

`format` only affects writing. Both formats can be read, so after changing the format, the file is converted on the next save.

To inspect the actual format of a file:

```bash
file data.plist          # Apple binary property list, or XML 1.0 document text
plutil -p data.plist     # print the contents in a readable form
plutil -convert xml1 data.plist      # convert to XML
plutil -convert binary1 data.plist   # convert to binary
```

> Xcode and Quick Look automatically convert binary plists into a readable form, so they may look like XML. To see the real contents, use a text editor or the `file` command.

## Error Handling

All save errors are reported through `onError` as a `SaveStrategyError`, which tells you which strategy was active when the error occurred:

```swift
await store.onError { error in
    switch error {
    case .immediate(let e): print("immediate:", e)
    case .debounced(let e): print("debounced:", e)
    case .manual(let e): print("manual:", e)
    }
    // The underlying error is available as error.underlying
}
```

- `update` only needs `try` when the closure you pass in can throw (`rethrows`)
- `set` and `save()` do not throw
- `init`, `reload()`, and `deleteFile()` can still throw
- The callback runs in the actor's isolation. To update UI, hop back to the main actor with `Task { @MainActor in ... }`

## Default File Location

```swift
// Documents (default)
let url = WWPlistStore<AppData>.defaultURL(fileName: "data.plist")

// Application Support
let url = WWPlistStore<AppData>.defaultURL(
    fileName: "data.plist",
    directory: .applicationSupportDirectory
)
```

If the parent directory does not exist, `save()` creates it automatically.

## Limitations and Recommendations

- **Whole-file reads and writes**: every save rewrites the entire file, so it is not suited to large or frequently written data
- **No querying**: there are no indexes, joins, or conditional queries; filter in memory when needed
- **Dictionary keys**: use `String` keys. A `[Int: Value]` dictionary is encoded as an alternating array, which is hard to read in a plist
- **No null**: plist has no null type, so `nil` fields are omitted
- **Data versioning**: add a `version` field to your model so you can detect and migrate older files when the structure changes

If you have thousands of records, need search or sorting, or need partial updates, consider SQLite (for example GRDB), SwiftData, or Core Data instead.
