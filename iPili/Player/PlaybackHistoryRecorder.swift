import Foundation

@MainActor
final class PlaybackHistoryRecorder {
    private var target: PlaybackHistoryTarget?
    private var generation: Int?
    private var history: (any HistoryAPI)?
    private var lastReport: TimeInterval?
    private var lastPosition = 0
    private var completed = false
    private var pending: Task<Void, Never>?

    func configure(key: PlaybackKey?, services: AppServices?) {
        configure(target: key.map(PlaybackHistoryTarget.archive), services: services)
    }

    /// 番剧 / 影视等非稿件内容使用显式目标（`type=4` + epid / 季 id）。
    func configure(target: PlaybackHistoryTarget?, services: AppServices?) {
        self.target = target
        generation = services?.accountGeneration
        if let services, case .authenticated = services.account.state { history = services.history }
        else { history = nil }
        lastReport = nil
        lastPosition = 0
        completed = false
    }

    func observe(position: Double, playing: Bool) {
        guard playing, position.isFinite, position >= 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if completed {
            guard position < 2 else { return }
            lastReport = nil
            completed = false
        }
        lastPosition = Int(position)
        if let lastReport {
            guard now - lastReport >= 15 else { return }
            emit(.periodic)
        } else {
            emit(.started)
        }
        lastReport = now
    }

    func flush(_ reason: PlaybackHistoryEvent.Reason) {
        guard lastReport != nil, !completed else { return }
        if reason == .completed { completed = true }
        emit(reason)
    }

    private func emit(_ reason: PlaybackHistoryEvent.Reason) {
        guard let target, let history else { return }
        let event = PlaybackHistoryEvent(target: target, positionSeconds: lastPosition, reason: reason)
        let generation = generation
        let previous = pending
        pending = Task {
            await previous?.value
            if let live = history as? LibraryService, let generation {
                try? await live.report(event, generation: generation)
            } else {
                try? await history.report(event)
            }
        }
    }
}
