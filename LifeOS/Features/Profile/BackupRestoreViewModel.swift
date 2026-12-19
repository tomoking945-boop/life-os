import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

// バックアップと復元の画面の状態（2026-12-07 Build 28。docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md）
//
// - 保存も復元も、利用者が手で行う（ログインは要らない。自動のクラウド同期・外部への送信はしない）
// - 保存の前に「個人情報が入る」ことを出し、保存先は iOS の「ファイル」の画面で利用者が選ぶ
// - 復元は、ファイルを選ぶ → すべてを確かめる → 作成日時と種類ごとの件数を出す → 「追加して復元」を押したときだけ端末に保存
// - 中身・名前・金額はログに出さない

/// 「ファイル」に保存するバックアップ（JSON のバイト列だけを持つ。アプリは一時ファイルを作らない）
struct PersonalBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// 選んだファイルの確認の結果（作成日時と件数。確定するまで端末には何も足さない）
struct PersonalBackupPreview: Equatable {
    let backup: PersonalBackup
    let plan: PersonalBackupPlan
}

@Observable
final class BackupRestoreViewModel {
    private let store: LifeStore
    private let now: () -> Date

    /// 保存の前の確認（個人情報が入ること）を出している
    var isConfirmingSave = false
    /// 「ファイル」の保存の画面を出している
    var isExporting = false
    /// 保存するバックアップ（保存の画面を閉じたら捨てる）
    private(set) var exportDocument: PersonalBackupDocument?
    /// 保存の画面のファイル名（拡張子は iOS が付ける）
    private(set) var exportFileName = ""
    /// 「ファイル」の選択の画面を出している
    var isImporting = false
    /// 復元の確認（作成日時・件数）。確定するまで端末には何も足さない
    private(set) var preview: PersonalBackupPreview?
    /// 復元の保存の途中（2回押しても、2回目は何もしない）
    private(set) var isRestoring = false
    /// 結果の一言（日本語）
    var message: String?
    /// ファイルの大きさの上限（保存・読み込みで同じ。テストでは小さくする）
    @ObservationIgnored var maxFileBytes = PersonalBackup.maxFileBytes
    /// 確かめ終わった、保存するバイト列（個人情報の確認のあいだだけ持つ）
    @ObservationIgnored private var checkedExportData: Data?
    @ObservationIgnored private var checkedExportDate: Date?

    init(store: LifeStore, now: @escaping () -> Date = { LifeCalendar.now }) {
        self.store = store
        self.now = now
    }

    // MARK: - 保存

    /// 「バックアップを保存」：先にバックアップを作り、復元で読み戻せること（大きさの上限・値の確かめ）を確かめる。
    /// 読み戻せなければ理由を出して止める（個人情報の確認も保存の画面も出さない）。読み戻せれば、個人情報が入ることを確かめる
    @discardableResult
    func requestSave() -> Bool {
        guard !isExporting, !isRestoring else { return false }
        message = nil
        checkedExportData = nil
        let date = now()
        switch PersonalBackupCoding.exportData(store.makePersonalBackup(now: date), limit: maxFileBytes) {
        case .failure(let error):
            message = error.exportMessage
            return false
        case .success(let data):
            checkedExportData = data
            checkedExportDate = date
            isConfirmingSave = true
            return true
        }
    }

    /// 個人情報の確認のあと：確かめ終わったバックアップで、保存先を選ぶ画面を出す
    @discardableResult
    func prepareExport() -> Bool {
        isConfirmingSave = false
        guard !isExporting, !isRestoring, let data = checkedExportData, let date = checkedExportDate else { return false }
        checkedExportData = nil
        checkedExportDate = nil
        exportDocument = PersonalBackupDocument(data: data)
        exportFileName = PersonalBackup.fileName(for: date).replacingOccurrences(of: ".json", with: "")
        isExporting = true
        return true
    }

    /// 個人情報の確認でやめた（確かめ終わったバイト列も捨てる）
    func cancelSaveConfirmation() {
        isConfirmingSave = false
        checkedExportData = nil
        checkedExportDate = nil
    }

    /// 保存の画面が閉じた（保存した・できなかった）
    func exportFinished(succeeded: Bool) {
        exportDocument = nil
        isExporting = false
        message = succeeded
            ? "バックアップを保存しました。保存した場所の管理は、ご自身で行ってください。"
            : "バックアップを保存できませんでした。保存先を選び直してください。端末のデータは変わっていません。"
    }

    /// 保存の画面でキャンセルした
    func exportCancelled() {
        exportDocument = nil
        isExporting = false
        message = "保存をやめました。"
    }

    // MARK: - 復元

    /// 「バックアップから復元」：「ファイル」の選択の画面を出す
    func requestRestore() {
        guard !isExporting, !isRestoring else { return }
        message = nil
        preview = nil
        isImporting = true
    }

    /// 選択の画面でキャンセルした（端末は変えない）
    func importCancelled() {
        isImporting = false
        message = "復元をやめました。端末のデータは変わっていません。"
    }

    /// 選択の画面でファイルを開けなかった（端末は変えない）
    func importFailed() {
        isImporting = false
        fail(.unreadable)
    }

    /// 選んだファイルを読む（大きさの上限を決めて読み、すべてを確かめてから確認を出す。端末は変えない）
    func importFile(at url: URL) {
        isImporting = false
        switch PersonalBackupReader.readData(from: url, limit: maxFileBytes) {
        case .failure(let error):
            fail(error)
        case .success(let data):
            importData(data)
        }
    }

    /// 読んだバイト列を確かめて、確認を出す（端末は変えない）
    func importData(_ data: Data) {
        switch PersonalBackupReader.parse(data, limit: maxFileBytes) {
        case .failure(let error):
            fail(error)
        case .success(let backup):
            preview = PersonalBackupPreview(backup: backup, plan: PersonalBackupPlanner.plan(backup, device: store.personalBackupDeviceState))
            message = nil
        }
    }

    /// 確認でやめた（端末は変えない）
    func cancelRestore() {
        guard !isRestoring else { return }
        preview = nil
        message = "復元をやめました。端末のデータは変わっていません。"
    }

    /// 「追加して復元」：端末の今の状態で競合をもう一度調べ、足りない分だけを足す。保存できなければ何も変えない
    @discardableResult
    func confirmRestore() -> Bool {
        guard let preview, !isRestoring else { return false }
        isRestoring = true
        defer { isRestoring = false }
        switch store.restorePersonalBackup(preview.backup) {
        case .failure(let error):
            message = error.message
            return false
        case .success(let plan):
            self.preview = nil
            message = plan.addedTotal == 0
                ? "追加する記録はありませんでした（すべて端末にあります）。"
                : "\(plan.addedTotal)件を追加しました。端末にすでにあった記録はそのまま残しています。"
            return true
        }
    }

    private func fail(_ error: PersonalBackupError) {
        preview = nil
        message = error.message
    }

    // MARK: - 表示

    /// 作成日時（「2026年12月7日 12:30」）
    func createdAtText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = LifeCalendar.calendar
        formatter.timeZone = LifeCalendar.calendar.timeZone
        formatter.dateFormat = "yyyy年M月d日 H:mm"
        return formatter.string(from: date)
    }

    /// 種類ごとの件数の文（「追加 3件・すでにある 2件」）
    func countText(_ count: PersonalBackupCount) -> String {
        var parts = ["追加 \(count.added)件", "すでにある \(count.existing)件"]
        if count.skipped > 0 { parts.append("追加しない \(count.skipped)件") }
        return parts.joined(separator: "・")
    }

    /// バックアップに入るもの（画面に出す）
    static let includedTitles = [
        "予定・ToDo・買い物・家事画面で設定した家事（「自分だけ」で、送信待ち・切り替えの途中ではないもの）",
        "自分だけの支出と商品明細",
        "自分だけの月の予算",
        "自分だけの定期支出の設定と、月ごとの実績（追加済み・今月は追加しない）"
    ]

    /// バックアップに入らないもの（画面に出す）
    static let excludedTitles = [
        "暮らしメモリー（メモ）・習慣・Inbox",
        "おまかせ家事・未設定の従来の家事・支払いの項目・リスト",
        "保証書と添付の写真",
        "プロフィール（名前・写真）・表示や通知の設定",
        "わが家で共有のデータとその写し・送信待ちや切り替えの途中の記録",
        "アカウントの識別子・メールアドレス・認証や通知のトークン"
    ]
}
