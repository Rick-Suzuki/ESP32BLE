import Foundation
import os

// MARK: - BM:🅱️ Temporary edit-movement timing diagnostics
struct MainGridEditTimingRequest {
    let movementID: UInt64
    let operation: String
    let sourceIndex: Int
    let destinationIndex: Int
    let releaseStartedAt: TimeInterval
    let gestureStartedAt: TimeInterval?
    let gridColumns: Int
    let gridRows: Int
    let visibleSlotCount: Int
    let popupWasOpen: Bool
    let frameRefreshTokenBefore: Int
}

enum MainGridEditTiming {
    // MARK: - BM:🅱️ Temporary Instruments signposts for edit-movement profiling
    private static let signpostLog = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "ESP32BLE",
        category: "MainGridEdit"
    )

    static func now() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    private static func signpostID(for request: MainGridEditTimingRequest) -> OSSignpostID {
        OSSignpostID(request.movementID)
    }

    static func begin(_ request: MainGridEditTimingRequest) {
        os_signpost(
            .begin,
            log: signpostLog,
            name: "GridMoveAfterRelease",
            signpostID: signpostID(for: request),
            "operation=%{public}s source=%{public}d destination=%{public}d columns=%{public}d rows=%{public}d visibleSlots=%{public}d popupOpen=%{public}s refreshTokenBefore=%{public}d",
            request.operation,
            request.sourceIndex,
            request.destinationIndex,
            request.gridColumns,
            request.gridRows,
            request.visibleSlotCount,
            request.popupWasOpen ? "true" : "false",
            request.frameRefreshTokenBefore
        )
    }

    static func emitGestureStart(
        sourceIndex: Int,
        gridDimensions: GridDimensions,
        visibleSlotCount: Int
    ) {
        let eventID = OSSignpostID(log: signpostLog)
        os_signpost(
            .event,
            log: signpostLog,
            name: "GridDragGestureStart",
            signpostID: eventID,
            "source=%{public}d columns=%{public}d rows=%{public}d visibleSlots=%{public}d",
            sourceIndex,
            gridDimensions.columns,
            gridDimensions.rows,
            visibleSlotCount
        )
        print(
            "🐞 edit-move gesture-start source=\(sourceIndex) columns=\(gridDimensions.columns) " +
            "rows=\(gridDimensions.rows) visibleSlots=\(visibleSlotCount)"
        )
    }

    static func emit(
        _ request: MainGridEditTimingRequest,
        phase: String,
        startedAt: TimeInterval,
        detail: String? = nil
    ) {
        let releaseElapsedMilliseconds = (now() - request.releaseStartedAt) * 1_000
        let phaseElapsedMilliseconds = (now() - startedAt) * 1_000
        let detailText = detail.map { " \($0)" } ?? ""
        os_signpost(
            .event,
            log: signpostLog,
            name: "GridMovePhase",
            signpostID: signpostID(for: request),
            "phase=%{public}s releaseElapsedMs=%{public}.1f phaseElapsedMs=%{public}.1f",
            phase,
            releaseElapsedMilliseconds,
            phaseElapsedMilliseconds
        )
        print(
            "🐞 edit-move id=\(request.movementID) operation=\(request.operation) phase=\(phase) " +
            "source=\(request.sourceIndex) destination=\(request.destinationIndex) " +
            "releaseElapsedMs=\(String(format: "%.1f", releaseElapsedMilliseconds)) " +
            "phaseElapsedMs=\(String(format: "%.1f", phaseElapsedMilliseconds))\(detailText)"
        )
    }

    static func emitGestureDuration(_ request: MainGridEditTimingRequest) {
        guard let gestureStartedAt = request.gestureStartedAt else {
            return
        }

        let gestureElapsedMilliseconds = (request.releaseStartedAt - gestureStartedAt) * 1_000
        print(
            "🐞 edit-move id=\(request.movementID) operation=\(request.operation) " +
            "phase=gesture-duration source=\(request.sourceIndex) " +
            "destination=\(request.destinationIndex) " +
            "gestureElapsedMs=\(String(format: "%.1f", gestureElapsedMilliseconds))"
        )
    }

    static func emitContext(_ request: MainGridEditTimingRequest, refreshTokenAfter: Int) {
        let refreshTokenIncremented = refreshTokenAfter != request.frameRefreshTokenBefore
        os_signpost(
            .event,
            log: signpostLog,
            name: "GridMoveContext",
            signpostID: signpostID(for: request),
            "columns=%{public}d rows=%{public}d visibleSlots=%{public}d popupOpen=%{public}s refreshTokenBefore=%{public}d refreshTokenAfter=%{public}d refreshTokenIncremented=%{public}s",
            request.gridColumns,
            request.gridRows,
            request.visibleSlotCount,
            request.popupWasOpen ? "true" : "false",
            request.frameRefreshTokenBefore,
            refreshTokenAfter,
            refreshTokenIncremented ? "true" : "false"
        )
        print(
            "🐞 edit-move id=\(request.movementID) operation=\(request.operation) phase=context " +
            "columns=\(request.gridColumns) rows=\(request.gridRows) visibleSlots=\(request.visibleSlotCount) " +
            "popupOpen=\(request.popupWasOpen) refreshTokenBefore=\(request.frameRefreshTokenBefore) " +
            "refreshTokenAfter=\(refreshTokenAfter) refreshTokenIncremented=\(refreshTokenIncremented)"
        )
    }

    static func endAtRenderedButtonFrame(_ request: MainGridEditTimingRequest) {
        os_signpost(
            .end,
            log: signpostLog,
            name: "GridMoveAfterRelease",
            signpostID: signpostID(for: request),
            "destination=%{public}d callback-not-proof-of-displayed-frame",
            request.destinationIndex
        )
    }
}

enum GridEditorCommand: CaseIterable, Equatable {
    case rowUp
    case rowDown
    case colLeft
    case colRight
    case rowDuplicate
    case columnDuplicate
    case rowDelete
    case columnDelete
}

enum GridEditorValidatedPlan: Equatable {
    case movement(GridEditorMovementPlan)
    case duplication(GridEditorDuplicationPlan)
    case deletion(GridEditorDeletionPlan)
}

enum GridEditorExecutionFailure: Error, Equatable {
    case gridEditorModeUnavailable
    case missingDocumentIdentity
    case missingValidatedPlan
    case invalidSlotCount(expected: Int, actual: Int)
    case invalidLogicalIndex(Int)
    case duplicateMappingIndex
    case incompleteMapping
    case unexpectedRawLineChange(Int)
    case invalidContinuationGeometry(Int)
}

struct GridEditorPreparedMutation: Equatable {
    let documentIdentity: String
    let command: GridEditorCommand
    let originalSlotLines: [String]
    let proposedSlotLines: [String]
    let affectedIndexes: [Int]
    let originalSelectedAnchor: Int
    let proposedSelectedAnchor: Int?
    let movementType: GridEditorMovementType?
    let movementMapping: [GridEditorLogicalCellMapping]?
}

extension GridEditorValidationResult {
    func validatedPlan(for command: GridEditorCommand) -> GridEditorValidatedPlan? {
        switch command {
        case .rowUp:
            operationEffects.moveUp.map(GridEditorValidatedPlan.movement)
        case .rowDown:
            operationEffects.moveDown.map(GridEditorValidatedPlan.movement)
        case .colLeft:
            operationEffects.moveLeft.map(GridEditorValidatedPlan.movement)
        case .colRight:
            operationEffects.moveRight.map(GridEditorValidatedPlan.movement)
        case .rowDuplicate:
            duplicateRowPlan.map(GridEditorValidatedPlan.duplication)
        case .columnDuplicate:
            duplicateColumnPlan.map(GridEditorValidatedPlan.duplication)
        case .rowDelete:
            deleteRowPlan.map(GridEditorValidatedPlan.deletion)
        case .columnDelete:
            deleteColumnPlan.map(GridEditorValidatedPlan.deletion)
        }
    }
}

enum GridEditorOperationExecutor {
    static func prepareCurrent(
        command: GridEditorCommand,
        documentIdentity: String,
        isGridEditorModeEnabled: Bool,
        slotLines: [String],
        gridDimensions: GridDimensions,
        selectedAnchor: Int
    ) -> Result<GridEditorPreparedMutation, GridEditorExecutionFailure> {
        guard isGridEditorModeEnabled else {
            return .failure(.gridEditorModeUnavailable)
        }
        guard !documentIdentity.isEmpty else {
            return .failure(.missingDocumentIdentity)
        }

        let validation = GridEditorAvailabilityValidator.validationResult(
            slotLines: slotLines,
            gridDimensions: gridDimensions,
            selectedAnchorIndex: selectedAnchor
        )

        return prepare(
            command: command,
            documentIdentity: documentIdentity,
            originalSlotLines: slotLines,
            gridDimensions: gridDimensions,
            selectedAnchor: selectedAnchor,
            validation: validation
        )
    }

    static func prepare(
        command: GridEditorCommand,
        documentIdentity: String,
        originalSlotLines: [String],
        gridDimensions: GridDimensions,
        selectedAnchor: Int,
        validation: GridEditorValidationResult
    ) -> Result<GridEditorPreparedMutation, GridEditorExecutionFailure> {
        let expectedCount = gridDimensions.columns * gridDimensions.rows
        guard originalSlotLines.count == expectedCount else {
            return .failure(.invalidSlotCount(expected: expectedCount, actual: originalSlotLines.count))
        }

        guard originalSlotLines.indices.contains(selectedAnchor) else {
            return .failure(.invalidLogicalIndex(selectedAnchor))
        }

        guard let plan = validation.validatedPlan(for: command) else {
            return .failure(.missingValidatedPlan)
        }

        let original = originalSlotLines
        let transformation: Result<(lines: [String], indexes: Set<Int>, selectedAnchor: Int?, mapping: [GridEditorLogicalCellMapping]?), GridEditorExecutionFailure>

        switch plan {
        case .movement(let movement):
            transformation = transformMovement(
                movement,
                original: original,
                gridDimensions: gridDimensions,
                selectedAnchor: selectedAnchor
            )
        case .duplication(let duplication):
            transformation = transformDuplication(
                duplication,
                original: original,
                gridDimensions: gridDimensions,
                selectedAnchor: selectedAnchor
            )
        case .deletion(let deletion):
            transformation = transformDeletion(
                deletion,
                original: original,
                gridDimensions: gridDimensions
            )
        }

        switch transformation {
        case .failure(let error):
            return .failure(error)
        case .success(let result):
            do {
                try validateProposedLines(
                    original: original,
                    proposed: result.lines,
                    affectedIndexes: result.indexes,
                    gridDimensions: gridDimensions
                )
            } catch let error as GridEditorExecutionFailure {
                return .failure(error)
            } catch {
                return .failure(.unexpectedRawLineChange(-1))
            }

            return .success(
                GridEditorPreparedMutation(
                    documentIdentity: documentIdentity,
                    command: command,
                    originalSlotLines: original,
                    proposedSlotLines: result.lines,
                    affectedIndexes: result.indexes.sorted(),
                    originalSelectedAnchor: selectedAnchor,
                    proposedSelectedAnchor: result.selectedAnchor,
                    movementType: {
                        if case .movement(let movement) = plan {
                            return movement.type
                        }
                        return nil
                    }(),
                    movementMapping: result.mapping
                )
            )
        }
    }

    private static func transformMovement(
        _ plan: GridEditorMovementPlan,
        original: [String],
        gridDimensions: GridDimensions,
        selectedAnchor: Int
    ) -> Result<(lines: [String], indexes: Set<Int>, selectedAnchor: Int?, mapping: [GridEditorLogicalCellMapping]?), GridEditorExecutionFailure> {
        let mapping: [GridEditorLogicalCellMapping]

        switch plan.type {
        case .translation:
            guard let translated = translatedBoundsMapping(
                source: plan.sourceLogicalBounds,
                destination: plan.destinationLogicalBounds,
                rowDelta: plan.rowDelta,
                columnDelta: plan.columnDelta,
                gridDimensions: gridDimensions
            ) else {
                return .failure(.incompleteMapping)
            }
            mapping = translated
        case .exchange:
            mapping = plan.logicalCellMapping
        }

        guard let mapped = applyMapping(mapping, to: original, clearIndexes: Set(mapping.flatMap { [$0.originalIndex, $0.finalIndex] }), gridDimensions: gridDimensions) else {
            return .failure(.incompleteMapping)
        }

        let selectedFinal = mapping.first { $0.originalIndex == selectedAnchor }?.finalIndex
        return .success((mapped.lines, mapped.indexes, selectedFinal, mapping))
    }

    private static func transformDuplication(
        _ plan: GridEditorDuplicationPlan,
        original: [String],
        gridDimensions: GridDimensions,
        selectedAnchor: Int
    ) -> Result<(lines: [String], indexes: Set<Int>, selectedAnchor: Int?, mapping: [GridEditorLogicalCellMapping]?), GridEditorExecutionFailure> {
        let mapping = plan.logicalCellMapping
        let destinationIndexes = Set(mapping.map(\.finalIndex))

        guard destinationIndexes.count == mapping.count else {
            return .failure(.duplicateMappingIndex)
        }

        guard let mapped = applyMapping(
            mapping,
            to: original,
            clearIndexes: destinationIndexes,
            gridDimensions: gridDimensions
        ) else {
            return .failure(.incompleteMapping)
        }

        let selectedFinal = mapping.first { $0.originalIndex == selectedAnchor }?.finalIndex
        return .success((mapped.lines, mapped.indexes, selectedFinal, nil))
    }

    private static func transformDeletion(
        _ plan: GridEditorDeletionPlan,
        original: [String],
        gridDimensions: GridDimensions
    ) -> Result<(lines: [String], indexes: Set<Int>, selectedAnchor: Int?, mapping: [GridEditorLogicalCellMapping]?), GridEditorExecutionFailure> {
        guard let indexes = indexes(in: plan.bounds, gridDimensions: gridDimensions) else {
            return .failure(.incompleteMapping)
        }

        var result = original
        for index in indexes {
            result[index] = "_"
        }

        return .success((result, Set(indexes), nil, nil))
    }

    private static func translatedBoundsMapping(
        source: GridEditorLogicalBounds,
        destination: GridEditorLogicalBounds,
        rowDelta: Int,
        columnDelta: Int,
        gridDimensions: GridDimensions
    ) -> [GridEditorLogicalCellMapping]? {
        guard source.maxRow - source.minRow == destination.maxRow - destination.minRow,
              source.maxColumn - source.minColumn == destination.maxColumn - destination.minColumn,
              let sourceIndexes = indexes(in: source, gridDimensions: gridDimensions),
              let destinationIndexes = indexes(in: destination, gridDimensions: gridDimensions) else {
            return nil
        }

        let mapping = sourceIndexes.sorted().map { index in
            GridEditorLogicalCellMapping(
                originalIndex: index,
                finalIndex: translatedIndex(
                    index,
                    rowDelta: rowDelta,
                    columnDelta: columnDelta,
                    columns: gridDimensions.columns
                )
            )
        }

        guard Set(mapping.map(\.finalIndex)) == Set(destinationIndexes),
              mapping.allSatisfy({ gridDimensionsIndexIsValid($0.finalIndex, gridDimensions: gridDimensions) }) else {
            return nil
        }

        return mapping
    }

    private static func applyMapping(
        _ mapping: [GridEditorLogicalCellMapping],
        to original: [String],
        clearIndexes: Set<Int>,
        gridDimensions: GridDimensions
    ) -> (lines: [String], indexes: Set<Int>)? {
        let originalIndexes = mapping.map(\.originalIndex)
        let finalIndexes = mapping.map(\.finalIndex)

        guard !mapping.isEmpty,
              Set(originalIndexes).count == originalIndexes.count,
              Set(finalIndexes).count == finalIndexes.count else {
            return nil
        }

        let allIndexes = Set(originalIndexes + finalIndexes)
        guard allIndexes.allSatisfy({ gridDimensionsIndexIsValid($0, gridDimensions: gridDimensions) }),
              clearIndexes.allSatisfy({ gridDimensionsIndexIsValid($0, gridDimensions: gridDimensions) }) else {
            return nil
        }

        let captured = Dictionary(uniqueKeysWithValues: mapping.map {
            ($0.originalIndex, original[$0.originalIndex])
        })

        var result = original
        for index in Set(clearIndexes) {
            result[index] = "_"
        }

        for item in mapping {
            guard let rawLine = captured[item.originalIndex] else {
                return nil
            }
            result[item.finalIndex] = rawLine
        }

        return (result, allIndexes)
    }

    private static func validateProposedLines(
        original: [String],
        proposed: [String],
        affectedIndexes: Set<Int>,
        gridDimensions: GridDimensions
    ) throws {
        guard proposed.count == original.count else {
            throw GridEditorExecutionFailure.invalidSlotCount(
                expected: original.count,
                actual: proposed.count
            )
        }

        for index in original.indices where original[index] != proposed[index] {
            guard affectedIndexes.contains(index) else {
                throw GridEditorExecutionFailure.unexpectedRawLineChange(index)
            }
        }

        for index in proposed.indices {
            let line = proposed[index].trimmingCharacters(in: .whitespacesAndNewlines)
            if line == wideButtonContinuationToken {
                guard index % gridDimensions.columns > 0,
                      !isBlank(proposed[index - 1]) else {
                    throw GridEditorExecutionFailure.invalidContinuationGeometry(index)
                }
            } else if line == blockButtonContinuationToken {
                guard index / gridDimensions.columns > 0,
                      !isBlank(proposed[index - gridDimensions.columns]) else {
                    throw GridEditorExecutionFailure.invalidContinuationGeometry(index)
                }
            }
        }
    }

    private static func indexes(
        in bounds: GridEditorLogicalBounds,
        gridDimensions: GridDimensions
    ) -> [Int]? {
        guard bounds.minRow >= 0,
              bounds.maxRow < gridDimensions.rows,
              bounds.minColumn >= 0,
              bounds.maxColumn < gridDimensions.columns else {
            return nil
        }

        return (bounds.minRow...bounds.maxRow).flatMap { row in
            (bounds.minColumn...bounds.maxColumn).map { column in
                row * gridDimensions.columns + column
            }
        }
    }

    private static func translatedIndex(
        _ index: Int,
        rowDelta: Int,
        columnDelta: Int,
        columns: Int
    ) -> Int {
        ((index / columns) + rowDelta) * columns + (index % columns) + columnDelta
    }

    private static func gridDimensionsIndexIsValid(
        _ index: Int,
        gridDimensions: GridDimensions
    ) -> Bool {
        index >= 0 && index < gridDimensions.columns * gridDimensions.rows
    }

    private static func isBlank(_ line: String) -> Bool {
        let normalized = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty || normalized == "_"
    }
}
