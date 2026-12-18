[English](./README.md) | [正體中文](./README.zh-TW.md)

# [WWPlistStore](https://swiftpackageindex.com/William-Weng)

[![Swift-5.10](https://img.shields.io/badge/Swift-5.10-orange.svg)](https://developer.apple.com/swift/)
[![iOS-17.0](https://img.shields.io/badge/iOS-17.0-pink.svg?style=flat)](https://developer.apple.com/swift/)
![TAG](https://img.shields.io/github/v/tag/William-Weng/WWPlistStore)
![SPM](https://img.shields.io/badge/SPM-supported-brightgreen.svg)
[![LICENSE](https://img.shields.io/badge/LICENSE-MIT-yellow.svg?style=flat)](https://developer.apple.com/swift/)

以 plist 為後端的輕量級資料儲存元件。整份資料以 `Codable` struct 常駐記憶體，所有修改都在 struct 上進行，存檔時以原子寫入整份寫回磁碟。使用 `actor` 確保多執行緒安全。

<img height="720" alt="Example" src="https://github.com/user-attachments/assets/b290e577-f87e-4f28-a8e9-5e5aae499bb3" />

## 特色

- 支援任何 `Codable & Sendable` 的型別，巢狀結構可直接使用
- 以 `actor` 保護讀寫，避免競態
- 三種存檔策略：立即、延遲合併（debounce）、手動
- 原子寫入（`.atomic`），避免寫到一半造成檔案損毀
- 支援 `binary` 與 `xml` 兩種 plist 格式
- 存檔錯誤統一透過 `onError` 回報，並標明是哪種策略造成的
- 沒有第三方相依

## 安裝

使用 Swift Package Manager：

```swift
dependencies: [
    .package(url: "https://github.com/William-Weng/WWPlistStore.git", from: "1.0.0")
]
```

或在 Xcode 選擇 **File > Add Package Dependencies...**，輸入套件網址。

## 快速開始

### 1. 定義資料模型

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

> 如果專案的 **Default Actor Isolation** 設為 `MainActor`（Xcode 26 新專案的預設值），model 必須標示 `nonisolated`，否則 `Codable` 會被推斷為主執行緒隔離，無法滿足 `Sendable` 的要求。

### 2. 建立 store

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

### 3. 讀取與修改

```swift
// 讀取：直接來自記憶體
let data = await store.value

// 修改：在閉包裡直接操作 struct，結束後依策略存檔
await store.update { data in
    data.levels.append(Level(id: 1, title: "Level 1"))
    data.settings["theme"] = "dark"
}

// 取代整份資料
await store.set(AppData())
```

### 4. 存檔與重新載入

```swift
// 立即寫入磁碟
await store.save()

// 捨棄尚未寫入的修改，從磁碟重新載入
try await store.reload()

// 刪除檔案（記憶體中的資料不受影響）
try await store.deleteFile()
```

## 存檔策略

| 策略 | 說明 |
|---|---|
| `.immediate` | 每次修改後立即寫入（預設） |
| `.debounced(Duration)` | 指定時間內沒有新的修改，才寫入一次 |
| `.manual` | 不自動存檔，由呼叫端呼叫 `save()` |

使用 `.debounced` 或 `.manual` 時，請在 App 進入背景前手動存檔：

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

## 檔案格式

| 格式 | 說明 |
|---|---|
| `.binary` | 體積小、速度快（預設建議） |
| `.xml` | 人類可讀，適合除錯與手動編輯 |

`format` 只影響寫入。讀取時兩種格式都能解析，所以更改格式後，檔案要等到下一次存檔才會轉換。

檢查檔案的實際格式：

```bash
file data.plist          # Apple binary property list 或 XML 1.0 document text
plutil -p data.plist     # 以可讀方式印出內容
plutil -convert xml1 data.plist      # 轉成 XML
plutil -convert binary1 data.plist   # 轉成 binary
```

> Xcode 與 Quick Look 開啟 binary plist 時會自動轉成可讀格式，看起來像 XML。要看真實內容，請用文字編輯器或 `file` 指令。

## 錯誤處理

存檔錯誤統一從 `onError` 回報，型別為 `SaveStrategyError`，會標示發生錯誤時使用的策略：

```swift
await store.onError { error in
    switch error {
    case .immediate(let e): print("immediate:", e)
    case .debounced(let e): print("debounced:", e)
    case .manual(let e): print("manual:", e)
    }
    // 取得底層錯誤：error.underlying
}
```

- `update` 只有在傳入的閉包本身會拋錯時才需要 `try`（`rethrows`）
- `set`、`save()` 不會拋錯
- `init`、`reload()`、`deleteFile()` 仍會拋錯
- 回呼在 actor 的隔離環境中執行，如果要更新 UI，請切回主執行緒：`Task { @MainActor in ... }`

## 預設檔案位置

```swift
// 預設放在 Documents
let url = WWPlistStore<AppData>.defaultURL(fileName: "data.plist")

// 放在 Application Support
let url = WWPlistStore<AppData>.defaultURL(
    fileName: "data.plist",
    directory: .applicationSupportDirectory
)
```

上層目錄不存在時，`save()` 會自動建立。

## 使用限制與建議

- **整份讀寫**：每次存檔都會重寫整份檔案，資料量大或寫入頻繁時不適合
- **沒有查詢功能**：沒有索引、join 或條件查詢，需要時請在記憶體中過濾
- **字典的 key**：建議使用 `String`。`[Int: Value]` 會被編碼成交錯的陣列，在 plist 裡不易閱讀
- **沒有 null**：plist 不支援 null，值為 `nil` 的欄位會被省略
- **資料版本**：建議在 model 中加入 `version` 欄位，之後調整結構時才能判斷是否需要遷移

資料達到數千筆以上、需要搜尋排序，或需要部分更新時，建議改用 SQLite（如 GRDB）、SwiftData 或 Core Data。
