import SwiftUI

/// この端末のプロフィールで使う名前を変更する。
struct AccountSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var draftName = ""

    var body: some View {
        SettingsScreen(title: "端末プロフィール") {
            VStack(spacing: LifeSpacing.md) {
                LifeAvatar(name: appState.profile.name, image: appState.profileImage, size: .large)
                Text(appState.profile.name)
                    .font(LifeTypography.title)
                    .foregroundStyle(LifeColors.text)
            }
            .frame(maxWidth: .infinity)

            SettingsTextField(label: "名前", text: $draftName, onCommit: commit)

            SettingsNote(text: "ここで編集する名前は、この端末のプロフィールで使います。サインインや共有の設定は「共有用アカウント・わが家」から行えます。")
        }
        .onAppear { draftName = appState.profile.name }
        .onDisappear(perform: commit)
    }

    private func commit() {
        appState.updateName(draftName)
        draftName = appState.profile.name
    }
}

#Preview {
    NavigationStack {
        AccountSettingsView()
    }
    .environment(AppState())
}
