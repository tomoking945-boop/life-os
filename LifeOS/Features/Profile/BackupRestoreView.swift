import SwiftUI

// プロフィール → 設定 → バックアップと復元（2026-12-07 Build 28。docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md）
//
// - 「バックアップを保存」：個人情報が入ることを確かめてから、iOS の「ファイル」の画面で保存先を選ぶ
// - 「バックアップから復元」：「ファイル」からバックアップを選ぶ → 作成日時と種類ごとの件数を出す → 「追加して復元」で足りない分だけ足す
// - 入るもの・入らないものを画面に出す。Build 27 の CSV の書き出し（月次レポート）はそのまま
// - ログイン不要。自動のクラウド同期・外部への送信はしない。中身はログに出さない

struct BackupRestoreView: View {
    @State private var viewModel: BackupRestoreViewModel

    init(store: LifeStore) {
        _viewModel = State(initialValue: BackupRestoreViewModel(store: store))
    }

    var body: some View {
        SettingsScreen(title: "バックアップと復元") {
            Text("機種変更のときに、「自分だけ」の記録を新しい iPhone へ引き継ぐためのファイルです。保存も復元も手で行います（ログインは要りません。アプリが自動でどこかへ送ることはありません）。")
                .font(LifeTypography.callout)
                .foregroundStyle(LifeColors.text)
                .fixedSize(horizontal: false, vertical: true)

            LifeGroupedSection("バックアップに入るもの") {
                bulletList(BackupRestoreViewModel.includedTitles)
            }
            LifeGroupedSection("入らないもの") {
                bulletList(BackupRestoreViewModel.excludedTitles)
            }

            VStack(alignment: .leading, spacing: LifeSpacing.sm) {
                LifeButton("バックアップを保存", systemImage: "square.and.arrow.down", kind: .primary) {
                    viewModel.requestSave()
                }
                .disabled(viewModel.isExporting || viewModel.isRestoring)
                .accessibilityHint("個人情報が入ることを確かめてから、保存先を選びます")
                .accessibilityIdentifier("backup.save")
                LifeButton("バックアップから復元", systemImage: "arrow.counterclockwise", kind: .secondary) {
                    viewModel.requestRestore()
                }
                .disabled(viewModel.isExporting || viewModel.isRestoring)
                .accessibilityHint("「ファイル」からバックアップを選び、追加する件数を確かめてから復元します")
                .accessibilityIdentifier("backup.restore")
            }

            if let preview = viewModel.preview {
                previewSection(preview)
            }

            if let message = viewModel.message {
                Label(message, systemImage: "info.circle")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(message)
                    .accessibilityIdentifier("backup.message")
            }

            Text("家計簿の CSV（確認・保管用）は、これまでどおり月次レポートの「データを書き出す」から作れます。CSV からは復元できません。")
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        // 保存の前の確認：個人情報が入ること
        .alert("バックアップには個人情報が入ります", isPresented: $viewModel.isConfirmingSave) {
            Button("保存先を選ぶ") { viewModel.prepareExport() }
            Button("キャンセル", role: .cancel) { viewModel.cancelSaveConfirmation() }
        } message: {
            Text("予定・ToDo・買い物の名前、支出の店名・金額・商品名などが、暗号化されていない JSON のファイルに入ります。保存先は次の画面で選びます。人に渡したり、共有のフォルダに置いたりしないでください。")
        }
        // FileDocument と onCancellation を一緒に使う iOS 17 の形は contentTypes（配列）。
        // contentType（1つ）だと WritableDocument 向けの形に決まってしまい、コンパイルできない（2026-12-07 修正）
        .fileExporter(
            isPresented: $viewModel.isExporting,
            document: viewModel.exportDocument,
            contentTypes: [.json],
            defaultFilename: viewModel.exportFileName
        ) { result in
            switch result {
            case .success: viewModel.exportFinished(succeeded: true)
            case .failure: viewModel.exportFinished(succeeded: false)
            }
        } onCancellation: {
            viewModel.exportCancelled()
        }
        .fileImporter(isPresented: $viewModel.isImporting, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    viewModel.importFile(at: url)
                } else {
                    viewModel.importCancelled()
                }
            case .failure:
                viewModel.importFailed()
            }
        } onCancellation: {
            viewModel.importCancelled()
        }
    }

    private func bulletList(_ titles: [String]) -> some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            ForEach(titles, id: \.self) { title in
                HStack(alignment: .firstTextBaseline, spacing: LifeSpacing.xs) {
                    Text("・")
                        .accessibilityHidden(true)
                    Text(title)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.text)
            }
        }
        .padding(.horizontal, LifeSpacing.xs)
    }

    /// 復元の確認：作成日時・種類ごとの件数・追加しない理由。「追加して復元」を押したときだけ端末に保存する
    private func previewSection(_ preview: PersonalBackupPreview) -> some View {
        LifeGroupedSection("復元の確認") {
            VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                Text("バックアップの作成日時：\(viewModel.createdAtText(preview.plan.createdAt))")
                    .font(LifeTypography.callout)
                    .foregroundStyle(LifeColors.text)
                    .accessibilityIdentifier("backup.preview.createdAt")
                ForEach(PersonalBackupCategory.allCases) { category in
                    HStack(alignment: .firstTextBaseline) {
                        Text(category.title)
                            .font(LifeTypography.callout)
                        Spacer(minLength: LifeSpacing.xs)
                        Text(viewModel.countText(preview.plan.count(category)))
                            .font(LifeTypography.footnote)
                    }
                    .foregroundStyle(LifeColors.text)
                    .frame(minHeight: LifeSpacing.minTapTarget)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(category.title)、\(viewModel.countText(preview.plan.count(category)))")
                }
                if !preview.plan.skipReasons.isEmpty {
                    Text("追加しないもの")
                        .font(LifeTypography.footnote)
                        .foregroundStyle(LifeColors.secondaryText)
                    ForEach(PersonalBackupSkipReason.allCases.filter { (preview.plan.skipReasons[$0] ?? 0) > 0 }) { reason in
                        Text("・\(reason.message)：\(preview.plan.skipReasons[reason] ?? 0)件")
                            .font(LifeTypography.footnote)
                            .foregroundStyle(LifeColors.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("端末にすでにある記録は、そのまま残します（上書きしません）。追加するのは足りない分だけです。")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                LifeButton(preview.plan.addedTotal == 0 ? "追加する記録はありません" : "\(preview.plan.addedTotal)件を追加して復元",
                           systemImage: "checkmark", kind: .primary) {
                    viewModel.confirmRestore()
                }
                .disabled(preview.plan.addedTotal == 0 || viewModel.isRestoring)
                .accessibilityIdentifier("backup.preview.confirm")
                LifeButton("やめる", kind: .secondary) {
                    viewModel.cancelRestore()
                }
                .disabled(viewModel.isRestoring)
                .accessibilityIdentifier("backup.preview.cancel")
            }
            .padding(.horizontal, LifeSpacing.xs)
        }
    }
}
