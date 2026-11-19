import SwiftUI
import UIKit

// 家計簿の CSV の書き出しの画面（2026-11-19 Build 27。docs/BUILD_27_EXPENSE_CSV_EXPORT.md）
//
// - 月次レポートの画面の下に「データを書き出す」。押すと「支出のCSV」「商品明細のCSV」「キャンセル」
// - 範囲は月次レポートで選んでいる条件（表示している月・すべて／自分／共有・カテゴリーの絞り込み）
// - CSV は端末の中で作り、iOS の共有の画面（ファイルに保存・AirDrop・メールなど）で、利用者が選んだ送り先にだけ渡す
// - 共有の画面が閉じたら（保存した・送った・キャンセルした）一時ファイルを消す
// - 書き出しの途中は、もう一度押しても2つ目を始めない。中身・店名・商品名・金額はログに出さない

/// 「データを書き出す」（月次レポートの画面の下）
struct ExpenseExportSection: View {
    @Bindable var viewModel: MoneyViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            LifeSectionTitle("データを書き出す")
            Text(viewModel.exportDescription)
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("money.export.description")
            LifeButton("データを書き出す", systemImage: "square.and.arrow.up", kind: .secondary) {
                viewModel.showExportOptions()
            }
            .disabled(viewModel.isExporting)
            .accessibilityLabel("データを書き出す")
            .accessibilityHint("\(viewModel.exportScope.title)の支出または商品明細を、CSVのファイルにします。送り先は次の画面で選びます")
            .accessibilityIdentifier("money.export.open")
            if let message = viewModel.exportMessage {
                Label(message, systemImage: "info.circle")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(message)
                    .accessibilityIdentifier("money.export.message")
            }
            Text("CSVは確認・保管用です。アプリへの読み込み（復元）はできません。")
                .font(LifeTypography.caption)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog("データを書き出す", isPresented: $viewModel.isShowingExportOptions, titleVisibility: .visible) {
            ForEach(ExpenseCSVKind.allCases) { kind in
                Button(kind.title) { viewModel.export(kind) }
                    .accessibilityIdentifier("money.export.\(kind.rawValue)")
            }
            Button("キャンセル", role: .cancel) {}
                .accessibilityIdentifier("money.export.cancel")
        } message: {
            Text(viewModel.exportDescription)
        }
        // 共有の画面（ファイルに保存・AirDrop・メールなど）。閉じたら一時ファイルを消す
        .sheet(item: $viewModel.exportedFile, onDismiss: { viewModel.finishExport() }) { file in
            ExpenseCSVShareSheet(url: file.url) {
                viewModel.finishExport()
            }
            .ignoresSafeArea()
        }
    }
}

/// iOS の共有の画面（利用者が送り先を選ぶ。アプリからは送らない）
struct ExpenseCSVShareSheet: UIViewControllerRepresentable {
    let url: URL
    /// 共有が終わった・やめた
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in
            onFinish()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
