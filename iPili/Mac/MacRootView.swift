#if os(macOS)
import AppKit
import SwiftUI

struct MacRootView: View {
    private enum Destination: String, CaseIterable, Identifiable {
        case search, today

        var id: Self { self }
        var title: String { self == .search ? "搜索" : "Today" }
        var symbol: String { self == .search ? "magnifyingglass" : "text.rectangle.page" }
    }

    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(SearchHistoryStore.self) private var history
    @State private var selection: Destination? = .today
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var searchText = ""
    @State private var searchRequest: MacSearchView.Request?
    @State private var searchFocusRequest = 0
    @State private var showsLogin = false
    @State private var confirmsSignOut = false

    private var destination: Destination { selection ?? .today }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 165, ideal: 220, max: 320)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                Text(destination.title)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 28)
                    .padding(.top, 22)

                ZStack {
                    MacHomeView(isActive: destination == .today)
                        .opacity(destination == .today ? 1 : 0)
                        .allowsHitTesting(destination == .today)
                        .accessibilityHidden(destination != .today)
                    MacSearchView(history: history, draft: searchText, request: searchRequest, submit: submitSearch) {
                        searchRequest = $0
                    }
                    .opacity(destination == .search ? 1 : 0)
                    .allowsHitTesting(destination == .search)
                    .accessibilityHidden(destination != .search)
                }
            }
            .frame(minWidth: 440, minHeight: 360)
            .toolbar {
                if destination == .search {
                    ToolbarItem(placement: .principal) { searchField }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .focusedSceneValue(\.macSearchAction, focusSearch)
        .onChange(of: selection) { _, selected in
            if selected == .search { searchFocusRequest += 1 }
        }
        .sheet(isPresented: $showsLogin, onDismiss: {
            uiState.isAccountSheetPresented = false
            uiState.handleAccountSheetDismissed()
        }) {
            QRLoginSheetView { _ in showsLogin = false }
        }
        .confirmationDialog("退出登录？", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                Task { await services.account.signOut() }
            }
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            Section("浏览") {
                ForEach(Destination.allCases) { item in
                    Label(item.title, systemImage: item.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                        .simultaneousGesture(TapGesture().onEnded {
                            if item == .search && selection == .search {
                                searchFocusRequest += 1
                            }
                        })
                        .tag(item)
                        .accessibilityIdentifier("mac.sidebar.\(item.rawValue)")
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                accountButton
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
            }
            .background(.bar)
        }
    }

    private var searchField: some View {
        MacToolbarSearchField(text: $searchText, focusRequest: searchFocusRequest) {
            submitSearch(searchText)
        }
        .frame(minWidth: 160, idealWidth: 300, maxWidth: 340)
        .onChange(of: searchText) {
            if searchText.isEmpty { searchRequest = nil }
        }
    }

    @ViewBuilder
    private var accountButton: some View {
        if let profile = services.account.state.profile {
            Menu {
                Button("退出登录", role: .destructive) { confirmsSignOut = true }
            } label: {
                accountLabel(profile)
            }
            .menuStyle(.borderlessButton)
            .accessibilityLabel("用户：\(profile.name)")
            .accessibilityIdentifier("mac.sidebar.account")
        } else {
            Button {
                guard !uiState.isAccountSheetPresented else { return }
                uiState.presentAccountSheet()
                showsLogin = true
            } label: { accountLabel(nil) }
                .disabled(uiState.isAccountSheetPresented && !showsLogin)
                .buttonStyle(.plain)
                .accessibilityLabel("用户")
                .accessibilityIdentifier("mac.sidebar.account")
        }
    }

    private func accountLabel(_ profile: AccountProfile?) -> some View {
        HStack(spacing: 9) {
            AvatarView(assetName: profile?.avatarURL?.absoluteString, size: 26)
            Text(profile?.name ?? "用户")
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }

    private func focusSearch() {
        if selection == .search {
            searchFocusRequest += 1
        } else {
            selection = .search
        }
    }

    private func submitSearch(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        searchText = query
        guard !query.isEmpty else {
            searchRequest = nil
            return
        }
        history.record(query)
        searchRequest = MacSearchView.Request(query: query)
    }
}

private struct MacToolbarSearchField: NSViewRepresentable {
    @Binding var text: String
    let focusRequest: Int
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> SearchField {
        let field = SearchField()
        field.placeholderString = "搜索视频"
        field.setAccessibilityIdentifier("mac.search.field")
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submitSearch(_:))
        field.sendsWholeSearchString = true
        return field
    }

    func updateNSView(_ field: SearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        field.focusRequest = focusRequest
    }

    final class SearchField: NSSearchField {
        var focusRequest: Int? {
            didSet {
                if oldValue != focusRequest { requestFocus() }
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            requestFocus()
        }

        private func requestFocus() {
            guard window != nil, focusRequest != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: MacToolbarSearchField

        init(_ parent: MacToolbarSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField {
                parent.text = field.stringValue
            }
        }

        @objc func submitSearch(_ field: NSSearchField) {
            parent.text = field.stringValue
            parent.submit()
        }
    }
}

extension FocusedValues {
    @Entry var macSearchAction: (() -> Void)?
}

struct MacSearchCommands: Commands {
    @FocusedValue(\.macSearchAction) private var search

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("搜索") { search?() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(search == nil)
        }
    }
}
#endif
