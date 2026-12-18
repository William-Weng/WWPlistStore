//
//  WWPlistStore.swift
//  WWPlistStore
//
//  Created by William.Weng on 2026/12/16.
//

import Foundation

/// 以 plist 為後端的輕量儲存元件，適用於任何 `Codable & Sendable` 的資料
///
/// 整份資料常駐記憶體，所有修改都在 `value` 上進行，存檔時整份以原子寫入的方式寫回磁碟；使用 `actor` 確保多執行緒下的讀寫安全
public actor WWPlistStore<Value: Codable & Sendable> {
    
    public nonisolated let url: URL                                     // 檔案位置；標記為 `nonisolated`，不用 `await` 就能讀取
    public private(set) var value: Value                                // 目前記憶體中的資料。外部只能讀取，修改必須透過 `update` 或 `set`，這樣每次修改都會觸發存檔邏輯
    
    private let format: Format                                          // 檔案格式（binary / xml）
    private let strategy: SaveStrategy                                  // 存檔策略（立即 / 延遲合併 / 手動）
    
    private var pendingSave: Task<Void, Never>?                         // 等待中的延遲存檔任務，新的修改進來時會取消並重新計時
    private var errorHandler: (@Sendable (SaveStrategyError) -> Void)?  // 所有存檔失敗都會從這裡回報，錯誤型別為 `SaveStrategyError`
    
    /// 建立儲存元件 (有檔案就載入；沒有就使用預設值)
    /// - Parameters:
    ///   - url: 檔案位置
    ///   - defaultValue: 檔案不存在時使用的預設值
    ///   - format: 檔案格式，預設為 `.binary`
    ///   - strategy: 存檔策略，預設為 `.immediate`
    /// - Throws: 檔案存在但讀取或解碼失敗時拋出錯誤
    public init(url: URL, defaultValue: Value, format: Format = .binary, strategy: SaveStrategy = .immediate) throws {
        
        self.url = url
        self.format = format
        self.strategy = strategy
        
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            self.value = try PropertyListDecoder().decode(Value.self, from: data)
        } else {
            self.value = defaultValue
        }
    }
}

// MARK: - 便利方法
public extension WWPlistStore {
    
    /// 組出預設檔案位置：`<directory>/<fileName>`。
    /// - Parameters:
    ///   - fileName: 檔名，例如 `"save.plist"`。
    ///   - directory: 存放目錄，預設為 Documents；想放在使用者看不到的位置，可改用 `.applicationSupportDirectory`
    static func defaultURL(fileName: String, directory: URL = .documentsDirectory) -> URL {
        directory.appending(path: fileName)
    }
}

// MARK: - 修改與存取
public extension WWPlistStore {
    
    /// 就地修改資料，並依存檔策略觸發存檔
    ///
    /// 巢狀資料可以直接修改，例如 `$0[0].levels.append(...)`
    /// - Parameter body: 接收 `inout Value` 的修改閉包
    /// - Returns: 閉包的回傳值
    /// - Throws: 閉包拋出的錯誤，或存檔失敗的錯誤
    @discardableResult
    func update<R>(_ body: (inout Value) throws -> R) rethrows -> R {
        
        let result = try body(&value)
        scheduleSave()
        
        return result
    }
    
    /// 以新值取代整份資料，並依存檔策略觸發存檔
    func set(_ newValue: Value) {
        value = newValue
        scheduleSave()
    }

    /// 捨棄記憶體中的修改，重新從磁碟載入 (會先取消等待中的延遲存檔。檔案不存在時，記憶體中的值維持不變)
    func reload() throws {

        pendingSave?.cancel()
        pendingSave = nil

        guard FileManager.default.fileExists(atPath: url.path) else { return }
        
        let data = try Data(contentsOf: url)
        value = try PropertyListDecoder().decode(Value.self, from: data)
    }
    
    /// 立即將資料寫回磁碟，同時取消等待中的延遲存檔 (會自動建立不存在的上層目錄，並使用 `.atomic` 寫入，避免寫到一半造成檔案損毀)
    func save() {
        
        pendingSave?.cancel()
        pendingSave = nil

        do {
            try writeToDisk()
        } catch {
            report(error)
        }
    }

    /// 刪除磁碟上的檔案，記憶體中的資料不受影響
    func deleteFile() throws {

        pendingSave?.cancel()
        pendingSave = nil

        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
    
    /// 設定或更新存檔錯誤的回呼
    func onError(_ handler: (@Sendable (SaveStrategyError) -> Void)?) {
        errorHandler = handler
    }
}

// MARK: - 內部實作
private extension WWPlistStore {

    /// 依存檔策略決定何時寫入；在 `update` / `set` 修改資料後呼叫
    func scheduleSave() {
        switch strategy {
        case .immediate: save()
        case .debounced(let delay): debounceSave(delay: delay)
        case .manual: break
        }
    }

    /// 延遲合併存檔 (每次呼叫都會取消上一次的計時並重新等待，只有在 `delay` 期間內沒有新的修改，才會真正寫入)
    func debounceSave(delay: Duration) {

        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.save()
        }
    }

    /// 實際編碼並原子寫入，錯誤直接拋出，由呼叫端統一處理
    func writeToDisk() throws {

        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = PropertyListEncoder()
        encoder.outputFormat = format.plistFormat

        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    /// 依目前策略包裝錯誤後回報給 `onError`；讓呼叫端能分辨錯誤是在哪種存檔策略下發生的
    func report(_ error: Error) {

        let wrapped: SaveStrategyError

        switch strategy {
        case .immediate: wrapped = .immediate(error)
        case .debounced: wrapped = .debounced(error)
        case .manual: wrapped = .manual(error)
        }

        errorHandler?(wrapped)
    }
}
