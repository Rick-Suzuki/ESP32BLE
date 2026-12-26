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

extension GridEditorAvailabilityValidator {
    static func diagnosticReport(
        slotLines: [String],
        gridDimensions: GridDimensions,
        selectedAnchorIndex: Int,
        selectedDisplayName: String?,
        displayNames: [Int: String]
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
        let selectedRectangularSection = rectangularSections.first {
            $0.minRow <= selected.minRow &&
            $0.maxRow >= selected.maxRow &&
            $0.minColumn <= selected.minColumn &&
            $0.maxColumn >= selected.maxColumn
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
        let result = availability(
            slotLines: slotLines,
            gridDimensions: gridDimensions,
            selectedAnchorIndex: selectedAnchorIndex
        )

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

        func scopeFootprints(_ scope: OperationScope?) -> (included: [Footprint], crossing: [Footprint]) {
            guard let scope else { return ([], []) }
            let intersecting = parsedGrid.footprints.filter {
                $0.minRow <= scope.rows.upperBound &&
                $0.maxRow >= scope.rows.lowerBound &&
                $0.minColumn <= scope.columns.upperBound &&
                $0.maxColumn >= scope.columns.lowerBound
            }
            let crossing = intersecting.filter {
                $0.minRow < scope.rows.lowerBound ||
                $0.maxRow > scope.rows.upperBound ||
                $0.minColumn < scope.columns.lowerBound ||
                $0.maxColumn > scope.columns.upperBound
            }
            return (intersecting.filter { !crossing.contains($0) }, crossing)
        }

        func anchorsText(_ footprints: [Footprint]) -> String {
            footprints.map(footprintText).joined(separator: " | ")
        }

        func deletionReason(axis: OperationAxis, scope: OperationScope?, value: Bool) -> String {
            let values = scopeFootprints(scope)
            if !values.crossing.isEmpty {
                return "rejected: crossing footprints=\(anchorsText(values.crossing))"
            }
            guard !values.included.isEmpty else {
                return "rejected: no occupied footprints in scope"
            }
            let aligned: Bool
            let compatibleSize: Bool
            switch axis {
            case .row:
                aligned = Set(values.included.map { "\($0.minRow)...\($0.maxRow)" }).count == 1
                compatibleSize = Set(values.included.map(\.shape.height)).count == 1
            case .column:
                aligned = Set(values.included.map { "\($0.minColumn)...\($0.maxColumn)" }).count == 1
                compatibleSize = Set(values.included.map(\.shape.width)).count == 1
            }
            if value {
                return "accepted: aligned boundaries and compatible perpendicular size"
            }
            if !aligned { return "rejected: operation boundaries do not align" }
            if !compatibleSize { return "rejected: incompatible perpendicular footprint size" }
            return "rejected by validator geometry checks"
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
        let rowScopeSection = rowSection.map { sectionText($0, axis: .column) }
            ?? selectedRectangularSection.map { "rectangular rows=\($0.minRow)...\($0.maxRow) columns=\($0.minColumn)...\($0.maxColumn) anchors=\($0.footprintAnchors)" }
            ?? "complete-grid fallback"
        lines.append("rowScope \(scopeText(rowScope)) section=\(rowScopeSection)")
        let rowValues = scopeFootprints(rowScope)
        lines.append("DELETE_ROW included=\(anchorsText(rowValues.included)) crossing=\(anchorsText(rowValues.crossing)) result=\(result.canDeleteRow) reason=\(deletionReason(axis: .row, scope: rowScope, value: result.canDeleteRow))")
        let columnScopeSection = columnSection.map { sectionText($0, axis: .row) }
            ?? selectedRectangularSection.map { "rectangular rows=\($0.minRow)...\($0.maxRow) columns=\($0.minColumn)...\($0.maxColumn) anchors=\($0.footprintAnchors)" }
            ?? "complete-grid fallback"
        lines.append("columnScope \(scopeText(columnScope)) section=\(columnScopeSection)")
        let columnValues = scopeFootprints(columnScope)
        lines.append("DELETE_COLUMN included=\(anchorsText(columnValues.included)) crossing=\(anchorsText(columnValues.crossing)) result=\(result.canDeleteColumn) reason=\(deletionReason(axis: .column, scope: columnScope, value: result.canDeleteColumn))")
        lines.append("VALIDATOR_RESULT anchor=\(selectedAnchorIndex) canMoveUp=\(result.canMoveUp) canMoveDown=\(result.canMoveDown) canMoveLeft=\(result.canMoveLeft) canMoveRight=\(result.canMoveRight) canDuplicateRow=\(result.canDuplicateRow) canDuplicateColumn=\(result.canDuplicateColumn) canDeleteRow=\(result.canDeleteRow) canDeleteColumn=\(result.canDeleteColumn) hasAvailableOperations=\(result.hasAvailableOperations)")
        return lines.joined(separator: "\n")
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

        let canDeleteRow = canDelete(
            scope: rowScope,
            parsedGrid: parsedGrid,
            axis: .row
        )
        let canDeleteColumn = canDelete(
            scope: columnScope,
            parsedGrid: parsedGrid,
            axis: .column
        )

        let canDuplicateRow = canDuplicate(
            scope: rowScope,
            rowDelta: rowScope.rows.count,
            columnDelta: 0,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        )
        let canDuplicateColumn = canDuplicate(
            scope: columnScope,
            rowDelta: 0,
            columnDelta: columnScope.columns.count,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        )

        let canMoveUp = canExchange(
            scope: rowScope,
            rowDelta: -rowScope.rows.count,
            columnDelta: 0,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        )
        let canMoveDown = canExchange(
            scope: rowScope,
            rowDelta: rowScope.rows.count,
            columnDelta: 0,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        )
        let canMoveLeft = canExchange(
            scope: columnScope,
            rowDelta: 0,
            columnDelta: -columnScope.columns.count,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        )
        let canMoveRight = canExchange(
            scope: columnScope,
            rowDelta: 0,
            columnDelta: columnScope.columns.count,
            parsedGrid: parsedGrid,
            columns: gridDimensions.columns,
            gridDimensions: gridDimensions
        )

        return GridEditorAvailability(
            canMoveUp: canMoveUp,
            canMoveDown: canMoveDown,
            canMoveLeft: canMoveLeft,
            canMoveRight: canMoveRight,
            canDuplicateRow: canDuplicateRow,
            canDuplicateColumn: canDuplicateColumn,
            canDeleteRow: canDeleteRow,
            canDeleteColumn: canDeleteColumn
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
        let rectangularSection = rectangularSections.first {
            $0.minRow <= selected.minRow &&
            $0.maxRow >= selected.maxRow &&
            $0.minColumn <= selected.minColumn &&
            $0.maxColumn >= selected.maxColumn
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

    private static func canDelete(
        scope: OperationScope,
        parsedGrid: ParsedGrid,
        axis: OperationAxis
    ) -> Bool {
        guard let source = footprints(in: scope, parsedGrid: parsedGrid),
              let first = source.first else {
            return false
        }

        switch axis {
        case .row:
            return source.allSatisfy {
                $0.minRow == first.minRow &&
                $0.maxRow == first.maxRow &&
                $0.shape.height == first.shape.height
            }
        case .column:
            return source.allSatisfy {
                $0.minColumn == first.minColumn &&
                $0.maxColumn == first.maxColumn &&
                $0.shape.width == first.shape.width
            }
        }
    }

    private static func canDuplicate(
        scope: OperationScope,
        rowDelta: Int,
        columnDelta: Int,
        parsedGrid: ParsedGrid,
        columns: Int,
        gridDimensions: GridDimensions
    ) -> Bool {
        guard let source = footprints(in: scope, parsedGrid: parsedGrid),
              !source.isEmpty,
              let destinationScope = translatedScope(
                  scope,
                  rowDelta: rowDelta,
                  columnDelta: columnDelta,
                  gridDimensions: gridDimensions
              ),
              let destination = footprints(
                  in: destinationScope,
                  parsedGrid: parsedGrid
              ),
              destination.isEmpty else {
            return false
        }

        let sourceIndexes = Set(source.flatMap { $0.indexes(columns: columns) })
        let destinationIndexes = Set(destinationScopeIndexes(
            destinationScope,
            columns: columns
        ))

        return sourceIndexes.isDisjoint(with: destinationIndexes)
    }

    private static func canExchange(
        scope: OperationScope,
        rowDelta: Int,
        columnDelta: Int,
        parsedGrid: ParsedGrid,
        columns: Int,
        gridDimensions: GridDimensions
    ) -> Bool {
        guard let source = footprints(in: scope, parsedGrid: parsedGrid),
              !source.isEmpty,
              let destinationScope = translatedScope(
                  scope,
                  rowDelta: rowDelta,
                  columnDelta: columnDelta,
                  gridDimensions: gridDimensions
              ),
              let destination = footprints(
                  in: destinationScope,
                  parsedGrid: parsedGrid
              ) else {
            return false
        }

        guard scopesAreDisjoint(scope, destinationScope) else {
            return false
        }

        guard !destination.isEmpty else {
            return true
        }

        return compatibleExchange(
            source: source,
            destination: destination,
            sourceScope: scope,
            destinationScope: destinationScope,
            parsedGrid: parsedGrid,
            columns: columns
        )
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

    private static func destinationScopeIndexes(
        _ scope: OperationScope,
        columns: Int
    ) -> [Int] {
        scope.rows.flatMap { row in
            scope.columns.map { column in
                (row * columns) + column
            }
        }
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

                guard let sourceFootprint = sourceByIndex[sourceIndex],
                      let destinationFootprint = destinationByIndex[destinationIndex] else {
                    continue
                }

                guard sourceFootprint.shape == destinationFootprint.shape,
                      sourceFootprint.minRow - sourceScope.rows.lowerBound ==
                      destinationFootprint.minRow - destinationScope.rows.lowerBound,
                      sourceFootprint.minColumn - sourceScope.columns.lowerBound ==
                      destinationFootprint.minColumn - destinationScope.columns.lowerBound else {
                    return false
                }
            }
        }

        return true
    }

    private static func translatedFootprints(
        _ section: [Footprint],
        rowDelta: Int,
        columnDelta: Int,
        columns: Int
    ) -> [Footprint] {
        section.map { footprint in
            let row = footprint.row + rowDelta
            let column = footprint.column + columnDelta

            return Footprint(
                anchor: (row * columns) + column,
                row: row,
                column: column,
                shape: footprint.shape
            )
        }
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
