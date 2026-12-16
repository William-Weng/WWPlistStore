//
//  Constant.swift
//  WWPlistStore
//
//  Created by William.Weng on 2026/12/16.
//

import Foundation

// MARK: - 設定型別
public extension WWPlistStore {
    
    /// 控制記憶體中的資料何時寫回磁碟
    enum SaveStrategy: Sendable {
        case immediate              // 每次修改（`update` / `set`）後立即寫入磁碟 (最安全的選項，但每次修改都會重寫整份檔案)
        case debounced(Duration)    // 將短時間內的多次修改合併成一次寫入 (在指定時間內沒有新的修改後，才會執行存檔)
        case manual                 // 不自動存檔 (由呼叫端自行呼叫 `save()`)
    }

    /// 屬性列表在磁碟上的序列化格式
    enum Format: Sendable {
        case binary                 // 體積小、速度快的二進位格式，預設建議使用
        case xml                    // 人類可讀的 XML 格式，適合除錯或手動編輯檔案
    }
    
    enum SaveStrategyError: Error {
        case immediate(Error)
        case debounced(Error)
        case manual(Error)
    }
}

// MARK: - 格式轉換
public extension WWPlistStore.Format {

    /// 對應的 Foundation 格式，用來設定`PropertyListEncoder.outputFormat`
    var plistFormat: PropertyListSerialization.PropertyListFormat {
        switch self {
        case .binary: return .binary
        case .xml: return .xml
        }
    }
}

public extension WWPlistStore.SaveStrategyError {
    
    /// 底層真正的錯誤。
    var underlying: Error {
        switch self {
        case .immediate(let error), .debounced(let error), .manual(let error): return error
        }
    }
}
