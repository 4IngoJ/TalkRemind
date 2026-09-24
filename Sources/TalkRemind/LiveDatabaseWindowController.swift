import AppKit
import SwiftUI
import TalkRemindCore

/// Developer tool (Settings › Developer): the newest rows of one database
/// table, updated live on every commit via `observeRecentRows`. Rows that
/// were just inserted or changed are highlighted for a moment. Observes
/// only while the window is open.
final class LiveDatabaseWindowController: NSWindowController, NSWindowDelegate {
    private let model: LiveDatabaseModel

    init(database: TalkRemindDatabase?) {
        model = LiveDatabaseModel(database: database)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.t(.liveDbWindowTitle)
        window.minSize = NSSize(width: 560, height: 320)
        window.contentView = NSHostingView(rootView: LiveDatabaseView(model: model))
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        model.start()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        model.stop()
    }
}

final class LiveDatabaseModel: ObservableObject {
    private static let highlightDuration: TimeInterval = 1.5

    @Published var table = "nudges" {
        didSet { if table != oldValue, observationToken != nil { observe() } }
    }
    @Published private(set) var snapshot = TalkRemindDatabase.TableSnapshot(columns: [], rows: [])
    @Published private(set) var freshRowIDs: Set<String> = []

    let isAvailable: Bool
    private let database: TalkRemindDatabase?
    private var observationToken: AnyObject?
    private var previousRows: [String: [String]]?

    init(database: TalkRemindDatabase?) {
        self.database = database
        self.isAvailable = database != nil
    }

    func start() {
        if observationToken == nil { observe() }
    }

    func stop() {
        observationToken = nil
    }

    private func observe() {
        observationToken = nil
        previousRows = nil
        freshRowIDs = []
        snapshot = .init(columns: [], rows: [])
        observationToken = database?.observeRecentRows(of: table) { [weak self] snapshot in
            self?.apply(snapshot)
        }
    }

    private func apply(_ snapshot: TalkRemindDatabase.TableSnapshot) {
        let rowsByID = Dictionary(snapshot.rows.compactMap { row in row.first.map { ($0, row) } }, uniquingKeysWith: { first, _ in first })
        if let previousRows {
            let changed = Set(rowsByID.filter { previousRows[$0.key] != $0.value }.keys)
            if !changed.isEmpty { highlight(changed) }
        }
        previousRows = rowsByID
        self.snapshot = snapshot
    }

    private func highlight(_ ids: Set<String>) {
        freshRowIDs.formUnion(ids)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.highlightDuration) { [weak self] in
            withAnimation(.easeOut(duration: 0.6)) { self?.freshRowIDs.subtract(ids) }
        }
    }
}

private struct LiveDatabaseView: View {
    @ObservedObject var model: LiveDatabaseModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker(L10n.t(.liveDbWindowTitle), selection: $model.table) {
                    ForEach(TalkRemindDatabase.inspectableTables, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if model.isAvailable {
                    Circle().fill(.green).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(String(format: L10n.t(.liveDbRowCountFormat), model.snapshot.rows.count))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            Divider()

            if model.isAvailable {
                rowsGrid
            } else {
                ContentUnavailableView(L10n.t(.liveDbUnavailable), systemImage: "cylinder")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var rowsGrid: some View {
        ScrollView([.horizontal, .vertical]) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(model.snapshot.columns, id: \.self) { column in
                        cell(column).font(.system(size: 11, weight: .semibold, design: .monospaced))
                    }
                }
                Divider()
                ForEach(model.snapshot.rows, id: \.first) { row in
                    let isFresh = row.first.map(model.freshRowIDs.contains) ?? false
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, value in
                            cell(Self.readable(value))
                                .font(.system(size: 11, design: .monospaced))
                                .help(value)
                                .background(isFresh ? Color.primary.opacity(0.14) : .clear)
                        }
                    }
                }
            }
            .padding(12)
            .textSelection(.enabled)
        }
    }

    private func cell(_ text: String) -> some View {
        Text(text)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
    }

    /// Unix timestamps (how every time column is stored) shown as local
    /// wall-clock time; the raw value stays in the tooltip.
    private static let plausibleUnixRange = 1_000_000_000.0...4_000_000_000.0
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM. HH:mm:ss"
        return formatter
    }()

    private static func readable(_ value: String) -> String {
        guard let number = Double(value), plausibleUnixRange.contains(number) else { return value }
        return timeFormatter.string(from: Date(timeIntervalSince1970: number))
    }
}
