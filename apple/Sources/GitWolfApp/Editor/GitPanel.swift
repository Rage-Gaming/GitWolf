import GitWolfCore
import SwiftUI

@MainActor @Observable
final class GitPanelModel {
    let root: URL
    var status = WorkingStatus.empty
    var remotes: [String] = []
    var branches: [Branch] = []
    var account: ProviderAccount?
    var remoteHost: String?
    var provider: ProviderKind?
    var message = ""
    var busy: String?
    var errorMessage: String?
    var isRepository = true
    var didChange: (() -> Void)?

    init(root: URL) { self.root = root }

    private var repo: GitRepository { AppSettings.shared.configure(GitRepository(root: root)) }

    var changes: [FileChange] { status.conflicted + status.unstaged + status.untracked }
    var badge: Int { status.changeCount }
    var canCommit: Bool { !status.staged.isEmpty && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && busy == nil }

    func refresh() async {
        let repo = repo
        guard let snapshot = try? await repo.status() else { isRepository = false; return }
        isRepository = true
        status = snapshot
        remotes = (try? await repo.remotes()) ?? []
        branches = (try? await repo.branches().local) ?? []
        if let host = await repo.remoteLocation()?.host {
            remoteHost = host
            account = AccountStorage.account(forHost: host)
            provider = account?.kind ?? ProviderKind.guess(host: host)
        } else {
            remoteHost = nil
            account = nil
            provider = nil
        }
    }

    func refreshAccount() {
        guard let host = remoteHost else { return }
        account = AccountStorage.account(forHost: host)
        provider = account?.kind ?? ProviderKind.guess(host: host)
    }

    func run(_ label: String, refreshEditor: Bool = true, _ operation: @escaping @Sendable (GitRepository) async throws -> Void) async {
        guard busy == nil else { return }
        busy = label
        defer { busy = nil }
        do { try await operation(repo) } catch { errorMessage = error.localizedDescription }
        await refresh()
        if refreshEditor { didChange?() }
    }

    func stage(_ paths: [String]) async { await run("Staging…") { try await $0.stage(paths) } }
    func unstage(_ paths: [String]) async { await run("Unstaging…") { try await $0.unstage(paths) } }
    func stageAll() async { await run("Staging…") { try await $0.stageAll() } }
    func unstageAll() async { await run("Unstaging…") { try await $0.unstageAll() } }

    func discard(_ change: FileChange) async {
        let tracked = change.kind == .untracked ? [] : [change.path]
        let untracked = change.kind == .untracked ? [change.path] : []
        await run("Discarding…") { try await $0.discard(tracked: tracked, untracked: untracked) }
    }

    func commit(thenPush: Bool) async {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        await run("Committing…") { try await $0.commit(message: text, amend: false) }
        guard errorMessage == nil else { return }
        message = ""
        if thenPush { await push() }
    }

    func push() async {
        let remotes = remotes
        await run("Pushing…") { repo in
            let current = try await repo.status()
            try await repo.push(status: current, remotes: remotes)
        }
    }

    func pull() async {
        let rebase = AppSettings.shared.pullRebase
        await run("Pulling…") { try await $0.pull(rebase: rebase) }
    }

    func fetch() async { await run("Fetching…", refreshEditor: false) { try await $0.fetch() } }

    func switchTo(_ branch: Branch) async {
        guard !branch.isCurrent else { return }
        await run("Switching…") { try await $0.checkout(branch) }
    }
}

struct GitPanelView: View {
    let panel: GitPanelModel
    let openFile: (String) -> Void
    @State private var settings = EditorSettings.shared

    var body: some View {
        VStack(spacing: 0) {
            if !panel.isRepository {
                Text("This folder isn’t a Git repository.").foregroundStyle(.secondary).padding(20)
                Spacer()
            } else {
                header
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        commitBox
                        if !panel.status.staged.isEmpty {
                            section("STAGED", count: panel.status.staged.count, actionIcon: "minus", help: "Unstage all") { await panel.unstageAll() }
                            ForEach(panel.status.staged) { row($0, staged: true) }
                        }
                        section("CHANGES", count: panel.changes.count, actionIcon: "plus", help: "Stage all") { await panel.stageAll() }
                        if panel.changes.isEmpty {
                            Text(panel.status.staged.isEmpty ? "No changes" : "Everything is staged")
                                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 6)
                        }
                        ForEach(panel.changes) { row($0, staged: false) }
                    }
                    .padding(.bottom, 8)
                }
            }
        }
        .task { await panel.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in panel.refreshAccount() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in panel.refreshAccount() }
        .alert("Git", isPresented: Binding(get: { panel.errorMessage != nil }, set: { if !$0 { panel.errorMessage = nil } })) {
            Button("OK") { panel.errorMessage = nil }
        } message: { Text(panel.errorMessage ?? "") }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Menu {
                    ForEach(panel.branches) { branch in
                        Button { Task { await panel.switchTo(branch) } } label: {
                            if branch.isCurrent { Label(branch.name, systemImage: "checkmark") } else { Text(branch.name) }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.branch").font(.system(size: 11, weight: .semibold))
                        Text(panel.status.branchDisplay).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 12).frame(height: 28)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
                Spacer(minLength: 0)
                syncButton("arrow.down", panel.status.behind, "Pull") { await panel.pull() }
                syncButton("arrow.up", panel.status.ahead, "Push") { await panel.push() }
                iconButton("arrow.clockwise", "Fetch") { await panel.fetch() }
            }
            accountRow
        }
        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6)
    }

    @ViewBuilder private var accountRow: some View {
        if let host = panel.remoteHost {
            let name = panel.provider?.title ?? host
            HStack(spacing: 6) {
                if let kind = panel.provider, let logo = ProviderLogo.image(kind, hex: panel.account == nil ? "#E08A2E" : "#6C6EF2") {
                    Image(nsImage: logo).resizable().scaledToFit().frame(width: 13, height: 13)
                } else {
                    Image(systemName: "externaldrive.connected.to.line.below").foregroundStyle(panel.account == nil ? .orange : Theme.brand)
                }
                if let account = panel.account {
                    Text(name).fontWeight(.medium)
                    Text(account.username).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text("No \(name) account").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.system(size: 11.5)).padding(.horizontal, 6)
            .help(panel.account == nil ? "Add a \(name) account in GitWolf Settings → Accounts to push and pull from \(host)" : host)
        }
    }

    private func iconButton(_ icon: String, _ help: String, _ action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).frame(width: 28, height: 28)
                .background(Color.primary.opacity(0.06), in: Circle())
        }
        .buttonStyle(.plain).help(help).disabled(panel.busy != nil)
    }

    private func syncButton(_ icon: String, _ count: Int, _ help: String, _ action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                if count > 0 { Text("\(count)").font(.system(size: 11, weight: .semibold)).monospacedDigit() }
            }
            .foregroundStyle(count > 0 ? Theme.brand : .primary)
            .padding(.horizontal, count > 0 ? 9 : 0).frame(minWidth: 28, minHeight: 28)
            .background(count > 0 ? Theme.brand.opacity(0.16) : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain).help(help).disabled(panel.busy != nil)
    }

    private var commitBox: some View {
        VStack(spacing: 8) {
            TextField("Message", text: Binding(get: { panel.message }, set: { panel.message = $0 }), axis: .vertical)
                .textFieldStyle(.plain).lineLimit(2...6)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            HStack(spacing: 6) {
                Button { Task { await panel.commit(thenPush: false) } } label: {
                    Text(panel.busy ?? "Commit").font(.system(size: 12.5, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 30)
                        .foregroundStyle(panel.canCommit ? Color.white : .secondary)
                        .background(panel.canCommit ? Theme.brand : Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain).disabled(!panel.canCommit).keyboardShortcut(.return, modifiers: .command)
                Menu {
                    Button("Commit & Push") { Task { await panel.commit(thenPush: true) } }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).frame(width: 30, height: 30)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize().disabled(!panel.canCommit)
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 6)
    }

    private func section(_ title: String, count: Int, actionIcon: String, help: String, _ action: @escaping () async -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.secondary)
            Text("\(count)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 1).background(Color.primary.opacity(0.08), in: Capsule())
            Spacer()
            if count > 0 {
                Button { Task { await action() } } label: { Image(systemName: actionIcon).font(.system(size: 10, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(help)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
    }

    private func row(_ change: FileChange, staged: Bool) -> some View {
        ChangeRow(change: change, staged: staged, pack: settings.iconPack,
                  toggle: { Task { staged ? await panel.unstage([change.path]) : await panel.stage([change.path]) } },
                  discard: staged ? nil : { Task { await panel.discard(change) } },
                  open: { if change.kind != .deleted { openFile(change.path) } })
    }
}

private struct ChangeRow: View {
    let change: FileChange
    let staged: Bool
    let pack: IconPack
    let toggle: () -> Void
    let discard: (() -> Void)?
    let open: () -> Void
    @State private var hovering = false

    private var tint: Color {
        switch change.kind {
        case .modified, .typeChanged: .orange
        case .added, .untracked: .green
        case .deleted: .red
        case .renamed, .copied: .blue
        case .unmerged: .pink
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            PackIcon(pack: pack, path: change.path, isFolder: false)
            Text(change.fileName).lineLimit(1).strikethrough(change.kind == .deleted).layoutPriority(2)
            if !change.directory.isEmpty {
                Text(change.directory).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head).layoutPriority(0)
            }
            Spacer(minLength: 4)
            if hovering {
                if let discard {
                    Button(action: discard) { Image(systemName: "arrow.uturn.backward").font(.system(size: 10.5, weight: .semibold)) }
                        .buttonStyle(.plain).help("Discard changes")
                }
                Button(action: toggle) { Image(systemName: staged ? "minus" : "plus").font(.system(size: 11, weight: .bold)) }
                    .buttonStyle(.plain).help(staged ? "Unstage" : "Stage")
            }
            Text(String(change.kind == .untracked ? "U" : change.kind.rawValue))
                .font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(tint)
        }
        .padding(.horizontal, 10).frame(height: 28)
        .background(hovering ? Color.primary.opacity(0.055) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
    }
}
