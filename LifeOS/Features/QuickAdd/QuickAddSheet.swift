import AVFAudio
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// なんでも追加（Bottom Sheet）。
/// Calm Future 第2段階：入力フォームではなく「生活コンソール」として見せる。
/// 入力するとその場で「LifeOSの理解」が現れ、3つの操作（提案どおり追加・そのまま預ける・詳しく整える）から選ぶ。
struct QuickAddSheet: View {
    @State private var viewModel: QuickAddViewModel
    @State private var voice = QuickAddVoiceInput(capture: OnDeviceQuickAddSpeechCapture())
    @State private var document = QuickAddDocumentInput()
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isChoosingPDF = false
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isInputFocused: Bool

    private let chipColumns = [
        GridItem(.flexible(), spacing: LifeSpacing.xs),
        GridItem(.flexible(), spacing: LifeSpacing.xs)
    ]

    init(store: LifeStore) {
        _viewModel = State(initialValue: QuickAddViewModel(store: store))
    }

    private var isImportActive: Bool { voice.isActive || document.isActive }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: LifeSpacing.lg) {
                    header
                    inputField
                    voiceStatus
                    documentStatus

                    Group {
                        if let understanding = viewModel.understanding {
                            understandingPanel(understanding)
                                .transition(.opacity)
                        } else {
                            examples
                        }

                        // 保存先（2026-10-28）：わが家に参加していて、ToDo・買い物を共有できるときだけ。初期値は「自分だけ」
                        if appState.usageStyle.showsScopeFilter, viewModel.canChooseDestination {
                            SaveDestinationPicker(selection: $viewModel.destination)
                        }

                        actions
                        typeSection
                    }
                    .disabled(isImportActive)
                }
                .padding(.horizontal, LifeSpacing.screenHorizontal)
                .padding(.vertical, LifeSpacing.lg)
                .animation(LifeMotion.animation(LifeMotion.quick, reduceMotion: reduceMotion), value: viewModel.understanding)
                // 2026-10-17：入力欄やボタン以外の場所（余白）を触ったら、キーボードを閉じる。
                // 背景にだけ置くので、ボタン・入力欄・候補の操作は妨げない
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { isInputFocused = false }
                        .accessibilityHidden(true)
                }
            }
            // スクロールしたらキーボードを閉じる
            .scrollDismissesKeyboard(.immediately)
            .background(LifeAmbientBackground(timeOfDay: appState.ambientPreview ?? LifeTimeOfDay(date: LifeCalendar.now)))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                        .foregroundStyle(LifeColors.secondaryText)
                }
                // キーボードの上の「完了」でも閉じられる
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") { isInputFocused = false }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $viewModel.isShowingResults) {
                QuickAddConfirmView(viewModel: viewModel) {
                    dismiss()
                }
            }
            .navigationDestination(isPresented: $viewModel.isShowingInboxLines) {
                QuickAddInboxLinesView(lines: QuickAddInboxDraft.lines(from: viewModel.inputText), onSave: viewModel.saveInboxLines) {
                    dismiss()
                }
            }
            .alert("日付を確かめてください", isPresented: $viewModel.isShowingDateNotice) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("書かれた日付はカレンダーにありません。日付を直すか、「詳しく整える」で日付を選んでください。")
            }
            .alert("金額を入力してください", isPresented: $viewModel.isShowingAmountNotice) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("支出は「ランチ 1200」のように、品目と金額を入力してください。")
            }
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            selectedPhoto = nil
            guard !isImportActive else { return }
            isInputFocused = false
            voice.cancel()
            document.start(.photo) {
                try await QuickAddPhotoRecognizer.importText { try await item.loadTransferable(type: Data.self) }
            }
        }
        .fileImporter(isPresented: $isChoosingPDF, allowedContentTypes: [.pdf]) { result in
            guard !isImportActive else { return }
            isInputFocused = false
            voice.cancel()
            document.start(.pdf) { try await QuickAddPDFReader.read(result.get()) }
        }
        .onDisappear { cancelImports() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                cancelImports()
            } else if phase == .inactive {
                voice.interrupted()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
            if event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                voice.interrupted()
            }
        }
    }

    private func cancelImports() {
        selectedPhoto = nil
        voice.cancel()
        document.cancel()
    }

    // MARK: - 見出し・入力

    private var header: some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            Text("LIFE CONSOLE")
                .font(LifeTypography.label)
                .tracking(LifeTypography.labelTracking)
                .foregroundStyle(LifeColors.secondaryText)
                .accessibilityHidden(true)
            Text("なんでも追加")
                .font(LifeTypography.title)
                .foregroundStyle(LifeColors.text)
                .accessibilityAddTraits(.isHeader)
            Text("思いついたことを、そのまま。くらしOS が整えます。")
                .font(LifeTypography.callout)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var inputField: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("何でも入力してください", text: $viewModel.inputText, axis: .vertical)
                .font(LifeTypography.editorialCopy)
                .foregroundStyle(LifeColors.text)
                .lineLimit(2...5)
                .focused($isInputFocused)
                .accessibilityLabel("何でも入力してください")
            HStack(spacing: LifeSpacing.xs) {
                Spacer(minLength: 0)
                Button {
                    isInputFocused = false
                    document.cancel()
                    voice.start()
                } label: {
                    importIcon("mic")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("音声入力")
                PhotosPicker(selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current) {
                    importIcon("photo")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("写真から文字を読む")
                .accessibilityHint("スクリーンショットや写真を1枚選びます")
                Button {
                    isInputFocused = false
                    isChoosingPDF = true
                } label: {
                    importIcon("doc.text")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("PDFから文字を読む")
                .accessibilityHint("ファイルからPDFを1つ選びます")
            }
        }
        .disabled(isImportActive)
        .padding(.leading, LifeSpacing.md)
        .padding(.vertical, LifeSpacing.xs)
        .padding(.trailing, LifeSpacing.xxs)
        .lifeGlassSurface(cornerRadius: LifeRadius.field)
    }

    private func importIcon(_ image: String) -> some View {
        Image(systemName: image)
            .font(LifeTypography.body)
            .foregroundStyle(LifeColors.secondaryText)
            .frame(width: LifeSpacing.minTapTarget, height: LifeSpacing.minTapTarget)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var documentStatus: some View {
        @Bindable var document = document
        if document.isActive {
            VStack(alignment: .leading, spacing: LifeSpacing.sm) {
                if document.phase == .reading {
                    ProgressView("このiPhoneで文字を読み取っています")
                } else {
                    Text("読み取った文字")
                        .font(LifeTypography.bodyEmphasis)
                    ForEach(document.notes.isEmpty ? ["必要な部分だけ残して入力欄に入れられます。"] : document.notes, id: \.self) { note in
                        Text(note)
                            .font(LifeTypography.footnote)
                            .foregroundStyle(LifeColors.secondaryText)
                    }
                    TextEditor(text: $document.draft)
                        .font(LifeTypography.body)
                        .frame(minHeight: 132, idealHeight: 160, maxHeight: 210)
                        .accessibilityLabel("読み取った文字を編集")
                    LifeButton("入力欄に入れる", systemImage: "text.insert") {
                        if let text = document.takeDraft() {
                            viewModel.appendImportedText(text, destination: .initial)
                        }
                    }
                    .disabled(!document.canUseDraft)
                }
                LifeButton("キャンセル", systemImage: "xmark", kind: .secondary) { document.cancel() }
            }
            .padding(LifeSpacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lifeSurface(.suggestion)
        } else if let notice = document.notice {
            Text(notice)
                .font(LifeTypography.callout)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var voiceStatus: some View {
        if voice.isActive {
            VStack(alignment: .leading, spacing: LifeSpacing.sm) {
                switch voice.phase {
                case .idle:
                    EmptyView()
                case .preparing:
                    ProgressView("音声入力を準備中")
                case .listening:
                    Label("聞き取り中", systemImage: "waveform")
                case .finishing:
                    ProgressView("聞き取った言葉を確認中")
                case .review:
                    Text("聞き取った内容")
                        .font(LifeTypography.bodyEmphasis)
                }

                if !voice.transcript.isEmpty {
                    Text(voice.transcript)
                        .font(LifeTypography.body)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if voice.phase == .listening {
                    LifeButton("聞き取りを終える", systemImage: "stop.circle", kind: .secondary) {
                        voice.stop()
                    }
                } else if voice.phase == .review {
                    LifeButton("入力欄に入れる", systemImage: "text.insert") {
                        if let text = voice.takeTranscript() { viewModel.appendImportedText(text) }
                    }
                }
                LifeButton("キャンセル", systemImage: "xmark", kind: .secondary) { voice.cancel() }
            }
            .padding(LifeSpacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lifeSurface(.suggestion)
        } else if let notice = voice.notice {
            Text(notice)
                .font(LifeTypography.callout)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 入力が空のときの例（押すと入力欄に入る）
    private var examples: some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            Text("たとえば")
                .font(LifeTypography.caption)
                .foregroundStyle(LifeColors.secondaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: LifeSpacing.xs) {
                    ForEach(QuickAddViewModel.examples, id: \.self) { example in
                        LifeCapsuleButton(example) {
                            viewModel.fillExample(example)
                        }
                        .accessibilityHint("入力欄に入れます")
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    // MARK: - LifeOSの理解

    private func understandingPanel(_ understanding: LifeUnderstanding) -> some View {
        VStack(alignment: .leading, spacing: LifeSpacing.sm) {
            HStack(spacing: LifeSpacing.xs) {
                LifeCategoryDot(color: LifeColors.accent)
                Text("くらしOSの理解")
                    .font(LifeTypography.label)
                    .tracking(LifeTypography.labelTracking)
                    .foregroundStyle(LifeColors.secondaryText)
            }

            Text(understanding.headline)
                .font(LifeTypography.editorialHeadline)
                .foregroundStyle(LifeColors.text)

            VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
                ForEach(understanding.titles, id: \.self) { title in
                    Text(title)
                        .font(LifeTypography.body)
                        .foregroundStyle(LifeColors.text)
                }
            }

            HStack(spacing: LifeSpacing.xs) {
                Text(viewModel.understandingTiming ?? "")
                if appState.usageStyle.showsScopeFilter, viewModel.canChooseDestination {
                    Text("・")
                        .accessibilityHidden(true)
                    Text(viewModel.destination.title)
                }
            }
            .font(LifeTypography.callout)
            .foregroundStyle(LifeColors.primary)

            Text(understanding.reason)
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(LifeSpacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeSurface(.suggestion)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 3つの操作

    private var actions: some View {
        let inboxLines = QuickAddInboxDraft.lines(from: viewModel.inputText)
        return VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            LifeButton(viewModel.addAsSuggestedTitle, systemImage: "checkmark") {
                isInputFocused = false
                if viewModel.addAsSuggested(usageStyle: appState.usageStyle) {
                    dismiss()
                }
            }
            .disabled(!viewModel.canAddAsSuggested)

            LifeButton("そのまま預ける", systemImage: "tray.and.arrow.down", kind: .secondary) {
                isInputFocused = false
                if viewModel.saveToInbox() {
                    dismiss()
                }
            }
            .disabled(!viewModel.canQuickAdd)
            .accessibilityHint("分類や日時を決めずに Inbox へ入れます")

            if inboxLines.count > QuickAddInboxDraft.lineLimit {
                Text("行ごとに預ける場合は\(QuickAddInboxDraft.lineLimit)行までです。")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.secondaryText)
            } else if inboxLines.count > 1 {
                LifeButton("行ごとにInboxへ", systemImage: "list.bullet", kind: .secondary) {
                    isInputFocused = false
                    viewModel.isShowingInboxLines = true
                }
            }

            if viewModel.canRefine {
                LifeButton("詳しく整える", systemImage: "slider.horizontal.3", kind: .secondary) {
                    isInputFocused = false
                    viewModel.refine(usageStyle: appState.usageStyle)
                }
            }

            Text(viewModel.understanding == nil
                 ? "そのまま預けると Inbox に入り、あとでまとめて整理できます。入力が空のまま「詳しく整える」を押すと、整理の例を表示します。"
                 : "そのまま預けると、分類や日時は決めずに Inbox に入ります。")
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 種類を決めて追加（これまでの「すぐ追加」）

    private var typeSection: some View {
        VStack(alignment: .leading, spacing: LifeSpacing.sm) {
            LifeDivider()
            Text("種類を決めて追加")
                .font(LifeTypography.label)
                .tracking(LifeTypography.labelTracking)
                .foregroundStyle(LifeColors.secondaryText)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: chipColumns, spacing: LifeSpacing.xs) {
                ForEach(QuickAddType.allCases) { type in
                    LifeChip(title: type.label, systemImage: type.systemImage) {
                        isInputFocused = false
                        if viewModel.quickAdd(type) {
                            dismiss()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(!viewModel.canQuickAdd)
                    .opacity(viewModel.canQuickAdd ? 1 : 0.4)
                    .accessibilityHint("入力した内容を\(type.label)として今日に追加します")
                }
            }
            Text("整理せずに、選んだ種類でそのまま今日に追加します。支出は「ランチ 1200」のように金額も入力してください。")
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    Text("")
        .sheet(isPresented: .constant(true)) {
            QuickAddSheet(store: LifeStore())
                .presentationDetents([.medium, .large])
        }
        .environment(AppState())
}
