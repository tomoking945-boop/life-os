import SwiftUI

/// やること。Calm Future 第4段階：時間帯の背景・セリフ体の見出し・カードに入れず細い線で区切る一覧。
struct TasksView: View {
    @State private var viewModel: TasksViewModel
    @State private var shoppingViewModel: ShoppingViewModel
    @State private var celebrationCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    init(store: LifeStore, appState: AppState) {
        _viewModel = State(initialValue: TasksViewModel(store: store, appState: appState))
        _shoppingViewModel = State(initialValue: ShoppingViewModel(store: store, appState: appState))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LifeSpacing.sectionGap) {
                LifeScreenHeader(eyebrow: "TASKS", title: "やること")

                LifeSegmentControl(TaskSegment.allCases, selection: $viewModel.segment) { $0.title }

                // すべて / 自分 / 共有（2026-10-28。今日画面と同じ切り替え）
                if viewModel.showsScopeFilter {
                    LifeSegmentControl(ScopeFilter.allCases, selection: $viewModel.scope) { $0.title }
                }

                let progress = viewModel.todayProgress
                if viewModel.segment == .today && progress.total > 0 {
                    VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                        Text("今日の分")
                            .font(LifeTypography.callout)
                            .foregroundStyle(LifeColors.text)
                            .accessibilityAddTraits(.isHeader)
                        LifeTaskProgressSummary(
                            progress: progress,
                            label: "今日の分",
                            completedTitle: "今日のやること、完了。おつかれさまでした。",
                            celebrationCount: celebrationCount
                        )
                    }
                    .padding(LifeSpacing.md)
                    .lifeSurface(.sunken, cornerRadius: LifeRadius.band)
                }

                if viewModel.segment == .shopping {
                    // v2：買い物は専用の表示（売り場ごと・よく買うもの・再購入候補・お店モード）
                    ShoppingSection(viewModel: shoppingViewModel)
                } else {
                    if viewModel.segment == .chores {
                        ChoreBalanceCard(model: viewModel)
                        LifeButton("家事を追加", systemImage: "plus") { viewModel.editChore() }
                    }
                    HStack {
                        Spacer()
                        LifeSegmentControl(CompletionFilter.allCases, selection: $viewModel.completion) { $0.title }
                            .fixedSize()
                    }

                    if viewModel.tasks.isEmpty {
                        LifeEmptyState(systemImage: "checkmark.circle", title: viewModel.emptyTitle)
                            .frame(maxWidth: .infinity)
                            .lifeSurface(.sunken, cornerRadius: LifeRadius.band)
                    } else {
                        LifeRuledList(viewModel.tasks) { item in
                            if viewModel.segment == .chores {
                                ChoreRow(item: item, detail: viewModel.choreDetail(item),
                                         edit: { viewModel.editChore(item) },
                                         postpone: { viewModel.startPostponing(item) },
                                         toggle: { _ = viewModel.toggle(item) })
                            } else {
                                let avatar = viewModel.avatar(for: item)
                                LifeTaskRow(
                                    title: item.title,
                                    detail: viewModel.assigneeText(for: item),
                                    trailing: viewModel.trailingText(for: item),
                                    assigneeName: avatar?.name,
                                    assigneeImage: avatar?.image,
                                    isCompleted: item.isCompleted,
                                    tint: item.kind.tint,
                                    isShared: viewModel.isShared(item),
                                    onLater: { viewModel.startPostponing(item) }
                                ) {
                                    withLifeAnimation(reduceMotion: reduceMotion) {
                                        if viewModel.toggle(item) { celebrationCount += 1 }
                                    }
                                }
                                .padding(.vertical, LifeSpacing.xxs)
                                .contextMenu {
                                    if item.chorePlan != nil {
                                        Button { viewModel.editChore(item) } label: { Label("家事を編集", systemImage: "pencil") }
                                    } else if HouseholdItemPolicy.kinds.contains(item.kind) {
                                        Button {
                                            viewModel.startEditing(item)
                                        } label: {
                                            Label("編集", systemImage: "pencil")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, LifeSpacing.screenHorizontal)
            .padding(.vertical, LifeSpacing.screenVertical)
        }
        .lifeScreenBackground()
        .sensoryFeedback(.success, trigger: celebrationCount)
        .toolbar(.hidden, for: .navigationBar)
        .quickAddAccessory()
        // 共有の通知をタップして開いたとき（2026-10-28 Build 8）
        .onAppear {
            // 日付が変わっていても、今日画面と同じ「今日」で出す（2026-10-28 Build 10）
            viewModel.refreshNow()
            shoppingViewModel.refreshNow()
            viewModel.applyRequestedSegment()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            viewModel.refreshNow()
            shoppingViewModel.refreshNow()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            viewModel.refreshNow()
        }
        .onChange(of: viewModel.requestedSegment) { viewModel.applyRequestedSegment() }
        .sheet(item: $viewModel.choreDraft) { draft in
            ChoreEditor(draft: draft, store: viewModel.storeForEditing, sharedMode: viewModel.showsScopeFilter,
                        didSave: viewModel.didSaveChore)
                .lifeSheetPresentation()
        }
        .sheet(item: $viewModel.editingItem) { item in
            LifeItemEditSheet(item: item, store: viewModel.storeForEditing)
                .lifeSheetPresentation()
        }
        .postponeSheet(item: $viewModel.postponingItem) { item, option in
            withLifeAnimation(reduceMotion: reduceMotion) {
                viewModel.postpone(item, to: option)
            }
        }
    }
}

#Preview {
    let appState = AppState()
    let store = LifeStore()
    return NavigationStack {
        TasksView(store: store, appState: appState)
    }
    .environment(appState)
    .environment(store)
}
