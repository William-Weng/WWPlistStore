//
//  ViewController.swift
//  Example
//
//  Created by William.Weng on 2026/12/16.
//

import UIKit
import WWPlistStore

// MARK: - ViewController
final class ViewController: UIViewController {

    @IBOutlet weak var textView: UITextView!
    
    private var store: WWPlistStore<AppData>?

    override func viewDidLoad() {
        super.viewDidLoad()
        
        // App 進入背景時強制存檔，避免 debounce 還沒寫入的修改遺失
        NotificationCenter.default.addObserver(self, selector: #selector(appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        
        // store 的建立與讀檔是 async，所以放進 Task
        Task { await setupStore() }
    }
    
    // 以下按鈕事件只負責轉成 async 呼叫，實際邏輯寫在下方的 Actions
    @IBAction func addLevelAction(_ sender: UIButton) { Task { await addLevel() }}
    @IBAction func removeLastLevelAction(_ sender: UIButton) { Task { await removeLastLevel() }}
    @IBAction func toggleThemeAction(_ sender: UIButton) { Task { await toggleTheme() }}
    @IBAction func saveNowAction(_ sender: UIButton) { Task { await saveNow() }}
    @IBAction func reloadFromDiskAction(_ sender: UIButton) { Task { await reloadFromDisk() }}
}

// MARK: - @objc
private extension ViewController {
    
    /// App 進入背景時立即存檔
    @objc func appDidEnterBackground() {
        Task { await store?.save() }
    }
}

// MARK: - Store
private extension ViewController {

    /// 建立 store，設定錯誤回呼，並顯示初始內容
    func setupStore() async {
        
        do {
            let url = WWPlistStore<AppData>.defaultURL(fileName: "demo.plist")
            let store = try WWPlistStore<AppData>(url: url, defaultValue: AppData(), format: .xml, strategy: .debounced(.seconds(5)))
            
            await store.onError { error in
                print("Save failed:", error)
            }

            self.store = store
            print("plist path:", url.path)
            await refresh()
        } catch {
            textView.text = "Init failed: \(error)"
        }
    }

    /// 讀取目前資料，整理成文字顯示在 textView
    func refresh() async {
        
        guard let store else { return }
        
        let data = await store.value
        var lines = ["file: \(store.url.lastPathComponent)", "version: \(data.version)", "levels (\(data.levels.count)):"]
        
        lines += data.levels.map { "  #\($0.id)  \($0.title)" }
        lines.append("settings: \(data.settings)")
        
        textView.text = lines.joined(separator: "\n")
    }
}

// MARK: - Actions
private extension ViewController {

    /// 新增一個關卡，編號為最後一個關卡的 id + 1
    func addLevel() async {
                
        await store?.update { data in
            let nextID = (data.levels.last?.id ?? 0) + 1
            data.levels.append(Level(id: nextID, title: "Level \(nextID)"))
        }
        
        await refresh()
    }

    /// 移除最後一個關卡（沒有關卡時不做事）
    func removeLastLevel() async {
        await store?.update { data in _ = data.levels.popLast() }
        await refresh()
    }

    /// 在 dark / light 之間切換 theme 設定
    func toggleTheme() async {
        await store?.update { data in data.settings["theme"] = (data.settings["theme"] == "dark") ? "light" : "dark" }
        await refresh()
    }

    /// 立即寫入磁碟，不等 debounce
    func saveNow() async {
        await store?.save()
    }
    
    /// 捨棄尚未寫入的修改，重新從磁碟載入
    func reloadFromDisk() async {
        try? await store?.reload()
        await refresh()
    }
}
