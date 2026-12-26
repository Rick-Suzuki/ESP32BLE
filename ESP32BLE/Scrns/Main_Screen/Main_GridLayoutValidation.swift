import Foundation

struct GridEditorAvailability: Equatable {
    let canMoveUp: Bool
    let canMoveDown: Bool
    let canMoveLeft: Bool
    let canMoveRight: Bool
    let canDuplicateRow: Bool
    let canDuplicateColumn: Bool
    let canDeleteRow: Bool
    let canDeleteColumn: Bool

    var hasAvailableOperations: Bool {
        canMoveUp ||
        canMoveDown ||
        canMoveLeft ||
        canMoveRight ||
        canDuplicateRow ||
        canDuplicateColumn ||
        canDeleteRow ||
        canDeleteColumn
    }

    static let unavailable = GridEditorAvailability(
        canMoveUp: false,
        canMoveDown: false,
        canMoveLeft: false,
        canMoveRight: false,
        canDuplicateRow: false,
        canDuplicateColumn: false,
        canDeleteRow: false,
        canDeleteColumn: false
    )
}

enum GridEditorSectionType: Equatable {
    case rectangular
    case repeatedHorizontal
    case repeatedVertical
    case completeGrid
}

struct GridEditorLogicalBounds: Equatable {
    let minRow: Int
    let maxRow: Int
    let minColumn: Int
    let maxColumn: Int
}

struct GridEditorSectionGeometry: Equatable {
    let bounds: GridEditorLogicalBounds
    let rowOperationScope: GridEditorLogicalBounds
    let columnOperationScope: GridEditorLogicalBounds
    let type: GridEditorSectionType
}

enum GridEditorOperationGroupOrientation: String, Equatable {
    case horizontal
    case vertical
}

struct GridEditorOperationGroup: Equatable {
    let orientation: GridEditorOperationGroupOrientation
    let selectedAnchor: Int
    let memberFootprints: [GridEditorFootprintGeometry]
    let occupiedBounds: GridEditorLogicalBounds
    let logicalBounds: GridEditorLogicalBounds
    let occupiedIndexes: [Int]
    let logicalIndexes: [Int]
    let parentSectionBounds: GridEditorLogicalBounds?

    var bounds: GridEditorLogicalBounds {
        logicalBounds
    }

    var memberAnchors: [Int] {
        memberFootprints.map(\.anchor)
    }
}

struct GridEditorDeletionPlan: Equatable {
    let orientation: GridEditorOperationGroupOrientation
    let selectedAnchor: Int
    let bounds: GridEditorLogicalBounds
    let memberFootprints: [GridEditorFootprintGeometry]
    let affectedIndexes: [Int]
    let parentSectionBounds: GridEditorLogicalBounds?
    let obstructionFootprints: [GridEditorFootprintGeometry]

    var memberAnchors: [Int] {
        memberFootprints.map(\.anchor)
    }
}

enum GridEditorMovementDirection: Equatable {
    case up
    case down
    case left
    case right
}

enum GridEditorMovementType: Equatable {
    case translation
    case exchange
}

struct GridEditorFootprintGeometry: Equatable {
    let anchor: Int
    let minRow: Int
    let maxRow: Int
    let minColumn: Int
    let maxColumn: Int
    let width: Int
    let height: Int
    let occupiedIndexes: [Int]
}

struct GridEditorLogicalCellMapping: Equatable {
    let originalIndex: Int
    let finalIndex: Int
}

struct GridEditorMovementPlan: Equatable {
    let direction: GridEditorMovementDirection
    let type: GridEditorMovementType
    let sourceFootprints: [GridEditorFootprintGeometry]
    let translatedFootprints: [GridEditorFootprintGeometry]
    let reverseTranslatedFootprints: [GridEditorFootprintGeometry]
    let occupiedExchangeDestinationFootprints: [GridEditorFootprintGeometry]
    let sourceBounds: GridEditorLogicalBounds
    let destinationBounds: GridEditorLogicalBounds
    let sourceLogicalBounds: GridEditorLogicalBounds
    let destinationLogicalBounds: GridEditorLogicalBounds
    let rowDelta: Int
    let columnDelta: Int
    let newlyOccupiedIndexes: [Int]
    let exchangePartnerFootprints: [GridEditorFootprintGeometry]
    let translatedExchangePartnerFootprints: [GridEditorFootprintGeometry]
    let exchangePartnerBounds: GridEditorLogicalBounds?
    let finalSourceBounds: GridEditorLogicalBounds?
    let finalPartnerBounds: GridEditorLogicalBounds?
    let combinedAffectedBounds: GridEditorLogicalBounds?
    let partnerRowDelta: Int
    let partnerColumnDelta: Int
    let logicalCellMapping: [GridEditorLogicalCellMapping]
}

enum GridEditorDuplicationDirection: String, Equatable {
    case below
    case above
    case right
    case left
}

struct GridEditorDuplicationPlan: Equatable {
    let orientation: GridEditorOperationGroupOrientation
    let direction: GridEditorDuplicationDirection
    let sourceBounds: GridEditorLogicalBounds
    let destinationBounds: GridEditorLogicalBounds
    let sourceFootprints: [GridEditorFootprintGeometry]
    let translatedFootprints: [GridEditorFootprintGeometry]
    let rowDelta: Int
    let columnDelta: Int
    let logicalCellMapping: [GridEditorLogicalCellMapping]
}

struct GridEditorOperationEffectGeometry: Equatable {
    let moveUp: GridEditorMovementPlan?
    let moveDown: GridEditorMovementPlan?
    let moveLeft: GridEditorMovementPlan?
    let moveRight: GridEditorMovementPlan?
}

struct GridEditorValidationResult: Equatable {
    let availability: GridEditorAvailability
    let sectionGeometry: GridEditorSectionGeometry?
    let horizontalOperationGroup: GridEditorOperationGroup?
    let verticalOperationGroup: GridEditorOperationGroup?
    let duplicateRowPlan: GridEditorDuplicationPlan?
    let duplicateColumnPlan: GridEditorDuplicationPlan?
    let deleteRowPlan: GridEditorDeletionPlan?
    let deleteColumnPlan: GridEditorDeletionPlan?
    let deleteRowReason: String
    let deleteColumnReason: String
    let operationEffects: GridEditorOperationEffectGeometry
    let horizontalOutlineBounds: GridEditorLogicalBounds?
    let verticalOutlineBounds: GridEditorLogicalBounds?
    let outlineBounds: GridEditorLogicalBounds?

    static let unavailable = GridEditorValidationResult(
        availability: .unavailable,
        sectionGeometry: nil,
        horizontalOperationGroup: nil,
        verticalOperationGroup: nil,
        duplicateRowPlan: nil,
        duplicateColumnPlan: nil,
        deleteRowPlan: nil,
        deleteColumnPlan: nil,
        deleteRowReason: "invalid selection or grid data",
        deleteColumnReason: "invalid selection or grid data",
        operationEffects: GridEditorOperationEffectGeometry(
            moveUp: nil,
            moveDown: nil,
            moveLeft: nil,
            moveRight: nil
        ),
        horizontalOutlineBounds: nil,
        verticalOutlineBounds: nil,
        outlineBounds: nil
    )
}

extension GridEditorAvailabilityValidator {
    static func diagnosticReport(
        slotLines: [String],
        gridDimensions: GridDimensions,
        selectedAnchorIndex: Int,
        selectedDisplayName: String?,
        displayNames: [Int: String],
        horizontalSpacing: CGFloat? = nil,
        verticalSpacing: CGFloat? = nil
    ) -> String? {
        guard let parsedGrid = parse(
            slotLines: slotLines,
            gridDimensions: gridDimensions
        ),
        let selected = parsedGrid.byAnchor[selectedAnchorIndex] else {
            return nil
        }

        let horizontalSections = horizontalSections(in: parsedGrid, gridDimensions: gridDimensions)
        let verticalSections = verticalSections(in: parsedGrid, gridDimensions: gridDimensions)
        let rectangularSections = rectangularSections(in: parsedGrid, gridDimensions: gridDimensions)
        let selectedRectangularSection = protectedRectangularSection(
            containing: selected,
            rectangularSections: rectangularSections,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions
        )
        let selectedParentSection = selectedRectangularSection.map {
            GridEditorLogicalBounds(
                minRow: $0.minRow,
                maxRow: $0.maxRow,
                minColumn: $0.minColumn,
                maxColumn: $0.maxColumn
            )
        }
        let rowSection = verticalSections
            .filter { $0.start <= selected.minColumn && $0.end >= selected.maxColumn }
            .max { $0.end - $0.start < $1.end - $1.start }
        let columnSection = horizontalSections
            .filter { $0.start <= selected.minRow && $0.end >= selected.maxRow }
            .max { $0.end - $0.start < $1.end - $1.start }
        let rowScope = sourceScope(
            for: selected,
            axis: .row,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions,
            horizontalSections: horizontalSections,
            verticalSections: verticalSections,
            rectangularSections: rectangularSections
        )
        let columnScope = sourceScope(
            for: selected,
            axis: .column,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions,
            horizontalSections: horizontalSections,
            verticalSections: verticalSections,
            rectangularSections: rectangularSections
        )
        let validation = validationResult(
            slotLines: slotLines,
            gridDimensions: gridDimensions,
            selectedAnchorIndex: selectedAnchorIndex
        )
        let result = validation.availability

        func name(for footprint: Footprint) -> String {
            displayNames[footprint.anchor] ?? "anchor \(footprint.anchor)"
        }

        func footprintText(_ footprint: Footprint) -> String {
            "\(footprint.anchor):\(name(for: footprint)) \(footprint.shape.width)x\(footprint.shape.height) rows=\(footprint.minRow)...\(footprint.maxRow) cols=\(footprint.minColumn)...\(footprint.maxColumn) indexes=\(footprint.indexes(columns: gridDimensions.columns).sorted())"
        }

        func sectionText(_ section: GridSection, axis: OperationAxis) -> String {
            let sectionFootprints = parsedGrid.footprints.filter { footprint in
                switch axis {
                case .row:
                    return footprint.minRow >= section.start && footprint.maxRow <= section.end
                case .column:
                    return footprint.minColumn >= section.start && footprint.maxColumn <= section.end
                }
            }
            let anchors = sectionFootprints.map(\.anchor).sorted()
            switch axis {
            case .row:
                return "rows=\(section.start)...\(section.end) columns=0...\(gridDimensions.columns - 1) anchors=\(anchors)"
            case .column:
                return "rows=0...\(gridDimensions.rows - 1) columns=\(section.start)...\(section.end) anchors=\(anchors)"
            }
        }

        func scopeText(_ scope: OperationScope?) -> String {
            guard let scope else { return "unresolved" }
            return "rows=\(scope.rows.lowerBound)...\(scope.rows.upperBound) columns=\(scope.columns.lowerBound)...\(scope.columns.upperBound)"
        }

        func movementPlanText(_ plan: GridEditorMovementPlan) -> String {
            let sourceAnchors = plan.sourceFootprints.map(\.anchor)
            let translatedAnchors = plan.translatedFootprints.map(\.anchor)
            let destinationAnchors = plan.occupiedExchangeDestinationFootprints.map(\.anchor)
            let reverseAnchors = plan.reverseTranslatedFootprints.map(\.anchor)
            return "direction=\(plan.direction) type=\(plan.type) source=\(sourceAnchors) destination=\(translatedAnchors) reverse=\(reverseAnchors) occupiedDestination=\(destinationAnchors) sourceBounds=rows=\(plan.sourceBounds.minRow)...\(plan.sourceBounds.maxRow) cols=\(plan.sourceBounds.minColumn)...\(plan.sourceBounds.maxColumn) destinationBounds=rows=\(plan.destinationBounds.minRow)...\(plan.destinationBounds.maxRow) cols=\(plan.destinationBounds.minColumn)...\(plan.destinationBounds.maxColumn) sourceLogicalBounds=rows=\(plan.sourceLogicalBounds.minRow)...\(plan.sourceLogicalBounds.maxRow) cols=\(plan.sourceLogicalBounds.minColumn)...\(plan.sourceLogicalBounds.maxColumn) destinationLogicalBounds=rows=\(plan.destinationLogicalBounds.minRow)...\(plan.destinationLogicalBounds.maxRow) cols=\(plan.destinationLogicalBounds.minColumn)...\(plan.destinationLogicalBounds.maxColumn) delta=(\(plan.rowDelta),\(plan.columnDelta)) newIndexes=\(plan.newlyOccupiedIndexes)"
        }

        func operationGroupText(_ group: GridEditorOperationGroup?) -> String {
            guard let group else { return "none" }
            let members = group.memberFootprints.map {
                let name = displayNames[$0.anchor] ?? "anchor \($0.anchor)"
                return "\($0.anchor):\(name) \($0.width)x\($0.height)"
            }.joined(separator: " | ")
            let parent = group.parentSectionBounds.map {
                "rows=\($0.minRow)...\($0.maxRow) cols=\($0.minColumn)...\($0.maxColumn)"
            } ?? "none"
            let logicalBlanks = Set(group.logicalIndexes)
                .subtracting(group.occupiedIndexes)
                .sorted()
            let leadingBlanks: [Int]
            let trailingBlanks: [Int]
            let internalBlanks: [Int]
            switch group.orientation {
            case .horizontal:
                leadingBlanks = logicalBlanks.filter {
                    ($0 % gridDimensions.columns) < group.occupiedBounds.minColumn
                }
                trailingBlanks = logicalBlanks.filter {
                    ($0 % gridDimensions.columns) > group.occupiedBounds.maxColumn
                }
                internalBlanks = logicalBlanks.filter {
                    let column = $0 % gridDimensions.columns
                    return column >= group.occupiedBounds.minColumn &&
                        column <= group.occupiedBounds.maxColumn
                }
            case .vertical:
                leadingBlanks = logicalBlanks.filter {
                    ($0 / gridDimensions.columns) < group.occupiedBounds.minRow
                }
                trailingBlanks = logicalBlanks.filter {
                    ($0 / gridDimensions.columns) > group.occupiedBounds.maxRow
                }
                internalBlanks = logicalBlanks.filter {
                    let row = $0 / gridDimensions.columns
                    return row >= group.occupiedBounds.minRow &&
                        row <= group.occupiedBounds.maxRow
                }
            }
            return "orientation=\(group.orientation.rawValue) selected=\(group.selectedAnchor) members=\(members) occupiedBounds=rows=\(group.occupiedBounds.minRow)...\(group.occupiedBounds.maxRow) cols=\(group.occupiedBounds.minColumn)...\(group.occupiedBounds.maxColumn) logicalBounds=rows=\(group.logicalBounds.minRow)...\(group.logicalBounds.maxRow) cols=\(group.logicalBounds.minColumn)...\(group.logicalBounds.maxColumn) occupied=\(group.occupiedIndexes) logical=\(group.logicalIndexes) leadingBlanks=\(leadingBlanks) trailingBlanks=\(trailingBlanks) internalBlanks=\(internalBlanks) parent=\(parent)"
        }

        func deletionPlanText(_ plan: GridEditorDeletionPlan?) -> String {
            guard let plan else { return "none" }
            let members = plan.memberFootprints.map {
                let name = displayNames[$0.anchor] ?? "anchor \($0.anchor)"
                return "\($0.anchor):\(name) \($0.width)x\($0.height)"
            }.joined(separator: " | ")
            let obstructions = plan.obstructionFootprints.map(\.anchor)
            return "orientation=\(plan.orientation.rawValue) selected=\(plan.selectedAnchor) members=\(members) bounds=rows=\(plan.bounds.minRow)...\(plan.bounds.maxRow) cols=\(plan.bounds.minColumn)...\(plan.bounds.maxColumn) affected=\(plan.affectedIndexes) obstructions=\(obstructions)"
        }

        func movementCandidateReason(
            direction: GridEditorMovementDirection
        ) -> String {
            let orientation: GridEditorOperationGroupOrientation =
                direction == .left || direction == .right ? .vertical : .horizontal
            let group = orientation == .horizontal
                ? validation.horizontalOperationGroup
                : validation.verticalOperationGroup

            guard let group,
                  group.memberFootprints.count > 1,
                  let source = footprints(for: group, parsedGrid: parsedGrid) else {
                return "authoritative=none(requires-two-footprints)"
            }

            let scope = OperationScope(
                rows: group.logicalBounds.minRow...group.logicalBounds.maxRow,
                columns: group.logicalBounds.minColumn...group.logicalBounds.maxColumn
            )
            let rowDelta = direction == .up ? -1 : direction == .down ? 1 : 0
            let columnDelta = direction == .left ? -1 : direction == .right ? 1 : 0
            let translation = translationMovementPlan(
                direction: direction,
                group: source,
                logicalSourceBounds: group.logicalBounds,
                rowDelta: rowDelta,
                columnDelta: columnDelta,
                parsedGrid: parsedGrid,
                gridDimensions: gridDimensions
            )
            let exchange = exchangeMovementPlan(
                direction: direction,
                scope: scope,
                sourceGroup: source,
                parsedGrid: parsedGrid,
                columns: gridDimensions.columns,
                gridDimensions: gridDimensions
            )

            func planText(_ plan: GridEditorMovementPlan?) -> String {
                guard let plan else { return "none" }
                let destination = "rows=\(plan.destinationLogicalBounds.minRow)...\(plan.destinationLogicalBounds.maxRow) cols=\(plan.destinationLogicalBounds.minColumn)...\(plan.destinationLogicalBounds.maxColumn)"
                let occupied = plan.occupiedExchangeDestinationFootprints.map(\.anchor)
                let partner = plan.exchangePartnerBounds.map {
                    "rows=\($0.minRow)...\($0.maxRow) cols=\($0.minColumn)...\($0.maxColumn)"
                } ?? "none"
                let finalSource = plan.finalSourceBounds.map {
                    "rows=\($0.minRow)...\($0.maxRow) cols=\($0.minColumn)...\($0.maxColumn)"
                } ?? "none"
                let finalPartner = plan.finalPartnerBounds.map {
                    "rows=\($0.minRow)...\($0.maxRow) cols=\($0.minColumn)...\($0.maxColumn)"
                } ?? "none"
                return "\(plan.type) destination=\(destination) occupiedDestination=\(occupied) partnerBounds=\(partner) finalSource=\(finalSource) finalPartner=\(finalPartner) sourceDelta=(\(plan.rowDelta),\(plan.columnDelta)) partnerDelta=(\(plan.partnerRowDelta),\(plan.partnerColumnDelta)) mapping=\(plan.logicalCellMapping.count)"
            }

            let adjacentCandidates = adjacentExchangeScopes(
                sourceScope: scope,
                direction: direction,
                parsedGrid: parsedGrid,
                gridDimensions: gridDimensions
            ).map(scopeText)

            return "authoritativeOrientation=\(orientation.rawValue) sourceAnchors=\(source.map(\.anchor)) sourceBounds=rows=\(group.logicalBounds.minRow)...\(group.logicalBounds.maxRow) cols=\(group.logicalBounds.minColumn)...\(group.logicalBounds.maxColumn) adjacentCandidates=\(adjacentCandidates) translation=\(translation.rejectionReason) plan=\(planText(translation.plan)) exchange=\(exchange.rejectionReason) plan=\(planText(exchange.plan))"
        }

        var lines: [String] = []
        lines.append("documentGeometry columns=\(gridDimensions.columns) rows=\(gridDimensions.rows) slotLines=\(slotLines.count)")
        lines.append("selected anchor=\(selected.anchor) name=\(selectedDisplayName ?? name(for: selected)) footprint=\(footprintText(selected))")
        lines.append("footprints \(parsedGrid.footprints.sorted { $0.anchor < $1.anchor }.map(footprintText).joined(separator: " | "))")
        lines.append("blankIndexes \((0..<(gridDimensions.columns * gridDimensions.rows)).filter { isBlank(line(at: $0, in: slotLines)) })")
        lines.append("continuationIndexes \((0..<(gridDimensions.columns * gridDimensions.rows)).filter { isContinuation(line(at: $0, in: slotLines)) })")
        lines.append("horizontalSections \(horizontalSections.map { sectionText($0, axis: .row) })")
        lines.append("verticalSections \(verticalSections.map { sectionText($0, axis: .column) })")
        lines.append("rectangularComponents \(rectangularComponentDiagnostics(in: parsedGrid, gridDimensions: gridDimensions, acceptedSections: rectangularSections).joined(separator: " | "))")
        lines.append("rectangularSections \(rectangularSections.map { "rows=\($0.minRow)...\($0.maxRow) columns=\($0.minColumn)...\($0.maxColumn) anchors=\($0.footprintAnchors)" })")
        lines.append("horizontalOperationGroup \(operationGroupText(validation.horizontalOperationGroup))")
        lines.append("verticalOperationGroup \(operationGroupText(validation.verticalOperationGroup))")
        lines.append("GE-2.4H.2 SOURCE_GROUPS horizontal=\(operationGroupText(validation.horizontalOperationGroup)) vertical=\(operationGroupText(validation.verticalOperationGroup)) color=cyan")
        lines.append("GE-2.4H.2A SOURCE_GROUPS horizontal=\(operationGroupText(validation.horizontalOperationGroup)) vertical=\(operationGroupText(validation.verticalOperationGroup))")
        lines.append("GE-2.4H.2 MOVEMENT_GROUPS authoritative-horizontal=\(operationGroupText(validation.horizontalOperationGroup)) authoritative-vertical=\(operationGroupText(validation.verticalOperationGroup))")
        lines.append("GE-2.4H.2 DELETION_GROUPS row=\(deletionPlanText(validation.deleteRowPlan)) column=\(deletionPlanText(validation.deleteColumnPlan))")
        let rowScopeSection = rowSection.map { sectionText($0, axis: .column) }
            ?? selectedRectangularSection.map { "rectangular rows=\($0.minRow)...\($0.maxRow) columns=\($0.minColumn)...\($0.maxColumn) anchors=\($0.footprintAnchors)" }
            ?? "complete-grid fallback"
        lines.append("rowScope \(scopeText(rowScope)) section=\(rowScopeSection)")
        lines.append("GE-2.4H DELETE_ROW plan=\(deletionPlanText(validation.deleteRowPlan)) result=\(result.canDeleteRow) reason=\(validation.deleteRowReason)")
        let columnScopeSection = columnSection.map { sectionText($0, axis: .row) }
            ?? selectedRectangularSection.map { "rectangular rows=\($0.minRow)...\($0.maxRow) columns=\($0.minColumn)...\($0.maxColumn) anchors=\($0.footprintAnchors)" }
            ?? "complete-grid fallback"
        lines.append("columnScope \(scopeText(columnScope)) section=\(columnScopeSection)")
        lines.append("GE-2.4H DELETE_COLUMN plan=\(deletionPlanText(validation.deleteColumnPlan)) result=\(result.canDeleteColumn) reason=\(validation.deleteColumnReason)")
        let movementPlans: [(String, GridEditorMovementPlan?)] = [
            ("MOVE_UP", validation.operationEffects.moveUp),
            ("MOVE_DOWN", validation.operationEffects.moveDown),
            ("MOVE_LEFT", validation.operationEffects.moveLeft),
            ("MOVE_RIGHT", validation.operationEffects.moveRight)
        ]
        for (operation, plan) in movementPlans {
            let planText = plan.map(movementPlanText) ?? "unavailable"
            let direction: GridEditorMovementDirection = switch operation {
            case "MOVE_UP": .up
            case "MOVE_DOWN": .down
            case "MOVE_LEFT": .left
            default: .right
            }
            lines.append("\(operation) candidates=\(movementCandidateReason(direction: direction)) plan=\(planText)")
        }
        func commandMovementText(
            _ name: String,
            orientation: GridEditorOperationGroupOrientation,
            plan: GridEditorMovementPlan?
        ) -> String {
            let group = orientation == .horizontal
                ? validation.horizontalOperationGroup
                : validation.verticalOperationGroup
            let source = group.map { operationGroupText($0) } ?? "none(requires-two-footprints)"
            return "command=\(name) sourceOrientation=\(orientation.rawValue) authoritativeSource=\(source) plan=\(plan.map(movementPlanText) ?? "unavailable") available=\(plan != nil)"
        }
        lines.append("[GE-2.4H.4]")
        lines.append(commandMovementText("row up", orientation: .horizontal, plan: validation.operationEffects.moveUp))
        lines.append(commandMovementText("row dn", orientation: .horizontal, plan: validation.operationEffects.moveDown))
        lines.append(commandMovementText("col L", orientation: .vertical, plan: validation.operationEffects.moveLeft))
        lines.append(commandMovementText("col R", orientation: .vertical, plan: validation.operationEffects.moveRight))
        lines.append("[GE-2.4H.6]")
        lines.append("command=row up availability=\(result.canMoveUp) \(movementCandidateReason(direction: .up))")
        lines.append("command=row dn availability=\(result.canMoveDown) \(movementCandidateReason(direction: .down))")
        lines.append("command=col L availability=\(result.canMoveLeft) \(movementCandidateReason(direction: .left))")
        lines.append("command=col R availability=\(result.canMoveRight) \(movementCandidateReason(direction: .right))")
        lines.append("[GE-2.4H.8]")
        lines.append("command=row up \(movementCandidateReason(direction: .up))")
        lines.append("command=row dn \(movementCandidateReason(direction: .down))")
        lines.append("command=col L \(movementCandidateReason(direction: .left))")
        lines.append("command=col R \(movementCandidateReason(direction: .right))")
        func duplicationCandidateText(
            group: GridEditorOperationGroup?,
            orientation: GridEditorOperationGroupOrientation,
            preferred: GridEditorDuplicationDirection,
            fallback: GridEditorDuplicationDirection
        ) -> String {
            guard let group else {
                return "source=none preferred=missing-authoritative-group fallback=missing-authoritative-group selected=none available=false"
            }
            let preferredCandidate = duplicationCandidate(
                group: group,
                orientation: orientation,
                direction: preferred,
                parsedGrid: parsedGrid,
                columns: gridDimensions.columns,
                gridDimensions: gridDimensions
            )
            let fallbackCandidate = duplicationCandidate(
                group: group,
                orientation: orientation,
                direction: fallback,
                parsedGrid: parsedGrid,
                columns: gridDimensions.columns,
                gridDimensions: gridDimensions
            )
            let selected = orientation == .horizontal
                ? validation.duplicateRowPlan
                : validation.duplicateColumnPlan
            let selectedText = selected.map {
                "direction=\($0.direction.rawValue) sourceBounds=rows=\($0.sourceBounds.minRow)...\($0.sourceBounds.maxRow) cols=\($0.sourceBounds.minColumn)...\($0.sourceBounds.maxColumn) destinationBounds=rows=\($0.destinationBounds.minRow)...\($0.destinationBounds.maxRow) cols=\($0.destinationBounds.minColumn)...\($0.destinationBounds.maxColumn) delta=(\($0.rowDelta),\($0.columnDelta)) translated=\($0.translatedFootprints.map(\.anchor)) mapping=\($0.logicalCellMapping.count)"
            } ?? "none"
            func resultText(_ candidate: GridEditorDuplicationCandidate) -> String {
                candidate.plan == nil ? candidate.rejectionReason : "valid"
            }
            return "source=\(operationGroupText(group)) preferredBounds=\(preferredCandidate.plan.map { "rows=\($0.destinationBounds.minRow)...\($0.destinationBounds.maxRow) cols=\($0.destinationBounds.minColumn)...\($0.destinationBounds.maxColumn)" } ?? "unavailable") preferredResult=\(resultText(preferredCandidate)) fallbackBounds=\(fallbackCandidate.plan.map { "rows=\($0.destinationBounds.minRow)...\($0.destinationBounds.maxRow) cols=\($0.destinationBounds.minColumn)...\($0.destinationBounds.maxColumn)" } ?? "unavailable") fallbackResult=\(resultText(fallbackCandidate)) selected=\(selectedText) available=\(selected != nil)"
        }
        lines.append("[GE-2.4I]")
        lines.append("row dup \(duplicationCandidateText(group: validation.horizontalOperationGroup, orientation: .horizontal, preferred: .below, fallback: .above))")
        lines.append("col dup \(duplicationCandidateText(group: validation.verticalOperationGroup, orientation: .vertical, preferred: .right, fallback: .left))")
        lines.append("finalAvailability=\(result) hasAvailableOperations=\(result.hasAvailableOperations) gridEditorEntryEnabled=\(result.hasAvailableOperations)")
        func outlineText(_ bounds: GridEditorLogicalBounds?) -> String {
            guard let bounds else { return "none" }
            return "rows=\(bounds.minRow)...\(bounds.maxRow) cols=\(bounds.minColumn)...\(bounds.maxColumn)"
        }
        lines.append("HORIZONTAL_OUTLINE bounds=\(outlineText(validation.horizontalOutlineBounds))")
        lines.append("VERTICAL_OUTLINE bounds=\(outlineText(validation.verticalOutlineBounds))")
        lines.append("GE-2.4H.2 OUTLINE horizontal=\(outlineText(validation.horizontalOutlineBounds)) vertical=\(outlineText(validation.verticalOutlineBounds)) color=cyan visible=\(validation.horizontalOutlineBounds != nil || validation.verticalOutlineBounds != nil)")
        let horizontalGap = horizontalSpacing.map(String.init) ?? "unprovided"
        let verticalGap = verticalSpacing.map(String.init) ?? "unprovided"
        let protectedParentText = selectedParentSection.map {
            "rows=\($0.minRow)...\($0.maxRow) cols=\($0.minColumn)...\($0.maxColumn)"
        } ?? "none"
        lines.append("GE-2.4H.2A SPACING horizontal=\(horizontalGap) vertical=\(verticalGap) internalOffsetHorizontal=\(horizontalSpacing.map { $0 / 2 } ?? 0) internalOffsetVertical=\(verticalSpacing.map { $0 / 2 } ?? 0) outerEdges=logical-grid-boundaries")
        lines.append("GE-2.4H.2C GROUP_BOUNDARIES horizontal=\(operationGroupText(validation.horizontalOperationGroup)) vertical=\(operationGroupText(validation.verticalOperationGroup)) rowScope=\(scopeText(rowScope)) columnScope=\(scopeText(columnScope)) protectedParent=\(protectedParentText)")
        lines.append("GE-2.4H.2F UNIFIED_LOGICAL_GROUPS horizontal=\(operationGroupText(validation.horizontalOperationGroup)) vertical=\(operationGroupText(validation.verticalOperationGroup)) rowDeletion=\(deletionPlanText(validation.deleteRowPlan)) columnDeletion=\(deletionPlanText(validation.deleteColumnPlan)) horizontalTermination=grid-edge-or-crossing-footprint verticalTermination=grid-edge-or-crossing-footprint genuineSections=horizontal-and-vertical-repeating-sections")
        lines.append("VALIDATOR_RESULT anchor=\(selectedAnchorIndex) canMoveUp=\(result.canMoveUp) canMoveDown=\(result.canMoveDown) canMoveLeft=\(result.canMoveLeft) canMoveRight=\(result.canMoveRight) canDuplicateRow=\(result.canDuplicateRow) canDuplicateColumn=\(result.canDuplicateColumn) canDeleteRow=\(result.canDeleteRow) canDeleteColumn=\(result.canDeleteColumn) hasAvailableOperations=\(result.hasAvailableOperations)")
        return lines.map { "[GE-2.4G] \($0)" }.joined(separator: "\n")
    }
}

struct GridEditorAvailabilityValidator {
    private struct Shape: Equatable {
        let width: Int
        let height: Int
    }

    private struct Footprint: Equatable {
        let anchor: Int
        let row: Int
        let column: Int
        let shape: Shape

        var minRow: Int { row }
        var maxRow: Int { row + shape.height - 1 }
        var minColumn: Int { column }
        var maxColumn: Int { column + shape.width - 1 }

        func indexes(columns: Int) -> Set<Int> {
            var result = Set<Int>()

            for rowOffset in 0..<shape.height {
                for columnOffset in 0..<shape.width {
                    result.insert(anchor + (rowOffset * columns) + columnOffset)
                }
            }

            return result
        }
    }

    private struct GridEditorMovementCandidate {
        let plan: GridEditorMovementPlan?
        let rejectionReason: String
    }

    private struct ParsedGrid {
        let footprints: [Footprint]
        let byAnchor: [Int: Footprint]
        let occupancy: [Int: Int]
    }

    private struct BoundaryPart: Equatable {
        let start: Int
        let span: Int
        let crossSpan: Int
        let offset: Int
    }

    private struct GridSection: Equatable {
        let start: Int
        let end: Int

        var range: ClosedRange<Int> {
            start...end
        }
    }

    private struct RectangularSection: Equatable {
        let minRow: Int
        let maxRow: Int
        let minColumn: Int
        let maxColumn: Int
        let footprintAnchors: [Int]

        var rows: ClosedRange<Int> {
            minRow...maxRow
        }

        var columns: ClosedRange<Int> {
            minColumn...maxColumn
        }
    }

    private struct OperationScope {
        let rows: ClosedRange<Int>
        let columns: ClosedRange<Int>
    }

    private struct DeletionResolution {
        let plan: GridEditorDeletionPlan?
        let reason: String
    }

    private enum OperationAxis {
        case row
        case column
    }

    private static let candidateShapes = [
        Shape(width: 3, height: 3),
        Shape(width: 3, height: 2),
        Shape(width: 2, height: 2),
        Shape(width: 1, height: 3),
        Shape(width: 3, height: 1),
        Shape(width: 1, height: 2),
        Shape(width: 2, height: 1),
        Shape(width: 1, height: 1)
    ]

    static func availability(
        slotLines: [String],
        gridDimensions: GridDimensions,
        selectedAnchorIndex: Int?
    ) -> GridEditorAvailability {
        validationResult(
            slotLines: slotLines,
            gridDimensions: gridDimensions,
            selectedAnchorIndex: selectedAnchorIndex
        ).availability
    }

    static func validationResult(
        slotLines: [String],
        gridDimensions: GridDimensions,
        selectedAnchorIndex: Int?
    ) -> GridEditorValidationResult {
        guard let parsedGrid = parse(
            slotLines: slotLines,
            gridDimensions: gridDimensions
        ),
        let selectedAnchorIndex,
        let selectedFootprint = parsedGrid.byAnchor[selectedAnchorIndex] else {
            return .unavailable
        }

        let horizontalSections = horizontalSections(
            in: parsedGrid,
            gridDimensions: gridDimensions
        )
        let verticalSections = verticalSections(
            in: parsedGrid,
            gridDimensions: gridDimensions
        )
        let rectangularSections = rectangularSections(
            in: parsedGrid,
            gridDimensions: gridDimensions
        )
        let selectedParentSection = protectedRectangularSection(
            containing: selectedFootprint,
            rectangularSections: rectangularSections,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions
        ).map {
            GridEditorLogicalBounds(
                minRow: $0.minRow,
                maxRow: $0.maxRow,
                minColumn: $0.minColumn,
                maxColumn: $0.maxColumn
            )
        }

        guard let rowScope = sourceScope(
            for: selectedFootprint,
            axis: .row,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions,
            horizontalSections: horizontalSections,
            verticalSections: verticalSections,
            rectangularSections: rectangularSections
        ),
        let columnScope = sourceScope(
            for: selectedFootprint,
            axis: .column,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions,
            horizontalSections: horizontalSections,
            verticalSections: verticalSections,
            rectangularSections: rectangularSections
        ) else {
            return .unavailable
        }

        let deleteRowResolution = resolveDeletion(
            selected: selectedFootprint,
            axis: .row,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions,
            horizontalSections: horizontalSections,
            verticalSections: verticalSections,
            parentSectionBounds: selectedParentSection
        )
        let deleteColumnResolution = resolveDeletion(
            selected: selectedFootprint,
            axis: .column,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions,
            horizontalSections: horizontalSections,
            verticalSections: verticalSections,
            parentSectionBounds: selectedParentSection
        )
        let canDeleteRow = canDelete(deleteRowResolution.plan)
        let canDeleteColumn = canDelete(deleteColumnResolution.plan)

        let horizontalOperationGroup = deleteRowResolution.plan.map {
            operationGroup(from: $0, gridDimensions: gridDimensions)
        } ?? operationGroup(
            containing: selectedFootprint,
            orientation: .horizontal,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions,
            parentSectionBounds: selectedParentSection
        )

        let verticalOperationGroup = deleteColumnResolution.plan.map {
            operationGroup(from: $0, gridDimensions: gridDimensions)
        } ?? operationGroup(
            containing: selectedFootprint,
            orientation: .vertical,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions,
            parentSectionBounds: selectedParentSection
        )

        let duplicateRowPlan = duplicationPlan(
            group: horizontalOperationGroup,
            orientation: .horizontal,
            preferredDirection: .below,
            fallbackDirection: .above,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        )
        let duplicateColumnPlan = duplicationPlan(
            group: verticalOperationGroup,
            orientation: .vertical,
            preferredDirection: .right,
            fallbackDirection: .left,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        )

        let moveUpPlan = resolvedMovementPlan(
            direction: .up,
            sourceGroup: horizontalOperationGroup,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions
        )
        let moveDownPlan = resolvedMovementPlan(
            direction: .down,
            sourceGroup: horizontalOperationGroup,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions
        )
        let moveLeftPlan = resolvedMovementPlan(
            direction: .left,
            sourceGroup: verticalOperationGroup,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions
        )
        let moveRightPlan = resolvedMovementPlan(
            direction: .right,
            sourceGroup: verticalOperationGroup,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions
        )

        let canMoveUp = moveUpPlan != nil
        let canMoveDown = moveDownPlan != nil
        let canMoveLeft = moveLeftPlan != nil
        let canMoveRight = moveRightPlan != nil

        let operationAvailability = GridEditorAvailability(
                canMoveUp: canMoveUp,
                canMoveDown: canMoveDown,
                canMoveLeft: canMoveLeft,
                canMoveRight: canMoveRight,
                canDuplicateRow: duplicateRowPlan != nil,
                canDuplicateColumn: duplicateColumnPlan != nil,
                canDeleteRow: canDeleteRow,
                canDeleteColumn: canDeleteColumn
        )

        let operationEffects = GridEditorOperationEffectGeometry(
            moveUp: moveUpPlan,
            moveDown: moveDownPlan,
            moveLeft: moveLeftPlan,
            moveRight: moveRightPlan
        )

        let resolvedSectionGeometry = sectionGeometry(
            selected: selectedFootprint,
            rowScope: rowScope,
            columnScope: columnScope,
            horizontalSections: horizontalSections,
            verticalSections: verticalSections,
            rectangularSections: rectangularSections,
            gridDimensions: gridDimensions
        )
        let horizontalOutlineBounds = directionalOutlineBounds(
            group: horizontalOperationGroup
        )
        let verticalOutlineBounds = directionalOutlineBounds(
            group: verticalOperationGroup
        )

        return GridEditorValidationResult(
            availability: operationAvailability,
            sectionGeometry: resolvedSectionGeometry,
            horizontalOperationGroup: horizontalOperationGroup,
            verticalOperationGroup: verticalOperationGroup,
            duplicateRowPlan: duplicateRowPlan,
            duplicateColumnPlan: duplicateColumnPlan,
            deleteRowPlan: deleteRowResolution.plan,
            deleteColumnPlan: deleteColumnResolution.plan,
            deleteRowReason: deleteRowResolution.reason,
            deleteColumnReason: deleteColumnResolution.reason,
            operationEffects: operationEffects,
            horizontalOutlineBounds: horizontalOutlineBounds,
            verticalOutlineBounds: verticalOutlineBounds,
            outlineBounds: horizontalOutlineBounds == verticalOutlineBounds
                ? horizontalOutlineBounds
                : nil
        )
    }

    private static func directionalOutlineBounds(
        group: GridEditorOperationGroup?
    ) -> GridEditorLogicalBounds? {
        group?.bounds
    }

    private static func footprints(
        for group: GridEditorOperationGroup,
        parsedGrid: ParsedGrid
    ) -> [Footprint]? {
        let members = group.memberFootprints.compactMap { parsedGrid.byAnchor[$0.anchor] }
        guard members.count == group.memberFootprints.count,
              Set(members.map(\.anchor)).count == group.memberFootprints.count else {
            return nil
        }

        return members.sorted { $0.anchor < $1.anchor }
    }

    private static func operationScopeBounds(
        scope: OperationScope,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> [GridEditorLogicalBounds] {
        guard let source = footprints(in: scope, parsedGrid: parsedGrid),
              !source.isEmpty else {
            return [logicalBounds(scope)]
        }

        return [footprintBounds(source, gridDimensions: gridDimensions) ?? logicalBounds(scope)]
    }

    private static func resolvedMovementPlan(
        direction: GridEditorMovementDirection,
        sourceGroup: GridEditorOperationGroup?,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> GridEditorMovementPlan? {
        guard let sourceGroup,
              sourceGroup.memberFootprints.count > 1,
              let group = footprints(for: sourceGroup, parsedGrid: parsedGrid) else {
            return nil
        }

        let rowDelta = direction == .up ? -1 : direction == .down ? 1 : 0
        let columnDelta = direction == .left ? -1 : direction == .right ? 1 : 0

        let translationCandidate = translationMovementPlan(
               direction: direction,
               group: group,
               logicalSourceBounds: sourceGroup.logicalBounds,
               rowDelta: rowDelta,
               columnDelta: columnDelta,
               parsedGrid: parsedGrid,
               gridDimensions: gridDimensions
           )
        if let plan = translationCandidate.plan {
            return plan
        }

        return exchangeMovementPlan(
            direction: direction,
            scope: OperationScope(
                rows: sourceGroup.logicalBounds.minRow...sourceGroup.logicalBounds.maxRow,
                columns: sourceGroup.logicalBounds.minColumn...sourceGroup.logicalBounds.maxColumn
            ),
            sourceGroup: group,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        ).plan
    }

    private static func operationGroup(
        containing selected: Footprint,
        orientation: GridEditorOperationGroupOrientation,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions,
        parentSectionBounds: GridEditorLogicalBounds?
    ) -> GridEditorOperationGroup? {
        guard let members = operationGroupFootprints(
            containing: selected,
            orientation: orientation,
            parsedGrid: parsedGrid
        ),
        let bounds = footprintBounds(members, gridDimensions: gridDimensions) else {
            return nil
        }

        let memberGeometry = members.map {
            footprintGeometry($0, columns: gridDimensions.columns)
        }
        let occupiedBounds = bounds
        let logicalBounds = completeLogicalBounds(
            occupiedBounds: occupiedBounds,
            orientation: orientation,
            members: members,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions
        )

        return GridEditorOperationGroup(
            orientation: orientation,
            selectedAnchor: selected.anchor,
            memberFootprints: memberGeometry,
            occupiedBounds: occupiedBounds,
            logicalBounds: logicalBounds,
            occupiedIndexes: memberGeometry
                .flatMap(\.occupiedIndexes)
                .sorted(),
            logicalIndexes: logicalIndexes(
                in: logicalBounds,
                columns: gridDimensions.columns
            ),
            parentSectionBounds: parentSectionBounds
        )
    }

    private static func operationGroup(
        from plan: GridEditorDeletionPlan,
        gridDimensions: GridDimensions
    ) -> GridEditorOperationGroup {
        let occupiedBounds = GridEditorLogicalBounds(
            minRow: plan.memberFootprints.map(\.minRow).min() ?? plan.bounds.minRow,
            maxRow: plan.memberFootprints.map(\.maxRow).max() ?? plan.bounds.maxRow,
            minColumn: plan.memberFootprints.map(\.minColumn).min() ?? plan.bounds.minColumn,
            maxColumn: plan.memberFootprints.map(\.maxColumn).max() ?? plan.bounds.maxColumn
        )
        let logicalBounds = plan.bounds
        return GridEditorOperationGroup(
            orientation: plan.orientation,
            selectedAnchor: plan.selectedAnchor,
            memberFootprints: plan.memberFootprints,
            occupiedBounds: occupiedBounds,
            logicalBounds: logicalBounds,
            occupiedIndexes: plan.affectedIndexes,
            logicalIndexes: logicalIndexes(
                in: logicalBounds,
                columns: gridDimensions.columns
            ),
            parentSectionBounds: plan.parentSectionBounds
        )
    }

    // MARK: - BM:🅱️ GE 2.4H.2A Logical Group Extent
    // Occupied bounds describe only complete button footprints. Logical bounds additionally
    // retain blank cells so a future operation preserves the group's relative layout.
    // The movement axis reaches the grid edge unless a complete footprint crosses the
    // selected band. The perpendicular axis remains the selected footprint span, so an
    // incompatible footprint is never partially included.
    private static func completeLogicalBounds(
        occupiedBounds: GridEditorLogicalBounds,
        orientation: GridEditorOperationGroupOrientation,
        members: [Footprint],
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> GridEditorLogicalBounds {
        let memberAnchors = Set(members.map(\.anchor))

        switch orientation {
        case .horizontal:
            var minColumn = 0
            var maxColumn = gridDimensions.columns - 1

            for footprint in parsedGrid.footprints where !memberAnchors.contains(footprint.anchor) {
                let overlapsRowBand = footprint.minRow <= occupiedBounds.maxRow &&
                    footprint.maxRow >= occupiedBounds.minRow
                guard overlapsRowBand else { continue }

                if footprint.maxColumn < occupiedBounds.minColumn {
                    minColumn = max(minColumn, footprint.maxColumn + 1)
                } else if footprint.minColumn > occupiedBounds.maxColumn {
                    maxColumn = min(maxColumn, footprint.minColumn - 1)
                }
            }

            return GridEditorLogicalBounds(
                minRow: occupiedBounds.minRow,
                maxRow: occupiedBounds.maxRow,
                minColumn: minColumn,
                maxColumn: maxColumn
            )
        case .vertical:
            var minRow = 0
            var maxRow = gridDimensions.rows - 1

            for footprint in parsedGrid.footprints where !memberAnchors.contains(footprint.anchor) {
                let overlapsColumnBand = footprint.minColumn <= occupiedBounds.maxColumn &&
                    footprint.maxColumn >= occupiedBounds.minColumn
                guard overlapsColumnBand else { continue }

                if footprint.maxRow < occupiedBounds.minRow {
                    minRow = max(minRow, footprint.maxRow + 1)
                } else if footprint.minRow > occupiedBounds.maxRow {
                    maxRow = min(maxRow, footprint.minRow - 1)
                }
            }

            return GridEditorLogicalBounds(
                minRow: minRow,
                maxRow: maxRow,
                minColumn: occupiedBounds.minColumn,
                maxColumn: occupiedBounds.maxColumn
            )
        }
    }

    private static func logicalIndexes(
        in bounds: GridEditorLogicalBounds,
        columns: Int
    ) -> [Int] {
        (bounds.minRow...bounds.maxRow)
            .flatMap { row in
                (bounds.minColumn...bounds.maxColumn)
                    .map { column in (row * columns) + column }
            }
    }

    private static func operationGroupFootprints(
        containing selected: Footprint,
        orientation: GridEditorOperationGroupOrientation,
        parsedGrid: ParsedGrid
    ) -> [Footprint]? {
        switch orientation {
        case .horizontal:
            let candidates = parsedGrid.footprints.filter {
                $0.minRow == selected.minRow &&
                $0.maxRow == selected.maxRow
            }
            return logicalHorizontalGroup(
                containing: selected,
                candidates: candidates
            )
        case .vertical:
            let candidates = parsedGrid.footprints.filter {
                $0.minColumn == selected.minColumn &&
                $0.maxColumn == selected.maxColumn
            }
            return logicalVerticalGroup(
                containing: selected,
                candidates: candidates
            )
        }
    }

    private static func horizontalMovementGroup(
        containing selected: Footprint,
        parsedGrid: ParsedGrid
    ) -> [Footprint]? {
        let candidates = parsedGrid.footprints.filter {
            $0.minRow == selected.minRow &&
            $0.maxRow == selected.maxRow
        }
        return contiguousHorizontalGroup(containing: selected, candidates: candidates)
    }

    private static func verticalMovementGroup(
        containing selected: Footprint,
        parsedGrid: ParsedGrid
    ) -> [Footprint]? {
        let candidates = parsedGrid.footprints.filter {
            $0.minColumn == selected.minColumn &&
            $0.maxColumn == selected.maxColumn
        }
        return contiguousVerticalGroup(containing: selected, candidates: candidates)
    }

    private static func logicalHorizontalGroup(
        containing selected: Footprint,
        candidates: [Footprint]
    ) -> [Footprint]? {
        // Candidates already have the selected footprint's complete row span.
        // Blank columns do not terminate a logical group; only complete-footprint
        // membership and the minimum two-button rule determine the group.
        let group = candidates.sorted { $0.anchor < $1.anchor }

        guard group.count > 1 else {
            return nil
        }

        return group
    }

    private static func logicalVerticalGroup(
        containing selected: Footprint,
        candidates: [Footprint]
    ) -> [Footprint]? {
        // Candidates already have the selected footprint's complete column span.
        // Blank rows do not terminate a logical group; crossing footprints are
        // excluded because they cannot satisfy this complete-span filter.
        let group = candidates.sorted { $0.anchor < $1.anchor }

        guard group.count > 1 else {
            return nil
        }

        return group
    }

    private static func contiguousHorizontalGroup(
        containing selected: Footprint,
        candidates: [Footprint]
    ) -> [Footprint]? {
        var group = [selected]
        var minColumn = selected.minColumn
        var maxColumn = selected.maxColumn

        while true {
            let neighbors = candidates.filter {
                !group.contains($0) &&
                ($0.maxColumn == minColumn - 1 || $0.minColumn == maxColumn + 1)
            }

            guard !neighbors.isEmpty else { break }

            group.append(contentsOf: neighbors)
            minColumn = min(minColumn, neighbors.map(\.minColumn).min() ?? minColumn)
            maxColumn = max(maxColumn, neighbors.map(\.maxColumn).max() ?? maxColumn)
        }

        guard group.count > 1 else { return nil }
        return group.sorted { $0.anchor < $1.anchor }
    }

    private static func contiguousVerticalGroup(
        containing selected: Footprint,
        candidates: [Footprint]
    ) -> [Footprint]? {
        var group = [selected]
        var minRow = selected.minRow
        var maxRow = selected.maxRow

        while true {
            let neighbors = candidates.filter {
                !group.contains($0) &&
                ($0.maxRow == minRow - 1 || $0.minRow == maxRow + 1)
            }

            guard !neighbors.isEmpty else { break }

            group.append(contentsOf: neighbors)
            minRow = min(minRow, neighbors.map(\.minRow).min() ?? minRow)
            maxRow = max(maxRow, neighbors.map(\.maxRow).max() ?? maxRow)
        }

        guard group.count > 1 else { return nil }
        return group.sorted { $0.anchor < $1.anchor }
    }

    private static func translationMovementPlan(
        direction: GridEditorMovementDirection,
        group: [Footprint],
        logicalSourceBounds: GridEditorLogicalBounds,
        rowDelta: Int,
        columnDelta: Int,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> GridEditorMovementCandidate {
        guard group.count > 1 else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "insufficient-source-membership"
            )
        }

        guard let logicalDestinationBounds = translatedLogicalBounds(
            logicalSourceBounds,
            rowDelta: rowDelta,
            columnDelta: columnDelta,
            gridDimensions: gridDimensions
        ) else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "grid-boundary"
            )
        }

        guard let translated = translatedFootprints(
            group,
            rowDelta: rowDelta,
            columnDelta: columnDelta,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        ) else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "invalid-forward-translation(boundary-or-footprint-overflow)"
            )
        }

        let sourceIndexes = Set(group.flatMap { $0.indexes(columns: gridDimensions.columns) })
        let translatedIndexes = Set(translated.flatMap { $0.indexes(columns: gridDimensions.columns) })
        let sourceAnchors = Set(group.map(\.anchor))

        guard translatedIndexes.allSatisfy({ index in
            guard let occupiedAnchor = parsedGrid.occupancy[index] else {
                return true
            }

            return sourceAnchors.contains(occupiedAnchor)
        }) else {
            let blockingAnchor = translatedIndexes.compactMap { parsedGrid.occupancy[$0] }
                .first(where: { !sourceAnchors.contains($0) })
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "occupied-translation-destination(anchor-\(blockingAnchor.map(String.init) ?? "unknown"))"
            )
        }

        guard logicalIndexes(
            in: logicalDestinationBounds,
            columns: gridDimensions.columns
        ).allSatisfy({ index in
            guard let occupiedAnchor = parsedGrid.occupancy[index] else {
                return true
            }
            return sourceAnchors.contains(occupiedAnchor)
        }) else {
            let blockingAnchor = logicalIndexes(
                in: logicalDestinationBounds,
                columns: gridDimensions.columns
            ).compactMap { parsedGrid.occupancy[$0] }
                .first(where: { !sourceAnchors.contains($0) })
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "occupied-logical-destination(anchor-\(blockingAnchor.map(String.init) ?? "unknown"))"
            )
        }

        guard let sourceBounds = footprintBounds(group, gridDimensions: gridDimensions),
              let destinationBounds = footprintBounds(translated, gridDimensions: gridDimensions) else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "invalid-forward-translation(empty-footprint-bounds)"
            )
        }

        return GridEditorMovementCandidate(
            plan: GridEditorMovementPlan(
            direction: direction,
            type: .translation,
            sourceFootprints: group.map {
                footprintGeometry($0, columns: gridDimensions.columns)
            },
            translatedFootprints: translated.map {
                footprintGeometry($0, columns: gridDimensions.columns)
            },
            reverseTranslatedFootprints: [],
            occupiedExchangeDestinationFootprints: [],
            sourceBounds: sourceBounds,
            destinationBounds: destinationBounds,
            sourceLogicalBounds: logicalSourceBounds,
            destinationLogicalBounds: logicalDestinationBounds,
            rowDelta: rowDelta,
            columnDelta: columnDelta,
            newlyOccupiedIndexes: translatedIndexes.subtracting(sourceIndexes).sorted(),
            exchangePartnerFootprints: [],
            translatedExchangePartnerFootprints: [],
            exchangePartnerBounds: nil,
            finalSourceBounds: logicalDestinationBounds,
            finalPartnerBounds: nil,
            combinedAffectedBounds: nil,
            partnerRowDelta: 0,
            partnerColumnDelta: 0,
            logicalCellMapping: []
            ),
            rejectionReason: "valid"
        )
    }

    private static func exchangeMovementPlan(
        direction: GridEditorMovementDirection,
        scope: OperationScope,
        sourceGroup: [Footprint]? = nil,
        parsedGrid: ParsedGrid,
        columns: Int,
        gridDimensions: GridDimensions
    ) -> GridEditorMovementCandidate {
        let source = sourceGroup ?? footprints(in: scope, parsedGrid: parsedGrid)
        guard let source else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "missing-source-footprints"
            )
        }
        guard !source.isEmpty else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "missing-source-footprints"
            )
        }
        guard source.count > 1 else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "insufficient-source-membership"
            )
        }
        let equalDelta = exchangeDelta(
            direction: direction,
            sourceScope: scope,
            partnerScope: scope
        )

        if let equalDestinationScope = translatedScope(
            scope,
            rowDelta: equalDelta.sourceRowDelta,
            columnDelta: equalDelta.sourceColumnDelta,
            gridDimensions: gridDimensions
        ) {
            let equalCandidate = makeExchangeMovementPlan(
                direction: direction,
                sourceScope: scope,
                destinationScope: equalDestinationScope,
                source: source,
                parsedGrid: parsedGrid,
                columns: columns,
                gridDimensions: gridDimensions,
                sourceRowDelta: equalDelta.sourceRowDelta,
                sourceColumnDelta: equalDelta.sourceColumnDelta,
                partnerRowDelta: equalDelta.partnerRowDelta,
                partnerColumnDelta: equalDelta.partnerColumnDelta,
                rejectionLabel: "equal-band"
            )
            if equalCandidate.plan != nil {
                return equalCandidate
            }
        }

        let unequalCandidates = adjacentExchangeScopes(
            sourceScope: scope,
            direction: direction,
            parsedGrid: parsedGrid,
            gridDimensions: gridDimensions
        )

        guard let unequalDestinationScope = unequalCandidates.first else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "no-adjacent-exchange-partner"
            )
        }

        let unequalDelta = exchangeDelta(
            direction: direction,
            sourceScope: scope,
            partnerScope: unequalDestinationScope
        )
        return makeExchangeMovementPlan(
            direction: direction,
            sourceScope: scope,
            destinationScope: unequalDestinationScope,
            source: source,
            parsedGrid: parsedGrid,
            columns: columns,
            gridDimensions: gridDimensions,
            sourceRowDelta: unequalDelta.sourceRowDelta,
            sourceColumnDelta: unequalDelta.sourceColumnDelta,
            partnerRowDelta: unequalDelta.partnerRowDelta,
            partnerColumnDelta: unequalDelta.partnerColumnDelta,
            rejectionLabel: "unequal-band"
        )
    }

    private static func makeExchangeMovementPlan(
        direction: GridEditorMovementDirection,
        sourceScope: OperationScope,
        destinationScope: OperationScope,
        source: [Footprint],
        parsedGrid: ParsedGrid,
        columns: Int,
        gridDimensions: GridDimensions,
        sourceRowDelta: Int,
        sourceColumnDelta: Int,
        partnerRowDelta: Int,
        partnerColumnDelta: Int,
        rejectionLabel: String
    ) -> GridEditorMovementCandidate {
        let destination = footprints(in: destinationScope, parsedGrid: parsedGrid)
        guard let destination else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "crossing-footprint-or-incomplete-destination"
            )
        }
        guard scopesAreDisjoint(sourceScope, destinationScope) else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "overlapping-exchange-bands"
            )
        }
        let perpendicularDimensionsMatch = direction == .left || direction == .right
            ? sourceScope.rows.count == destinationScope.rows.count
            : sourceScope.columns.count == destinationScope.columns.count
        guard perpendicularDimensionsMatch else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "invalid-perpendicular-band-dimensions"
            )
        }
        if !destination.isEmpty,
           !compatibleExchange(
               source: source,
               destination: destination,
               sourceScope: sourceScope,
               destinationScope: destinationScope,
               parsedGrid: parsedGrid,
               columns: columns
           ) {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "exchange-compatibility-rejected"
            )
        }
        guard let sourceBounds = footprintBounds(source, gridDimensions: gridDimensions) else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "invalid-source-footprint-bounds"
            )
        }
        guard let translated = translatedFootprints(
            source,
            rowDelta: sourceRowDelta,
            columnDelta: sourceColumnDelta,
            columns: columns,
            gridDimensions: gridDimensions
        ),
        let reverseTranslated = translatedFootprints(
            destination,
            rowDelta: partnerRowDelta,
            columnDelta: partnerColumnDelta,
            columns: columns,
            gridDimensions: gridDimensions
        ) else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "invalid-forward-or-reverse-translation"
            )
        }
        guard let finalSourceScope = translatedScope(
            sourceScope,
            rowDelta: sourceRowDelta,
            columnDelta: sourceColumnDelta,
            gridDimensions: gridDimensions
        ),
        let finalPartnerScope = translatedScope(
            destinationScope,
            rowDelta: partnerRowDelta,
            columnDelta: partnerColumnDelta,
            gridDimensions: gridDimensions
        ),
        scopesAreDisjoint(finalSourceScope, finalPartnerScope),
        footprintsFitWithinScope(translated, scope: finalSourceScope),
        footprintsFitWithinScope(reverseTranslated, scope: finalPartnerScope) else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "translated-footprint-outside-final-band"
            )
        }
        guard let mapping = logicalCellMapping(
            sourceScope: sourceScope,
            destinationScope: destinationScope,
            sourceRowDelta: sourceRowDelta,
            sourceColumnDelta: sourceColumnDelta,
            partnerRowDelta: partnerRowDelta,
            partnerColumnDelta: partnerColumnDelta,
            columns: columns
        ) else {
            return GridEditorMovementCandidate(
                plan: nil,
                rejectionReason: "invalid-logical-cell-mapping"
            )
        }

        let sourceLogicalBounds = logicalBounds(sourceScope)
        let destinationLogicalBounds = logicalBounds(destinationScope)
        let combinedBounds = combinedBounds(sourceLogicalBounds, destinationLogicalBounds)
        let destinationReason = destination.isEmpty ? "blank-destination" : "occupied-band"

        return GridEditorMovementCandidate(
            plan: GridEditorMovementPlan(
                direction: direction,
                type: .exchange,
                sourceFootprints: source.map { footprintGeometry($0, columns: columns) },
                translatedFootprints: translated.map { footprintGeometry($0, columns: columns) },
                reverseTranslatedFootprints: reverseTranslated.map { footprintGeometry($0, columns: columns) },
                occupiedExchangeDestinationFootprints: destination.map { footprintGeometry($0, columns: columns) },
                sourceBounds: sourceBounds,
                destinationBounds: destinationLogicalBounds,
                sourceLogicalBounds: sourceLogicalBounds,
                destinationLogicalBounds: destinationLogicalBounds,
                rowDelta: sourceRowDelta,
                columnDelta: sourceColumnDelta,
                newlyOccupiedIndexes: [],
                exchangePartnerFootprints: destination.map { footprintGeometry($0, columns: columns) },
                translatedExchangePartnerFootprints: reverseTranslated.map { footprintGeometry($0, columns: columns) },
                exchangePartnerBounds: destinationLogicalBounds,
                finalSourceBounds: logicalBounds(finalSourceScope),
                finalPartnerBounds: logicalBounds(finalPartnerScope),
                combinedAffectedBounds: combinedBounds,
                partnerRowDelta: partnerRowDelta,
                partnerColumnDelta: partnerColumnDelta,
                logicalCellMapping: mapping
            ),
            rejectionReason: "valid(\(rejectionLabel),\(destinationReason))"
        )
    }

    private static func adjacentExchangeScopes(
        sourceScope: OperationScope,
        direction: GridEditorMovementDirection,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> [OperationScope] {
        let sourceAxisStart: Int
        let sourceAxisEnd: Int
        let gridAxisEnd: Int
        let candidates: [Int]
        let isHorizontalAxis = direction == .left || direction == .right

        if isHorizontalAxis {
            sourceAxisStart = sourceScope.columns.lowerBound
            sourceAxisEnd = sourceScope.columns.upperBound
            gridAxisEnd = gridDimensions.columns - 1
            candidates = parsedGrid.footprints.compactMap { footprint in
                guard footprint.minRow <= sourceScope.rows.upperBound,
                      footprint.maxRow >= sourceScope.rows.lowerBound else {
                    return nil
                }
                return direction == .left ? footprint.minColumn : footprint.maxColumn
            }
        } else {
            sourceAxisStart = sourceScope.rows.lowerBound
            sourceAxisEnd = sourceScope.rows.upperBound
            gridAxisEnd = gridDimensions.rows - 1
            candidates = parsedGrid.footprints.compactMap { footprint in
                guard footprint.minColumn <= sourceScope.columns.upperBound,
                      footprint.maxColumn >= sourceScope.columns.lowerBound else {
                    return nil
                }
                return direction == .up ? footprint.minRow : footprint.maxRow
            }
        }

        let frontier = direction == .left || direction == .up
            ? sourceAxisStart - 1
            : sourceAxisEnd + 1
        guard frontier >= 0, frontier <= gridAxisEnd else {
            return []
        }

        let boundaryCandidates: Set<Int>
        if direction == .left || direction == .up {
            boundaryCandidates = Set([0] + candidates.filter { $0 <= frontier })
                .filter { $0 <= frontier }
        } else {
            boundaryCandidates = Set([gridAxisEnd] + candidates.filter { $0 >= frontier })
                .filter { $0 >= frontier }
        }

        let scopes = boundaryCandidates.compactMap { boundary -> (scope: OperationScope, memberCount: Int)? in
            let candidate: OperationScope
            if isHorizontalAxis {
                candidate = direction == .left
                    ? OperationScope(rows: sourceScope.rows, columns: boundary...frontier)
                    : OperationScope(rows: sourceScope.rows, columns: frontier...boundary)
            } else {
                candidate = direction == .up
                    ? OperationScope(rows: boundary...frontier, columns: sourceScope.columns)
                    : OperationScope(rows: frontier...boundary, columns: sourceScope.columns)
            }

            let sourceAxisDimension = sourceAxisEnd - sourceAxisStart + 1
            let candidateAxisDimension = isHorizontalAxis
                ? candidate.columns.count
                : candidate.rows.count
            guard candidateAxisDimension != sourceAxisDimension,
                  !candidate.rows.isEmpty,
                  !candidate.columns.isEmpty,
                  let destination = footprints(in: candidate, parsedGrid: parsedGrid),
                  !destination.isEmpty else {
                return nil
            }

            return (scope: candidate, memberCount: destination.count)
        }

        let multiMemberScopes = scopes.filter { $0.memberCount > 1 }
        let consideredScopes = multiMemberScopes.isEmpty ? scopes : multiMemberScopes

        if direction == .left || direction == .up {
            return consideredScopes.sorted {
                let lhs = isHorizontalAxis ? $0.scope.columns.lowerBound : $0.scope.rows.lowerBound
                let rhs = isHorizontalAxis ? $1.scope.columns.lowerBound : $1.scope.rows.lowerBound
                return lhs > rhs
            }.prefix(1).map(\.scope)
        }

        return consideredScopes.sorted {
            let lhs = isHorizontalAxis ? $0.scope.columns.upperBound : $0.scope.rows.upperBound
            let rhs = isHorizontalAxis ? $1.scope.columns.upperBound : $1.scope.rows.upperBound
            return lhs < rhs
        }.prefix(1).map(\.scope)
    }

    private static func exchangeDelta(
        direction: GridEditorMovementDirection,
        sourceScope: OperationScope,
        partnerScope: OperationScope
    ) -> (sourceRowDelta: Int, sourceColumnDelta: Int, partnerRowDelta: Int, partnerColumnDelta: Int) {
        switch direction {
        case .up:
            return (-partnerScope.rows.count, 0, sourceScope.rows.count, 0)
        case .down:
            return (partnerScope.rows.count, 0, -sourceScope.rows.count, 0)
        case .left:
            return (0, -partnerScope.columns.count, 0, sourceScope.columns.count)
        case .right:
            return (0, partnerScope.columns.count, 0, -sourceScope.columns.count)
        }
    }

    private static func footprintsFitWithinScope(
        _ footprints: [Footprint],
        scope: OperationScope
    ) -> Bool {
        footprints.allSatisfy {
            $0.minRow >= scope.rows.lowerBound &&
            $0.maxRow <= scope.rows.upperBound &&
            $0.minColumn >= scope.columns.lowerBound &&
            $0.maxColumn <= scope.columns.upperBound
        }
    }

    private static func logicalCellMapping(
        sourceScope: OperationScope,
        destinationScope: OperationScope,
        sourceRowDelta: Int,
        sourceColumnDelta: Int,
        partnerRowDelta: Int,
        partnerColumnDelta: Int,
        columns: Int
    ) -> [GridEditorLogicalCellMapping]? {
        let sourceIndexes = Set(logicalIndexes(in: logicalBounds(sourceScope), columns: columns))
        let destinationIndexes = Set(logicalIndexes(in: logicalBounds(destinationScope), columns: columns))
        let translatedSource = translatedLogicalIndexes(
            in: sourceScope,
            rowDelta: sourceRowDelta,
            columnDelta: sourceColumnDelta,
            columns: columns
        )
        let translatedPartner = translatedLogicalIndexes(
            in: destinationScope,
            rowDelta: partnerRowDelta,
            columnDelta: partnerColumnDelta,
            columns: columns
        )

        let originalIndexes = sourceIndexes.union(destinationIndexes)
        let finalIndexes = translatedSource.union(translatedPartner)
        guard sourceIndexes.isDisjoint(with: destinationIndexes),
              translatedSource.isDisjoint(with: translatedPartner),
              finalIndexes == originalIndexes else {
            return nil
        }

        let sourceMapping = sourceIndexes.sorted().map { index in
            GridEditorLogicalCellMapping(
                originalIndex: index,
                finalIndex: translatedIndex(
                    index,
                    rowDelta: sourceRowDelta,
                    columnDelta: sourceColumnDelta,
                    columns: columns
                )
            )
        }
        let partnerMapping = destinationIndexes.sorted().map { index in
            GridEditorLogicalCellMapping(
                originalIndex: index,
                finalIndex: translatedIndex(
                    index,
                    rowDelta: partnerRowDelta,
                    columnDelta: partnerColumnDelta,
                    columns: columns
                )
            )
        }
        let mapping = sourceMapping + partnerMapping
        guard Set(mapping.map(\.originalIndex)).count == mapping.count,
              Set(mapping.map(\.finalIndex)).count == mapping.count else {
            return nil
        }
        return mapping
    }

    private static func translatedLogicalIndexes(
        in scope: OperationScope,
        rowDelta: Int,
        columnDelta: Int,
        columns: Int
    ) -> Set<Int> {
        Set(scope.rows.flatMap { row in
            scope.columns.map { column in
                ((row + rowDelta) * columns) + column + columnDelta
            }
        })
    }

    private static func translatedIndex(
        _ index: Int,
        rowDelta: Int,
        columnDelta: Int,
        columns: Int
    ) -> Int {
        ((index / columns) + rowDelta) * columns + (index % columns) + columnDelta
    }

    private static func combinedBounds(
        _ lhs: GridEditorLogicalBounds,
        _ rhs: GridEditorLogicalBounds
    ) -> GridEditorLogicalBounds {
        GridEditorLogicalBounds(
            minRow: min(lhs.minRow, rhs.minRow),
            maxRow: max(lhs.maxRow, rhs.maxRow),
            minColumn: min(lhs.minColumn, rhs.minColumn),
            maxColumn: max(lhs.maxColumn, rhs.maxColumn)
        )
    }

    private static func footprintGeometry(
        _ footprint: Footprint,
        columns: Int
    ) -> GridEditorFootprintGeometry {
        GridEditorFootprintGeometry(
            anchor: footprint.anchor,
            minRow: footprint.minRow,
            maxRow: footprint.maxRow,
            minColumn: footprint.minColumn,
            maxColumn: footprint.maxColumn,
            width: footprint.shape.width,
            height: footprint.shape.height,
            occupiedIndexes: footprint.indexes(columns: columns).sorted()
        )
    }

    private static func footprintBounds(
        _ footprints: [Footprint],
        gridDimensions: GridDimensions
    ) -> GridEditorLogicalBounds? {
        guard !footprints.isEmpty else {
            return nil
        }

        return GridEditorLogicalBounds(
            minRow: max(0, footprints.map(\.minRow).min() ?? 0),
            maxRow: min(gridDimensions.rows - 1, footprints.map(\.maxRow).max() ?? 0),
            minColumn: max(0, footprints.map(\.minColumn).min() ?? 0),
            maxColumn: min(gridDimensions.columns - 1, footprints.map(\.maxColumn).max() ?? 0)
        )
    }

    private static func translatedLogicalBounds(
        _ bounds: GridEditorLogicalBounds,
        rowDelta: Int,
        columnDelta: Int,
        gridDimensions: GridDimensions
    ) -> GridEditorLogicalBounds? {
        let minRow = bounds.minRow + rowDelta
        let maxRow = bounds.maxRow + rowDelta
        let minColumn = bounds.minColumn + columnDelta
        let maxColumn = bounds.maxColumn + columnDelta

        guard minRow >= 0,
              minColumn >= 0,
              maxRow < gridDimensions.rows,
              maxColumn < gridDimensions.columns else {
            return nil
        }

        return GridEditorLogicalBounds(
            minRow: minRow,
            maxRow: maxRow,
            minColumn: minColumn,
            maxColumn: maxColumn
        )
    }

    private static func contains(
        _ container: GridEditorLogicalBounds,
        _ contained: GridEditorLogicalBounds
    ) -> Bool {
        container.minRow <= contained.minRow &&
        container.maxRow >= contained.maxRow &&
        container.minColumn <= contained.minColumn &&
        container.maxColumn >= contained.maxColumn
    }

    private static func boundingBounds(
        _ bounds: [GridEditorLogicalBounds],
        gridDimensions: GridDimensions
    ) -> GridEditorLogicalBounds? {
        guard !bounds.isEmpty else {
            return nil
        }

        return GridEditorLogicalBounds(
            minRow: max(0, bounds.map(\.minRow).min() ?? 0),
            maxRow: min(gridDimensions.rows - 1, bounds.map(\.maxRow).max() ?? 0),
            minColumn: max(0, bounds.map(\.minColumn).min() ?? 0),
            maxColumn: min(gridDimensions.columns - 1, bounds.map(\.maxColumn).max() ?? 0)
        )
    }

    private static func parse(
        slotLines: [String],
        gridDimensions: GridDimensions
    ) -> ParsedGrid? {
        let columns = gridDimensions.columns
        let rows = gridDimensions.rows

        guard columns > 0, rows > 0 else {
            return nil
        }

        let cellCount = columns * rows
        var claimedIndexes = Set<Int>()
        var footprints: [Footprint] = []

        for index in 0..<cellCount {
            let line = line(at: index, in: slotLines)

            guard !isBlank(line),
                  !isContinuation(line),
                  !claimedIndexes.contains(index) else {
                continue
            }

            guard let shape = inferredShape(
                startingAt: index,
                slotLines: slotLines,
                gridDimensions: gridDimensions,
                claimedIndexes: claimedIndexes
            ) else {
                return nil
            }

            let footprint = Footprint(
                anchor: index,
                row: index / columns,
                column: index % columns,
                shape: shape
            )
            let indexes = footprint.indexes(columns: columns)

            guard indexes.allSatisfy({ $0 >= 0 && $0 < cellCount }),
                  claimedIndexes.isDisjoint(with: indexes) else {
                return nil
            }

            claimedIndexes.formUnion(indexes)
            footprints.append(footprint)
        }

        for index in 0..<cellCount {
            if isContinuation(line(at: index, in: slotLines)),
               !claimedIndexes.contains(index) {
                return nil
            }
        }

        let byAnchor = Dictionary(uniqueKeysWithValues: footprints.map { ($0.anchor, $0) })
        var occupancy: [Int: Int] = [:]

        for footprint in footprints {
            for index in footprint.indexes(columns: columns) {
                guard occupancy[index] == nil else {
                    return nil
                }

                occupancy[index] = footprint.anchor
            }
        }

        return ParsedGrid(
            footprints: footprints,
            byAnchor: byAnchor,
            occupancy: occupancy
        )
    }

    private static func inferredShape(
        startingAt index: Int,
        slotLines: [String],
        gridDimensions: GridDimensions,
        claimedIndexes: Set<Int>
    ) -> Shape? {
        for shape in candidateShapes where fits(
            shape,
            startingAt: index,
            gridDimensions: gridDimensions
        ) {
            let assignments = continuationAssignments(
                startingAt: index,
                shape: shape,
                columns: gridDimensions.columns
            )

            let matches = assignments.allSatisfy { assignment in
                guard assignment.index < gridDimensions.columns * gridDimensions.rows,
                      !claimedIndexes.contains(assignment.index) else {
                    return false
                }

                return normalized(line(at: assignment.index, in: slotLines)) == assignment.token
            }

            if matches {
                return shape
            }
        }

        return nil
    }

    private static func horizontalSections(
        in parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> [GridSection] {
        var sections: [GridSection] = []
        var row = 0

        while row < gridDimensions.rows {
            guard isFullyOccupiedRow(
                row,
                parsedGrid: parsedGrid,
                columns: gridDimensions.columns
            ) else {
                row += 1
                continue
            }

            let signature = rowSignature(
                row,
                parsedGrid: parsedGrid
            )
            var end = row

            while end + 1 < gridDimensions.rows,
                  isFullyOccupiedRow(
                      end + 1,
                      parsedGrid: parsedGrid,
                      columns: gridDimensions.columns
                  ),
                  rowSignature(end + 1, parsedGrid: parsedGrid) == signature {
                end += 1
            }

            if end - row + 1 >= 2 {
                let section = GridSection(start: row, end: end)
                if !crossesExternalBoundary(
                    section: section,
                    axis: .row,
                    footprints: parsedGrid.footprints
                ) {
                    sections.append(section)
                }
            }

            row = end + 1
        }

        return sections
    }

    private static func verticalSections(
        in parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> [GridSection] {
        var sections: [GridSection] = []
        var column = 0

        while column < gridDimensions.columns {
            guard isFullyOccupiedColumn(
                column,
                parsedGrid: parsedGrid,
                rows: gridDimensions.rows,
                columns: gridDimensions.columns
            ) else {
                column += 1
                continue
            }

            let signature = columnSignature(
                column,
                parsedGrid: parsedGrid
            )
            var end = column

            while end + 1 < gridDimensions.columns,
                  isFullyOccupiedColumn(
                      end + 1,
                      parsedGrid: parsedGrid,
                      rows: gridDimensions.rows,
                      columns: gridDimensions.columns
                  ),
                  columnSignature(end + 1, parsedGrid: parsedGrid) == signature {
                end += 1
            }

            if end - column + 1 >= 2 {
                let section = GridSection(start: column, end: end)
                if !crossesExternalBoundary(
                    section: section,
                    axis: .column,
                    footprints: parsedGrid.footprints
                ) {
                    sections.append(section)
                }
            }

            column = end + 1
        }

        return sections
    }

    // MARK: - BM:🅱️ Protected rectangular section boundaries
    // A local occupied rectangle is not automatically an independent section. It becomes
    // protected only when a blank separator leads to an aligned occupied band on the other
    // side for every row or column in the rectangle. This keeps AI's separated sections
    // isolated while allowing Test Area's locally separated buttons to form one logical row.
    private static func protectedRectangularSection(
        containing selected: Footprint,
        rectangularSections: [RectangularSection],
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> RectangularSection? {
        rectangularSections
            .filter {
                $0.minRow <= selected.minRow &&
                $0.maxRow >= selected.maxRow &&
                $0.minColumn <= selected.minColumn &&
                $0.maxColumn >= selected.maxColumn
            }
            .first {
                isProtectedRectangularSection(
                    $0,
                    orientation: .horizontal,
                    parsedGrid: parsedGrid,
                    gridDimensions: gridDimensions
                ) || isProtectedRectangularSection(
                    $0,
                    orientation: .vertical,
                    parsedGrid: parsedGrid,
                    gridDimensions: gridDimensions
                )
            }
    }

    private static func isProtectedRectangularSection(
        _ section: RectangularSection,
        orientation: GridEditorOperationGroupOrientation,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> Bool {
        switch orientation {
        case .horizontal:
            return hasProtectedColumnBoundary(
                section,
                side: .left,
                parsedGrid: parsedGrid,
                gridDimensions: gridDimensions
            ) || hasProtectedColumnBoundary(
                section,
                side: .right,
                parsedGrid: parsedGrid,
                gridDimensions: gridDimensions
            )
        case .vertical:
            return hasProtectedRowBoundary(
                section,
                side: .top,
                parsedGrid: parsedGrid,
                gridDimensions: gridDimensions
            ) || hasProtectedRowBoundary(
                section,
                side: .bottom,
                parsedGrid: parsedGrid,
                gridDimensions: gridDimensions
            )
        }
    }

    private enum RectangularBoundarySide {
        case left
        case right
        case top
        case bottom
    }

    private static func hasProtectedColumnBoundary(
        _ section: RectangularSection,
        side: RectangularBoundarySide,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> Bool {
        guard side == .left || side == .right else {
            return false
        }

        let rows = section.minRow...section.maxRow
        let step = side == .left ? -1 : 1
        var column = side == .left ? section.minColumn - 1 : section.maxColumn + 1
        var foundSeparator = false

        while column >= 0 && column < gridDimensions.columns {
            let isBlankSeparator = rows.allSatisfy { row in
                parsedGrid.occupancy[(row * gridDimensions.columns) + column] == nil
            }
            guard isBlankSeparator else {
                break
            }
            foundSeparator = true
            column += step
        }

        guard foundSeparator,
              column >= 0,
              column < gridDimensions.columns else {
            return false
        }

        return rows.allSatisfy { row in
            parsedGrid.occupancy[(row * gridDimensions.columns) + column] != nil
        }
    }

    private static func hasProtectedRowBoundary(
        _ section: RectangularSection,
        side: RectangularBoundarySide,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> Bool {
        guard side == .top || side == .bottom else {
            return false
        }

        let columns = section.minColumn...section.maxColumn
        let step = side == .top ? -1 : 1
        var row = side == .top ? section.minRow - 1 : section.maxRow + 1
        var foundSeparator = false

        while row >= 0 && row < gridDimensions.rows {
            let isBlankSeparator = columns.allSatisfy { column in
                parsedGrid.occupancy[(row * gridDimensions.columns) + column] == nil
            }
            guard isBlankSeparator else {
                break
            }
            foundSeparator = true
            row += step
        }

        guard foundSeparator,
              row >= 0,
              row < gridDimensions.rows else {
            return false
        }

        return columns.allSatisfy { column in
            parsedGrid.occupancy[(row * gridDimensions.columns) + column] != nil
        }
    }

    private static func rectangularSections(
        in parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions
    ) -> [RectangularSection] {
        var unvisited = Set(parsedGrid.occupancy.keys)
        var sections: [RectangularSection] = []

        while let startingIndex = unvisited.first {
            var queue = [startingIndex]
            var component = Set<Int>()
            unvisited.remove(startingIndex)

            while let index = queue.popLast() {
                component.insert(index)

                let row = index / gridDimensions.columns
                let column = index % gridDimensions.columns
                let neighbors = [
                    row > 0 ? index - gridDimensions.columns : nil,
                    row + 1 < gridDimensions.rows ? index + gridDimensions.columns : nil,
                    column > 0 ? index - 1 : nil,
                    column + 1 < gridDimensions.columns ? index + 1 : nil
                ].compactMap { $0 }

                for neighbor in neighbors where unvisited.remove(neighbor) != nil {
                    queue.append(neighbor)
                }
            }

            guard let minRow = component.map({ $0 / gridDimensions.columns }).min(),
                  let maxRow = component.map({ $0 / gridDimensions.columns }).max(),
                  let minColumn = component.map({ $0 % gridDimensions.columns }).min(),
                  let maxColumn = component.map({ $0 % gridDimensions.columns }).max() else {
                continue
            }

            let boundingIndexes = Set(
                (minRow...maxRow).flatMap { row in
                    (minColumn...maxColumn).map { column in
                        (row * gridDimensions.columns) + column
                    }
                }
            )
            guard boundingIndexes == component else {
                continue
            }

            let componentAnchors = Set(component.compactMap { parsedGrid.occupancy[$0] })
            let componentFootprints = parsedGrid.footprints.filter {
                componentAnchors.contains($0.anchor)
            }
            guard componentFootprints.count >= 2 else {
                continue
            }

            let footprintIndexes = Set(
                componentFootprints.flatMap {
                    $0.indexes(columns: gridDimensions.columns)
                }
            )
            guard footprintIndexes == component,
                  componentFootprints.allSatisfy({ footprint in
                      footprint.minRow >= minRow &&
                      footprint.maxRow <= maxRow &&
                      footprint.minColumn >= minColumn &&
                      footprint.maxColumn <= maxColumn
                  }) else {
                continue
            }

            sections.append(
                RectangularSection(
                    minRow: minRow,
                    maxRow: maxRow,
                    minColumn: minColumn,
                    maxColumn: maxColumn,
                    footprintAnchors: componentFootprints.map(\.anchor).sorted()
                )
            )
        }

        return sections.sorted {
            let lhsArea = ($0.maxRow - $0.minRow + 1) * ($0.maxColumn - $0.minColumn + 1)
            let rhsArea = ($1.maxRow - $1.minRow + 1) * ($1.maxColumn - $1.minColumn + 1)
            if lhsArea != rhsArea {
                return lhsArea > rhsArea
            }
            return ($0.minRow, $0.minColumn) < ($1.minRow, $1.minColumn)
        }
    }

    private static func rectangularComponentDiagnostics(
        in parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions,
        acceptedSections: [RectangularSection]
    ) -> [String] {
        var unvisited = Set(parsedGrid.occupancy.keys)
        var diagnostics: [String] = []

        while let startingIndex = unvisited.first {
            var queue = [startingIndex]
            var component = Set<Int>()
            unvisited.remove(startingIndex)

            while let index = queue.popLast() {
                component.insert(index)
                let row = index / gridDimensions.columns
                let column = index % gridDimensions.columns
                let neighbors = [
                    row > 0 ? index - gridDimensions.columns : nil,
                    row + 1 < gridDimensions.rows ? index + gridDimensions.columns : nil,
                    column > 0 ? index - 1 : nil,
                    column + 1 < gridDimensions.columns ? index + 1 : nil
                ].compactMap { $0 }

                for neighbor in neighbors where unvisited.remove(neighbor) != nil {
                    queue.append(neighbor)
                }
            }

            guard let minRow = component.map({ $0 / gridDimensions.columns }).min(),
                  let maxRow = component.map({ $0 / gridDimensions.columns }).max(),
                  let minColumn = component.map({ $0 % gridDimensions.columns }).min(),
                  let maxColumn = component.map({ $0 % gridDimensions.columns }).max() else {
                continue
            }

            let anchors = Set(component.compactMap { parsedGrid.occupancy[$0] })
            let footprintAnchors = parsedGrid.footprints
                .filter { anchors.contains($0.anchor) }
                .map(\.anchor)
                .sorted()
            let bounds = "rows=\(minRow)...\(maxRow) columns=\(minColumn)...\(maxColumn)"
            let accepted = acceptedSections.contains {
                $0.minRow == minRow &&
                $0.maxRow == maxRow &&
                $0.minColumn == minColumn &&
                $0.maxColumn == maxColumn &&
                $0.footprintAnchors == footprintAnchors
            }

            if accepted {
                diagnostics.append("accepted \(bounds) anchors=\(footprintAnchors)")
                continue
            }

            let boundingCount = (maxRow - minRow + 1) * (maxColumn - minColumn + 1)
            if boundingCount != component.count {
                diagnostics.append("rejected irregular \(bounds) occupied=\(component.count)/\(boundingCount) anchors=\(footprintAnchors)")
            } else if footprintAnchors.count < 2 {
                diagnostics.append("rejected single-footprint \(bounds) anchors=\(footprintAnchors)")
            } else {
                diagnostics.append("rejected footprint-boundary \(bounds) anchors=\(footprintAnchors)")
            }
        }

        return diagnostics.sorted()
    }

    private static func rowSignature(
        _ row: Int,
        parsedGrid: ParsedGrid
    ) -> [BoundaryPart] {
        parsedGrid.footprints
            .filter { $0.minRow <= row && $0.maxRow >= row }
            .sorted { $0.minColumn < $1.minColumn }
            .map {
                BoundaryPart(
                    start: $0.minColumn,
                    span: $0.shape.width,
                    crossSpan: $0.shape.height,
                    offset: row - $0.minRow
                )
            }
    }

    private static func columnSignature(
        _ column: Int,
        parsedGrid: ParsedGrid
    ) -> [BoundaryPart] {
        parsedGrid.footprints
            .filter { $0.minColumn <= column && $0.maxColumn >= column }
            .sorted { $0.minRow < $1.minRow }
            .map {
                BoundaryPart(
                    start: $0.minRow,
                    span: $0.shape.height,
                    crossSpan: $0.shape.width,
                    offset: column - $0.minColumn
                )
            }
    }

    private static func isFullyOccupiedRow(
        _ row: Int,
        parsedGrid: ParsedGrid,
        columns: Int
    ) -> Bool {
        (0..<columns).allSatisfy {
            parsedGrid.occupancy[(row * columns) + $0] != nil
        }
    }

    private static func isFullyOccupiedColumn(
        _ column: Int,
        parsedGrid: ParsedGrid,
        rows: Int,
        columns: Int
    ) -> Bool {
        (0..<rows).allSatisfy {
            parsedGrid.occupancy[($0 * columns) + column] != nil
        }
    }

    private static func crossesExternalBoundary(
        section: GridSection,
        axis: OperationAxis,
        footprints: [Footprint]
    ) -> Bool {
        switch axis {
        case .row:
            return footprints.contains {
                ($0.minRow < section.start && $0.maxRow >= section.start) ||
                ($0.minRow <= section.end && $0.maxRow > section.end)
            }
        case .column:
            return footprints.contains {
                ($0.minColumn < section.start && $0.maxColumn >= section.start) ||
                ($0.minColumn <= section.end && $0.maxColumn > section.end)
            }
        }
    }

    private static func sourceScope(
        for selected: Footprint,
        axis: OperationAxis,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions,
        horizontalSections: [GridSection],
        verticalSections: [GridSection],
        rectangularSections: [RectangularSection]
    ) -> OperationScope? {
        // Movement and duplication retain their existing section scopes in this
        // stage. Unified logical groups feed deletion and outlines; movement and
        // duplication corrections are deferred to the next stages.
        let rectangularSection = rectangularSections.first {
            $0.minRow <= selected.minRow &&
            $0.maxRow >= selected.maxRow &&
            $0.minColumn <= selected.minColumn &&
            $0.maxColumn >= selected.maxColumn &&
            (axis == .column || isProtectedRectangularSection(
                $0,
                orientation: .horizontal,
                parsedGrid: parsedGrid,
                gridDimensions: gridDimensions
            ))
        }

        switch axis {
        case .row:
            let fallbackColumns = rectangularSection?.columns ?? (0...(gridDimensions.columns - 1))
            let columns = verticalSections
                .filter {
                    $0.start <= selected.minColumn &&
                    $0.end >= selected.maxColumn
                }
                .max { $0.end - $0.start < $1.end - $1.start }
                .map(\.range) ?? fallbackColumns

            return OperationScope(
                rows: selected.minRow...selected.maxRow,
                columns: columns
            )
        case .column:
            let fallbackRows = rectangularSection?.rows ?? (0...(gridDimensions.rows - 1))
            let rows = horizontalSections
                .filter {
                    $0.start <= selected.minRow &&
                    $0.end >= selected.maxRow
                }
                .max { $0.end - $0.start < $1.end - $1.start }
                .map(\.range) ?? fallbackRows

            return OperationScope(
                rows: rows,
                columns: selected.minColumn...selected.maxColumn
            )
        }
    }

    private static func resolveDeletion(
        selected: Footprint,
        axis: OperationAxis,
        parsedGrid: ParsedGrid,
        gridDimensions: GridDimensions,
        horizontalSections: [GridSection],
        verticalSections: [GridSection],
        parentSectionBounds: GridEditorLogicalBounds?
    ) -> DeletionResolution {
        let initialScope: OperationScope

        switch axis {
        case .row:
            let columns = verticalSections
                .filter {
                    $0.start <= selected.minColumn &&
                    $0.end >= selected.maxColumn
                }
                .max { $0.end - $0.start < $1.end - $1.start }
                .map(\.range)
                ?? (0...(gridDimensions.columns - 1))

            initialScope = OperationScope(
                rows: selected.minRow...selected.maxRow,
                columns: columns
            )
        case .column:
            let rows = horizontalSections
                .filter {
                    $0.start <= selected.minRow &&
                    $0.end >= selected.maxRow
                }
                .max { $0.end - $0.start < $1.end - $1.start }
                .map(\.range)
                ?? (0...(gridDimensions.rows - 1))

            initialScope = OperationScope(
                rows: rows,
                columns: selected.minColumn...selected.maxColumn
            )
        }

        var lowerRow = initialScope.rows.lowerBound
        var upperRow = initialScope.rows.upperBound
        var lowerColumn = initialScope.columns.lowerBound
        var upperColumn = initialScope.columns.upperBound
        var obstructions: [Footprint] = []

        let intersecting = parsedGrid.footprints.filter {
            $0.minRow <= upperRow &&
            $0.maxRow >= lowerRow &&
            $0.minColumn <= upperColumn &&
            $0.maxColumn >= lowerColumn
        }

        for footprint in intersecting where footprint.anchor != selected.anchor {
            let contained = footprint.minRow >= lowerRow &&
                footprint.maxRow <= upperRow &&
                footprint.minColumn >= lowerColumn &&
                footprint.maxColumn <= upperColumn
            if contained {
                continue
            }

            obstructions.append(footprint)

            switch axis {
            case .row:
                if footprint.minRow < lowerRow || footprint.maxRow > upperRow {
                    if footprint.maxColumn < selected.minColumn {
                        lowerColumn = max(lowerColumn, footprint.maxColumn + 1)
                    } else if footprint.minColumn > selected.maxColumn {
                        upperColumn = min(upperColumn, footprint.minColumn - 1)
                    } else {
                        return DeletionResolution(
                            plan: nil,
                            reason: "rejected: footprint " + String(footprint.anchor) + " crosses the selected row band"
                        )
                    }
                } else if footprint.maxColumn < lowerColumn {
                    lowerColumn = max(lowerColumn, footprint.maxColumn + 1)
                } else if footprint.minColumn > upperColumn {
                    upperColumn = min(upperColumn, footprint.minColumn - 1)
                } else {
                    return DeletionResolution(
                        plan: nil,
                        reason: "rejected: footprint " + String(footprint.anchor) + " crosses the row deletion boundary"
                    )
                }
            case .column:
                if footprint.minColumn < lowerColumn || footprint.maxColumn > upperColumn {
                    if footprint.maxRow < selected.minRow {
                        lowerRow = max(lowerRow, footprint.maxRow + 1)
                    } else if footprint.minRow > selected.maxRow {
                        upperRow = min(upperRow, footprint.minRow - 1)
                    } else {
                        return DeletionResolution(
                            plan: nil,
                            reason: "rejected: footprint " + String(footprint.anchor) + " crosses the selected column band"
                        )
                    }
                } else if footprint.maxRow < lowerRow {
                    lowerRow = max(lowerRow, footprint.maxRow + 1)
                } else if footprint.minRow > upperRow {
                    upperRow = min(upperRow, footprint.minRow - 1)
                } else {
                    return DeletionResolution(
                        plan: nil,
                        reason: "rejected: footprint " + String(footprint.anchor) + " crosses the column deletion boundary"
                    )
                }
            }
        }

        guard lowerRow <= upperRow,
              lowerColumn <= upperColumn,
              selected.minRow >= lowerRow,
              selected.maxRow <= upperRow,
              selected.minColumn >= lowerColumn,
              selected.maxColumn <= upperColumn else {
            return DeletionResolution(
                plan: nil,
                reason: "rejected: deletion band became empty or excluded the selected footprint"
            )
        }

        let finalScope = OperationScope(
            rows: lowerRow...upperRow,
            columns: lowerColumn...upperColumn
        )
        let members = parsedGrid.footprints
            .filter {
                $0.minRow >= finalScope.rows.lowerBound &&
                $0.maxRow <= finalScope.rows.upperBound &&
                $0.minColumn >= finalScope.columns.lowerBound &&
                $0.maxColumn <= finalScope.columns.upperBound
            }
            .sorted { $0.anchor < $1.anchor }

        guard members.contains(where: { $0.anchor == selected.anchor }) else {
            return DeletionResolution(
                plan: nil,
                reason: "rejected: selected footprint is not completely contained"
            )
        }
        guard members.count >= 2 else {
            return DeletionResolution(
                plan: nil,
                reason: "rejected: fewer than two complete buttons"
            )
        }

        let geometry = members.map {
            footprintGeometry($0, columns: gridDimensions.columns)
        }
        let plan = GridEditorDeletionPlan(
            orientation: axis == .row ? .horizontal : .vertical,
            selectedAnchor: selected.anchor,
            bounds: GridEditorLogicalBounds(
                minRow: lowerRow,
                maxRow: upperRow,
                minColumn: lowerColumn,
                maxColumn: upperColumn
            ),
            memberFootprints: geometry,
            affectedIndexes: members
                .flatMap { Array($0.indexes(columns: gridDimensions.columns)) }
                .sorted(),
            parentSectionBounds: parentSectionBounds,
            obstructionFootprints: obstructions
                .sorted { $0.anchor < $1.anchor }
                .map { footprintGeometry($0, columns: gridDimensions.columns) }
        )

        let axisName = axis == .row ? "row" : "column"
        return DeletionResolution(
            plan: plan,
            reason: "accepted: \(members.count) complete buttons in \(axisName) deletion band"
        )
    }

    private static func sectionGeometry(
        selected: Footprint,
        rowScope: OperationScope,
        columnScope: OperationScope,
        horizontalSections: [GridSection],
        verticalSections: [GridSection],
        rectangularSections: [RectangularSection],
        gridDimensions: GridDimensions
    ) -> GridEditorSectionGeometry {
        let fullGridBounds = GridEditorLogicalBounds(
            minRow: 0,
            maxRow: gridDimensions.rows - 1,
            minColumn: 0,
            maxColumn: gridDimensions.columns - 1
        )

        func contains(_ bounds: GridEditorLogicalBounds, _ scope: OperationScope) -> Bool {
            bounds.minRow <= scope.rows.lowerBound &&
            bounds.maxRow >= scope.rows.upperBound &&
            bounds.minColumn <= scope.columns.lowerBound &&
            bounds.maxColumn >= scope.columns.upperBound
        }

        func horizontalBounds(_ section: GridSection) -> GridEditorLogicalBounds {
            GridEditorLogicalBounds(
                minRow: section.start,
                maxRow: section.end,
                minColumn: 0,
                maxColumn: gridDimensions.columns - 1
            )
        }

        func verticalBounds(_ section: GridSection) -> GridEditorLogicalBounds {
            GridEditorLogicalBounds(
                minRow: 0,
                maxRow: gridDimensions.rows - 1,
                minColumn: section.start,
                maxColumn: section.end
            )
        }

        let applicableHorizontal = horizontalSections
            .map(horizontalBounds)
            .filter { contains($0, rowScope) && contains($0, columnScope) }
        let applicableVertical = verticalSections
            .map(verticalBounds)
            .filter { contains($0, rowScope) && contains($0, columnScope) }

        if applicableHorizontal.count == 1,
           applicableVertical.isEmpty {
            return GridEditorSectionGeometry(
                bounds: applicableHorizontal[0],
                rowOperationScope: logicalBounds(rowScope),
                columnOperationScope: logicalBounds(columnScope),
                type: .repeatedHorizontal
            )
        }

        if applicableVertical.count == 1,
           applicableHorizontal.isEmpty {
            return GridEditorSectionGeometry(
                bounds: applicableVertical[0],
                rowOperationScope: logicalBounds(rowScope),
                columnOperationScope: logicalBounds(columnScope),
                type: .repeatedVertical
            )
        }

        if applicableHorizontal.count == 1,
           applicableVertical.count == 1,
           applicableHorizontal[0] == applicableVertical[0] {
            return GridEditorSectionGeometry(
                bounds: applicableHorizontal[0],
                rowOperationScope: logicalBounds(rowScope),
                columnOperationScope: logicalBounds(columnScope),
                type: .repeatedHorizontal
            )
        }

        if applicableHorizontal.isEmpty,
           applicableVertical.isEmpty,
           let rectangularSection = rectangularSections.first(where: {
               let bounds = GridEditorLogicalBounds(
                   minRow: $0.minRow,
                   maxRow: $0.maxRow,
                   minColumn: $0.minColumn,
                   maxColumn: $0.maxColumn
               )
               return contains(bounds, rowScope) && contains(bounds, columnScope) &&
                   bounds.minRow <= selected.minRow &&
                   bounds.maxRow >= selected.maxRow &&
                   bounds.minColumn <= selected.minColumn &&
                   bounds.maxColumn >= selected.maxColumn
           }) {
            let bounds = GridEditorLogicalBounds(
                minRow: rectangularSection.minRow,
                maxRow: rectangularSection.maxRow,
                minColumn: rectangularSection.minColumn,
                maxColumn: rectangularSection.maxColumn
            )
            return GridEditorSectionGeometry(
                bounds: bounds,
                rowOperationScope: logicalBounds(rowScope),
                columnOperationScope: logicalBounds(columnScope),
                type: .rectangular
            )
        }

        return GridEditorSectionGeometry(
            bounds: fullGridBounds,
            rowOperationScope: logicalBounds(rowScope),
            columnOperationScope: logicalBounds(columnScope),
            type: .completeGrid
        )
    }

    private static func logicalBounds(_ scope: OperationScope) -> GridEditorLogicalBounds {
        GridEditorLogicalBounds(
            minRow: scope.rows.lowerBound,
            maxRow: scope.rows.upperBound,
            minColumn: scope.columns.lowerBound,
            maxColumn: scope.columns.upperBound
        )
    }

    private static func footprints(
        in scope: OperationScope,
        parsedGrid: ParsedGrid
    ) -> [Footprint]? {
        let intersecting = parsedGrid.footprints.filter {
            $0.minRow <= scope.rows.upperBound &&
            $0.maxRow >= scope.rows.lowerBound &&
            $0.minColumn <= scope.columns.upperBound &&
            $0.maxColumn >= scope.columns.lowerBound
        }

        guard intersecting.allSatisfy({
            $0.minRow >= scope.rows.lowerBound &&
            $0.maxRow <= scope.rows.upperBound &&
            $0.minColumn >= scope.columns.lowerBound &&
            $0.maxColumn <= scope.columns.upperBound
        }) else {
            return nil
        }

        return intersecting
    }

    private static func canDelete(_ plan: GridEditorDeletionPlan?) -> Bool {
        plan != nil
    }

    private struct GridEditorDuplicationCandidate {
        let plan: GridEditorDuplicationPlan?
        let rejectionReason: String
    }

    private static func duplicationPlan(
        group: GridEditorOperationGroup?,
        orientation: GridEditorOperationGroupOrientation,
        preferredDirection: GridEditorDuplicationDirection,
        fallbackDirection: GridEditorDuplicationDirection,
        parsedGrid: ParsedGrid,
        columns: Int,
        gridDimensions: GridDimensions
    ) -> GridEditorDuplicationPlan? {
        guard let group,
              group.orientation == orientation else {
            return nil
        }

        let preferred = duplicationCandidate(
            group: group,
            orientation: orientation,
            direction: preferredDirection,
            parsedGrid: parsedGrid,
            columns: columns,
            gridDimensions: gridDimensions
        )
        if let plan = preferred.plan {
            return plan
        }

        return duplicationCandidate(
            group: group,
            orientation: orientation,
            direction: fallbackDirection,
            parsedGrid: parsedGrid,
            columns: columns,
            gridDimensions: gridDimensions
        ).plan
    }

    private static func duplicationCandidate(
        group: GridEditorOperationGroup,
        orientation: GridEditorOperationGroupOrientation,
        direction: GridEditorDuplicationDirection,
        parsedGrid: ParsedGrid,
        columns: Int,
        gridDimensions: GridDimensions
    ) -> GridEditorDuplicationCandidate {
        guard group.orientation == orientation else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "orientation-mismatch"
            )
        }
        guard group.memberFootprints.count > 1 else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "insufficient-source-membership"
            )
        }
        guard let source = footprints(for: group, parsedGrid: parsedGrid),
              source.count == group.memberFootprints.count else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "missing-authoritative-source"
            )
        }

        let sourceScope = OperationScope(
            rows: group.logicalBounds.minRow...group.logicalBounds.maxRow,
            columns: group.logicalBounds.minColumn...group.logicalBounds.maxColumn
        )
        let rowDelta: Int
        let columnDelta: Int
        switch direction {
        case .below:
            rowDelta = sourceScope.rows.count
            columnDelta = 0
        case .above:
            rowDelta = -sourceScope.rows.count
            columnDelta = 0
        case .right:
            rowDelta = 0
            columnDelta = sourceScope.columns.count
        case .left:
            rowDelta = 0
            columnDelta = -sourceScope.columns.count
        }

        guard let destinationScope = translatedScope(
            sourceScope,
            rowDelta: rowDelta,
            columnDelta: columnDelta,
            gridDimensions: gridDimensions
        ) else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "grid-boundary"
            )
        }
        guard scopesAreDisjoint(sourceScope, destinationScope) else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "source-destination-overlap"
            )
        }
        guard let destination = footprints(in: destinationScope, parsedGrid: parsedGrid) else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "crossing-footprint"
            )
        }
        guard destination.isEmpty else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "occupied-destination"
            )
        }
        guard let translated = translatedFootprints(
            source,
            rowDelta: rowDelta,
            columnDelta: columnDelta,
            columns: columns,
            gridDimensions: gridDimensions
        ),
        footprintsFitWithinScope(translated, scope: destinationScope) else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "invalid-translated-geometry"
            )
        }

        let sourceIndexes = Set(logicalIndexes(in: logicalBounds(sourceScope), columns: columns))
        let destinationIndexes = Set(logicalIndexes(in: logicalBounds(destinationScope), columns: columns))
        let translatedIndexes = Set(sourceIndexes.map {
            translatedIndex(
                $0,
                rowDelta: rowDelta,
                columnDelta: columnDelta,
                columns: columns
            )
        })
        guard translatedIndexes == destinationIndexes,
              sourceIndexes.isDisjoint(with: destinationIndexes),
              translatedIndexes.count == sourceIndexes.count else {
            return GridEditorDuplicationCandidate(
                plan: nil,
                rejectionReason: "invalid-logical-cell-mapping"
            )
        }

        let mapping = sourceIndexes.sorted().map {
            GridEditorLogicalCellMapping(
                originalIndex: $0,
                finalIndex: translatedIndex(
                    $0,
                    rowDelta: rowDelta,
                    columnDelta: columnDelta,
                    columns: columns
                )
            )
        }
        let plan = GridEditorDuplicationPlan(
            orientation: orientation,
            direction: direction,
            sourceBounds: logicalBounds(sourceScope),
            destinationBounds: logicalBounds(destinationScope),
            sourceFootprints: source.map { footprintGeometry($0, columns: columns) },
            translatedFootprints: translated.map { footprintGeometry($0, columns: columns) },
            rowDelta: rowDelta,
            columnDelta: columnDelta,
            logicalCellMapping: mapping
        )
        return GridEditorDuplicationCandidate(
            plan: plan,
            rejectionReason: "valid"
        )
    }

    private static func canExchange(
        scope: OperationScope,
        rowDelta: Int,
        columnDelta: Int,
        parsedGrid: ParsedGrid,
        columns: Int,
        gridDimensions: GridDimensions
    ) -> Bool {
        let direction: GridEditorMovementDirection?
        if rowDelta < 0, columnDelta == 0 {
            direction = .up
        } else if rowDelta > 0, columnDelta == 0 {
            direction = .down
        } else if columnDelta < 0, rowDelta == 0 {
            direction = .left
        } else if columnDelta > 0, rowDelta == 0 {
            direction = .right
        } else {
            direction = nil
        }

        guard let direction else {
            return false
        }

        return exchangeMovementPlan(
            direction: direction,
            scope: scope,
            parsedGrid: parsedGrid,
            columns: columns,
            gridDimensions: gridDimensions
        ).plan != nil
    }

    private static func translatedScope(
        _ scope: OperationScope,
        rowDelta: Int,
        columnDelta: Int,
        gridDimensions: GridDimensions
    ) -> OperationScope? {
        let lowerRow = scope.rows.lowerBound + rowDelta
        let upperRow = scope.rows.upperBound + rowDelta
        let lowerColumn = scope.columns.lowerBound + columnDelta
        let upperColumn = scope.columns.upperBound + columnDelta

        guard lowerRow >= 0,
              lowerColumn >= 0,
              upperRow < gridDimensions.rows,
              upperColumn < gridDimensions.columns else {
            return nil
        }

        return OperationScope(
            rows: lowerRow...upperRow,
            columns: lowerColumn...upperColumn
        )
    }

    private static func scopesAreDisjoint(
        _ lhs: OperationScope,
        _ rhs: OperationScope
    ) -> Bool {
        lhs.rows.upperBound < rhs.rows.lowerBound ||
        rhs.rows.upperBound < lhs.rows.lowerBound ||
        lhs.columns.upperBound < rhs.columns.lowerBound ||
        rhs.columns.upperBound < lhs.columns.lowerBound
    }

    private static func compatibleExchange(
        source: [Footprint],
        destination: [Footprint],
        sourceScope: OperationScope,
        destinationScope: OperationScope,
        parsedGrid: ParsedGrid,
        columns: Int
    ) -> Bool {
        var sourceByIndex: [Int: Footprint] = [:]
        var destinationByIndex: [Int: Footprint] = [:]

        for footprint in source {
            for index in footprint.indexes(columns: columns) {
                sourceByIndex[index] = footprint
            }
        }

        for footprint in destination {
            for index in footprint.indexes(columns: columns) {
                destinationByIndex[index] = footprint
            }
        }

        for rowOffset in 0..<sourceScope.rows.count {
            for columnOffset in 0..<sourceScope.columns.count {
                let sourceIndex = ((sourceScope.rows.lowerBound + rowOffset) * columns) +
                    sourceScope.columns.lowerBound + columnOffset
                let destinationIndex = ((destinationScope.rows.lowerBound + rowOffset) * columns) +
                    destinationScope.columns.lowerBound + columnOffset

                let sourceFootprint = sourceByIndex[sourceIndex]
                let destinationFootprint = destinationByIndex[destinationIndex]

                guard sourceFootprint != nil,
                      destinationFootprint != nil else {
                    continue
                }
            }
        }

        return true
    }

    private static func translatedFootprints(
        _ section: [Footprint],
        rowDelta: Int,
        columnDelta: Int,
        columns: Int,
        gridDimensions: GridDimensions
    ) -> [Footprint]? {
        var translated: [Footprint] = []

        for footprint in section {
            let row = footprint.row + rowDelta
            let column = footprint.column + columnDelta

            guard row >= 0,
                  column >= 0,
                  row + footprint.shape.height <= gridDimensions.rows,
                  column + footprint.shape.width <= gridDimensions.columns else {
                return nil
            }

            translated.append(Footprint(
                anchor: (row * columns) + column,
                row: row,
                column: column,
                shape: footprint.shape
            ))
        }

        return translated
    }

    private static func horizontalSectionHeight(_ section: [Footprint]) -> Int {
        guard let first = section.first else {
            return 0
        }

        return first.shape.height
    }

    private static func verticalSectionWidth(_ section: [Footprint]) -> Int {
        guard let first = section.first else {
            return 0
        }

        return first.shape.width
    }

    private static func fits(
        _ shape: Shape,
        startingAt index: Int,
        gridDimensions: GridDimensions
    ) -> Bool {
        let row = index / gridDimensions.columns
        let column = index % gridDimensions.columns

        return index >= 0 &&
            column + shape.width <= gridDimensions.columns &&
            row + shape.height <= gridDimensions.rows
    }

    private static func continuationAssignments(
        startingAt index: Int,
        shape: Shape,
        columns: Int
    ) -> [(index: Int, token: String)] {
        var assignments: [(index: Int, token: String)] = []

        for rowOffset in 0..<shape.height {
            for columnOffset in 0..<shape.width {
                guard rowOffset != 0 || columnOffset != 0 else {
                    continue
                }

                let token = rowOffset == 0 ? wideButtonContinuationToken : blockButtonContinuationToken
                assignments.append((
                    index: index + (rowOffset * columns) + columnOffset,
                    token: token
                ))
            }
        }

        return assignments
    }

    private static func line(at index: Int, in slotLines: [String]) -> String {
        guard slotLines.indices.contains(index) else {
            return ""
        }

        return slotLines[index]
    }

    private static func normalized(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isBlank(_ line: String) -> Bool {
        let value = normalized(line)
        return value.isEmpty || value == "_"
    }

    private static func isContinuation(_ line: String) -> Bool {
        let value = normalized(line)
        return value == wideButtonContinuationToken || value == blockButtonContinuationToken
    }
}
