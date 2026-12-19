import Foundation

#if canImport(FirebaseFirestore) && canImport(FirebaseAuth)
import FirebaseAuth
import FirebaseFirestore

/// わが家の共有項目を Firestore で読み書きする実装（2026-10-28。docs/SHARED_TODO_SHOPPING_FOUNDATION.md）
///
/// - アプリの中で Firestore を使うのは、このファイルだけ。読み書きするのは groups/{groupID}/items だけ
/// - 書く項目は SharedItemPayload が決めたものだけ。作成者・更新者には、サインインしている本人の UID を入れる（画面・ログには出さない）
/// - 作成日時・更新日時はサーバーの時刻（端末の時刻で競合を決めない）
/// - オフラインのあいだの変更は、Firestore が端末にためておき、つながったら送る（標準の設定のまま）
/// - エラーの中身は画面・ログに出さず、決まった種類（SharedItemsFailure）に分けるだけ
final class FirestoreSharedItemsBackend: SharedItemsBackend {
    private var db: Firestore { Firestore.firestore() }

    private func items(_ groupID: String) -> CollectionReference {
        db.collection("groups").document(groupID).collection("items")
    }

    // 2人がそろった日時だけを渡す。メンバー交代前の記録は分担に含めない。
    func listenForChoreMembership(groupID: String, onChange: @escaping (Date?) -> Void) -> RepositoryObservation {
        let holder = ListenerHolder()
        FirestoreAccessGate.shared.whenOpen { [weak self] in
            guard let self else { return }
            holder.attach {
                self.db.collection("groups").document(groupID).collection("members").addSnapshotListener { snapshot, _ in
                    let dates = snapshot?.documents.compactMap { ($0.data()["joinedAt"] as? Timestamp)?.dateValue() } ?? []
                    onChange(dates.count == 2 ? dates.max() : nil)
                }
            }
        }
        return RepositoryObservation { holder.cancel() }
    }

    func listen(groupID: String, onChange: @escaping ([SharedItemSnapshot]) -> Void, onError: @escaping (SharedItemsFailure) -> Void) -> RepositoryObservation {
        // 端末の中の Firestore の片付け（FirestoreLocalCacheRepair）が終わってから見張りを始める（2026-10-31）
        let holder = ListenerHolder()
        FirestoreAccessGate.shared.whenOpen { [weak self] in
            guard let self else { return }
            holder.attach { self.startListening(groupID: groupID, onChange: onChange, onError: onError) }
        }
        return RepositoryObservation { holder.cancel() }
    }

    private func startListening(groupID: String, onChange: @escaping ([SharedItemSnapshot]) -> Void, onError: @escaping (SharedItemsFailure) -> Void) -> ListenerRegistration {
        // includeMetadataChanges：送信待ち → サーバーで確かめられた、の変化も受け取る（共有への変換の片付けに使う）
        items(groupID).addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
            if let error {
                onError(Self.failure(from: error))
                return
            }
            guard let snapshot else { return }
            // 登録した人（Build 19）：createdBy とサインインしている本人の UID を比べて「自分／パートナー／不明」にするだけ。
            // UID は画面・ログ・端末の保存へ渡さない
            let currentUID = Auth.auth().currentUser?.uid
            let result = snapshot.documents.compactMap { document -> SharedItemSnapshot? in
                let data = document.data(with: .estimate)
                guard let item = SharedItemPayload.item(documentID: document.documentID, data: Self.plain(data)) else {
                    return nil
                }
                return SharedItemSnapshot(
                    item: item,
                    isConfirmed: !document.metadata.hasPendingWrites,
                    registrant: ItemRegistrant.from(createdBy: data["createdBy"], currentUID: currentUID)
                )
            }
            onChange(result)
        }
    }

    func create(groupID: String, id: UUID, fields: [String: SharedItemValue], completion: @escaping (SharedItemsFailure?) -> Void) {
        guard let data = firestoreData(fields) else {
            completion(.notSignedIn)
            return
        }
        FirestoreAccessGate.shared.whenOpen { [weak self] in
            guard let self else { return }
            self.items(groupID).document(id.uuidString).setData(data) { error in
                completion(error.map(Self.failure(from:)))
            }
        }
    }

    func update(groupID: String, id: UUID, fields: [String: SharedItemValue], completion: @escaping (SharedItemsFailure?) -> Void) {
        guard let data = firestoreData(fields) else {
            completion(.notSignedIn)
            return
        }
        FirestoreAccessGate.shared.whenOpen { [weak self] in
            guard let self else { return }
            self.items(groupID).document(id.uuidString).updateData(data) { error in
                completion(error.map(Self.failure(from:)))
            }
        }
    }

    func delete(groupID: String, id: UUID, completion: @escaping (SharedItemsFailure?) -> Void) {
        FirestoreAccessGate.shared.whenOpen { [weak self] in
            guard let self else { return }
            self.items(groupID).document(id.uuidString).delete { error in
                completion(error.map(Self.failure(from:)))
            }
        }
    }

    /// 決まった値を Firestore の値にする。サインインしていなければ nil（送らない）
    private func firestoreData(_ fields: [String: SharedItemValue]) -> [String: Any]? {
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        var data: [String: Any] = [:]
        for (key, value) in fields {
            switch value {
            case .string(let text): data[key] = text
            case .bool(let flag): data[key] = flag
            case .int(let number): data[key] = number
            case .date(let date): data[key] = Timestamp(date: date)
            case .null:
                if key.hasPrefix("choreLog.") { data[key] = FieldValue.delete() }
                else { data[key] = NSNull() }
            case .serverTimestamp: data[key] = FieldValue.serverTimestamp()
            case .currentUser: data[key] = uid
            }
        }
        return data
    }

    /// 受け取った値の日時（Timestamp）を Date にする
    private static func plain(_ data: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, value) in data {
            if let timestamp = value as? Timestamp {
                result[key] = timestamp.dateValue()
            } else if let nested = value as? [String: Any] {
                result[key] = plain(nested)
            } else {
                result[key] = value
            }
        }
        return result
    }

    /// Firestore のエラーを、画面で説明できる種類に分ける（エラーの中身は出さない）。
    /// コードは gRPC と同じ番号（7：権限が無い、16：サインインしていない、14・4：通信できない）
    private static func failure(from error: Error) -> SharedItemsFailure {
        let nsError = error as NSError
        guard nsError.domain == FirestoreErrorDomain else { return .other }
        switch nsError.code {
        case 7: return .permissionDenied
        case 16: return .notSignedIn
        case 14, 4: return .unavailable
        default: return .other
        }
    }

    // MARK: - 共有の状態の確認（読み取りだけ。2026-10-28 Build 9）

    /// サインイン・サインインの更新・わが家の文書・自分のメンバー文書・共有項目の読み取りを、サーバーに直接たずねる。
    /// 書き込みはしない。結果は決まった番号だけ（エラーの文・UID・トークンは出さない・保存しない）
    func diagnose(groupID: String) async -> SharedSyncCheck {
        await FirestoreAccessGate.shared.waitUntilOpen()
        var check = SharedSyncCheck.notAvailable
        guard let user = Auth.auth().currentUser else { return check }
        check.isSignedIn = true
        do {
            _ = try await user.getIDTokenResult(forcingRefresh: true)
            check.tokenRefresh = .ok
        } catch {
            check.tokenRefresh = .failed(code: (error as NSError).code)
        }
        let groupRef = db.collection("groups").document(groupID)
        do {
            let group = try await groupRef.getDocument(source: .server)
            check.groupRead = group.exists ? .ok : .missing
            let kinds = group.get("sharedKinds") as? [String] ?? []
            check.serverKinds = kinds.filter { name in HouseholdItemPolicy.kinds.contains { $0.rawValue == name } }
        } catch {
            check.groupRead = .failed(code: (error as NSError).code)
        }
        do {
            let member = try await groupRef.collection("members").document(user.uid).getDocument(source: .server)
            check.memberDocument = member.exists ? .ok : .missing
        } catch {
            check.memberDocument = .failed(code: (error as NSError).code)
        }
        do {
            _ = try await items(groupID).limit(to: 1).getDocuments(source: .server)
            check.itemsRead = .ok
        } catch {
            check.itemsRead = .failed(code: (error as NSError).code)
        }
        return check
    }
}

/// 見張りの登録を持つ（片付けを待つあいだに解除されたら、始めない）
private final class ListenerHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var registration: ListenerRegistration?
    private var isCancelled = false

    func attach(_ start: () -> ListenerRegistration) {
        lock.lock()
        defer { lock.unlock() }
        guard !isCancelled, registration == nil else { return }
        registration = start()
    }

    func cancel() {
        lock.lock()
        let current = registration
        registration = nil
        isCancelled = true
        lock.unlock()
        current?.remove()
    }
}
#endif
