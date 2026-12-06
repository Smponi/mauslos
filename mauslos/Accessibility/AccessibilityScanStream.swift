import Foundation

// MARK: - AccessibilityScanStream

/// Bounded newest-value delivery plus explicit producer ownership for cancellation and runtime drain.
nonisolated struct AccessibilityScanStream: Sendable {
    // MARK: - Lifecycle

    init(_ operation: @escaping @Sendable (@escaping @Sendable (ScanSnapshot) -> Void) async throws -> Void) {
        let (updates, continuation) = AsyncThrowingStream<ScanSnapshot, Error>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        self.updates = updates
        let task = Task {
            do {
                try await operation { continuation.yield($0) }
                continuation.finish()
            } catch { continuation.finish(throwing: error) }
        }
        producer = task
        continuation.onTermination = { _ in task.cancel() }
    }

    // MARK: - Internal

    let updates: AsyncThrowingStream<ScanSnapshot, Error>
    let producer: Task<Void, Never>
}

// MARK: - AccessibilityScanStreaming

nonisolated protocol AccessibilityScanStreaming: Sendable {
    func scanUpdates(_ request: ScanRequest) -> AccessibilityScanStream
}

extension AccessibilityAccessing {
    nonisolated func scanUpdates(_ request: ScanRequest) -> AccessibilityScanStream {
        AccessibilityScanStream { publish in try await publish(scan(request)) }
    }
}

extension AccessibilityScanner {
    nonisolated func scanUpdates(_ request: ScanRequest) -> AccessibilityScanStream {
        AccessibilityScanStream { [self] publish in
            let final = try await runScan(request, publish: publish)
            publish(final)
        }
    }

    func streamTargets(_ request: ScanRequest, state: inout ScanState<Node>) -> [TargetSnapshot] {
        let targets = deduplicate(state.targets, scope: request.configuration.scope)
        let base = Array(request.configuration.hintCharacters.isEmpty ? "asdfghjkl" : request.configuration
            .hintCharacters)
        let length = request.configuration.maxResults > base.count * base.count ? 3 : 2
        let hints = generateHints(base: base, length: length, count: request.configuration.maxResults)
        return targets.map { target in
            guard target.kind != .menuItem else {
                return target
            }
            if state.streamHints[target.id] == nil, state.streamHints.count < hints.count {
                state.streamHints[target.id] = hints[state.streamHints.count]
            }
            var result = target
            result.hint = state.streamHints[target.id] ?? ""
            return result
        }
    }

    func publishIfNeeded(_ request: ScanRequest, state: inout ScanState<Node>) {
        guard let publish = state.publish, state.targets.count > state.lastPublishedCount,
              state.lastPublishedCount == 0 || state.targets.count - state.lastPublishedCount >= 32 ||
              clock.now() >= state.lastPublishedAt.advanced(by: .milliseconds(40))
        else {
            return
        }
        let targets = streamTargets(request, state: &state)
        retainTargets(targets, nodes: state.targetNodes, session: state.registrationSession)
        state.lastPublishedCount = state.targets.count
        state.lastPublishedAt = clock.now()
        publish(ScanSnapshot(
            pid: request.pid, generation: request.generation, targets: targets,
            metrics: ScanMetrics(
                totalDurationNanoseconds: nanoseconds(from: state.startedAt, to: clock.now()),
                firstUsefulResultNanoseconds: state.firstResultAt.map { nanoseconds(from: state.startedAt, to: $0) },
                visitedNodes: state.visitedNodes, axCalls: state.axCalls, axBatchCalls: state.axBatchCalls,
                axRequestedAttributes: state.axRequestedAttributes, resultCount: targets.count,
                mainThreadAXCalls: state.mainThreadAXCalls
            ), isComplete: false
        ))
    }
}
