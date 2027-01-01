//
import SwiftUI
import UIKit
import ImageIO
import Network
import Combine
import Security

// MARK: - BM:🔳 SET GRID SIZE
let maxGridDimension = 20

let maxFunctionKeyCount = maxGridDimension * maxGridDimension
private let defaultNamedFunctionKeyCount = 20
let hiddenButtonMetadataToken = "@@hidden"
let wideButtonContinuationToken = "@@wide"
let blockButtonContinuationToken = "@@block"

struct TSVScreenCreationResult {
    let createdFileNames: [String]
    let errorMessage: String?
}

// True on iPad, false on iPhone.
var isPad: Bool {
    UIDevice.current.userInterfaceIdiom == .pad
}

private let maxDocumentNavigationHistoryCount = 50
private let defaultStartupScreenBaseName = "sample"

enum SpeechOpenDocumentSelectionResult {
    case selected
    case ambiguous
    case notFound
}

private enum AppRuntimeFlags {
    static var orientationState = false
}

// True when horizontal, false when vertical.
var orientationState: Bool {
    AppRuntimeFlags.orientationState
}

enum OutputMode: String, CaseIterable {
    case none
    case esp32
    case mac

    init(persistedValue: String) {
        self = OutputMode(rawValue: persistedValue) ?? .none
    }

    var title: String {
        switch self {
        case .none:
            return ""
        case .esp32:
            return "ESP32"
        case .mac:
            return "Mac"
        }
    }
}

struct FunctionKeyEntry {
    let rawLine: String
    let sendTexts: [String]
    let alternateDisplayText: String?
    let buttonColorCode: String?
    let isBlankPlaceholder: Bool
    let isHiddenInNormalMode: Bool

    var primaryDisplayText: String {
        sendTexts.joined(separator: ":")
    }

    var displayUsesAlternateText: Bool {
        alternateDisplayText != nil
    }
}

private let compactDisplayModifierTokens: [(symbol: Character, code: String)] = [
    ("⌃", "ct"),
    ("⌥", "op"),
    ("⇧", "sh"),
    ("⌘", "cm")
]

func parsedActionTokens(from text: String) -> [String] {
    text
        .components(separatedBy: ":")
        .flatMap { component -> [String] in
            if !component.isEmpty,
               component.allSatisfy({ $0.isWhitespace && !$0.isNewline }) {
                return [" "]
            }

            let trimmedComponent = component.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedComponent.isEmpty else {
                return []
            }

            return expandedCompactDisplayModifierToken(trimmedComponent) ?? [trimmedComponent]
        }
}

private func expandedCompactDisplayModifierToken(_ token: String) -> [String]? {
    let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedToken.isEmpty else {
        return nil
    }

    var remainingToken = trimmedToken[...]
    var activeModifierCodes = Set<String>()

    while let firstCharacter = remainingToken.first,
          let matchingModifier = compactDisplayModifierTokens.first(where: { $0.symbol == firstCharacter }) {
        activeModifierCodes.insert(matchingModifier.code)
        remainingToken.removeFirst()
    }

    guard !activeModifierCodes.isEmpty else {
        return nil
    }

    var expandedTokens = compactDisplayModifierTokens
        .compactMap { activeModifierCodes.contains($0.code) ? $0.code : nil }

    let remainingComponent = String(remainingToken).trimmingCharacters(in: .whitespacesAndNewlines)
    if !remainingComponent.isEmpty {
        expandedTokens.append(remainingComponent)
    }

    return expandedTokens
}

private struct StoredGridDimensions: Codable {
    let columns: Int
    let rows: Int
}

nonisolated func downsampledUIImage(at url: URL, maxPixelDimension: CGFloat) -> UIImage? {
    guard maxPixelDimension > 0 else {
        return UIImage(contentsOfFile: url.path)
    }

    let imageSourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
    let imageSource = CGImageSourceCreateWithURL(url as CFURL, imageSourceOptions)
    guard let imageSource else {
        return nil
    }

    let thumbnailMaxPixelSize = Int(maxPixelDimension.rounded(.up))
    let downsampleOptions = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: false,
        kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixelSize
    ] as CFDictionary

    guard let downsampledImage = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, downsampleOptions) else {
        return nil
    }

    return UIImage(cgImage: downsampledImage)
}

struct ContentView: View {
    private enum MainScreenSaveResult {
        case saved
        case unchanged
        case conflict
        case missing
        case failed
    }

    private let defaultDocumentFontSize: Double = 20
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("selectedBackgroundImageIndex") private var selectedBackgroundImageIndex = 0
    @AppStorage("selectedBackgroundImageName") private var selectedBackgroundImageName = ""
    @AppStorage("selectedBackgroundImagePath") private var selectedBackgroundImagePath = ""
    @AppStorage("documentGridDimensionsData") private var documentGridDimensionsData = ""
    @AppStorage("backgroundImageOpacity") private var backgroundImageOpacity = 0.5
    @AppStorage("mainGridBackgroundOpacity") private var mainGridBackgroundOpacity = 1.0
    @AppStorage("outputMode") private var outputModeRawValue = OutputMode.none.rawValue
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false
    @StateObject private var ble = BLEKeyboardManager()
    @StateObject private var macConnection = MacConnectionManager()
    @State private var midiDocumentSession = UUID()
    @State private var functionKeys = ContentView.makeDefaultFunctionKeys()
    @State private var functionKeySlotLines = ContentView.defaultFunctionKeyTitles()
    @State private var loadedFunctionKeySlotCount = defaultNamedFunctionKeyCount
    @State private var loadedScreenConfig: ScreenConfig?
    @State private var loadedScreenBaselineURL: URL?
    @State private var loadedScreenBaselineText: String?
    @State private var mainScreenSaveAlertTitle = ""
    @State private var mainScreenSaveAlertMessage = ""
    @State private var isMainScreenSaveAlertPresented = false
    @State private var documentFiles: [URL] = []
    @State private var documentDirectorySnapshot: [URL] = []
    @State private var backgroundImageFiles: [URL] = []
    @State private var loadedBackgroundImage: UIImage?
    @State private var backgroundImageLoadRequestID = UUID()
    @State private var isRestoringBackgroundImageSelection = false
    @State private var documentNavigationHistory: [String] = []
    @State private var documentForwardNavigationHistory: [String] = []
    @AppStorage("selectedDocumentName") private var selectedDocumentName = screenDocumentFileName(forBaseName: defaultStartupScreenBaseName)
    @AppStorage("documentFontSizesData") private var documentFontSizesData = ""
    @State private var documentFontSizeRefreshToken = 0
    @State private var settingsBLEText = ""
    @State private var settingsSelectedScreenPath: String?
    @State private var settingsSelectedTextPath: String?
    @State private var settingsSelectedMarkdownPath: String?
    @State private var settingsSelectedTemplatePath: String?
    @State private var isKeyboardScreenPresented = false
    @State private var isSettingsScreenPresented = true
    @State private var didPresentInitialSettingsScreen = false
    @State private var didApplyStartupOutputMode = false
    @State private var isDeletingAllData = false
    @AppStorage("settingsStatusBarVisible") private var isStatusBarVisible = true

    var body: some View {
        ZStack {
            GeometryReader { geometry in
                let containerWidth = geometry.size.width.isFinite ? max(0, geometry.size.width) : 0
                let containerHeight = geometry.size.height.isFinite ? max(0, geometry.size.height) : 0
                let containerClipHeight = isPad ? containerHeight : containerHeight + geometry.safeAreaInsets.bottom

                ZStack(alignment: .top) {
                    KeyboardScreen(
                        ble: ble,
                        macConnection: macConnection,
                        outputMode: OutputMode(persistedValue: outputModeRawValue),
                        isPresented: isKeyboardScreenPresented
                    ) {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            isKeyboardScreenPresented = false
                        }
                    }
                    .frame(width: containerWidth, height: containerHeight)
                    .offset(x: isKeyboardScreenPresented ? 0 : -containerWidth)

                    let _ = documentFontSizeRefreshToken

                    MainScreen(
                        ble: ble,
                        macConnection: macConnection,
                        outputMode: OutputMode(persistedValue: outputModeRawValue),
                        functionKeys: functionKeys,
                        midiDocumentSession: midiDocumentSession,
                        isMainScreenVisible: !isKeyboardScreenPresented && !isSettingsScreenPresented,
                        documentFiles: documentFiles,
                        selectedDocumentName: selectedDocumentName,
                        selectedDocumentDisplayName: displayName(for: selectedDocumentName),
                        boxFontSize: Binding(
                            get: {
                                fontSize(for: selectedDocumentName)
                            },
                            set: { newFontSize in
                                updateDocumentFontSize(newFontSize)
                            }
                        ),
                        mainGridBackgroundOpacity: Binding(
                            get: {
                                buttonsBackgroundOpacity(for: selectedDocumentName)
                            },
                            set: { newOpacity in
                                updateButtonsBackgroundOpacity(newOpacity)
                            }
                        ),
                        currentFileNumber: currentFileNumber,
                        totalFileCount: documentFiles.count,
                        definedFunctionKeyCount: loadedFunctionKeySlotCount,
                        refreshDocumentFiles: refreshDocumentFiles,
                        loadFunctionKeys: selectDocument,
                        saveSelectedDocumentAndReload: saveSelectedDocumentAndReload,
                        renameDocument: renameSelectedDocument,
                        deleteDocument: deleteDocument,
                        duplicateDocument: duplicateDocument,
                        canDeleteDocuments: documentFiles.count > 1,
                        selectPreviousDocument: selectPreviousDocument,
                        selectNextDocument: selectNextDocument,
                        goBackToPreviousDocument: goBackToPreviousDocument,
                        goForwardToNextDocument: goForwardToNextDocument,
                        canGoBackToPreviousDocument: canGoBackToPreviousDocument,
                        previousDocumentDisplayName: previousDocumentDisplayName,
                        adjacentPreviousDocumentDisplayName: adjacentPreviousDocumentDisplayName,
                        adjacentNextDocumentDisplayName: adjacentNextDocumentDisplayName,
                        selectDocumentNamedFromGrid: selectDocumentNamedFromGrid,
                        selectScreenDocumentNamedForSpeechOpen: selectScreenDocumentNamedForSpeechOpen,
                        resizeVisibleBoxCount: resizeSelectedDocumentGrid,
                        moveFunctionKeySlot: { sourceIndex, targetIndex, span, gridDimensions, timingRequest in
                            moveSelectedDocumentSlot(
                                from: sourceIndex,
                                to: targetIndex,
                                span: span,
                                gridDimensions: gridDimensions,
                                movementTiming: timingRequest
                            )
                        },
                        duplicateFunctionKeySlot: duplicateSelectedDocumentSlot,
                        updateFunctionKeySlot: updateSelectedDocumentSlot,
                        currentFunctionKeySlotLines: {
                            functionKeySlotLines
                        },
                        restoreFunctionKeySlotLines: { slotLines in
                            return persistSlotLines(slotLines)
                        },
                        restoreMovementSlotLines: { slotLines, timingRequest in
                            persistSlotLines(slotLines, movementTiming: timingRequest)
                        },
                        restoreCompleteGridStateInContentView: { snapshot, publishVisibleGridState in
                            restoreCompleteGridState(
                                snapshot,
                                publishVisibleGridState: publishVisibleGridState
                            )
                        },
                        loadGridDimensions: loadStoredGridDimensions,
                        saveGridDimensions: { documentName, gridDimensions in
                            saveGridDimensions(gridDimensions, for: documentName)
                        },
                        openKeyboardScreen: {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                isKeyboardScreenPresented = true
                            }
                        },
                        openSettingsScreen: {
                            showSettingsScreen()
                        },
                        isSettingsScreenPresented: isSettingsScreenPresented,
                        settingsBLEText: $settingsBLEText
                    )
                    .frame(width: containerWidth, height: containerHeight)
                    .ignoresSafeArea(.keyboard)
                    .offset(x: isKeyboardScreenPresented ? containerWidth : 0)

                    if isSettingsScreenPresented {
                        launchedSettingsScreen
                            .frame(width: containerWidth, height: containerHeight)
                            .transition(.move(edge: .trailing))
                    }
                }
                .frame(width: containerWidth, height: containerClipHeight, alignment: .top)
                .clipped()
                .ignoresSafeArea(.keyboard)
            }
            .ignoresSafeArea(.keyboard)
        }
        .ignoresSafeArea(.keyboard)
        .background { 
            mainScreenBackgroundView
        }
        .id(isStatusBarVisible)
        .ignoresSafeArea(.keyboard)
        .statusBarHidden(!isStatusBarVisible)
        .alert(mainScreenSaveAlertTitle, isPresented: $isMainScreenSaveAlertPresented) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(mainScreenSaveAlertMessage)
        }
        .onAppear {
            presentInitialSettingsScreenIfNeeded()
            applyKeepScreenAwakePreference()
        }
        .task {
            applyStartupOutputModeIfNeeded()
            SpeechSubstitutions.ensureFileExists()
            refreshBackgroundImageFiles()
            ensureDefaultFunctionKeysFile()
            updateLoadedBackgroundImageForVisibleScreen()
            refreshOrientationState()
            updateTransportStateForOutputMode()
        }
        .task {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            defer {
                UIDevice.current.endGeneratingDeviceOrientationNotifications()
            }

            for await _ in NotificationCenter.default.notifications(named: UIDevice.orientationDidChangeNotification) {
                refreshOrientationState()
            }
        }
        .onChange(of: selectedBackgroundImageIndex) {
            refreshBackgroundImageFiles()
            updateLoadedBackgroundImageForVisibleScreen()
        }
        .onChange(of: selectedBackgroundImagePath) {
            refreshBackgroundImageFiles()
            updateLoadedBackgroundImageForVisibleScreen()
        }
        .onChange(of: selectedBackgroundImageName) {
            refreshBackgroundImageFiles()
            if !isRestoringBackgroundImageSelection {
                saveBackgroundImageSelection(for: selectedDocumentName)
            }
            updateLoadedBackgroundImageForVisibleScreen()
        }
        .onChange(of: isSettingsScreenPresented) {
            updateLoadedBackgroundImageForVisibleScreen()
        }
        .onChange(of: backgroundImageOpacity) {
            if !isRestoringBackgroundImageSelection {
                saveBackgroundImageOpacity(for: selectedDocumentName)
            }
        }
        .onChange(of: outputModeRawValue) {
            updateTransportStateForOutputMode()
        }
        .onChange(of: keepScreenAwake) {
            applyKeepScreenAwakePreference()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active {
                applyKeepScreenAwakePreference()
            }
        }
    }

    private func applyKeepScreenAwakePreference() {
        UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
    }

    private func updateTransportStateForOutputMode() {
        switch OutputMode(persistedValue: outputModeRawValue) {
        case .none:
            macConnection.stop()
            ble.stop()
        case .esp32:
            macConnection.stop()
            ble.startScan()
        case .mac:
            ble.stop()
            macConnection.start()
        }
    }

    private func applyStartupOutputModeIfNeeded() {
        guard !didApplyStartupOutputMode else { return }
        didApplyStartupOutputMode = true
        outputModeRawValue = OutputMode.none.rawValue
    }

    private func refreshOrientationState() {
        if let activeScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) {
            let interfaceOrientation = activeScene.effectiveGeometry.interfaceOrientation
            if interfaceOrientation.isLandscape {
                AppRuntimeFlags.orientationState = true
                return
            }
            if interfaceOrientation.isPortrait {
                AppRuntimeFlags.orientationState = false
                return
            }

            if let keyWindow = activeScene.keyWindow {
                AppRuntimeFlags.orientationState = keyWindow.bounds.width > keyWindow.bounds.height
                return
            }
        }

        let deviceOrientation = UIDevice.current.orientation
        if deviceOrientation.isLandscape {
            AppRuntimeFlags.orientationState = true
            return
        }
        if deviceOrientation.isPortrait {
            AppRuntimeFlags.orientationState = false
            return
        }

        AppRuntimeFlags.orientationState = isPad
    }
    private static func defaultFunctionKeyTitles() -> [String] {
        (1...defaultNamedFunctionKeyCount).map { "F\($0)" }
    }

    private static func makeDefaultFunctionKeys() -> [FunctionKeyEntry] {
        let namedEntries = (1...defaultNamedFunctionKeyCount).map { index in
            FunctionKeyEntry(rawLine: "F\(index)", sendTexts: ["F\(index)"], alternateDisplayText: nil, buttonColorCode: nil, isBlankPlaceholder: false, isHiddenInNormalMode: false)
        }
        let emptyEntries = Array(
            repeating: FunctionKeyEntry(rawLine: "", sendTexts: [], alternateDisplayText: nil, buttonColorCode: nil, isBlankPlaceholder: false, isHiddenInNormalMode: false),
            count: maxFunctionKeyCount - defaultNamedFunctionKeyCount
        )

        return namedEntries + emptyEntries
    }

    private func defaultFunctionKeys() -> [FunctionKeyEntry] {
        Self.makeDefaultFunctionKeys()
    }


    private func documentsDirectoryURL() -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    private func ensureDefaultFunctionKeysFile() {
        guard let documentsDirectoryURL = documentsDirectoryURL() else {
            functionKeys = defaultFunctionKeys()
            loadedFunctionKeySlotCount = defaultNamedFunctionKeyCount
            return
        }

        let existingURLs = (try? FileManager.default.contentsOfDirectory(
            at: documentsDirectoryURL,
            includingPropertiesForKeys: [URLResourceKey.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let existingScreenURLs = preferredScreenDocumentURLs(
            from: existingURLs.filter { url in
                let values = try? url.resourceValues(forKeys: [URLResourceKey.isRegularFileKey])
                return values?.isRegularFile == true
            }
        )
        let fileURL = documentsDirectoryURL.appendingPathComponent(screenDocumentFileName(forBaseName: defaultStartupScreenBaseName))

        if existingScreenURLs.isEmpty,
           !FileManager.default.fileExists(atPath: fileURL.path) {
            let defaultContents = Self.defaultFunctionKeyTitles().joined(separator: "\n")

            do {
                try defaultContents.write(to: fileURL, atomically: true, encoding: .utf8)
            } catch {
                functionKeys = defaultFunctionKeys()
                return
            }
        }

        refreshDocumentFiles()
        selectInitialDocument()
    }

    private func createScreensFromImportedTSV(
        _ importedLines: [String],
        sourceBaseName: String,
        gridDimensions: GridDimensions?
    ) -> TSVScreenCreationResult {
        guard !importedLines.isEmpty else {
            return TSVScreenCreationResult(createdFileNames: [], errorMessage: "The imported TSV contains no entries.")
        }

        guard let directoryURL = documentsDirectoryURL() else {
            return TSVScreenCreationResult(createdFileNames: [], errorMessage: "Couldn't access the documents folder.")
        }

        let resolvedDimensions = gridDimensions ?? functionKeyGridDimensions(for: min(importedLines.count, maxFunctionKeyCount))
        guard (1...maxGridDimension).contains(resolvedDimensions.columns),
              (1...maxGridDimension).contains(resolvedDimensions.rows) else {
            return TSVScreenCreationResult(createdFileNames: [], errorMessage: "The imported TSV could not be assigned a valid grid.")
        }

        let cellCount = resolvedDimensions.columns * resolvedDimensions.rows
        let chunks: [[String]]
        if gridDimensions == nil {
            guard importedLines.count <= maxFunctionKeyCount,
                  cellCount >= importedLines.count else {
                return TSVScreenCreationResult(createdFileNames: [], errorMessage: "The imported TSV must contain between 1 and 400 entries.")
            }
            chunks = [importedLines]
        } else {
            chunks = stride(from: 0, to: importedLines.count, by: cellCount).map { start in
                Array(importedLines[start..<min(start + cellCount, importedLines.count)])
            }
        }

        var createdURLs: [URL] = []
        for (chunkIndex, chunk) in chunks.enumerated() {
            let targetURL: URL
            if gridDimensions == nil {
                targetURL = nextAvailableImportedScreenURL(
                    in: directoryURL,
                    sourceBaseName: sourceBaseName
                )
            } else {
                targetURL = nextAvailableSplitScreenURL(
                    in: directoryURL,
                    sourceBaseName: sourceBaseName,
                    startingOrdinal: chunkIndex + 1
                )
            }

            let fileResult = createImportedScreenFile(
                lines: chunk,
                targetURL: targetURL,
                gridDimensions: resolvedDimensions,
                directoryURL: directoryURL
            )
            if let createdURL = fileResult.url {
                createdURLs.append(createdURL)
            } else {
                let fileManager = FileManager.default
                for createdURL in createdURLs {
                    try? fileManager.removeItem(at: createdURL)
                    try? fileManager.removeItem(at: configURL(forDocumentURL: createdURL))
                }
                return TSVScreenCreationResult(
                    createdFileNames: [],
                    errorMessage: fileResult.errorMessage ?? "Couldn't create the imported screen."
                )
            }
        }

        guard let firstCreatedURL = createdURLs.first else {
            return TSVScreenCreationResult(createdFileNames: [], errorMessage: "The imported TSV contains no entries.")
        }

        refreshDocumentFiles()
        loadFunctionKeys(from: firstCreatedURL)
        return TSVScreenCreationResult(
            createdFileNames: createdURLs.map(\.lastPathComponent),
            errorMessage: nil
        )
    }

    private func createImportedScreenFile(
        lines: [String],
        targetURL: URL,
        gridDimensions: GridDimensions,
        directoryURL: URL
    ) -> (url: URL?, errorMessage: String?) {
        let targetConfigURL = configURL(forDocumentURL: targetURL)
        let cellCount = gridDimensions.columns * gridDimensions.rows
        let storedLines = lines + Array(repeating: "_", count: cellCount - lines.count)
        let screenContents = storedLines
            .map(escapedSlotLineForPersistence)
            .joined(separator: "\n")
        var config = defaultScreenConfig(
            for: targetURL.lastPathComponent,
            requiredBoxCount: lines.count
        )
        config.grid = ScreenConfig.Grid(
            rows: gridDimensions.rows,
            columns: gridDimensions.columns
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        guard let configData = try? encoder.encode(config) else {
            return (nil, "The imported screen configuration could not be prepared.")
        }

        let stagedScreenURL = directoryURL
            .appendingPathComponent(".\(UUID().uuidString).screen-import")
        let stagedConfigURL = directoryURL
            .appendingPathComponent(".\(UUID().uuidString).config-import")
        let fileManager = FileManager.default
        var createdScreen = false

        defer {
            try? fileManager.removeItem(at: stagedScreenURL)
            try? fileManager.removeItem(at: stagedConfigURL)
        }

        do {
            try screenContents.write(to: stagedScreenURL, atomically: true, encoding: .utf8)
            try configData.write(to: stagedConfigURL, options: [.atomic])
            try fileManager.moveItem(at: stagedScreenURL, to: targetURL)
            createdScreen = true

            do {
                try fileManager.moveItem(at: stagedConfigURL, to: targetConfigURL)
            } catch {
                if createdScreen {
                    try? fileManager.removeItem(at: targetURL)
                }
                throw error
            }

            return (targetURL, nil)
        } catch {
            if createdScreen {
                try? fileManager.removeItem(at: targetURL)
            }
            return (nil, "Couldn't create the imported screen: \(error.localizedDescription)")
        }
    }

    private func nextAvailableSplitScreenURL(
        in directoryURL: URL,
        sourceBaseName: String,
        startingOrdinal: Int
    ) -> URL {
        let trimmedSourceBaseName = sourceBaseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeBaseName = isValidImportedScreenBaseName(trimmedSourceBaseName)
            ? trimmedSourceBaseName
            : "imported"
        let existingFileNameKeys = existingDocumentDirectoryFileNameKeys(in: directoryURL)
        var ordinal = max(startingOrdinal, 1)

        while true {
            let baseName = "\(safeBaseName)_\(ordinal)"
            let candidateFileName = screenDocumentFileName(forBaseName: baseName)
            let candidateURL = directoryURL.appendingPathComponent(candidateFileName)
            let candidateConfigURL = configURL(forDocumentURL: candidateURL)

            if !existingFileNameKeys.contains(candidateFileName.lowercased()),
               !existingFileNameKeys.contains(candidateConfigURL.lastPathComponent.lowercased()) {
                return candidateURL
            }

            ordinal += 1
        }
    }

    private func nextAvailableImportedScreenURL(
        in directoryURL: URL,
        sourceBaseName: String
    ) -> URL {
        let trimmedSourceBaseName = sourceBaseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeBaseName = isValidImportedScreenBaseName(trimmedSourceBaseName)
            ? trimmedSourceBaseName
            : "imported"
        let existingFileNameKeys = existingDocumentDirectoryFileNameKeys(in: directoryURL)
        var suffix = 0

        while true {
            let baseName = suffix == 0 ? safeBaseName : "\(safeBaseName)_\(suffix)"
            let candidateFileName = screenDocumentFileName(forBaseName: baseName)
            let candidateURL = directoryURL.appendingPathComponent(candidateFileName)
            let candidateConfigURL = configURL(forDocumentURL: candidateURL)

            if !existingFileNameKeys.contains(candidateFileName.lowercased()),
               !existingFileNameKeys.contains(candidateConfigURL.lastPathComponent.lowercased()) {
                return candidateURL
            }

            suffix += 1
        }
    }

    private func isValidImportedScreenBaseName(_ baseName: String) -> Bool {
        guard !baseName.isEmpty,
              baseName != ".",
              baseName != "..",
              !baseName.contains("/"),
              !baseName.contains("\\"),
              !baseName.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            return false
        }

        return true
    }

    private func existingDocumentDirectoryFileNameKeys(in directoryURL: URL) -> Set<String> {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        return Set(urls.map { $0.lastPathComponent.lowercased() })
    }

    private func refreshDocumentFiles() {
        defer {
            NotificationCenter.default.post(name: .mainButtonImageFilesDidRefresh, object: nil)
        }
        guard let documentsDirectoryURL = documentsDirectoryURL() else {
            documentFiles = []
            documentDirectorySnapshot = []
            return
        }

        do {
            var urls = try FileManager.default.contentsOfDirectory(
                at: documentsDirectoryURL,
                includingPropertiesForKeys: [URLResourceKey.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )

            let updatedDocumentFiles = preferredScreenDocumentURLs(
                from: urls.filter { url in
                    let values = try? url.resourceValues(forKeys: [URLResourceKey.isRegularFileKey])
                    return values?.isRegularFile == true
                }
            )
            if isDeletingAllData {
            } else {
                if ensureScreenConfigFilesFromAppStorageFallback(for: updatedDocumentFiles) {
                    urls = try FileManager.default.contentsOfDirectory(
                        at: documentsDirectoryURL,
                        includingPropertiesForKeys: [URLResourceKey.isRegularFileKey],
                        options: [.skipsHiddenFiles]
                    )
                }
            }
            documentFiles = updatedDocumentFiles
            documentDirectorySnapshot = urls
        } catch {
            documentFiles = []
            documentDirectorySnapshot = []
        }
    }

    private func refreshDocumentFilesAfterDeletingAllData() {
        isDeletingAllData = true
        defer {
            isDeletingAllData = false
        }
        refreshDocumentFiles()
    }

    private func refreshBackgroundImageFiles() {
        guard let documentsDirectoryURL = documentsDirectoryURL() else {
            backgroundImageFiles = []
            loadedBackgroundImage = nil
            return
        }

        let supportedExtensions = Set(["png", "jpg", "jpeg", "heic", "heif", "gif", "bmp", "tiff", "webp"])
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: documentsDirectoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        backgroundImageFiles = urls
            .filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile == true && supportedExtensions.contains(url.pathExtension.lowercased())
            }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func reloadBackgroundImage() {
        let maxPixelDimension = max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) * UIScreen.main.scale

        if !selectedBackgroundImagePath.isEmpty {
            let pathImageURL = URL(fileURLWithPath: selectedBackgroundImagePath)
            let pathExists = FileManager.default.fileExists(atPath: pathImageURL.path)
            if pathExists {
                selectedBackgroundImageName = pathImageURL.lastPathComponent
                if let pathImageIndex = backgroundImageFiles.firstIndex(where: { $0.path == pathImageURL.path }) {
                    selectedBackgroundImageIndex = pathImageIndex + 1
                }
                startBackgroundImageDecode(imageURL: pathImageURL, maxPixelDimension: maxPixelDimension)
                return
            }
        }

        if !selectedBackgroundImageName.isEmpty,
           let namedImageURL = backgroundImageFiles.first(where: { $0.lastPathComponent == selectedBackgroundImageName }) {
            selectedBackgroundImagePath = namedImageURL.path
            if let namedImageIndex = backgroundImageFiles.firstIndex(where: { $0.lastPathComponent == selectedBackgroundImageName }) {
                selectedBackgroundImageIndex = namedImageIndex + 1
            }
            startBackgroundImageDecode(imageURL: namedImageURL, maxPixelDimension: maxPixelDimension)
            return
        }

        guard selectedBackgroundImageIndex > 0 else {
            backgroundImageLoadRequestID = UUID()
            selectedBackgroundImagePath = ""
            selectedBackgroundImageName = ""
            loadedBackgroundImage = nil
            return
        }

        let imageIndex = selectedBackgroundImageIndex - 1
        guard backgroundImageFiles.indices.contains(imageIndex) else {
            backgroundImageLoadRequestID = UUID()
            loadedBackgroundImage = nil
            return
        }

        let resolvedImageURL = backgroundImageFiles[imageIndex]
        selectedBackgroundImagePath = resolvedImageURL.path
        selectedBackgroundImageName = resolvedImageURL.lastPathComponent
        startBackgroundImageDecode(imageURL: resolvedImageURL, maxPixelDimension: maxPixelDimension)
    }

    private func startBackgroundImageDecode(imageURL: URL, maxPixelDimension: CGFloat) {
        let requestID = UUID()
        backgroundImageLoadRequestID = requestID
        loadedBackgroundImage = nil

        Task.detached(priority: .userInitiated) {
            let decodedImage = downsampledUIImage(at: imageURL, maxPixelDimension: maxPixelDimension)

            await MainActor.run {
                guard backgroundImageLoadRequestID == requestID else {
                    return
                }

                guard !isSettingsScreenPresented else {
                    return
                }

                guard selectedBackgroundImagePath == imageURL.path,
                      selectedBackgroundImageName == imageURL.lastPathComponent else {
                    return
                }

                loadedBackgroundImage = decodedImage
            }
        }
    }

    private func updateLoadedBackgroundImageForVisibleScreen() {
        if isSettingsScreenPresented {
            backgroundImageLoadRequestID = UUID()
            loadedBackgroundImage = nil
        } else {
            reloadBackgroundImage()
        }
    }

    private func selectInitialDocument() {
        guard !documentFiles.isEmpty else {
            functionKeys = defaultFunctionKeys()
            selectedDocumentName = screenDocumentFileName(forBaseName: defaultStartupScreenBaseName)
            loadedFunctionKeySlotCount = defaultNamedFunctionKeyCount
            return
        }

        if let savedFileURL = documentFiles.first(where: { $0.lastPathComponent == selectedDocumentName }) {
            loadFunctionKeys(from: savedFileURL)
            return
        }

        loadFunctionKeys(from: documentFiles[0])
    }

    private func loadFunctionKeys(from fileURL: URL) {
        midiDocumentSession = UUID()
        do {
            let contents = try String(contentsOf: fileURL, encoding: .utf8)
            let loadedTitles = normalizedSlotLines(from: contents)
            loadedScreenConfig = loadScreenConfigForDocument(
                fileURL,
                requiredBoxCount: min(max(loadedTitles.count, 1), maxFunctionKeyCount)
            )
            applySlotLines(loadedTitles)
            loadedScreenBaselineURL = fileURL
            loadedScreenBaselineText = contents
            selectedDocumentName = fileURL.lastPathComponent
            restoreBackgroundImageSelection(for: selectedDocumentName)
        } catch {
            loadedScreenBaselineURL = nil
            loadedScreenBaselineText = nil
            loadedScreenConfig = nil
            functionKeySlotLines = []
            functionKeys = Array(repeating: FunctionKeyEntry(rawLine: "", sendTexts: [], alternateDisplayText: nil, buttonColorCode: nil, isBlankPlaceholder: false, isHiddenInNormalMode: false), count: maxFunctionKeyCount)
            loadedFunctionKeySlotCount = 0
        }
    }

    @discardableResult
    private func createTemplateFromSelectedDocument(
        requestedName: String,
        description: String?,
        expectedSourceDocumentName: String
    ) throws -> TemplateCreationResult {
        guard selectedDocumentName == expectedSourceDocumentName else {
            throw TemplateCreationError.sourceSelectionChanged(
                expected: expectedSourceDocumentName,
                actual: selectedDocumentName
            )
        }
        guard let sourceDocumentURL = selectedDocumentURL() else {
            let unresolvedSourceURL = documentsDirectoryURL()?
                .appendingPathComponent(expectedSourceDocumentName) ??
                URL(fileURLWithPath: expectedSourceDocumentName)
            throw TemplateCreationError.sourceNotFound(unresolvedSourceURL)
        }
        if let documentsDirectoryURL = documentsDirectoryURL()?.standardizedFileURL {
            guard sourceDocumentURL.deletingLastPathComponent().standardizedFileURL == documentsDirectoryURL else {
                throw TemplateCreationError.destinationOutsideDocuments(sourceDocumentURL)
            }
        }

        return try createTemplateDocument(
            from: sourceDocumentURL,
            expectedSourceDocumentName: expectedSourceDocumentName,
            requestedTemplateName: requestedName,
            description: description,
            selectedSourceDocumentName: { selectedDocumentName },
            maximumButtonCount: maxFunctionKeyCount,
            effectiveButtonLineCount: { contents in
                normalizedSlotLines(from: contents).count
            }
        )
    }

    @discardableResult
    private func applyTemplateToSelectedDocument(
        _ templateURL: URL,
        expectedTargetDocumentName: String
    ) throws -> TemplateApplicationResult {
        guard selectedDocumentName == expectedTargetDocumentName else {
            throw TemplateApplicationError.targetSelectionChanged(
                expected: expectedTargetDocumentName,
                actual: selectedDocumentName
            )
        }
        guard let targetDocumentURL = selectedDocumentURL() else {
            let unresolvedTargetURL = documentsDirectoryURL()?
                .appendingPathComponent(expectedTargetDocumentName) ??
                URL(fileURLWithPath: expectedTargetDocumentName)
            throw TemplateApplicationError.targetNotFound(unresolvedTargetURL)
        }

        let result = try applyTemplateDocument(
            at: templateURL,
            to: targetDocumentURL,
            expectedTargetDocumentName: expectedTargetDocumentName,
            activeTargetDocumentName: { selectedDocumentName },
            maximumButtonCount: maxFunctionKeyCount,
            effectiveButtonLineCount: { contents in
                normalizedSlotLines(from: contents).count
            }
        )

        loadFunctionKeys(from: targetDocumentURL)
        synchronizeLegacyConfigurationValues(
            result.screenConfig,
            for: expectedTargetDocumentName
        )
        return result
    }

    private func synchronizeLegacyConfigurationValues(
        _ config: ScreenConfig,
        for documentName: String
    ) {
        var fontSizes = loadDocumentFontSizes()
        fontSizes[documentName] = config.fontSize
        saveDocumentFontSizes(fontSizes)

        var gridDimensions = loadDocumentGridDimensions()
        gridDimensions[documentName] = StoredGridDimensions(
            columns: config.grid.columns,
            rows: config.grid.rows
        )
        saveDocumentGridDimensions(gridDimensions)

        mainGridBackgroundOpacity = config.buttonsBackgroundOpacity ?? ScreenConfig.defaultButtonsBackgroundOpacity
        documentFontSizeRefreshToken += 1
    }

    private func normalizedSlotLines(from contents: String) -> [String] {
        contents
            .components(separatedBy: CharacterSet.newlines.union(.init(charactersIn: "\t")))
            .compactMap { line -> String? in
                let normalizedLine = line.replacingOccurrences(of: "\r", with: "")
                let trimmedLine = normalizedLine.trimmingCharacters(in: .whitespacesAndNewlines)

                guard !trimmedLine.isEmpty, !trimmedLine.hasPrefix("//") else {
                    return nil
                }

                return normalizedLine
            }
    }

    private func escapedSlotLineForPersistence(_ line: String) -> String {
        line
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    private func applySlotLines(_ slotLines: [String]) {
        functionKeySlotLines = Array(slotLines.prefix(maxFunctionKeyCount))
        let parsedFunctionKeys = normalizedFunctionKeys(from: functionKeySlotLines)
        functionKeys = parsedFunctionKeys.entries
        loadedFunctionKeySlotCount = parsedFunctionKeys.definedSlotCount
    }

    private func normalizedFunctionKeys(from loadedTitles: [String]) -> (entries: [FunctionKeyEntry], definedSlotCount: Int) {
        let firstHundred = Array(loadedTitles.prefix(maxFunctionKeyCount))

        let entries = (0..<maxFunctionKeyCount).map { index in
            guard index < firstHundred.count else {
                return FunctionKeyEntry(rawLine: "", sendTexts: [], alternateDisplayText: nil, buttonColorCode: nil, isBlankPlaceholder: false, isHiddenInNormalMode: false)
            }

            return functionKeyEntry(from: firstHundred[index])
        }

        return (entries, firstHundred.count)
    }

    private func selectedDocumentURL() -> URL? {
        documentURL(forDocumentName: selectedDocumentName)
    }

    private func documentURL(forDocumentName documentName: String) -> URL? {
        if let matchingURL = documentFiles.first(where: { $0.lastPathComponent == documentName }) {
            return matchingURL
        }

        if isScreenDocumentFileName(documentName),
           let matchingURL = documentFiles.first(where: {
               screenDocumentBaseKey(for: $0.lastPathComponent) == screenDocumentBaseKey(for: documentName)
           }) {
            return matchingURL
        }

        return documentsDirectoryURL()?.appendingPathComponent(documentName)
    }

    @discardableResult
    private func persistSlotLines(
        _ slotLines: [String],
        movementTiming: MainGridEditTimingRequest? = nil
    ) -> Bool {
        let persistenceStartedAt = MainGridEditTiming.now()
        let normalizedLines = Array(slotLines.prefix(maxFunctionKeyCount))
            .map(escapedSlotLineForPersistence)
        let contents = normalizedLines.joined(separator: "\n")
        defer {
            if let movementTiming {
                MainGridEditTiming.emit(
                    movementTiming,
                    phase: "persistence-total",
                    startedAt: persistenceStartedAt
                )
            }
        }

        let saveStartedAt = MainGridEditTiming.now()
        let saveResult = saveMainScreenText(contents)
        if let movementTiming {
            MainGridEditTiming.emit(
                movementTiming,
                phase: "persistence-disk",
                startedAt: saveStartedAt
            )
        }

        switch saveResult {
        case .saved, .unchanged:
            let publicationStartedAt = MainGridEditTiming.now()
            applySlotLines(normalizedLines)
            if let movementTiming {
                MainGridEditTiming.emit(
                    movementTiming,
                    phase: "slot-parse-publication",
                    startedAt: publicationStartedAt
                )
            }
            return true
        case .conflict:
            presentMainScreenSaveAlert(
                title: "File Changed Externally",
                message: "This screen was changed outside ESP.\nYour edit has not been saved."
            )
            return false
        case .missing:
            presentMainScreenSaveAlert(
                title: "File Removed",
                message: "This screen was removed outside ESP.\nYour edit has not been saved."
            )
            return false
        case .failed:
            presentMainScreenSaveAlert(
                title: "File Could Not Be Saved",
                message: "Your edit has not been saved."
            )
            return false
        }
    }

    @discardableResult
    private func restoreCompleteGridState(
        _ snapshot: GridStateSnapshot,
        publishVisibleGridState: () -> Void
    ) -> Bool {
        guard snapshot.isConsistent,
              snapshot.documentName == selectedDocumentName,
              let documentURL = selectedDocumentURL(),
              let loadedScreenBaselineURL,
              loadedScreenBaselineURL.standardizedFileURL == documentURL.standardizedFileURL,
              let loadedScreenBaselineText else {
            return false
        }

        let fileManager = FileManager.default
        let configFileURL = configURL(forDocumentURL: documentURL)
        let currentRawText: String
        do {
            currentRawText = try String(contentsOf: documentURL, encoding: .utf8)
        } catch {
            presentMainScreenSaveAlert(
                title: "Grid State Could Not Be Restored",
                message: "The screen document could not be read."
            )
            return false
        }

        guard currentRawText == loadedScreenBaselineText else {
            presentMainScreenSaveAlert(
                title: "File Changed Externally",
                message: "This screen was changed outside ESP.\nUndo or Redo was not applied."
            )
            return false
        }

        let configFilePreviouslyExisted = fileManager.fileExists(atPath: configFileURL.path)
        guard configFilePreviouslyExisted == (loadedScreenConfig != nil) else {
            presentMainScreenSaveAlert(
                title: "File Changed Externally",
                message: "The screen configuration changed outside ESP.\nUndo or Redo was not applied."
            )
            return false
        }

        let previousConfigData: Data?
        if configFilePreviouslyExisted {
            guard let data = try? Data(contentsOf: configFileURL),
                  let diskConfig = try? JSONDecoder().decode(ScreenConfig.self, from: data),
                  let loadedScreenConfig,
                  diskConfig == loadedScreenConfig else {
                presentMainScreenSaveAlert(
                    title: "File Changed Externally",
                    message: "The screen configuration changed outside ESP.\nUndo or Redo was not applied."
                )
                return false
            }
            previousConfigData = data
        } else {
            previousConfigData = nil
        }

        var restoredConfig = loadedScreenConfig ?? screenConfigFromAppStorageFallback(
            for: selectedDocumentName,
            requiredBoxCount: max(snapshot.slotLines.count, 1)
        )
        restoredConfig.grid = snapshot.structuralConfiguration

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let restoredConfigData = try? encoder.encode(restoredConfig) else {
            presentMainScreenSaveAlert(
                title: "Grid State Could Not Be Restored",
                message: "The screen configuration could not be prepared."
            )
            return false
        }

        let restoredRawText = snapshot.slotLines
            .map(escapedSlotLineForPersistence)
            .joined(separator: "\n")
        let previousRawData = Data(currentRawText.utf8)

        do {
            try restoredConfigData.write(to: configFileURL, options: [.atomic])
        } catch {
            presentMainScreenSaveAlert(
                title: "Grid State Could Not Be Restored",
                message: "The screen configuration could not be saved."
            )
            return false
        }

        do {
            try Data(restoredRawText.utf8).write(to: documentURL, options: [.atomic])
        } catch {
            let rawRecoverySucceeded = (try? previousRawData.write(to: documentURL, options: [.atomic])) != nil
            let configRecoverySucceeded: Bool

            if let previousConfigData {
                configRecoverySucceeded = (try? previousConfigData.write(to: configFileURL, options: [.atomic])) != nil
            } else {
                do {
                    try fileManager.removeItem(at: configFileURL)
                    configRecoverySucceeded = true
                } catch {
                    configRecoverySucceeded = false
                }
            }

            let recoveryMessage = rawRecoverySucceeded && configRecoverySucceeded
                ? "Undo or Redo was not applied."
                : "The original state could not be fully recovered."
            presentMainScreenSaveAlert(
                title: "Grid State Could Not Be Restored",
                message: recoveryMessage
            )
            return false
        }

        loadedScreenConfig = restoredConfig
        var storedGridDimensions = loadDocumentGridDimensions()
        storedGridDimensions[selectedDocumentName] = StoredGridDimensions(
            columns: snapshot.columns,
            rows: snapshot.rows
        )
        saveDocumentGridDimensions(storedGridDimensions)
        applySlotLines(snapshot.slotLines)
        self.loadedScreenBaselineURL = documentURL
        self.loadedScreenBaselineText = restoredRawText
        publishVisibleGridState()
        return true
    }

    private func saveMainScreenText(_ text: String) -> MainScreenSaveResult {
        guard let loadedScreenBaselineURL,
              let loadedScreenBaselineText,
              loadedScreenBaselineURL.lastPathComponent == selectedDocumentName else {
            return .failed
        }

        guard FileManager.default.fileExists(atPath: loadedScreenBaselineURL.path) else {
            return .missing
        }

        do {
            let diskText = try String(contentsOf: loadedScreenBaselineURL, encoding: .utf8)

            if diskText == text {
                self.loadedScreenBaselineText = diskText
                return .unchanged
            }

            guard diskText == loadedScreenBaselineText else {
                return .conflict
            }

            try text.write(to: loadedScreenBaselineURL, atomically: true, encoding: .utf8)
            self.loadedScreenBaselineText = text
            return .saved
        } catch {
            return .failed
        }
    }

    private func presentMainScreenSaveAlert(title: String, message: String) {
        mainScreenSaveAlertTitle = title
        mainScreenSaveAlertMessage = message
        isMainScreenSaveAlertPresented = true
    }

    private func saveSelectedDocumentAndReload(_ text: String) {
        defer {
        }
        guard let selectedDocumentURL = selectedDocumentURL() else { return }

        do {
            try text.write(to: selectedDocumentURL, atomically: true, encoding: .utf8)
            let loadedTitles = normalizedSlotLines(from: text)
            applySlotLines(loadedTitles)
        } catch {
            loadFunctionKeys(from: selectedDocumentURL)
        }
    }

    private func fontSize(for fileName: String) -> Double {
        if fileName == selectedDocumentName,
           let config = loadedScreenConfig {
            return config.fontSize
        }

        return loadDocumentFontSizes()[fileName] ?? defaultDocumentFontSize
    }

    private func updateDocumentFontSize(_ newFontSize: Double) {
        var updatedFontSizes = loadDocumentFontSizes()
        updatedFontSizes[selectedDocumentName] = newFontSize
        saveDocumentFontSizes(updatedFontSizes)

        if let selectedDocumentURL = existingScreenDocumentURLForConfigWrite(
            documentName: selectedDocumentName,
            caller: "updateDocumentFontSize"
        ) {
            var updatedConfig = loadedScreenConfig ?? screenConfigFromAppStorageFallback(
                for: selectedDocumentName,
                requiredBoxCount: requiredBoxCountForDocumentURL(selectedDocumentURL)
            )
            updatedConfig.fontSize = newFontSize
            loadedScreenConfig = updatedConfig
            _ = saveScreenConfig(updatedConfig, for: selectedDocumentURL)
        } else if var updatedConfig = loadedScreenConfig {
            updatedConfig.fontSize = newFontSize
            loadedScreenConfig = updatedConfig
        }

        documentFontSizeRefreshToken += 1
    }

    private func buttonsBackgroundOpacity(for fileName: String) -> Double {
        if fileName == selectedDocumentName,
           let configOpacity = loadedScreenConfig?.buttonsBackgroundOpacity {
            return configOpacity
        }

        return mainGridBackgroundOpacity
    }

    private func updateButtonsBackgroundOpacity(_ newOpacity: Double) {
        let sanitizedOpacity = min(max(newOpacity, 0), 1)
        mainGridBackgroundOpacity = sanitizedOpacity

        updateScreenConfig(for: selectedDocumentName) { config in
            config.buttonsBackgroundOpacity = sanitizedOpacity
        }
    }

    private func loadDocumentFontSizes() -> [String: Double] {
        guard let data = documentFontSizesData.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data) else {
            return [:]
        }

        return decoded
    }

    private func saveDocumentFontSizes(_ fontSizes: [String: Double]) {
        guard let data = try? JSONEncoder().encode(fontSizes),
              let encoded = String(data: data, encoding: .utf8) else {
            return
        }

        documentFontSizesData = encoded
    }

    private func existingScreenDocumentURLForConfigWrite(documentName: String, caller: String) -> URL? {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedDocumentName.isEmpty,
              isScreenDocumentFileName(trimmedDocumentName) else {
            return nil
        }

        let resolvedURL: URL?
        if let matchingURL = documentFiles.first(where: { $0.lastPathComponent == trimmedDocumentName }) {
            resolvedURL = matchingURL
        } else if let matchingURL = documentFiles.first(where: {
            screenDocumentBaseKey(for: $0.lastPathComponent) == screenDocumentBaseKey(for: trimmedDocumentName)
        }) {
            resolvedURL = matchingURL
        } else {
            resolvedURL = documentsDirectoryURL()?.appendingPathComponent(trimmedDocumentName)
        }

        guard let resolvedURL,
              FileManager.default.fileExists(atPath: resolvedURL.path),
              isScreenDocumentURL(resolvedURL) else {
            return nil
        }

        return resolvedURL
    }

    private func loadScreenConfigForDocument(_ documentURL: URL, requiredBoxCount: Int) -> ScreenConfig {
        if let config = loadScreenConfig(for: documentURL) {
            return config
        }

        return screenConfigFromAppStorageFallback(
            for: documentURL.lastPathComponent,
            requiredBoxCount: requiredBoxCount
        )
    }

    @discardableResult
    private func ensureScreenConfigFilesFromAppStorageFallback(for documentURLs: [URL]) -> Bool {
        var didCreateConfigFile = false
        for documentURL in documentURLs {
            guard FileManager.default.fileExists(atPath: documentURL.path),
                  isScreenDocumentURL(documentURL) else {
                continue
            }

            if loadScreenConfig(for: documentURL) != nil {
                continue
            }

            let requiredBoxCount = requiredBoxCountForDocumentURL(documentURL)
            let config = screenConfigFromAppStorageFallback(
                for: documentURL.lastPathComponent,
                requiredBoxCount: requiredBoxCount
            )
            let didSave = saveScreenConfig(config, for: documentURL)
            didCreateConfigFile = didCreateConfigFile || didSave
        }
        return didCreateConfigFile
    }

    private func requiredBoxCountForDocumentURL(_ documentURL: URL) -> Int {
        guard let contents = try? String(contentsOf: documentURL, encoding: .utf8) else {
            return 1
        }

        return min(max(normalizedSlotLines(from: contents).count, 1), maxFunctionKeyCount)
    }

    private func screenConfigFromAppStorageFallback(for documentName: String, requiredBoxCount: Int) -> ScreenConfig {
        let fallbackConfig = defaultScreenConfig(for: documentName, requiredBoxCount: requiredBoxCount)
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDocumentName.isEmpty else {
            return fallbackConfig
        }

        let fontSize = loadDocumentFontSizes()[trimmedDocumentName] ?? fallbackConfig.fontSize
        let gridDimensions = appStorageGridDimensions(for: trimmedDocumentName, requiredBoxCount: requiredBoxCount)
        let buttonsBackgroundOpacity = min(max(mainGridBackgroundOpacity, 0), 1)

        return ScreenConfig(
            schemaVersion: fallbackConfig.schemaVersion,
            fontSize: fontSize,
            grid: ScreenConfig.Grid(rows: gridDimensions.rows, columns: gridDimensions.columns),
            backgroundImageName: fallbackConfig.backgroundImageName,
            backgroundOpacity: fallbackConfig.backgroundOpacity,
            buttonsBackgroundOpacity: buttonsBackgroundOpacity
        )
    }

    private func loadDocumentGridDimensions() -> [String: StoredGridDimensions] {
        guard let data = documentGridDimensionsData.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String: StoredGridDimensions].self, from: data) else {
            return [:]
        }

        return decoded
    }

    private func saveDocumentGridDimensions(_ mappings: [String: StoredGridDimensions]) {
        guard let data = try? JSONEncoder().encode(mappings),
              let encoded = String(data: data, encoding: .utf8) else {
            return
        }

        documentGridDimensionsData = encoded
    }

    private func loadStoredGridDimensions(for documentName: String, requiredBoxCount: Int) -> GridDimensions {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        let minimumRequiredCount = max(requiredBoxCount, 1)

        if trimmedDocumentName == selectedDocumentName,
           let config = loadedScreenConfig {
            let sanitizedColumns = max(config.grid.columns, 1)
            let sanitizedRows = max(config.grid.rows, 1)
            if sanitizedColumns * sanitizedRows >= minimumRequiredCount,
               sanitizedColumns * sanitizedRows <= maxFunctionKeyCount {
                return (columns: sanitizedColumns, rows: sanitizedRows)
            }
        }

        return appStorageGridDimensions(for: trimmedDocumentName, requiredBoxCount: minimumRequiredCount)
    }

    private func appStorageGridDimensions(for documentName: String, requiredBoxCount: Int) -> GridDimensions {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        let minimumRequiredCount = max(requiredBoxCount, 1)

        guard !trimmedDocumentName.isEmpty else {
            return functionKeyGridDimensions(for: minimumRequiredCount)
        }

        let mappings = loadDocumentGridDimensions()
        if let storedDimensions = mappings[trimmedDocumentName] {
            let sanitizedColumns = max(storedDimensions.columns, 1)
            let sanitizedRows = max(storedDimensions.rows, 1)
            if sanitizedColumns * sanitizedRows >= minimumRequiredCount,
               sanitizedColumns * sanitizedRows <= maxFunctionKeyCount {
                return (columns: sanitizedColumns, rows: sanitizedRows)
            }
        }

        return functionKeyGridDimensions(for: minimumRequiredCount)
    }

    @discardableResult
    private func saveGridDimensions(_ gridDimensions: GridDimensions, for documentName: String) -> Bool {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDocumentName.isEmpty else {
            return false
        }

        let sanitizedGridDimensions = (
            columns: max(gridDimensions.columns, 1),
            rows: max(gridDimensions.rows, 1)
        )

        guard let documentURL = existingScreenDocumentURLForConfigWrite(
            documentName: trimmedDocumentName,
            caller: "saveGridDimensions"
        ) else {
            return false
        }

        var updatedConfig: ScreenConfig
        if trimmedDocumentName == selectedDocumentName,
           let config = loadedScreenConfig {
            updatedConfig = config
        } else if let config = loadScreenConfig(for: documentURL) {
            updatedConfig = config
        } else {
            updatedConfig = screenConfigFromAppStorageFallback(
                for: trimmedDocumentName,
                requiredBoxCount: sanitizedGridDimensions.columns * sanitizedGridDimensions.rows
            )
        }

        updatedConfig.grid = ScreenConfig.Grid(
            rows: sanitizedGridDimensions.rows,
            columns: sanitizedGridDimensions.columns
        )

        guard saveScreenConfig(updatedConfig, for: documentURL) else {
            return false
        }

        var mappings = loadDocumentGridDimensions()
        mappings[trimmedDocumentName] = StoredGridDimensions(
            columns: sanitizedGridDimensions.columns,
            rows: sanitizedGridDimensions.rows
        )
        saveDocumentGridDimensions(mappings)

        if trimmedDocumentName == selectedDocumentName {
            loadedScreenConfig = updatedConfig
        }

        return true
    }

    private func updateScreenConfig(for documentName: String, mutate: (inout ScreenConfig) -> Void) {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDocumentName.isEmpty,
              let documentURL = existingScreenDocumentURLForConfigWrite(
                documentName: trimmedDocumentName,
                caller: "updateScreenConfig"
              ) else {
            return
        }

        var updatedConfig: ScreenConfig
        if trimmedDocumentName == selectedDocumentName,
           let config = loadedScreenConfig {
            updatedConfig = config
        } else if let config = loadScreenConfig(for: documentURL) {
            updatedConfig = config
        } else {
            updatedConfig = screenConfigFromAppStorageFallback(
                for: trimmedDocumentName,
                requiredBoxCount: requiredBoxCountForDocumentURL(documentURL)
            )
        }

        mutate(&updatedConfig)

        if trimmedDocumentName == selectedDocumentName {
            loadedScreenConfig = updatedConfig
        }

        _ = saveScreenConfig(updatedConfig, for: documentURL)
    }

    private func saveBackgroundImageOpacity(for documentName: String) {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDocumentName.isEmpty else {
            return
        }

        let sanitizedOpacity = min(max(backgroundImageOpacity, 0), 1)

        updateScreenConfig(for: trimmedDocumentName) { config in
            config.backgroundOpacity = sanitizedOpacity
        }
    }

    private func restoreBackgroundImageOpacity(for documentName: String) {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDocumentName.isEmpty else {
            backgroundImageOpacity = 0.5
            return
        }

        if trimmedDocumentName == selectedDocumentName,
           let config = loadedScreenConfig {
            backgroundImageOpacity = config.backgroundOpacity
            return
        }

        if let documentURL = documentURL(forDocumentName: trimmedDocumentName),
           let config = loadScreenConfig(for: documentURL) {
            backgroundImageOpacity = config.backgroundOpacity
            return
        }

        backgroundImageOpacity = 0.5
    }

    private func saveBackgroundImageSelection(for documentName: String) {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDocumentName.isEmpty else {
            return
        }

        let portableImageName = selectedBackgroundImageName.isEmpty
            ? nil
            : URL(fileURLWithPath: selectedBackgroundImageName).lastPathComponent

        updateScreenConfig(for: trimmedDocumentName) { config in
            config.backgroundImageName = portableImageName
        }
    }

    private func restoreBackgroundImageSelection(for documentName: String) {
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)
        isRestoringBackgroundImageSelection = true
        DispatchQueue.main.async {
            isRestoringBackgroundImageSelection = false
        }

        guard !trimmedDocumentName.isEmpty else {
            selectedBackgroundImageIndex = 0
            selectedBackgroundImagePath = ""
            selectedBackgroundImageName = ""
            backgroundImageOpacity = 0.5
            loadedBackgroundImage = nil
            return
        }

        restoreBackgroundImageOpacity(for: trimmedDocumentName)

        let savedImageName: String
        let savedImagePath: String
        if trimmedDocumentName == selectedDocumentName,
           let config = loadedScreenConfig {
            savedImageName = config.backgroundImageName ?? ""
            savedImagePath = ""
        } else if let documentURL = documentURL(forDocumentName: trimmedDocumentName),
                  let config = loadScreenConfig(for: documentURL) {
            savedImageName = config.backgroundImageName ?? ""
            savedImagePath = ""
        } else {
            savedImageName = ""
            savedImagePath = ""
        }

        if !savedImagePath.isEmpty,
           let pathImageURL = backgroundImageFiles.first(where: { $0.path == savedImagePath }) {
            selectedBackgroundImagePath = pathImageURL.path
            selectedBackgroundImageName = pathImageURL.lastPathComponent
            selectedBackgroundImageIndex = (backgroundImageFiles.firstIndex(where: { $0.path == pathImageURL.path }) ?? -1) + 1
            guard !isSettingsScreenPresented else {
                loadedBackgroundImage = nil
                return
            }
            reloadBackgroundImage()
            return
        }

        guard !savedImageName.isEmpty,
              let nameImageURL = backgroundImageFiles.first(where: { $0.lastPathComponent == URL(fileURLWithPath: savedImageName).lastPathComponent }) else {
            selectedBackgroundImageIndex = 0
            selectedBackgroundImagePath = ""
            selectedBackgroundImageName = ""
            loadedBackgroundImage = nil
            return
        }

        selectedBackgroundImagePath = nameImageURL.path
        selectedBackgroundImageName = nameImageURL.lastPathComponent
        if let imageIndex = backgroundImageFiles.firstIndex(where: { $0.path == nameImageURL.path }) {
            selectedBackgroundImageIndex = imageIndex + 1
        }
        guard !isSettingsScreenPresented else {
            loadedBackgroundImage = nil
            return
        }
        reloadBackgroundImage()
    }

    @discardableResult
    private func resizeSelectedDocumentGrid(from oldDimensions: GridDimensions, to newDimensions: GridDimensions) -> Bool {
        let sanitizedOldDimensions = (
            columns: max(oldDimensions.columns, 1),
            rows: max(oldDimensions.rows, 1)
        )
        let sanitizedNewDimensions = (
            columns: max(newDimensions.columns, 1),
            rows: max(newDimensions.rows, 1)
        )
        let boundedCount = min(
            max(sanitizedNewDimensions.columns * sanitizedNewDimensions.rows, 1),
            maxFunctionKeyCount
        )
        let currentCount = sanitizedOldDimensions.columns * sanitizedOldDimensions.rows

        guard boundedCount == sanitizedNewDimensions.columns * sanitizedNewDimensions.rows else {
            return false
        }

        guard boundedCount != currentCount else {
            return true
        }

        let currentLines = Array(functionKeySlotLines.prefix(currentCount))

        guard let resizedLines = resizedSlotLines(
            from: currentLines,
            oldGrid: sanitizedOldDimensions,
            newGrid: sanitizedNewDimensions
        ) else {
            db("Can't resize grid because occupied buttons would fall outside the new dimensions.")
            return false
        }

        return persistSlotLines(resizedLines)
    }

    private func resizedSlotLines(from slotLines: [String], oldGrid: GridDimensions, newGrid: GridDimensions) -> [String]? {
        let oldCount = oldGrid.columns * oldGrid.rows
        let newCount = newGrid.columns * newGrid.rows
        var remappedLines = Array(repeating: "_", count: newCount)
        let occupiedSlots: [(line: String, row: Int, column: Int)] = (0..<oldCount).compactMap { index in
            let line = index < slotLines.count ? slotLines[index] : "_"
            guard !isEmptyGridSlotLine(line) else {
                return nil
            }

            return (
                line: line,
                row: index / oldGrid.columns,
                column: index % oldGrid.columns
            )
        }

        guard !occupiedSlots.isEmpty else {
            return remappedLines
        }

        let minimumRow = occupiedSlots.map(\.row).min() ?? 0
        let maximumRow = occupiedSlots.map(\.row).max() ?? 0
        let minimumColumn = occupiedSlots.map(\.column).min() ?? 0
        let maximumColumn = occupiedSlots.map(\.column).max() ?? 0
        let occupiedHeight = maximumRow - minimumRow + 1
        let occupiedWidth = maximumColumn - minimumColumn + 1

        guard occupiedHeight <= newGrid.rows, occupiedWidth <= newGrid.columns else {
            return nil
        }

        let upwardShift = max(0, maximumRow - (newGrid.rows - 1))
        let leftwardShift = max(0, maximumColumn - (newGrid.columns - 1))

        for occupiedSlot in occupiedSlots {
            let newRow = occupiedSlot.row - upwardShift
            let newColumn = occupiedSlot.column - leftwardShift

            guard newRow >= 0,
                  newColumn >= 0,
                  newRow < newGrid.rows,
                  newColumn < newGrid.columns else {
                return nil
            }

            let newIndex = newRow * newGrid.columns + newColumn
            guard newIndex < newCount else {
                return nil
            }

            remappedLines[newIndex] = occupiedSlot.line
        }

        return remappedLines
    }

    @discardableResult
    private func moveSelectedDocumentSlot(
        from sourceIndex: Int,
        to targetIndex: Int,
        span: Int,
        gridDimensions: GridDimensions,
        movementTiming: MainGridEditTimingRequest
    ) -> Int? {
        let planningStartedAt = MainGridEditTiming.now()
        guard sourceIndex != targetIndex,
              functionKeySlotLines.indices.contains(sourceIndex),
              targetIndex >= 0,
              targetIndex < maxFunctionKeyCount else {
            return nil
        }

        var updatedLines = functionKeySlotLines
        // The drag target was calculated from the grid currently on screen. Reusing those
        // dimensions here keeps large-tile movement from being planned against stale saved
        // dimensions after a document resize or repair.
        let moveGridDimensions = (
            columns: max(gridDimensions.columns, 1),
            rows: max(gridDimensions.rows, 1)
        )
        let gridCellCount = moveGridDimensions.columns * moveGridDimensions.rows
        let requiredLineCount = max(gridCellCount, targetIndex + 1, sourceIndex + 1)

        if requiredLineCount > updatedLines.count {
            updatedLines += Array(repeating: "_", count: requiredLineCount - updatedLines.count)
        }

        guard let movePlan = resolvedTileMovePlan(
            sourceIndex: sourceIndex,
            targetIndex: targetIndex,
            lines: updatedLines,
            gridDimensions: moveGridDimensions
        ) else {
            return nil
        }
        MainGridEditTiming.emit(
            movementTiming,
            phase: "planning-validation",
            startedAt: planningStartedAt
        )

        let mutationStartedAt = MainGridEditTiming.now()
        guard let movedSourceAnchor = movePlan.first(where: { $0.tile.anchor == sourceIndex })?.anchor else {
            return nil
        }

        // Clear both the old footprints and the new footprints before writing anchors and
        // continuation markers. Without clearing the destination cells, stale wide/block
        // markers can survive and later make blank-looking cells behave as blocked cells.
        let oldIndexes = movePlan.flatMap { placement in
            buttonIndexes(startingAt: placement.tile.anchor, shape: placement.tile.shape, gridDimensions: moveGridDimensions)
        }
        let newIndexes = movePlan.flatMap { placement in
            buttonIndexes(startingAt: placement.anchor, shape: placement.tile.shape, gridDimensions: moveGridDimensions)
        }
        let affectedIndexes = Set(oldIndexes + newIndexes)

        for index in affectedIndexes where index < updatedLines.count {
            updatedLines[index] = "_"
        }

        for placement in movePlan {
            let targetIndexes = buttonIndexes(startingAt: placement.anchor, shape: placement.tile.shape, gridDimensions: moveGridDimensions)
            if let maximumTargetIndex = targetIndexes.max(), maximumTargetIndex >= updatedLines.count {
                updatedLines += Array(repeating: "_", count: maximumTargetIndex - updatedLines.count + 1)
            }

            updatedLines[placement.anchor] = placement.tile.line
            for continuation in continuationAssignments(
                startingAt: placement.anchor,
                shape: placement.tile.shape,
                gridDimensions: moveGridDimensions
            ) {
                updatedLines[continuation.index] = continuation.token
            }
        }
        MainGridEditTiming.emit(
            movementTiming,
            phase: "mutation",
            startedAt: mutationStartedAt
        )

        guard persistSlotLines(updatedLines, movementTiming: movementTiming) else {
            return nil
        }
        return movedSourceAnchor
    }

    private struct StoredTileMove {
        let tile: StoredGridTile
        let anchor: Int
    }

    private struct StoredGridTile {
        let anchor: Int
        let line: String
        let shape: ButtonStorageShape

        var area: Int {
            shape.width * shape.height
        }
    }

    private struct ButtonStorageShape: Equatable {
        let width: Int
        let height: Int
    }

    private func resolvedTileMovePlan(
        sourceIndex: Int,
        targetIndex: Int,
        lines: [String],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        let tiles = storedGridTiles(in: lines, gridDimensions: gridDimensions)
        let tilesByAnchor = Dictionary(uniqueKeysWithValues: tiles.map { ($0.anchor, $0) })
        let occupancy = tileOccupancy(for: tiles, gridDimensions: gridDimensions)

        guard let sourceTile = tilesByAnchor[sourceIndex] else {
            return nil
        }

        let columns = max(gridDimensions.columns, 1)
        let sourceRow = sourceIndex / columns
        let sourceColumn = sourceIndex % columns
        let targetRow = targetIndex / columns
        let targetColumn = targetIndex % columns
        let rowDelta = targetRow - sourceRow
        let columnDelta = targetColumn - sourceColumn
        let rowStep = rowDelta == 0 ? 0 : (rowDelta > 0 ? 1 : -1)
        let columnStep = columnDelta == 0 ? 0 : (columnDelta > 0 ? 1 : -1)

        guard rowStep != 0 || columnStep != 0 else {
            return nil
        }

        guard rowStep == 0 || columnStep == 0 else {
            return nil
        }

        guard shapeFits(sourceTile.shape, startingAt: targetIndex, gridDimensions: gridDimensions) else {
            return nil
        }

        let destinationIndexes = Set(buttonIndexes(startingAt: targetIndex, shape: sourceTile.shape, gridDimensions: gridDimensions))
        let blockingAnchors = Set(destinationIndexes.compactMap { occupancy[$0] }.filter { $0 != sourceIndex })

        guard !blockingAnchors.isEmpty else {
            return [StoredTileMove(tile: sourceTile, anchor: targetIndex)]
        }

        if let localSlideMoves = directionalLocalSlideMoves(
            from: sourceTile,
            targetIndex: targetIndex,
            rowStep: rowStep,
            columnStep: columnStep,
            occupancy: occupancy,
            tilesByAnchor: tilesByAnchor,
            gridDimensions: gridDimensions
        ) {
            return localSlideMoves
        }

        if let crossingMoves = crossingPushMoves(
            from: sourceTile,
            blockingAnchors: blockingAnchors,
            rowStep: rowStep,
            columnStep: columnStep,
            occupancy: occupancy,
            tilesByAnchor: tilesByAnchor,
            gridDimensions: gridDimensions
        ) {
            return crossingMoves
        }

        if let edgePushMoves = edgePushMoves(
            from: sourceTile,
            targetIndex: targetIndex,
            blockingAnchors: blockingAnchors,
            rowStep: rowStep,
            columnStep: columnStep,
            occupancy: occupancy,
            tilesByAnchor: tilesByAnchor,
            gridDimensions: gridDimensions
        ) {
            return edgePushMoves
        }

        if let groupSwapMoves = directionalGroupSwapMoves(
            from: sourceTile,
            rowStep: rowStep,
            columnStep: columnStep,
            occupancy: occupancy,
            tilesByAnchor: tilesByAnchor,
            gridDimensions: gridDimensions
        ) {
            return groupSwapMoves
        }

        if let footprintSwapMoves = directionalFootprintGroupSwapMoves(
            from: sourceTile,
            rowStep: rowStep,
            columnStep: columnStep,
            occupancy: occupancy,
            tilesByAnchor: tilesByAnchor,
            gridDimensions: gridDimensions
        ) {
            return footprintSwapMoves
        }

        if let swapMoves = directionalCompatibleSwapMoves(
            from: sourceTile,
            rowStep: rowStep,
            columnStep: columnStep,
            tilesByAnchor: tilesByAnchor,
            occupancy: occupancy,
            gridDimensions: gridDimensions
        ) {
            return swapMoves
        }

        if blockingAnchors.count == 1,
           let blockingAnchor = blockingAnchors.first,
           let blockingTile = tilesByAnchor[blockingAnchor],
           blockingTile.shape == sourceTile.shape {
            if columnStep != 0, rowStep == 0 {
                guard blockingTile.anchor / columns == sourceRow else {
                    return nil
                }
            } else if rowStep != 0, columnStep == 0 {
                guard blockingTile.anchor % columns == sourceColumn else {
                    return nil
                }
            }

            return [
                StoredTileMove(tile: sourceTile, anchor: blockingTile.anchor),
                StoredTileMove(tile: blockingTile, anchor: sourceIndex)
            ]
        }

        // The named movement helpers above are intentionally exhaustive. If a
        // blocked move reaches this point, allowing a generic fallback would let
        // tiles jump through islands or move more than one logical step.
        return nil
    }

    private func directionalLocalSlideMoves(
        from sourceTile: StoredGridTile,
        targetIndex: Int,
        rowStep: Int,
        columnStep: Int,
        occupancy: [Int: Int],
        tilesByAnchor: [Int: StoredGridTile],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        // Local slide rule:
        // - the dragged tile moves exactly one cell in the drag direction
        // - only tiles on the newly-entered edge are displaced
        // - those displaced tiles move into the edge strip just vacated
        //
        // This is what lets a 3x3 tile move right one cell while the small
        // tiles on its right edge move into the 3x3 tile's old left edge.
        let sourceIndexes = Set(buttonIndexes(
            startingAt: sourceTile.anchor,
            shape: sourceTile.shape,
            gridDimensions: gridDimensions
        ))
        let destinationIndexes = Set(buttonIndexes(
            startingAt: targetIndex,
            shape: sourceTile.shape,
            gridDimensions: gridDimensions
        ))
        let enteringIndexes = destinationIndexes.subtracting(sourceIndexes)
        let enteringBlockers = Set(enteringIndexes.compactMap { occupancy[$0] }.filter { $0 != sourceTile.anchor })

        guard !enteringBlockers.isEmpty else {
            return nil
        }

        let columns = max(gridDimensions.columns, 1)
        let columnShift = columnStep == 0 ? 0 : -columnStep * sourceTile.shape.width
        let rowShift = rowStep == 0 ? 0 : -rowStep * sourceTile.shape.height
        var displacedMoves: [StoredTileMove] = []

        for blockingAnchor in enteringBlockers {
            guard let blockingTile = tilesByAnchor[blockingAnchor],
                  blockingTile.area < sourceTile.area else {
                return nil
            }

            let blockingIndexes = Set(buttonIndexes(
                startingAt: blockingTile.anchor,
                shape: blockingTile.shape,
                gridDimensions: gridDimensions
            ))

            // The whole blocking tile must sit on the entered strip. If only
            // part of a tile is on that edge, moving it would drag an island
            // from outside the affected lane and create hard-to-predict jumps.
            guard blockingIndexes.isSubset(of: enteringIndexes) else {
                return nil
            }

            let newRow = (blockingTile.anchor / columns) + rowShift
            let newColumn = (blockingTile.anchor % columns) + columnShift

            guard newRow >= 0, newColumn >= 0 else {
                return nil
            }

            let newAnchor = (newRow * columns) + newColumn

            guard shapeFits(blockingTile.shape, startingAt: newAnchor, gridDimensions: gridDimensions) else {
                return nil
            }

            displacedMoves.append(StoredTileMove(tile: blockingTile, anchor: newAnchor))
        }

        let plannedMoves = [StoredTileMove(tile: sourceTile, anchor: targetIndex)] + displacedMoves
        guard movePlanFits(plannedMoves, occupancy: occupancy, gridDimensions: gridDimensions) else {
            return nil
        }

        return plannedMoves
    }

    private func edgePushMoves(
        from sourceTile: StoredGridTile,
        targetIndex: Int,
        blockingAnchors: Set<Int>,
        rowStep: Int,
        columnStep: Int,
        occupancy: [Int: Int],
        tilesByAnchor: [Int: StoredGridTile],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        guard blockingAnchors.count == 1,
              let blockingAnchor = blockingAnchors.first,
              let blockingTile = tilesByAnchor[blockingAnchor],
              sourceTile.area > blockingTile.area else {
            return nil
        }

        let columns = max(gridDimensions.columns, 1)
        let sourceRow = sourceTile.anchor / columns
        let sourceColumn = sourceTile.anchor % columns
        let blockingRow = blockingTile.anchor / columns
        let blockingColumn = blockingTile.anchor % columns
        let sourceRowRange = sourceRow..<(sourceRow + sourceTile.shape.height)
        let sourceColumnRange = sourceColumn..<(sourceColumn + sourceTile.shape.width)
        let blockingRowRange = blockingRow..<(blockingRow + blockingTile.shape.height)
        let blockingColumnRange = blockingColumn..<(blockingColumn + blockingTile.shape.width)

        let blockingNewAnchor: Int

        if columnStep != 0, rowStep == 0 {
            guard sourceRowRange.overlaps(blockingRowRange) else {
                return nil
            }

            let blockingNewColumn = blockingColumn - columnStep
            guard blockingNewColumn >= 0 else {
                return nil
            }

            blockingNewAnchor = blockingRow * columns + blockingNewColumn
        } else if rowStep != 0, columnStep == 0 {
            guard sourceColumnRange.overlaps(blockingColumnRange) else {
                return nil
            }

            let blockingNewRow = blockingRow - rowStep
            guard blockingNewRow >= 0 else {
                return nil
            }

            blockingNewAnchor = blockingNewRow * columns + blockingColumn
        } else {
            return nil
        }

        let moves = [
            StoredTileMove(tile: sourceTile, anchor: targetIndex),
            StoredTileMove(tile: blockingTile, anchor: blockingNewAnchor)
        ]

        guard movePlanFits(moves, occupancy: occupancy, gridDimensions: gridDimensions) else {
            return nil
        }

        return moves
    }

    private func crossingPushMoves(
        from sourceTile: StoredGridTile,
        blockingAnchors: Set<Int>,
        rowStep: Int,
        columnStep: Int,
        occupancy: [Int: Int],
        tilesByAnchor: [Int: StoredGridTile],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        guard blockingAnchors.count == 1,
              let blockingAnchor = blockingAnchors.first,
              let blockingTile = tilesByAnchor[blockingAnchor],
              blockingTile.area > sourceTile.area else {
            return nil
        }

        let columns = max(gridDimensions.columns, 1)
        let sourceRow = sourceTile.anchor / columns
        let sourceColumn = sourceTile.anchor % columns
        let blockingRow = blockingTile.anchor / columns
        let blockingColumn = blockingTile.anchor % columns
        let sourceRowRange = sourceRow..<(sourceRow + sourceTile.shape.height)
        let sourceColumnRange = sourceColumn..<(sourceColumn + sourceTile.shape.width)
        let blockingRowRange = blockingRow..<(blockingRow + blockingTile.shape.height)
        let blockingColumnRange = blockingColumn..<(blockingColumn + blockingTile.shape.width)

        let sourceNewAnchor: Int
        let blockingNewAnchor: Int

        if columnStep != 0, rowStep == 0 {
            guard sourceRowRange.overlaps(blockingRowRange) else {
                return nil
            }

            let blockingNewColumn = blockingColumn - (columnStep * sourceTile.shape.width)
            let sourceNewColumn = columnStep > 0
                ? blockingNewColumn + blockingTile.shape.width
                : blockingNewColumn - sourceTile.shape.width

            guard blockingNewColumn >= 0, sourceNewColumn >= 0 else {
                return nil
            }

            blockingNewAnchor = blockingRow * columns + blockingNewColumn
            sourceNewAnchor = sourceRow * columns + sourceNewColumn
        } else if rowStep != 0, columnStep == 0 {
            guard sourceColumnRange.overlaps(blockingColumnRange) else {
                return nil
            }

            let blockingNewRow = blockingRow - (rowStep * sourceTile.shape.height)
            let sourceNewRow = rowStep > 0
                ? blockingNewRow + blockingTile.shape.height
                : blockingNewRow - sourceTile.shape.height

            guard blockingNewRow >= 0, sourceNewRow >= 0 else {
                return nil
            }

            blockingNewAnchor = blockingNewRow * columns + blockingColumn
            sourceNewAnchor = sourceNewRow * columns + sourceColumn
        } else {
            return nil
        }

        let moves = [
            StoredTileMove(tile: sourceTile, anchor: sourceNewAnchor),
            StoredTileMove(tile: blockingTile, anchor: blockingNewAnchor)
        ]

        guard movePlanFits(moves, occupancy: occupancy, gridDimensions: gridDimensions) else {
            return nil
        }

        return moves
    }

    private func directionalGroupSwapMoves(
        from sourceTile: StoredGridTile,
        rowStep: Int,
        columnStep: Int,
        occupancy: [Int: Int],
        tilesByAnchor: [Int: StoredGridTile],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        let columns = max(gridDimensions.columns, 1)
        let sourceRow = sourceTile.anchor / columns
        let sourceColumn = sourceTile.anchor % columns

        if columnStep != 0, rowStep == 0 {
            let targetColumn = sourceColumn + columnStep
            guard targetColumn >= 0, targetColumn + sourceTile.shape.width <= columns else {
                return nil
            }

            return groupSwapMoves(
                sourceTile: sourceTile,
                targetAnchor: (sourceRow * columns) + targetColumn,
                occupancy: occupancy,
                tilesByAnchor: tilesByAnchor,
                gridDimensions: gridDimensions
            )
        }

        if rowStep != 0, columnStep == 0 {
            let targetRow = sourceRow + rowStep
            guard targetRow >= 0, targetRow + sourceTile.shape.height <= gridDimensions.rows else {
                return nil
            }

            return groupSwapMoves(
                sourceTile: sourceTile,
                targetAnchor: (targetRow * columns) + sourceColumn,
                occupancy: occupancy,
                tilesByAnchor: tilesByAnchor,
                gridDimensions: gridDimensions
            )
        }

        return nil
    }

    private func directionalFootprintGroupSwapMoves(
        from sourceTile: StoredGridTile,
        rowStep: Int,
        columnStep: Int,
        occupancy: [Int: Int],
        tilesByAnchor: [Int: StoredGridTile],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        let columns = max(gridDimensions.columns, 1)
        let sourceRow = sourceTile.anchor / columns
        let sourceColumn = sourceTile.anchor % columns

        // Footprint swaps handle a large tile exchanging places with a same-sized
        // rectangular group of smaller tiles. Example: a 2x2 tile can move left into
        // two stacked 2-wide tiles, while those two tiles move into the 2x2's old space.
        //
        // This is deliberately different from a one-cell slide. The target rectangle starts
        // one full source-width/height away, so the exchanged footprints do not overlap.
        if columnStep != 0, rowStep == 0 {
            if let moves = horizontalRectangularGroupSwapMoves(
                from: sourceTile,
                sourceRow: sourceRow,
                sourceColumn: sourceColumn,
                columnStep: columnStep,
                occupancy: occupancy,
                tilesByAnchor: tilesByAnchor,
                gridDimensions: gridDimensions
            ) {
                return moves
            }

            let targetColumn = sourceColumn + (columnStep * sourceTile.shape.width)
            guard targetColumn >= 0, targetColumn + sourceTile.shape.width <= columns else {
                return nil
            }

            return groupSwapMoves(
                sourceTile: sourceTile,
                targetAnchor: (sourceRow * columns) + targetColumn,
                occupancy: occupancy,
                tilesByAnchor: tilesByAnchor,
                gridDimensions: gridDimensions
            )
        }

        if rowStep != 0, columnStep == 0 {
            if let moves = verticalRectangularGroupSwapMoves(
                from: sourceTile,
                sourceRow: sourceRow,
                sourceColumn: sourceColumn,
                rowStep: rowStep,
                occupancy: occupancy,
                tilesByAnchor: tilesByAnchor,
                gridDimensions: gridDimensions
            ) {
                return moves
            }

            return nil
        }

        return nil
    }

    private func horizontalRectangularGroupSwapMoves(
        from sourceTile: StoredGridTile,
        sourceRow: Int,
        sourceColumn: Int,
        columnStep: Int,
        occupancy: [Int: Int],
        tilesByAnchor: [Int: StoredGridTile],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        let columns = max(gridDimensions.columns, 1)
        let sourceRowRange = sourceRow..<(sourceRow + sourceTile.shape.height)
        let groupStartColumn = columnStep > 0 ? sourceColumn + sourceTile.shape.width : sourceColumn - 1

        guard groupStartColumn >= 0, groupStartColumn < columns else {
            return nil
        }

        let blockingAnchors = Set(sourceRowRange.compactMap { row in
            let index = (row * columns) + groupStartColumn
            return occupancy[index].flatMap { $0 == sourceTile.anchor ? nil : $0 }
        })

        guard !blockingAnchors.isEmpty else {
            return nil
        }

        if blockingAnchors.count == 1,
           let anchor = blockingAnchors.first,
           let tile = tilesByAnchor[anchor],
           tile.shape == sourceTile.shape {
            guard tile.anchor / columns == sourceRow else {
                return nil
            }
        }

        var minGroupRow = sourceRow
        var maxGroupRow = sourceRow + sourceTile.shape.height - 1
        var minGroupColumn = groupStartColumn
        var maxGroupColumn = groupStartColumn

        for anchor in blockingAnchors {
            guard let tile = tilesByAnchor[anchor] else {
                return nil
            }

            let tileRow = tile.anchor / columns
            let tileColumn = tile.anchor % columns
            let tileMinRow = tileRow
            let tileMaxRow = tileRow + tile.shape.height - 1
            let tileMinColumn = tileColumn
            let tileMaxColumn = tileColumn + tile.shape.width - 1

            if columnStep > 0 {
                guard tileMinColumn >= groupStartColumn else {
                    return nil
                }
            } else {
                guard tileMaxColumn <= groupStartColumn else {
                    return nil
                }
            }

            minGroupRow = min(minGroupRow, tileMinRow)
            maxGroupRow = max(maxGroupRow, tileMaxRow)
            minGroupColumn = min(minGroupColumn, tileMinColumn)
            maxGroupColumn = max(maxGroupColumn, tileMaxColumn)
        }

        guard minGroupRow >= 0,
              maxGroupRow < gridDimensions.rows,
              minGroupColumn >= 0,
              maxGroupColumn < columns else {
            return nil
        }

        let groupRowRange = minGroupRow...maxGroupRow
        let groupIndexes = Set(groupRowRange.flatMap { row in
            (minGroupColumn...maxGroupColumn).map { column in
                (row * columns) + column
            }
        })

        for index in groupIndexes {
            if let anchor = occupancy[index],
               anchor != sourceTile.anchor,
               !blockingAnchors.contains(anchor) {
                return nil
            }
        }

        for anchor in blockingAnchors {
            guard let tile = tilesByAnchor[anchor] else {
                return nil
            }

            let tileIndexes = Set(buttonIndexes(startingAt: tile.anchor, shape: tile.shape, gridDimensions: gridDimensions))
            guard tileIndexes.isSubset(of: groupIndexes) else {
                return nil
            }
        }

        let groupWidth = maxGroupColumn - minGroupColumn + 1
        let sourceNewAnchor = sourceTile.anchor + (columnStep * groupWidth)
        var moves = [StoredTileMove(tile: sourceTile, anchor: sourceNewAnchor)]

        for anchor in blockingAnchors {
            guard let tile = tilesByAnchor[anchor] else {
                return nil
            }

            moves.append(StoredTileMove(tile: tile, anchor: tile.anchor - (columnStep * sourceTile.shape.width)))
        }

        guard movePlanFits(moves, occupancy: occupancy, gridDimensions: gridDimensions) else {
            return nil
        }

        return moves
    }

    private func verticalRectangularGroupSwapMoves(
        from sourceTile: StoredGridTile,
        sourceRow: Int,
        sourceColumn: Int,
        rowStep: Int,
        occupancy: [Int: Int],
        tilesByAnchor: [Int: StoredGridTile],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        let columns = max(gridDimensions.columns, 1)
        let sourceColumnRange = sourceColumn..<(sourceColumn + sourceTile.shape.width)
        let groupStartRow = rowStep > 0 ? sourceRow + sourceTile.shape.height : sourceRow - 1

        guard groupStartRow >= 0, groupStartRow < gridDimensions.rows else {
            return nil
        }

        let blockingAnchors = Set(sourceColumnRange.compactMap { column in
            let index = (groupStartRow * columns) + column
            return occupancy[index].flatMap { $0 == sourceTile.anchor ? nil : $0 }
        })

        guard !blockingAnchors.isEmpty else {
            return nil
        }

        if blockingAnchors.count == 1,
           let anchor = blockingAnchors.first,
           let tile = tilesByAnchor[anchor],
           tile.shape == sourceTile.shape {
            guard tile.anchor % columns == sourceColumn else {
                return nil
            }
        }

        var minGroupRow = groupStartRow
        var maxGroupRow = groupStartRow
        var minGroupColumn = sourceColumn
        var maxGroupColumn = sourceColumn + sourceTile.shape.width - 1

        for anchor in blockingAnchors {
            guard let tile = tilesByAnchor[anchor] else {
                return nil
            }

            let tileRow = tile.anchor / columns
            let tileColumn = tile.anchor % columns
            let tileMinRow = tileRow
            let tileMaxRow = tileRow + tile.shape.height - 1
            let tileMinColumn = tileColumn
            let tileMaxColumn = tileColumn + tile.shape.width - 1

            if rowStep > 0 {
                guard tileMinRow >= groupStartRow else {
                    return nil
                }
            } else {
                guard tileMaxRow <= groupStartRow else {
                    return nil
                }
            }

            minGroupRow = min(minGroupRow, tileMinRow)
            maxGroupRow = max(maxGroupRow, tileMaxRow)
            minGroupColumn = min(minGroupColumn, tileMinColumn)
            maxGroupColumn = max(maxGroupColumn, tileMaxColumn)
        }

        guard minGroupRow >= 0,
              maxGroupRow < gridDimensions.rows,
              minGroupColumn >= 0,
              maxGroupColumn < columns else {
            return nil
        }

        let groupColumnRange = minGroupColumn...maxGroupColumn
        let groupIndexes = Set((minGroupRow...maxGroupRow).flatMap { row in
            groupColumnRange.map { column in
                (row * columns) + column
            }
        })

        for index in groupIndexes {
            if let anchor = occupancy[index],
               anchor != sourceTile.anchor,
               !blockingAnchors.contains(anchor) {
                return nil
            }
        }

        for anchor in blockingAnchors {
            guard let tile = tilesByAnchor[anchor] else {
                return nil
            }

            let tileIndexes = Set(buttonIndexes(startingAt: tile.anchor, shape: tile.shape, gridDimensions: gridDimensions))
            guard tileIndexes.isSubset(of: groupIndexes) else {
                return nil
            }
        }

        let groupHeight = maxGroupRow - minGroupRow + 1
        let sourceNewAnchor = sourceTile.anchor + (rowStep * groupHeight * columns)
        var moves = [StoredTileMove(tile: sourceTile, anchor: sourceNewAnchor)]

        for anchor in blockingAnchors {
            guard let tile = tilesByAnchor[anchor] else {
                return nil
            }

            moves.append(StoredTileMove(tile: tile, anchor: tile.anchor - (rowStep * sourceTile.shape.height * columns)))
        }

        guard movePlanFits(moves, occupancy: occupancy, gridDimensions: gridDimensions) else {
            return nil
        }

        return moves
    }

    private func groupSwapMoves(
        sourceTile: StoredGridTile,
        targetAnchor: Int,
        occupancy: [Int: Int],
        tilesByAnchor: [Int: StoredGridTile],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        guard shapeFits(sourceTile.shape, startingAt: targetAnchor, gridDimensions: gridDimensions) else {
            return nil
        }

        let targetIndexes = Set(buttonIndexes(startingAt: targetAnchor, shape: sourceTile.shape, gridDimensions: gridDimensions))
        let blockingAnchors = Set(targetIndexes.compactMap { occupancy[$0] }.filter { $0 != sourceTile.anchor })

        guard !blockingAnchors.isEmpty else {
            return nil
        }

        let targetRow = targetAnchor / max(gridDimensions.columns, 1)
        let targetColumn = targetAnchor % max(gridDimensions.columns, 1)
        var moves = [StoredTileMove(tile: sourceTile, anchor: targetAnchor)]

        for anchor in blockingAnchors {
            guard let tile = tilesByAnchor[anchor] else {
                return nil
            }

            let tileIndexes = Set(buttonIndexes(startingAt: tile.anchor, shape: tile.shape, gridDimensions: gridDimensions))
            guard tileIndexes.isSubset(of: targetIndexes) else {
                return nil
            }

            let relativeRow = (tile.anchor / max(gridDimensions.columns, 1)) - targetRow
            let relativeColumn = (tile.anchor % max(gridDimensions.columns, 1)) - targetColumn
            let newAnchor = sourceTile.anchor + (relativeRow * max(gridDimensions.columns, 1)) + relativeColumn
            moves.append(StoredTileMove(tile: tile, anchor: newAnchor))
        }

        return movePlanFits(moves, occupancy: occupancy, gridDimensions: gridDimensions) ? moves : nil
    }

    private func directionalCompatibleSwapMoves(
        from sourceTile: StoredGridTile,
        rowStep: Int,
        columnStep: Int,
        tilesByAnchor: [Int: StoredGridTile],
        occupancy: [Int: Int],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        let columns = max(gridDimensions.columns, 1)
        let sourceRow = sourceTile.anchor / columns
        let sourceColumn = sourceTile.anchor % columns

        if columnStep != 0, rowStep == 0 {
            let scanRow = sourceRow
            var scanColumn = columnStep > 0 ? sourceColumn + sourceTile.shape.width : sourceColumn - 1

            while scanColumn >= 0, scanColumn < columns {
                let index = (scanRow * columns) + scanColumn
                if let anchor = occupancy[index], anchor != sourceTile.anchor {
                    guard let tile = tilesByAnchor[anchor],
                          tile.shape.height == sourceTile.shape.height,
                          tile.anchor / columns == sourceRow,
                          let moves = horizontalCompatibleSwapMoves(
                            sourceTile,
                            tile,
                            occupancy: occupancy,
                            gridDimensions: gridDimensions
                          ) else {
                        return nil
                    }

                    return moves
                }

                scanColumn += columnStep
            }

            return nil
        }

        if rowStep != 0, columnStep == 0 {
            let scanColumn = sourceColumn
            var scanRow = rowStep > 0 ? sourceRow + sourceTile.shape.height : sourceRow - 1

            while scanRow >= 0, scanRow < gridDimensions.rows {
                let index = (scanRow * columns) + scanColumn
                if let anchor = occupancy[index], anchor != sourceTile.anchor {
                    guard let tile = tilesByAnchor[anchor],
                          tile.shape.width == sourceTile.shape.width,
                          tile.anchor % columns == sourceColumn,
                          let moves = verticalCompatibleSwapMoves(
                            sourceTile,
                            tile,
                            occupancy: occupancy,
                            gridDimensions: gridDimensions
                          ) else {
                        return nil
                    }

                    return moves
                }

                scanRow += rowStep
            }

        }

        return nil
    }

    private func horizontalCompatibleSwapMoves(
        _ sourceTile: StoredGridTile,
        _ targetTile: StoredGridTile,
        occupancy: [Int: Int],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        let columns = max(gridDimensions.columns, 1)
        let sourceColumn = sourceTile.anchor % columns
        let targetColumn = targetTile.anchor % columns
        let leftAnchor = min(sourceTile.anchor, targetTile.anchor)
        let sourceIsLeft = sourceColumn < targetColumn
        let sourceAnchor = sourceIsLeft ? leftAnchor + targetTile.shape.width : leftAnchor
        let targetAnchor = sourceIsLeft ? leftAnchor : leftAnchor + sourceTile.shape.width
        let moves = [
            StoredTileMove(tile: sourceTile, anchor: sourceAnchor),
            StoredTileMove(tile: targetTile, anchor: targetAnchor)
        ]

        return movePlanFits(moves, occupancy: occupancy, gridDimensions: gridDimensions) ? moves : nil
    }

    private func verticalCompatibleSwapMoves(
        _ sourceTile: StoredGridTile,
        _ targetTile: StoredGridTile,
        occupancy: [Int: Int],
        gridDimensions: GridDimensions
    ) -> [StoredTileMove]? {
        let columns = max(gridDimensions.columns, 1)
        let sourceRow = sourceTile.anchor / columns
        let targetRow = targetTile.anchor / columns
        let topAnchor = min(sourceTile.anchor, targetTile.anchor)
        let sourceIsTop = sourceRow < targetRow
        let sourceAnchor = sourceIsTop ? topAnchor + (targetTile.shape.height * columns) : topAnchor
        let targetAnchor = sourceIsTop ? topAnchor : topAnchor + (sourceTile.shape.height * columns)
        let moves = [
            StoredTileMove(tile: sourceTile, anchor: sourceAnchor),
            StoredTileMove(tile: targetTile, anchor: targetAnchor)
        ]

        return movePlanFits(moves, occupancy: occupancy, gridDimensions: gridDimensions) ? moves : nil
    }

    private func movePlanFits(
        _ moves: [StoredTileMove],
        occupancy: [Int: Int],
        gridDimensions: GridDimensions
    ) -> Bool {
        let movingAnchors = Set(moves.map(\.tile.anchor))
        var plannedOccupancy = Set<Int>()

        for move in moves {
            guard shapeFits(move.tile.shape, startingAt: move.anchor, gridDimensions: gridDimensions) else {
                return false
            }

            for index in buttonIndexes(startingAt: move.anchor, shape: move.tile.shape, gridDimensions: gridDimensions) {
                if let anchor = occupancy[index], !movingAnchors.contains(anchor) {
                    return false
                }

                guard plannedOccupancy.insert(index).inserted else {
                    return false
                }
            }
        }

        return true
    }

    private func storedGridTiles(in lines: [String], gridDimensions: GridDimensions) -> [StoredGridTile] {
        let gridCellCount = gridDimensions.columns * gridDimensions.rows
        var claimedIndexes = Set<Int>()
        var tiles: [StoredGridTile] = []

        for index in 0..<gridCellCount {
            guard lines.indices.contains(index),
                  !claimedIndexes.contains(index),
                  !isBlankPlaceholderLine(lines[index]),
                  !isButtonContinuationLine(lines[index]) else {
                continue
            }

            let shape = buttonShape(startingAt: index, in: lines, gridDimensions: gridDimensions, claimedIndexes: claimedIndexes)
            let tileIndexes = buttonIndexes(startingAt: index, shape: shape, gridDimensions: gridDimensions)
            claimedIndexes.formUnion(tileIndexes)
            tiles.append(StoredGridTile(anchor: index, line: lines[index], shape: shape))
        }

        return tiles
    }

    private func tileOccupancy(for tiles: [StoredGridTile], gridDimensions: GridDimensions) -> [Int: Int] {
        var occupancy: [Int: Int] = [:]

        for tile in tiles {
            for index in buttonIndexes(startingAt: tile.anchor, shape: tile.shape, gridDimensions: gridDimensions) {
                occupancy[index] = tile.anchor
            }
        }

        return occupancy
    }

    private func shapeFits(_ shape: ButtonStorageShape, startingAt index: Int, gridDimensions: GridDimensions) -> Bool {
        let columns = max(gridDimensions.columns, 1)
        let row = index / columns
        let column = index % columns

        return index >= 0 &&
            column + shape.width <= columns &&
            row + shape.height <= gridDimensions.rows
    }

    private func buttonShape(
        startingAt index: Int,
        in lines: [String],
        gridDimensions: GridDimensions,
        claimedIndexes: Set<Int>
    ) -> ButtonStorageShape {
        let candidateShapes = [
            ButtonStorageShape(width: 3, height: 3),
            ButtonStorageShape(width: 3, height: 2),
            ButtonStorageShape(width: 2, height: 3),
            ButtonStorageShape(width: 2, height: 2),
            ButtonStorageShape(width: 1, height: 3),
            ButtonStorageShape(width: 3, height: 1),
            ButtonStorageShape(width: 1, height: 2),
            ButtonStorageShape(width: 2, height: 1)
        ]

        for shape in candidateShapes where shapeFits(shape, startingAt: index, gridDimensions: gridDimensions) &&
            continuationTokensMatch(
                startingAt: index,
                shape: shape,
                in: lines,
                claimedIndexes: claimedIndexes,
                gridDimensions: gridDimensions
            ) {
            return shape
        }

        return ButtonStorageShape(width: 1, height: 1)
    }

    private func buttonShape(startingAt index: Int, in lines: [String], gridDimensions: GridDimensions) -> ButtonStorageShape {
        let candidateShapes = [
            ButtonStorageShape(width: 3, height: 3),
            ButtonStorageShape(width: 3, height: 2),
            ButtonStorageShape(width: 2, height: 3),
            ButtonStorageShape(width: 2, height: 2),
            ButtonStorageShape(width: 1, height: 3),
            ButtonStorageShape(width: 3, height: 1),
            ButtonStorageShape(width: 1, height: 2),
            ButtonStorageShape(width: 2, height: 1)
        ]

        for shape in candidateShapes where shapeFits(shape, startingAt: index, gridDimensions: gridDimensions) &&
            continuationTokensMatch(
                startingAt: index,
                shape: shape,
                in: lines,
                claimedIndexes: [],
                gridDimensions: gridDimensions
            ) {
            return shape
        }

        return ButtonStorageShape(width: 1, height: 1)
    }

    private func continuationTokensMatch(
        startingAt index: Int,
        shape: ButtonStorageShape,
        in lines: [String],
        claimedIndexes: Set<Int>,
        gridDimensions: GridDimensions
    ) -> Bool {
        for assignment in continuationAssignments(startingAt: index, shape: shape, gridDimensions: gridDimensions) {
            guard lines.indices.contains(assignment.index),
                  !claimedIndexes.contains(assignment.index),
                  lines[assignment.index].trimmingCharacters(in: .whitespacesAndNewlines) == assignment.token else {
                return false
            }
        }

        return true
    }

    private func buttonIndexes(startingAt index: Int, shape: ButtonStorageShape, gridDimensions: GridDimensions) -> [Int] {
        let columns = max(gridDimensions.columns, 1)
        var indexes: [Int] = []

        for rowOffset in 0..<shape.height {
            for columnOffset in 0..<shape.width {
                indexes.append(index + (rowOffset * columns) + columnOffset)
            }
        }

        return indexes
    }

    private func continuationAssignments(
        startingAt index: Int,
        shape: ButtonStorageShape,
        gridDimensions: GridDimensions
    ) -> [(index: Int, token: String)] {
        let columns = max(gridDimensions.columns, 1)
        var assignments: [(index: Int, token: String)] = []

        for rowOffset in 0..<shape.height {
            for columnOffset in 0..<shape.width {
                guard rowOffset != 0 || columnOffset != 0 else {
                    continue
                }

                let token = rowOffset == 0 ? wideButtonContinuationToken : blockButtonContinuationToken
                assignments.append((index + (rowOffset * columns) + columnOffset, token))
            }
        }

        return assignments
    }

    @discardableResult
    private func duplicateSelectedDocumentSlot(from sourceIndex: Int, to targetIndex: Int) -> Bool {
        guard sourceIndex != targetIndex,
              functionKeySlotLines.indices.contains(sourceIndex),
              targetIndex >= 0,
              targetIndex < maxFunctionKeyCount else {
            return false
        }

        var updatedLines = functionKeySlotLines

        if targetIndex >= updatedLines.count {
            updatedLines += Array(repeating: "_", count: targetIndex - updatedLines.count + 1)
        }

        let sourceLine = updatedLines[sourceIndex]
        let targetLine = updatedLines[targetIndex]

        guard !isBlankPlaceholderLine(sourceLine),
              !isWideButtonContinuationLine(sourceLine),
              isBlankPlaceholderLine(targetLine) else {
            return false
        }

        updatedLines[targetIndex] = sourceLine
        return persistSlotLines(updatedLines)
    }

    @discardableResult
    private func updateSelectedDocumentSlot(at index: Int, with line: String) -> Bool {
        guard index >= 0, index < maxFunctionKeyCount else {
            return false
        }

        var updatedLines = functionKeySlotLines
        let normalizedLine = line.replacingOccurrences(of: "\r", with: "")
        let persistedLine = normalizedLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "_" : normalizedLine

        if index >= updatedLines.count {
            updatedLines += Array(repeating: "_", count: index - updatedLines.count + 1)
        }

        updatedLines[index] = persistedLine
        return persistSlotLines(updatedLines)
    }

    private func isBlankPlaceholderLine(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespacesAndNewlines) == "_"
    }

    private func isWideButtonContinuationLine(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespacesAndNewlines) == wideButtonContinuationToken
    }

    private func isBlockButtonContinuationLine(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespacesAndNewlines) == blockButtonContinuationToken
    }

    private func isButtonContinuationLine(_ line: String) -> Bool {
        isWideButtonContinuationLine(line) || isBlockButtonContinuationLine(line)
    }

    private func isEmptyGridSlotLine(_ line: String) -> Bool {
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedLine.isEmpty || trimmedLine == "_"
    }

    private func functionKeyEntry(from line: String) -> FunctionKeyEntry {
        if isWideButtonContinuationLine(line) {
            return FunctionKeyEntry(rawLine: wideButtonContinuationToken, sendTexts: [], alternateDisplayText: nil, buttonColorCode: nil, isBlankPlaceholder: true, isHiddenInNormalMode: false)
        }

        if isBlockButtonContinuationLine(line) {
            return FunctionKeyEntry(rawLine: blockButtonContinuationToken, sendTexts: [], alternateDisplayText: nil, buttonColorCode: nil, isBlankPlaceholder: true, isHiddenInNormalMode: false)
        }

        if line == "_" || line.isEmpty {
            return FunctionKeyEntry(rawLine: "", sendTexts: [], alternateDisplayText: nil, buttonColorCode: nil, isBlankPlaceholder: true, isHiddenInNormalMode: false)
        }

        let components = line.components(separatedBy: "::")

        guard components.count >= 2 else {
            return FunctionKeyEntry(rawLine: line, sendTexts: [line], alternateDisplayText: nil, buttonColorCode: nil, isBlankPlaceholder: false, isHiddenInNormalMode: false)
        }

        let leftText = components[0]
        let rightSideComponents = components.dropFirst().filter { $0 != hiddenButtonMetadataToken }
        let isHiddenInNormalMode = components.dropFirst().contains(hiddenButtonMetadataToken)
        let rightText = rightSideComponents.joined(separator: "::").trimmingCharacters(in: .whitespacesAndNewlines)

        guard !rightText.isEmpty else {
            return FunctionKeyEntry(
                rawLine: line,
                sendTexts: parsedSendTexts(from: leftText),
                alternateDisplayText: nil,
                buttonColorCode: nil,
                isBlankPlaceholder: false,
                isHiddenInNormalMode: isHiddenInNormalMode
            )
        }

        let sendTexts = parsedSendTexts(from: leftText)
        let parsedRightText = parsedRightTextAndColor(from: rightText)
        let usesLegacyVisibilitySymbol = parsedRightText.text == "eye" || parsedRightText.text == "eye.slash"
        return FunctionKeyEntry(
            rawLine: line,
            sendTexts: sendTexts,
            alternateDisplayText: usesLegacyVisibilitySymbol ? nil : parsedRightText.text,
            buttonColorCode: parsedRightText.colorCode,
            isBlankPlaceholder: false,
            isHiddenInNormalMode: isHiddenInNormalMode || parsedRightText.text == "eye.slash"
        )
    }

    private func parsedSendTexts(from leftText: String) -> [String] {
        let trimmedLeftText = leftText.trimmingCharacters(in: .whitespacesAndNewlines)
        let loweredLeftText = trimmedLeftText.lowercased()

        if loweredLeftText.hasPrefix("http:") ||
            loweredLeftText.hasPrefix("https:") {
            return trimmedLeftText.isEmpty ? [] : [trimmedLeftText]
        }

        if isBareWidgetCommandText(loweredLeftText) {
            return parsedWidgetSendTexts(from: trimmedLeftText)
        }

        return parsedActionTokens(from: leftText)
    }

    private func isBareWidgetCommandText(_ loweredText: String) -> Bool {
        let widgetCommands = [
            ".plus", ".minus", ".power", ".rnd", ".random", ".clock", ".date",
            ".dow", ".sec", ".min", ".hour", ".ord", ".ordinal", ".month", ".year", ".timer",
            ".stop", ".stopwatch", ".amb", ".ambient"
        ]

        return widgetCommands.contains { command in
            loweredText == command || loweredText.hasPrefix("\(command) ")
        }
    }

    private func parsedWidgetSendTexts(from text: String) -> [String] {
        guard !text.isEmpty else {
            return []
        }

        var components: [String] = []
        var currentComponent = ""
        let characters = Array(text)
        var index = 0

        while index < characters.count {
            let character = characters[index]

            if character == ":", index + 1 < characters.count, characters[index + 1].isWhitespace {
                let trimmedComponent = currentComponent.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedComponent.isEmpty {
                    components.append(trimmedComponent)
                }
                currentComponent = ""
                index += 1

                while index < characters.count, characters[index].isWhitespace {
                    index += 1
                }
                continue
            }

            currentComponent.append(character)
            index += 1
        }

        let trimmedComponent = currentComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedComponent.isEmpty {
            components.append(trimmedComponent)
        }

        return components
    }

    private func parsedRightTextAndColor(from rightText: String) -> (text: String, colorCode: String?) {
        let components = rightText.components(separatedBy: ":")

        if components.count > 1,
           let firstComponent = components.first,
           isHexColorPrefix(firstComponent) {
            let remainingText = components.dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespacesAndNewlines)
            let colorCode = firstComponent.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return (remainingText, colorCode)
        }

        return (rightText, nil)
    }

    private func isHexColorPrefix(_ text: String) -> Bool {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedText.count == 6 else {
            return false
        }

        let hexDigits = "0123456789abcdefABCDEF"
        return trimmedText.allSatisfy { hexDigits.contains($0) }
    }

    private func selectDocument(_ fileURL: URL) {
        loadFunctionKeys(from: fileURL)
    }

    private func selectDocument(_ fileURL: URL, recordHistory: Bool) {
        if recordHistory {
            recordDocumentHistory(beforeSwitchingTo: fileURL.lastPathComponent)
        }
        loadFunctionKeys(from: fileURL)
    }

    private func recordDocumentHistory(beforeSwitchingTo targetDocumentName: String) {
        guard !selectedDocumentName.isEmpty,
              selectedDocumentName != targetDocumentName else {
            return
        }
        documentNavigationHistory = appendingDocumentHistoryName(
            selectedDocumentName,
            to: documentNavigationHistory
        )
    }
    private func appendingDocumentHistoryName(_ documentName: String, to history: [String]) -> [String] {
        guard history.last != documentName else {
            return history
        }

        var updatedHistory = history
        updatedHistory.append(documentName)
        if updatedHistory.count > maxDocumentNavigationHistoryCount {
            updatedHistory.removeFirst(updatedHistory.count - maxDocumentNavigationHistoryCount)
        }
        return updatedHistory
    }

    private func canonicalDocumentFileName(from rawName: String) -> String {
        let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return trimmedName }
        let pathExtension = URL(fileURLWithPath: trimmedName).pathExtension.lowercased()
        if pathExtension == screenDocumentFileExtension || pathExtension == legacyScreenDocumentFileExtension {
            return trimmedName
        }

        return "\(trimmedName).\(legacyScreenDocumentFileExtension)"
    }

    @discardableResult
    private func selectDocumentNamedFromGrid(_ rawName: String) -> Bool {
        let targetFileName = canonicalDocumentFileName(from: rawName)
        guard !targetFileName.isEmpty else {
            db("ERROR ContentView.selectDocumentNamedFromGrid failed rawName=\(rawName) current selectedDocumentName=\(selectedDocumentName) new=\(targetFileName) thread=\(Thread.isMainThread ? "main" : "background")")
            return false
        }

        let exactFileURL = documentFiles.first(where: {
            $0.lastPathComponent == targetFileName
        })
        guard let fileURL = exactFileURL else {
            db("ERROR ContentView.selectDocumentNamedFromGrid failed rawName=\(rawName) current selectedDocumentName=\(selectedDocumentName) new=\(targetFileName) thread=\(Thread.isMainThread ? "main" : "background")")
            return false
        }

        selectDocument(fileURL, recordHistory: true)
        return true
    }

    @discardableResult
    func selectScreenDocumentNamedForSpeechOpen(_ rawName: String) -> SpeechOpenDocumentSelectionResult {
        let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return .notFound
        }

        let inputURL = URL(fileURLWithPath: trimmedName)
        let requestedExtension = inputURL.pathExtension.lowercased()
        let explicitExtension: String?

        switch requestedExtension {
        case "s", screenDocumentFileExtension:
            explicitExtension = requestedExtension
        case "", legacyScreenDocumentFileExtension, "text":
            explicitExtension = nil
            if !requestedExtension.isEmpty {
                return .notFound
            }
        default:
            return .notFound
        }

        let requestedBaseName = explicitExtension == nil
            ? trimmedName
            : inputURL.deletingPathExtension().lastPathComponent
        let requestedBaseKey = requestedBaseName.lowercased()
        let matchingURLs = documentDirectorySnapshot.filter { url in
            guard let isRegularFile = try? url.resourceValues(
                forKeys: [URLResourceKey.isRegularFileKey]
            ).isRegularFile, isRegularFile else {
                return false
            }

            let fileExtension = url.pathExtension.lowercased()
            guard fileExtension == "s" || fileExtension == screenDocumentFileExtension else {
                return false
            }

            if let explicitExtension, fileExtension != explicitExtension {
                return false
            }

            return url.deletingPathExtension().lastPathComponent.lowercased() == requestedBaseKey
        }

        switch matchingURLs.count {
        case 0:
            return .notFound
        case 1:
            selectDocument(matchingURLs[0], recordHistory: true)
            return .selected
        default:
            return .ambiguous
        }
    }

    private func displayName(for fileName: String) -> String {
        URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
    }

    @ViewBuilder
    private var launchedSettingsScreen: some View {
        SettingsScreen(
            ble: ble,
            macConnection: macConnection,
            outputModeRawValue: $outputModeRawValue,
            documentFiles: documentFiles,
            documentDirectorySnapshot: documentDirectorySnapshot,
            selectedDocumentName: selectedDocumentName,
            selectedScreenSelectionPath: $settingsSelectedScreenPath,
            selectedTextSelectionPath: $settingsSelectedTextPath,
            selectedMarkdownSelectionPath: $settingsSelectedMarkdownPath,
            selectedTemplateSelectionPath: $settingsSelectedTemplatePath,
            refreshDocumentFiles: refreshDocumentFiles,
            refreshDocumentFilesAfterDeletingAllData: refreshDocumentFilesAfterDeletingAllData,
            loadFunctionKeys: selectDocument,
            createTemplate: createTemplateFromSelectedDocument,
            applyTemplate: applyTemplateToSelectedDocument,
            saveSelectedDocumentAndReload: saveSelectedDocumentAndReload,
            createScreensFromImportedTSV: createScreensFromImportedTSV,
            renameScreenDocument: renameScreenDocument,
            deleteDocument: deleteDocument,
            duplicateDocument: duplicateDocument,
            canDeleteDocuments: documentFiles.count > 1,
            isSettingsScreenPresented: isSettingsScreenPresented,
            bleTextToSend: $settingsBLEText,
            returnToMain: {
                withAnimation(.easeInOut(duration: 0.25)) {
                    isSettingsScreenPresented = false
                }
            }
        )
        .onAppear {
            isSettingsScreenPresented = true
        }
    }

    private func presentInitialSettingsScreenIfNeeded() {
        guard isSettingsScreenPresented, !didPresentInitialSettingsScreen else {
            return
        }

        didPresentInitialSettingsScreen = true
        isSettingsScreenPresented = true
    }

    private func showSettingsScreen() {
        guard !isSettingsScreenPresented else {
            return
        }

        withAnimation(.easeInOut(duration: 0.25)) {
            isSettingsScreenPresented = true
        }
    }

    @ViewBuilder
    private var mainScreenBackgroundView: some View {
        ZStack {
            Color.black

            if let loadedBackgroundImage, !isKeyboardScreenPresented, !isSettingsScreenPresented {
                Image(uiImage: loadedBackgroundImage)
                    .resizable()
                    .scaledToFill()
                    .opacity(backgroundImageOpacity)
            }
        }
        .ignoresSafeArea()
    }

    private var currentFileNumber: Int {
        guard let index = documentFiles.firstIndex(where: { $0.lastPathComponent == selectedDocumentName }) else {
            return 1
        }

        return index + 1
    }

    @discardableResult
    private func moveDocumentConfigIfPresent(from sourceDocumentURL: URL, to targetDocumentURL: URL) throws -> Bool {
        let fileManager = FileManager.default
        let sourceConfigURL = configURL(forDocumentURL: sourceDocumentURL)
        guard fileManager.fileExists(atPath: sourceConfigURL.path) else {
            return false
        }

        let targetConfigURL = configURL(forDocumentURL: targetDocumentURL)
        guard sourceConfigURL.path != targetConfigURL.path else {
            return true
        }

        if fileManager.fileExists(atPath: targetConfigURL.path) {
            try fileManager.removeItem(at: targetConfigURL)
        }

        try fileManager.moveItem(at: sourceConfigURL, to: targetConfigURL)
        return true
    }

    private func deleteDocumentConfigIfPresent(for documentURL: URL) throws {
        let configFileURL = configURL(forDocumentURL: documentURL)
        guard FileManager.default.fileExists(atPath: configFileURL.path) else {
            return
        }

        try FileManager.default.removeItem(at: configFileURL)
    }

    private func copyDocumentConfigOrCreateDefault(from sourceDocumentURL: URL, to targetDocumentURL: URL) throws {
        let fileManager = FileManager.default
        let sourceConfigURL = configURL(forDocumentURL: sourceDocumentURL)
        let targetConfigURL = configURL(forDocumentURL: targetDocumentURL)

        if fileManager.fileExists(atPath: targetConfigURL.path) {
            try fileManager.removeItem(at: targetConfigURL)
        }

        if fileManager.fileExists(atPath: sourceConfigURL.path) {
            try fileManager.copyItem(at: sourceConfigURL, to: targetConfigURL)
            return
        }

        let requiredBoxCount = requiredBoxCountForDocumentURL(targetDocumentURL)
        let config = screenConfigFromAppStorageFallback(
            for: targetDocumentURL.lastPathComponent,
            requiredBoxCount: requiredBoxCount
        )
        _ = saveScreenConfig(config, for: targetDocumentURL)
    }

    private func moveItemForScreenRename(from sourceURL: URL, to targetURL: URL) throws {
        let fileManager = FileManager.default
        guard sourceURL.path != targetURL.path else {
            return
        }

        let needsCaseOnlyMove = sourceURL.lastPathComponent.caseInsensitiveCompare(targetURL.lastPathComponent) == .orderedSame
        guard needsCaseOnlyMove else {
            try fileManager.moveItem(at: sourceURL, to: targetURL)
            return
        }

        let temporaryURL = sourceURL
            .deletingLastPathComponent()
            .appendingPathComponent(".esp-screen-rename-\(UUID().uuidString)")

        try fileManager.moveItem(at: sourceURL, to: temporaryURL)
        do {
            try fileManager.moveItem(at: temporaryURL, to: targetURL)
        } catch {
            try? fileManager.moveItem(at: temporaryURL, to: sourceURL)
            throw error
        }
    }

    private func renameScreenDocument(
        _ sourceURL: URL,
        _ proposedBaseName: String
    ) -> (targetURL: URL?, errorMessage: String?) {
        let fileManager = FileManager.default
        let sourceURL = sourceURL.standardizedFileURL

        guard let documentsDirectoryURL = documentsDirectoryURL()?.standardizedFileURL,
              sourceURL.deletingLastPathComponent().standardizedFileURL == documentsDirectoryURL,
              fileManager.fileExists(atPath: sourceURL.path),
              isScreenDocumentURL(sourceURL) else {
            return (nil, "The selected screen is no longer available.")
        }

        var baseName = proposedBaseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fileExtension = sourceURL.pathExtension
        let trailingExtension = ".\(fileExtension)"
        if baseName.count > trailingExtension.count,
           baseName.lowercased().hasSuffix(trailingExtension.lowercased()) {
            baseName.removeLast(trailingExtension.count)
        }

        guard !baseName.isEmpty else {
            return (nil, "Filename can't be blank.")
        }

        guard baseName != ".", baseName != "..",
              !baseName.contains("/"),
              !baseName.contains("\\"),
              !baseName.contains("\0"),
              URL(fileURLWithPath: baseName).lastPathComponent == baseName else {
            return (nil, "Enter a valid filename.")
        }

        let targetFileName = "\(baseName).\(fileExtension)"
        if targetFileName == sourceURL.lastPathComponent {
            return (sourceURL, nil)
        }

        let targetURL = documentsDirectoryURL.appendingPathComponent(targetFileName)
        let isCaseOnlyRename = targetFileName.caseInsensitiveCompare(sourceURL.lastPathComponent) == .orderedSame
        let sourceStandardizedURL = sourceURL.standardizedFileURL
        let sourceAttributes = try? fileManager.attributesOfItem(atPath: sourceURL.path)
        let sourceDeviceNumber = sourceAttributes?[.systemNumber] as? NSNumber
        let sourceFileNumber = sourceAttributes?[.systemFileNumber] as? NSNumber
        func sameFilesystemItem(_ candidateURL: URL) -> Bool? {
            let candidateAttributes = try? fileManager.attributesOfItem(atPath: candidateURL.path)
            guard let sourceDeviceNumber,
                  let sourceFileNumber,
                  let candidateDeviceNumber = candidateAttributes?[.systemNumber] as? NSNumber,
                  let candidateFileNumber = candidateAttributes?[.systemFileNumber] as? NSNumber else {
                return nil
            }
            return sourceDeviceNumber.int64Value == candidateDeviceNumber.int64Value &&
                sourceFileNumber.int64Value == candidateFileNumber.int64Value
        }
        func candidateRepresentsSource(_ candidateURL: URL) -> Bool {
            if candidateURL.standardizedFileURL == sourceStandardizedURL {
                return true
            }
            return sameFilesystemItem(candidateURL) == true
        }
        let matchingCandidates = documentFiles.filter {
            $0.lastPathComponent.caseInsensitiveCompare(targetFileName) == .orderedSame
        }
        let collisionCandidates = matchingCandidates.filter {
            !candidateRepresentsSource($0)
        }
        if !collisionCandidates.isEmpty {
            return (nil, "A file with that name already exists.")
        }

        if !isCaseOnlyRename && fileManager.fileExists(atPath: targetURL.path) {
            return (nil, "A file with that name already exists.")
        }

        let sourceConfigURL = configURL(forDocumentURL: sourceURL)
        let targetConfigURL = configURL(forDocumentURL: targetURL)
        let hasSourceConfig = fileManager.fileExists(atPath: sourceConfigURL.path)

        if !isCaseOnlyRename,
           fileManager.fileExists(atPath: targetConfigURL.path) {
            return (nil, "A screen configuration with that name already exists.")
        }

        do {
            try moveItemForScreenRename(from: sourceURL, to: targetURL)

            if hasSourceConfig {
                do {
                    try moveItemForScreenRename(from: sourceConfigURL, to: targetConfigURL)
                } catch {
                    try? moveItemForScreenRename(from: targetURL, to: sourceURL)
                    throw error
                }
            }

            var updatedFontSizes = loadDocumentFontSizes()
            if let fontSize = updatedFontSizes.removeValue(forKey: sourceURL.lastPathComponent) {
                updatedFontSizes[targetFileName] = fontSize
                saveDocumentFontSizes(updatedFontSizes)
            }

            var updatedGridDimensions = loadDocumentGridDimensions()
            if let gridDimensions = updatedGridDimensions.removeValue(forKey: sourceURL.lastPathComponent) {
                updatedGridDimensions[targetFileName] = gridDimensions
                saveDocumentGridDimensions(updatedGridDimensions)
            }

            documentNavigationHistory = documentNavigationHistory.map {
                $0 == sourceURL.lastPathComponent ? targetFileName : $0
            }
            documentForwardNavigationHistory = documentForwardNavigationHistory.map {
                $0 == sourceURL.lastPathComponent ? targetFileName : $0
            }

            if selectedDocumentName == sourceURL.lastPathComponent {
                loadFunctionKeys(from: targetURL)
            }

            return (targetURL, nil)
        } catch {
            let threadName = Thread.isMainThread ? "main" : "background"
            db("ERROR ContentView.renameScreenDocument failed source=\(sourceURL.lastPathComponent) target=\(targetFileName) error=\(String(describing: error)) thread=\(threadName)")
            return (nil, "Couldn't rename the screen.")
        }
    }

    private func renameSelectedDocument(to proposedName: String) -> String? {
        let trimmedName = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedName.isEmpty else {
            return "Filename can't be blank."
        }

        let targetFileName = screenDocumentFileName(forBaseName: trimmedName)

        if targetFileName.caseInsensitiveCompare(selectedDocumentName) == .orderedSame {
            return nil
        }

        guard let documentsDirectoryURL = documentsDirectoryURL() else {
            return "Couldn't access the documents folder."
        }

        if documentFiles.contains(where: { $0.lastPathComponent.caseInsensitiveCompare(targetFileName) == .orderedSame }) {
            return "a file with that name already exists."
        }

        let sourceURL = documentsDirectoryURL.appendingPathComponent(selectedDocumentName)
        let targetURL = documentsDirectoryURL.appendingPathComponent(targetFileName)

        do {
            var updatedFontSizes = loadDocumentFontSizes()
            if let existingFontSize = updatedFontSizes.removeValue(forKey: selectedDocumentName) {
                updatedFontSizes[targetFileName] = existingFontSize
                saveDocumentFontSizes(updatedFontSizes)
            }
            var updatedGridDimensions = loadDocumentGridDimensions()
            if let existingGridDimensions = updatedGridDimensions.removeValue(forKey: selectedDocumentName) {
                updatedGridDimensions[targetFileName] = existingGridDimensions
                saveDocumentGridDimensions(updatedGridDimensions)
            }
            let didMoveConfig = try moveDocumentConfigIfPresent(from: sourceURL, to: targetURL)
            do {
                try FileManager.default.moveItem(at: sourceURL, to: targetURL)
            } catch {
                if didMoveConfig {
                    _ = try? moveDocumentConfigIfPresent(from: targetURL, to: sourceURL)
                }
                throw error
            }
            loadFunctionKeys(from: targetURL)
            refreshDocumentFiles()
            return nil
        } catch {
            db("ERROR ContentView.renameSelectedDocument failed current selectedDocumentName=\(selectedDocumentName) new=\(targetFileName) error=\(String(describing: error)) thread=\(Thread.isMainThread ? "main" : "background")")
            return "Couldn't rename the file."
        }
    }

    private func deleteDocument(_ fileURL: URL) {
        guard documentFiles.count > 1 else {
            return
        }

        let fallbackFileURL: URL?

        if selectedDocumentName == fileURL.lastPathComponent,
           let currentIndex = documentFiles.firstIndex(where: { $0.lastPathComponent == fileURL.lastPathComponent }) {
            let remainingFiles = documentFiles.enumerated()
                .filter { $0.offset != currentIndex }
                .map(\.element)

            if currentIndex > 0 {
                fallbackFileURL = remainingFiles[currentIndex - 1]
            } else {
                fallbackFileURL = remainingFiles.first
            }
        } else {
            fallbackFileURL = nil
        }

        do {
            try FileManager.default.removeItem(at: fileURL)
            try deleteDocumentConfigIfPresent(for: fileURL)
            var updatedFontSizes = loadDocumentFontSizes()
            updatedFontSizes.removeValue(forKey: fileURL.lastPathComponent)
            saveDocumentFontSizes(updatedFontSizes)
            var updatedGridDimensions = loadDocumentGridDimensions()
            updatedGridDimensions.removeValue(forKey: fileURL.lastPathComponent)
            saveDocumentGridDimensions(updatedGridDimensions)
            refreshDocumentFiles()

            if let fallbackFileURL {
                documentNavigationHistory.removeAll { $0 == fileURL.lastPathComponent }
                documentForwardNavigationHistory.removeAll { $0 == fileURL.lastPathComponent }
                selectDocument(fallbackFileURL)
            }
        } catch {
            refreshDocumentFiles()
        }
    }

    private func duplicateDocument(_ fileURL: URL) {
        let directoryURL = fileURL.deletingLastPathComponent()
        let fileExtension = screenDocumentFileExtension
        let baseName = fileURL.deletingPathExtension().lastPathComponent

        var index = 1
        var targetURL: URL

        repeat {
            let candidateName = "\(baseName)_\(index)"
            targetURL = directoryURL.appendingPathComponent(candidateName).appendingPathExtension(fileExtension)
            index += 1
        } while FileManager.default.fileExists(atPath: targetURL.path)

        do {
            try FileManager.default.copyItem(at: fileURL, to: targetURL)
            var updatedFontSizes = loadDocumentFontSizes()
            updatedFontSizes[targetURL.lastPathComponent] = defaultDocumentFontSize
            saveDocumentFontSizes(updatedFontSizes)
            var updatedGridDimensions = loadDocumentGridDimensions()
            if let existingGridDimensions = updatedGridDimensions[fileURL.lastPathComponent] {
                updatedGridDimensions[targetURL.lastPathComponent] = existingGridDimensions
                saveDocumentGridDimensions(updatedGridDimensions)
            }
            try copyDocumentConfigOrCreateDefault(from: fileURL, to: targetURL)
            refreshDocumentFiles()
            selectDocument(targetURL)
        } catch {
            refreshDocumentFiles()
        }
    }

    private func selectPreviousDocument() {
        guard let currentIndex = documentFiles.firstIndex(where: { $0.lastPathComponent == selectedDocumentName }),
              currentIndex > 0 else {
            return
        }

        selectDocument(documentFiles[currentIndex - 1], recordHistory: true)
    }

    private func selectNextDocument() {
        guard let currentIndex = documentFiles.firstIndex(where: { $0.lastPathComponent == selectedDocumentName }),
              currentIndex < documentFiles.count - 1 else {
            return
        }

        selectDocument(documentFiles[currentIndex + 1], recordHistory: true)
    }

    private var canGoBackToPreviousDocument: Bool {
        documentNavigationHistory.contains { previousName in
            previousName != selectedDocumentName &&
            documentFiles.contains(where: { $0.lastPathComponent == previousName })
        }
    }

    private var adjacentPreviousDocumentDisplayName: String? {
        guard let currentIndex = documentFiles.firstIndex(where: { $0.lastPathComponent == selectedDocumentName }),
              currentIndex > 0 else {
            return nil
        }

        return displayName(for: documentFiles[currentIndex - 1].lastPathComponent)
    }

    private var adjacentNextDocumentDisplayName: String? {
        guard let currentIndex = documentFiles.firstIndex(where: { $0.lastPathComponent == selectedDocumentName }),
              currentIndex < documentFiles.count - 1 else {
            return nil
        }

        return displayName(for: documentFiles[currentIndex + 1].lastPathComponent)
    }

    private var previousDocumentDisplayName: String? {
        for previousName in documentNavigationHistory.reversed() {
            guard previousName != selectedDocumentName,
                  documentFiles.contains(where: { $0.lastPathComponent == previousName }) else {
                continue
            }

            return displayName(for: previousName)
        }

        return nil
    }

    private func goBackToPreviousDocument() {
        while let previousName = documentNavigationHistory.popLast() {
            guard previousName != selectedDocumentName,
                  let fileURL = documentFiles.first(where: { $0.lastPathComponent == previousName }) else {
                continue
            }

            if !selectedDocumentName.isEmpty {
                documentForwardNavigationHistory = appendingDocumentHistoryName(
                    selectedDocumentName,
                    to: documentForwardNavigationHistory
                )
            }
            selectDocument(fileURL)
            return
        }
    }

    private func goForwardToNextDocument() {
        while let nextName = documentForwardNavigationHistory.popLast() {
            guard nextName != selectedDocumentName,
                  let fileURL = documentFiles.first(where: { $0.lastPathComponent == nextName }) else {
                continue
            }

            if !selectedDocumentName.isEmpty {
                documentNavigationHistory = appendingDocumentHistoryName(
                    selectedDocumentName,
                    to: documentNavigationHistory
                )
            }
            selectDocument(fileURL)
            return
        }

        if let (_, fileURL) = nextDocumentFromNavigationHistory() {
            selectDocument(fileURL)
            return
        }
    }

    private func nextDocumentFromNavigationHistory() -> (name: String, fileURL: URL)? {
        guard !selectedDocumentName.isEmpty else {
            return nil
        }

        for currentIndex in documentNavigationHistory.indices.reversed()
            where documentNavigationHistory[currentIndex] == selectedDocumentName {
            var nextIndex = documentNavigationHistory.index(after: currentIndex)
            while nextIndex < documentNavigationHistory.endIndex {
                let nextName = documentNavigationHistory[nextIndex]
                guard nextName != selectedDocumentName,
                      let fileURL = documentFiles.first(where: { $0.lastPathComponent == nextName }) else {
                    nextIndex = documentNavigationHistory.index(after: nextIndex)
                    continue
                }

                return (nextName, fileURL)
            }
        }

        return nil
    }
}
