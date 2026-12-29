import SwiftUI
import UIKit
import AVFoundation
import UniformTypeIdentifiers

private struct TSVImportDialogsModifier: ViewModifier {
    @Binding var isChoicePresented: Bool
    @Binding var isSplitPresetPresented: Bool
    let pendingEntryCount: Int?
    let importAsOneScreen: () -> Void
    let importAsSplitScreens: (Int, Int) -> Void
    let cancel: () -> Void

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                "Import TSV",
                isPresented: $isChoicePresented,
                titleVisibility: .visible
            ) {
                Button("Split into multiple screens") {
                    isChoicePresented = false
                    isSplitPresetPresented = true
                }
                Button("Import as one screen") {
                    importAsOneScreen()
                }
                Button("Cancel", role: .cancel) {
                    cancel()
                }
            } message: {
                if let pendingEntryCount {
                    Text("This file contains \(pendingEntryCount) entries.")
                }
            }
            .confirmationDialog(
                "Split TSV into Screens",
                isPresented: $isSplitPresetPresented,
                titleVisibility: .visible
            ) {
                Button("3 × 3 — 9") { importAsSplitScreens(3, 3) }
                Button("4 × 3 — 12") { importAsSplitScreens(4, 3) }
                Button("4 × 4 — 16") { importAsSplitScreens(4, 4) }
                Button("5 × 4 — 20") { importAsSplitScreens(5, 4) }
                Button("6 × 4 — 24 (default)") { importAsSplitScreens(6, 4) }
                Button("5 × 5 — 25") { importAsSplitScreens(5, 5) }
                Button("6 × 5 — 30") { importAsSplitScreens(6, 5) }
                Button("8 × 4 — 32") { importAsSplitScreens(8, 4) }
                Button("6 × 6 — 36") { importAsSplitScreens(6, 6) }
                Button("Cancel", role: .cancel) {
                    cancel()
                }
            } message: {
                Text("Choose the grid size for each screen.")
            }
    }
}
import WebKit

struct SettingsScreen: View {
    private final class SoundPreviewCompletionDelegate: NSObject, AVAudioPlayerDelegate {
        let playbackID: UUID
        let completedPlaybackID: Binding<UUID?>

        init(playbackID: UUID, completedPlaybackID: Binding<UUID?>) {
            self.playbackID = playbackID
            self.completedPlaybackID = completedPlaybackID
        }

        func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
            guard flag else { return }

            Task { @MainActor [playbackID, completedPlaybackID] in
                completedPlaybackID.wrappedValue = playbackID
            }
        }
    }

    private enum SettingsListMode: String {
        case files
        case text
        case images
        case markdown
        case sounds
        case pdfs
        case templates
        case all

        static let visibleMenuModes: [SettingsListMode] = [
            .files,
            .templates,
            .images,
            .markdown,
            .pdfs,
            .sounds,
            .text
        ]

        var selectorTitle: String {
            switch self {
            case .files:
                return "screens"
            case .text:
                return "text"
            case .images:
                return "images"
            case .markdown:
                return "MDs"
            case .sounds:
                return "sounds"
            case .pdfs:
                return "PDFs"
            case .templates:
                return "plates"
            case .all:
                return "all Ffles"
            }
        }

        var menuItemTitle: String {
            switch self {
            case .templates:
                return "templates"
            case .markdown:
                return "MDs"
            default:
                return selectorTitle
            }
        }

        var selectedButtonTitle: String {
            guard !isPad else { return selectorTitle }

            switch self {
            case .files:
                return "scrns"
            case .images:
                return "imgs"
            case .markdown:
                return "MDs"
            case .sounds:
                return "snds"
            default:
                return selectorTitle
            }
        }

        mutating func toggle(developerMode: Bool) {
            switch self {
            case .files:
                self = .templates
            case .templates:
                self = .images
            case .images:
                self = .markdown
            case .markdown:
                self = .pdfs
            case .pdfs:
                self = .sounds
            case .sounds:
                self = .text
            case .text:
                self = developerMode ? .all : .files
            case .all:
                self = .files
            }
        }
    }

    private enum ImportedContentKind {
        case document
        case config
        case text
        case markdown
        case image
        case sound
        case pdf
        case templateDocument
        case templateConfiguration
    }

    private enum SettingsImportMode {
        case screen
        case files
        case allFiles
        case tsvNewScreen
    }

    private enum ImportConflictResolution {
        case replace
        case keepBoth
    }

    private enum RestoreConflictResolution {
        case replaceAll
        case skipAll
    }

    private enum DocumentSaveResult {
        case unchanged
        case saved
        case reloadedFromDisk
        case conflict
        case missing
        case failed

        var allowsDocumentTransition: Bool {
            switch self {
            case .unchanged, .saved, .reloadedFromDisk, .missing:
                return true
            case .conflict, .failed:
                return false
            }
        }
    }

    private enum RestoreArchiveValidationError: LocalizedError {
        case invalidBackupArchive
        case invalidArchivePath(String)
        case unsupportedArchiveEntry(String)
        case duplicateDestinationFilename(String)
        case invalidScreenConfiguration(String)
        case orphanedTemplateConfiguration(String)

        var errorDescription: String? {
            switch self {
            case .invalidBackupArchive:
                return "Invalid backup archive."
            case .invalidArchivePath(let fileName):
                return "Invalid backup archive path: \(fileName)."
            case .unsupportedArchiveEntry(let fileName):
                return "Unsupported file in backup: \(fileName)."
            case .duplicateDestinationFilename(let fileName):
                return "Duplicate filenames in backup: \(fileName)."
            case .invalidScreenConfiguration(let fileName):
                return "Invalid screen configuration in backup: \(fileName)."
            case .orphanedTemplateConfiguration(let fileName):
                return "Template configuration has no matching template in backup: \(fileName)."
            }
        }
    }

    private enum OrdinaryFileImportValidationError: LocalizedError {
        case emptySelection
        case invalidFileName(String)
        case unsupportedFile(String)
        case nonRegularFile(String)
        case duplicateFileName(String)
        case unreadableFile(String)

        var errorDescription: String? {
            switch self {
            case .emptySelection:
                return "No files were selected."
            case .invalidFileName(let fileName):
                return "Invalid file name: \(fileName)."
            case .unsupportedFile(let fileName):
                return "Unsupported file: \(fileName)."
            case .nonRegularFile(let fileName):
                return "Only individual files can be imported: \(fileName)."
            case .duplicateFileName(let fileName):
                return "The selected files contain duplicate names: \(fileName)."
            case .unreadableFile(let fileName):
                return "Couldn't read \(fileName)."
            }
        }
    }

    private enum TSVImportError: LocalizedError {
        case unsupportedEncoding
        case emptyFile
        case tooFewColumns(row: Int)
        case emptyCell(row: Int, column: Int)
        case colonInCell(row: Int, column: Int)
        case quotedTab(row: Int)
        case multilineQuotedField(row: Int)
        case malformedQuotes(row: Int)

        var errorDescription: String? {
            switch self {
            case .unsupportedEncoding:
                return "Unsupported encoding. Use a UTF-8 text or TSV file."
            case .emptyFile:
                return "The TSV file contains no nonblank rows."
            case .tooFewColumns(let row):
                return "Row \(row) has no importable columns."
            case .emptyCell(let row, let column):
                return "Row \(row), column \(column) is empty. Empty cells are not supported."
            case .colonInCell(let row, let column):
                return "Row \(row), column \(column) contains a colon. Colons are reserved by ESP button syntax."
            case .quotedTab(let row):
                return "Row \(row) contains a quoted tab. Quoted tabs are not supported in this import."
            case .multilineQuotedField(let row):
                return "Row \(row) starts a quoted multiline field. Multiline fields are not supported in this import."
            case .malformedQuotes(let row):
                return "Row \(row) contains malformed quoted text."
            }
        }
    }

    private struct ParsedTSVImport {
        let slotLines: [String]
        let omittedEntryCount: Int
    }

    private struct PendingTSVImport {
        let data: Data
        let sourceBaseName: String
        let nonblankEntryCount: Int
    }

    private struct PendingImportConflict {
        let sourceURL: URL
        let targetURL: URL
        let fileName: String
        let contentKind: ImportedContentKind
    }

    private struct PendingImportedSelection {
        let id = UUID()
        let result: Result<[URL], Error>
        let importMode: SettingsImportMode?
    }

    private struct PendingImportSession {
        let directoryURL: URL
        var importListMode: SettingsListMode?
        var importMode: SettingsImportMode
        var remainingURLs: [URL]
        var processedItemCount = 0
        var selectedConfigURLsByName: [String: URL]
        var temporaryImportDirectoryURLs: [URL] = []
        var skipFileNameKeys: Set<String> = []
        var existingFileNames: Set<String>
        var existingTextNames: Set<String>
        var existingMarkdownNames: Set<String>
        var existingConfigNames: Set<String>
        var existingImageNames: Set<String>
        var existingSoundNames: Set<String>
        var existingPDFNames: Set<String>
        var templateRestorePairs: [TemplateArchiveRestorePair] = []
        var skipTemplatePairKeys: Set<String> = []
        var templateRestoreAttempted = false
        var firstImportedDocumentURL: URL?
        var firstImportedTextURL: URL?
        var firstImportedImageURL: URL?
        var firstImportedSoundURL: URL?
        var firstImportedPDFURL: URL?
        var applyToAllResolution: ImportConflictResolution?
        var importedAnything = false
        var importedFileCount = 0
        var replacedFileCount = 0
        var failedFileCount = 0
        var skippedFileCount = 0
        var wasCancelled = false
        var stagedCustomPalette: [String]?
    }

    private struct ScreenPackageImport {
        let documentURL: URL
        let configURL: URL?
        let temporaryDirectoryURL: URL
    }

    private struct FullArchiveImport {
        let fileURLs: [URL]
        let configURLsByName: [String: URL]
        let templatePairs: [TemplateArchiveRestorePair]
        let customPalette: [String]?
        let temporaryDirectoryURL: URL
    }

    private struct TemplateArchiveRestorePair {
        let templateFileName: String
        let templateData: Data
        let configurationData: Data?

        var templateKey: String {
            templateFileNameCollisionKey(templateFileName)
        }

        var configurationKey: String {
            templateFileNameCollisionKey(
                templateConfigFileName(forTemplateDocumentName: templateFileName)
            )
        }
    }

    private struct PendingFullRestore {
        var session: PendingImportSession
        let skipFileNameKeys: Set<String>
        let skipTemplatePairKeys: Set<String>
    }

    private struct FullRestorePreflight {
        var session: PendingImportSession
        let conflictFileNameKeys: Set<String>
        let skipFileNameKeys: Set<String>
        let skipTemplatePairKeys: Set<String>
    }

    private struct FullArchiveEntryPlan {
        let entry: SettingsArchiveFileDocument.ArchiveEntry
        let folderName: String
        let fileName: String
        let contentKind: ImportedContentKind
        let fileNameKey: String
    }

    private struct FullArchiveEntryClassification {
        let fileURLs: [URL]
        let configURLsByName: [String: URL]
        let templatePairs: [TemplateArchiveRestorePair]
        let customPalette: [String]?
    }

    private struct SettingsStoredGridDimensions: Codable {
        let columns: Int
        let rows: Int
    }

    private struct SettingsButtonStorageShape {
        let width: Int
        let height: Int
    }

    private struct BackgroundImageReferenceUpdate {
        let documentURL: URL
        let configurationURL: URL
        let originalConfigurationData: Data
        let updatedConfiguration: ScreenConfig
    }

    private struct PendingTemplateApplication {
        let templateURL: URL
        let templateName: String
        let targetName: String
    }

    // MARK: - BM:🅱️ TEMPLATE EDITING SESSION

    private struct TemplateEditingSession {
        let templateURL: URL
        let originalTemplateData: Data
        let originalConfigurationData: Data
        let originalTemplateContents: String
        let originalDescription: String
        var templateContentsDraft: String
        var descriptionDraft: String
        var isSaved = false

        var isValid: Bool {
            !templateURL.path.isEmpty
        }
    }

    private enum TemplateGridExpansionDirection {
        case rows
        case columns

        var diagnosticName: String {
            switch self {
            case .rows:
                return "rows"
            case .columns:
                return "columns"
            }
        }
    }

    private struct PendingTemplateGridExpansion: Identifiable {
        let id = UUID()
        let templateURL: URL
        let originalTemplateData: Data
        let originalConfigurationData: Data
        let buttonCount: Int
        let currentColumns: Int
        let currentRows: Int
        let rowCandidate: ScreenConfig.Grid?
        let columnCandidate: ScreenConfig.Grid?

        var currentCapacity: Int {
            currentColumns * currentRows
        }

        var message: String {
            "This template contains \(buttonCount) buttons, but its \(currentColumns)×\(currentRows) grid supports only \(currentCapacity).\n\nYou can increase the rows or columns to accommodate the additional buttons."
        }
    }

    private struct TemplateGridExpansionAlertModifier: ViewModifier {
        @Binding var pendingExpansion: PendingTemplateGridExpansion?
        let saveExpansion: (PendingTemplateGridExpansion, TemplateGridExpansionDirection) -> Void

        func body(content: Content) -> some View {
            content.alert(
                "Template Grid Too Small",
                item: $pendingExpansion
            ) { expansion in
                Button("Increase Rows") {
                    saveExpansion(expansion, .rows)
                }
                .disabled(expansion.rowCandidate == nil)

                Button("Increase Columns") {
                    saveExpansion(expansion, .columns)
                }
                .disabled(expansion.columnCandidate == nil)

                Button("Cancel", role: .cancel) {
                    pendingExpansion = nil
                }
            } message: { expansion in
                Text(expansion.message)
            }
        }
    }

    private enum TemplateDescriptionState {
        case description(String)
        case noDescription
        case unavailable

        var displayText: String {
            switch self {
            case .description(let description):
                return description
            case .noDescription:
                return "No description"
            case .unavailable:
                return "Description unavailable"
            }
        }
    }

    private enum DedicatedDocumentEditorPresentationState {
        case viewing
        case opening
        case editing
    }

    // MARK: - BM:🅱️
    // ========================================
    // SETTINGS EDITOR OPENING ANIMATION
    // USER-ADJUSTABLE PARAMETERS
    // ========================================
    // MARK: - BM:🅱️ Fractions are relative insets of the presentation bounds; timings are seconds.
    private enum SettingsEditorOpeningAnimation {
        static let iPhoneDestinationTopInsetFraction: CGFloat = 0
        static let iPhoneDestinationBottomInsetFraction: CGFloat = 0.48
        static let iPhoneDestinationLeadingInsetFraction: CGFloat = 0
        static let iPhoneDestinationTrailingInsetFraction: CGFloat = 0
        static let iPadDestinationTopInsetFraction: CGFloat = 0
        static let iPadDestinationBottomInsetFraction: CGFloat = 0.44
        static let iPadDestinationLeadingInsetFraction: CGFloat = 0
        static let iPadDestinationTrailingInsetFraction: CGFloat = 0
        
		
		static let previewFadeOutDuration: TimeInterval = 0.25
		static let rectangleFadeInDuration: TimeInterval = 0.1
		static let rectangleMovementDuration: TimeInterval = 0.25
		static let finalSizeAdjustmentDuration: TimeInterval = 0.1
		static let rectangleFadeOutDuration: TimeInterval = 0.11
        
		static let keyboardActivationDelay: TimeInterval = 0.05
    }

    private let ttsControlColor = Color(red: 0.0, green: 0.2, blue: 0.45)
    private let defaultTextToSpeechRate = Double(AVSpeechUtteranceDefaultSpeechRate)
    private let minimumTextToSpeechPercentage = 40.0
    private let maximumTextToSpeechPercentage = 140.0
    private let textToSpeechPercentageStep = 5.0
    private let maximumSpeechRecognitionAutoOffMinutes = 31
    
	
	// MARK: - BM:🐞 DEBUG: Set false before release
	// DEBUG ONLY
    // Set false before release to hide internal files such as Screen.config.json.
    private let developerMode = true
	
	
    @AppStorage("speechRecognitionAutoOffMinutes") private var speechRecognitionAutoOffMinutes = 5
    @AppStorage("sendControlABeforeText") var sendControlABeforeText = false
    @AppStorage("keyboardTimingOnMs") private var keyboardTimingOnMs = 0.0
    @AppStorage("keyboardTimingOffMs") private var keyboardTimingOffMs = 0.0
    @AppStorage("keepScreenAwake") private var keepScreenAwake = false
    private let timingLabelWidth = 90.0
    @ObservedObject var ble: BLEKeyboardManager
    @ObservedObject var macConnection: MacConnectionManager
    @Binding var outputModeRawValue: String
    let documentFiles: [URL]
    let documentDirectorySnapshot: [URL]
    let selectedDocumentName: String
    @Binding var selectedScreenSelectionPath: String?
    @Binding var selectedTextSelectionPath: String?
    @Binding var selectedMarkdownSelectionPath: String?
    @Binding var selectedTemplateSelectionPath: String?
    let refreshDocumentFiles: () -> Void
    let refreshDocumentFilesAfterDeletingAllData: () -> Void
    let loadFunctionKeys: (URL) -> Void
    let createTemplate: (String, String?, String) throws -> TemplateCreationResult
    let applyTemplate: (URL, String) throws -> TemplateApplicationResult
    let saveSelectedDocumentAndReload: (String) -> Void
    let createScreensFromImportedTSV: ([String], String, GridDimensions?) -> TSVScreenCreationResult
    let renameScreenDocument: (URL, String) -> (targetURL: URL?, errorMessage: String?)
    let deleteDocument: (URL) -> Void
    let duplicateDocument: (URL) -> Void
    let canDeleteDocuments: Bool
    let isSettingsScreenPresented: Bool
    @Binding var bleTextToSend: String
    let returnToMain: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var documentEditorText = ""
    @State private var documentEditorFontSize: CGFloat = 18
    @AppStorage("settingsTemplateTextZoom") private var templateViewerFontSizeStorage = 18.0
    @State private var isLoadingDocumentText = false
    @State private var isDocumentEditorFocused = false
    @State private var speechSynthesizer = AVSpeechSynthesizer()
    @State private var soundPreviewPlayer: AVAudioPlayer?
    @State private var soundPlaybackPresentation = SettingsSoundPlaybackPresentation()
    @State private var soundProgressTask: Task<Void, Never>?
    @State private var soundPreparationTask: Task<Void, Never>?
    @State private var soundPreparationRequestID = UUID()
    @State private var soundPreparationURLPath: String?
    @State private var soundPreviewDelegate: SoundPreviewCompletionDelegate?
    @State private var soundPlaybackID: UUID?
    @State private var completedSoundPlaybackID: UUID?
    @State private var hasSoundPreviewCompleted = false
    @State private var loadedDocumentName = ""
    @State private var loadedDocumentURL: URL?
    @State private var savedDocumentEditorText = ""
    @State private var documentSaveAlertTitle = ""
    @State private var documentSaveAlertMessage = ""
    @State private var isDocumentSaveAlertPresented = false
    @State private var blockedDocumentSaveResult: DocumentSaveResult?
    @AppStorage("settingsBluetoothMonitorMode") private var isBluetoothMonitorMode = false
    @State private var isEditingDocumentName = false
    @State private var screenTitleSelectionPath: String?
    @State private var documentNameDraft = ""
    @State private var renameAlertMessage: String?
    @State private var repairAlertMessage: String?
    @State private var isDeleteAllDataConfirmationPresented = false
    @State private var isRestoreAllFilesConfirmationPresented = false
    @AppStorage("settingsListMode") private var listModeRawValue = SettingsListMode.files.rawValue
    @State private var isIPhoneSettingsCategoryPopoverPresented = false
    @State private var isIPhoneSettingsImportPopoverPresented = false
    @State private var isIPhoneSettingsExportPopoverPresented = false
    @AppStorage("settingsFilesScrollPositionID") private var fileScrollPositionIDStorage = ""
    @AppStorage("settingsTextScrollPositionID") private var textScrollPositionIDStorage = ""
    @AppStorage("settingsMDsScrollPositionID") private var markdownScrollPositionIDStorage = ""
    @AppStorage("settingsImagesScrollPositionID") private var imageScrollPositionIDStorage = ""
    @AppStorage("settingsSoundsScrollPositionID") private var soundScrollPositionIDStorage = ""
    @AppStorage("settingsPDFsScrollPositionID") private var pdfScrollPositionIDStorage = ""
    @AppStorage("settingsTemplatesScrollPositionID") private var templateScrollPositionIDStorage = ""
    @AppStorage("settingsAllScrollPositionID") private var allScrollPositionIDStorage = ""
    @State private var pendingImportListMode: SettingsListMode?
    @State private var pendingImportMode: SettingsImportMode?
    @State private var activeImportMode: SettingsImportMode?
    @State private var pendingImportedSelection: PendingImportedSelection?
    @State private var pendingImportSession: PendingImportSession?
    @State private var pendingTSVImport: PendingTSVImport?
    @State private var isTSVImportChoicePresented = false
    @State private var isTSVSplitPresetPresented = false
    @State private var pendingImportConflict: PendingImportConflict?
    @State private var isImportConflictDialogPresented = false
    @State private var pendingOrdinaryFileImportSession: PendingImportSession?
    @State private var pendingFullRestore: PendingFullRestore?
    @State private var importConflictApplyToAll = false
    @State private var importRefreshID = UUID()
    @State private var isExportingArchive = false
    @State private var exportArchiveDocument: SettingsArchiveFileDocument?
    @State private var singleFileExportURL: URL?
    @State private var singleFileExportTemporaryURL: URL?
    @State private var availableSpeechVoices: [SpeechVoiceOption] = []
    @State private var availableSystemSpeechVoices: [AVSpeechSynthesisVoice] = []
    @State private var savedSpeechVoiceIdentifier = ""
    @State private var resolvedSpeechVoiceIdentifier = ""
    @State private var isSavedSpeechVoiceUnavailable = false
    @AppStorage("textToSpeechRate") private var textToSpeechRate = Double(AVSpeechUtteranceDefaultSpeechRate)
    @AppStorage("backgroundImageOpacity") private var opacitySliderValue = 0.5
    @AppStorage("selectedBackgroundImageIndex") var selectedImageIndex = 0
    @AppStorage("selectedBackgroundImageName") var selectedImageName = ""
    @AppStorage("selectedBackgroundImagePath") var selectedImagePath = ""
    @AppStorage("settingsSoundBackgroundImageIndex") private var settingsSoundBackgroundImageIndex = 0
    @AppStorage("settingsSoundBackgroundImagePrefixSortMigrationV1") private var hasMigratedSoundBackgroundImagePrefixSort = false
    @AppStorage("settingsSoundBackgroundOpacity") private var settingsSoundBackgroundOpacity = 1.0
    @AppStorage("selectedSoundName") var selectedSoundName = ""
    @AppStorage("selectedSoundPath") var selectedSoundPath = ""
    @AppStorage("settingsSoundAutoStartEnabled") private var isSoundAutoStartEnabled = false
    @AppStorage("settingsSoundRepeatEnabled") private var isSoundRepeatEnabled = false
    @AppStorage("settingsSoundRandomEnabled") private var isSoundRandomEnabled = false
    @AppStorage("settingsSoundAutoRandomBackground") private var isSoundAutoRandomBackgroundEnabled = false
    @AppStorage("selectedPDFName") var selectedPDFName = ""
    @AppStorage("selectedPDFPath") var selectedPDFPath = ""
    @AppStorage("documentGridDimensionsData") private var documentGridDimensionsData = ""
    @ObservedObject private var keypressSounds = KeypressSoundManager.shared
    @AppStorage("settingsStatusBarVisible") private var isStatusBarVisible = true
    @FocusState var focusedField: SettingsFocusField?
    @FocusState private var isDocumentNameFieldFocused: Bool
    @State private var isCancellingDocumentNameFromOutsideTap = false
    @State private var previewImageURL: URL?
    @State private var isIPhoneImagePreviewPresented = false
    @State private var isIPhonePDFPreviewPresented = false
    @State private var isIPhoneDocumentEditorPresented = false
    @State private var isIPhoneTemplatePreviewPresented = false
    @State private var isIPhoneSoundPlayerPresented = true
    @State private var isDedicatedDocumentEditorPresented = false
    @State private var isDedicatedTemplateEditorPresented = false
    @State private var dedicatedDocumentEditorFocusRequestID: UUID?
    @State private var dedicatedDocumentEditorPresentationState: DedicatedDocumentEditorPresentationState = .viewing
    @State private var dedicatedDocumentEditorPreviewFrame: CGRect = .zero
    @State private var dedicatedDocumentEditorTransitionFrame: CGRect = .zero
    @State private var dedicatedDocumentEditorPresentationFrame: CGRect = .zero
    @State private var dedicatedDocumentEditorDestinationFrame: CGRect = .zero
    @State private var dedicatedDocumentEditorRectangleOpacity: Double = 0
    @State private var dedicatedDocumentEditorOpacity: Double = 0
    @State private var hidesDedicatedDocumentEditorText = true
    @State private var dedicatedDocumentEditorInitialScrollResetID: UUID?
    @State private var isDedicatedDocumentEditorOpeningAnimationComplete = false
    @State private var isDedicatedDocumentEditorKeyboardLayoutReady = false
    @State private var hasDedicatedDocumentEditorKeyboardFrame = false
    @State private var hasDedicatedDocumentEditorTextInputFocus = false
    @State private var dedicatedDocumentEditorOpeningID = UUID()
    @State private var dedicatedDocumentEditorKeyboardFocusTask: Task<Void, Never>?
    @State private var pendingImageRenameDestinationURL: URL?
    @State private var imageNavigationScrollRequest: SettingsImageNavigationScrollRequest?
    @State private var pdfNavigationScrollRequest: SettingsPDFNavigationScrollRequest?
    @State private var documentNavigationScrollRequest: SettingsDocumentNavigationScrollRequest?
    @State private var isImagePreviewRestorePending = false
    @State private var backgroundChangeFeedbackID = UUID()
    @State private var imageOpacitySliderPosition = 0.5
    @State private var imageOpacityPreviewValue = 0.5
    @State private var isImageOpacitySliderEditing = false
    @State private var imageOpacityPreviewTask: Task<Void, Never>?
    @State private var imageOpacityPreviewSessionID = UUID()
    @State private var lastImageOpacityPreviewUpdate = Date.distantPast
    @State private var templateURLs: [URL] = []
    @State private var templateDescriptionState: TemplateDescriptionState?
    @State private var templateViewerContents = "Select a template to view its contents."
    @State private var templateViewerDescription = "Select a template to view its description."
    @State private var templateViewerContentsScrollResetID = UUID()
    @State private var templateViewerDescriptionScrollResetID = UUID()
    @State private var isTemplateViewerContentsFocused = false
    @State private var isTemplateViewerDescriptionFocused = false
    @State private var templateEditorFocusTarget: TemplateEditorFocusTarget?
    @State private var isTemplateEditorContentsFocused = false
    @State private var isTemplateEditorDescriptionFocused = false
    @State private var isTemplateEditorSaveInProgress = false
    @State private var templateEditingSession: TemplateEditingSession?
    @State private var templateEditingLoadError: String?
    @State private var templateEditingSaveError: String?
    @State private var pendingTemplateGridExpansion: PendingTemplateGridExpansion?
    @State private var pendingTemplateApplication: PendingTemplateApplication?
    @State private var isTemplateApplicationAlertPresented = false
    @State private var isSaveAsTemplateAlertPresented = false
    @State private var saveAsTemplateSourceName: String?
    @State private var templateNameDraft = ""
    @State private var templateDescriptionDraft = ""
    @State private var settingsFeedbackMessage: String?
    @State private var settingsFeedbackTask: Task<Void, Never>?
    @State private var isHelpPresented = false
    @State private var isDedicatedManualPresented = false
    @State private var shouldPresentManualAfterHelpDismissal = false
    @State private var shouldRestoreHelpAfterManualDismissal = false
    @State private var helpContentsRecommendation: ESPHelpDestination?

    // MARK: - BM:🅱️ IMAGE OPACITY PREVIEW THROTTLING
    // 🐞 USER ADJUSTABLE:
    // Minimum seconds between image opacity
    // preview updates while dragging.
    private let imageOpacityPreviewInterval: TimeInterval = 0.25

    // MARK: - BM:🅱️ TEMPLATE EDITOR LAYOUT

    private let templateEditorContentWidthFraction: CGFloat = 0.75

    var body: some View {
        configuredSettingsScreen
            .onAppear {
                beginImagePreviewRestoration()
                synchronizeImageOpacityPresentation()
                normalizeSoundBackgroundImageIndex()
                keypressSounds.refresh()
            }
            .onDisappear {
                cancelImageOpacityPreviewUpdate()
                isImageOpacitySliderEditing = false
                synchronizeImageOpacityPresentation()
                stopSoundPreviewPlayback()
            }
            .onChange(of: scenePhase) { _, newScenePhase in
                if newScenePhase == .active {
                    loadSpeechVoicesIfNeeded(forceRefresh: true)
                } else {
                    cancelDedicatedDocumentEditorOpeningIfNeeded()
                }
            }
            .onChange(of: completedSoundPlaybackID) { _, playbackID in
                guard let playbackID else { return }
                handleNaturalSoundPlaybackCompletion(playbackID: playbackID)
            }
            .onChange(of: selectedDocumentName) {
                cancelDedicatedDocumentEditorOpeningIfNeeded()
                cancelImageOpacityPreviewUpdate()
                isImageOpacitySliderEditing = false
                synchronizeImageOpacityPresentation()
                previewImageURL = nil
                isIPhoneImagePreviewPresented = false
                isIPhonePDFPreviewPresented = false
                beginImagePreviewRestoration()
                updateResolvedSpeechVoiceSelection()
            }
            .onChange(of: opacitySliderValue) { _, _ in
                guard !isSoundsListActive,
                      !isImageOpacitySliderEditing else { return }
                synchronizeImageOpacityPresentation()
            }
            .onChange(of: settingsSoundBackgroundOpacity) { _, _ in
                guard isSoundsListActive,
                      !isImageOpacitySliderEditing else { return }
                synchronizeImageOpacityPresentation()
            }
            .onChange(of: listMode) { previousMode, newMode in
                if newMode == .sounds {
                    if !isPad {
                        isIPhoneSoundPlayerPresented = true
                    }
                    print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS ENTER SOUNDS previous=\(previousMode.rawValue)")
                }

                if !isImagesListActive {
                    cancelImageOpacityPreviewUpdate()
                    isImageOpacitySliderEditing = false
                    synchronizeImageOpacityPresentation()
                } else if previousMode == .sounds {
                    synchronizeImageOpacityPresentation()
                }

                if !isPDFsListActive {
                    isIPhonePDFPreviewPresented = false
                }

                if !isDocumentEditorListActive {
                    isIPhoneDocumentEditorPresented = false
                }

                if !isTemplatesListActive {
                    isIPhoneTemplatePreviewPresented = false
                }
            }
            .onChange(of: documentDirectorySnapshot) {
                reconcilePendingImageRenameSelection()
                normalizeSoundBackgroundImageIndex()
                if let previewImageURL,
                   !availableImageURLs.contains(where: {
                       $0.standardizedFileURL == previewImageURL.standardizedFileURL
                   }) {
                    self.previewImageURL = nil
                }
                validateRememberedTableSelections()
                restorePendingImagePreviewIfPossible()
            }
    }

	// MARK: - BM:⬇️⬆️ SETTINGS - Top Toolbar
    private var settingsScreenBase: some View {
        GeometryReader { screenGeometry in
            VStack(spacing: 0) {
                settingsTopToolbar(availableWidth: screenGeometry.size.width)

                GeometryReader { geometry in
                    if isPad {
                        HStack(alignment: .top, spacing: 0) {
                            VStack(spacing: 0) {
                                if isSoundsListActive {
                                    largeSoundPlayerSection
                                } else {
                                    if isImagesListActive {
                                        largeImagePreviewSection
                                    } else if isPDFsListActive {
                                        largePDFPreviewSection
                                    } else if isTemplatesListActive {
                                        iPadTemplateViewerSection
                                    } else {
                                        editableDocumentSection
                                    }
                                }

                                if !isDocumentEditorFocused {
                                    combinedBottomPanelSection
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                            documentTableSection
                                .frame(width: documentTableWidth(for: geometry.size.width))
                        }
                        .frame(maxHeight: .infinity, alignment: .top)
                        .overlay(alignment: .bottomLeading) {
                            HStack(spacing: 8) {
                                SettingsHelpButton {
                                    isHelpPresented = true
                                }

                                Text(verbatim: debugVersion.value)
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                        }
                    } else {
                        iPhoneSettingsBody(availableWidth: geometry.size.width)
                    }
                }
            }
            .frame(width: screenGeometry.size.width, height: screenGeometry.size.height)
        }
    }

    @ViewBuilder
    private var screenImportConflictOverlay: some View {
        if isImportConflictDialogPresented,
           let conflict = pendingImportConflict {
            let conflictButtonWidth: CGFloat = 200
            let conflictButtonLabelHeight: CGFloat = 20
            let conflictButtonHeight: CGFloat = 36

            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Screen Already Exists")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)

                    Text("\(conflict.fileName) already exists.\nDo you want to replace it?")
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .center, spacing: 8) {
                        Button {
                            resolvePendingImportConflictByReplacing()
                        } label: {
                            Text("Replace Existing")
                                .frame(width: conflictButtonWidth, height: conflictButtonLabelHeight)
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.roundedRectangle(radius: 8))
                        .frame(width: conflictButtonWidth, height: conflictButtonHeight)

                        Button {
                            resolvePendingImportConflictBySkipping()
                        } label: {
                            Text("Skip This File")
                                .frame(width: conflictButtonWidth, height: conflictButtonLabelHeight)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 8))
                        .frame(width: conflictButtonWidth, height: conflictButtonHeight)

                        Button(role: .destructive) {
                            cancelPendingImportSession()
                        } label: {
                            Text("Cancel")
                                .frame(width: conflictButtonWidth, height: conflictButtonLabelHeight)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 8))
                        .frame(width: conflictButtonWidth, height: conflictButtonHeight)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(width: isPad ? 330 : nil)
                .frame(maxWidth: isPad ? 330 : 340)
                .background(Color(white: 0.12))
                .clipShape(.rect(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
                .accessibilityElement(children: .contain)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
    }

    private func iPhoneSettingsBody(availableWidth: CGFloat) -> some View {
        let contentLeadingInset: CGFloat = 8
        let panelWidth = availableWidth.isFinite ? max(0, availableWidth) : 0
        let tableWidth = iPhoneDocumentTableWidth(for: availableWidth)
        let leftRegionWidth = max(0, panelWidth - tableWidth)
        let leftContentWidth = max(0, leftRegionWidth - 20)

        return HStack(alignment: .top, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                availableDevicesContent(iPhoneEditorLeadingInset: contentLeadingInset)
                    .frame(width: 230, alignment: .topLeading)

                keyboardSettingsContent
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(width: leftContentWidth, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .padding(.leading, contentLeadingInset)
            .padding(.trailing, 12)
            .padding(.vertical, 8)

            documentTableSection
                .frame(width: tableWidth)
        }
        .frame(width: panelWidth, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.black)
        .overlay {
            Rectangle()
                .stroke(Color.white, lineWidth: 1)
        }
        .clipShape(.rect(cornerRadius: 0))
    }

    private func settingsTopToolbar(availableWidth: CGFloat) -> some View {
			//
			//----------------------------------------
			// back to main
		//
				HStack(spacing: 8) {
					SettingsToolbarButton(title: "main", backgroundColor: Color.gray.opacity(0.45), minWidth: isPad ? 92 : 70, isEnabled: true) {
				print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS TOOLBAR MAIN TAP mode=\(listMode.rawValue)")
				saveAndReturnToMain()
				print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS TOOLBAR MAIN ACTION INVOKED")
			}
				//
			//----------------------------------------
			// tts voice
			//
				textToSpeechVoiceMenu
			//
			//----------------------------------------
			// tts slider
			//
				textToSpeechRateControl
			//
				//----------------------------------------
				// title text
				//
				if isPad {
					Spacer()
				}
						settingsTitleControl(availableWidth: availableWidth)
							.padding(.horizontal, 12)

				if isPad {
					Spacer()
				}
			//
			//----------------------------------------
			// import btn
			//
                    if isPad {
                        settingsImportNativeMenu
                    } else {
                        settingsIPhoneImportButton
                    }

				if isPad {
					Spacer()
						.frame(width:10)
				}
			//
			//----------------------------------------
			// export btn/menu
			//
                    settingsExportControl
			
			Spacer()
			//
			//----------------------------------------
			// show type of table
			//
						settingsTableSelector
			//----------------------------------------
			// new file
			//
						SettingsToolbarButton(title: "new", backgroundColor: Color.green.opacity(0.5), minWidth: isPad ? 64.4 : 52, isEnabled: listMode == .files) {
					createNewDocument()
			}
			}
			.padding(.horizontal, 8)
			.padding(.vertical, 6)
		}

    private var settingsScreenWithPresentations: some View {
        settingsScreenBase
        .background {
            Color.black
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    handleSettingsBackgroundTap()
                }
        }
        .overlay { dedicatedDocumentEditorPresentationOverlay }
        .overlay { screenImportConflictOverlay }
        .coordinateSpace(
            name: SettingsDocumentEditorAnimationGeometry.coordinateSpaceName
        )
        .onPreferenceChange(SettingsEditorPreviewFramePreferenceKey.self) { frame in
            updateDedicatedDocumentEditorPreviewFrame(frame)
        }
        .sheet(
            isPresented: Binding(
                get: { singleFileExportURL != nil },
                set: { isPresented in
                    guard !isPresented else { return }
                    cleanupSingleFileExportTemporaryURLIfNeeded()
                    singleFileExportURL = nil
                }
            )
        ) {
            if let exportURL = singleFileExportURL {
                SettingsSingleFileExportPicker(
                    url: exportURL,
                    onExported: {
                        showSettingsFeedback("Export Complete")
                        cleanupSingleFileExportTemporaryURLIfNeeded()
                        singleFileExportURL = nil
                    },
                    onCancel: {
                        cleanupSingleFileExportTemporaryURLIfNeeded()
                        singleFileExportURL = nil
                    }
                )
                .onAppear {
                }
                .onDisappear {
                }
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { !isPad && isHelpPresented },
                set: { isPresented in
                    if !isPresented {
                        isHelpPresented = false
                    }
                }
            )
        ) {
            ESPHelpView {
                isHelpPresented = false
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { isPad && isDedicatedManualPresented },
                set: { isPresented in
                    if !isPresented {
                        isDedicatedManualPresented = false
                    }
                }
            ),
            onDismiss: handleDedicatedManualDismissal
        ) {
            ESPHelpUserManualView(
                onReturnToContents: { _ in
                    returnFromDedicatedManualToHelpContents()
                },
                onContentsSelection: {},
                onClose: closeDedicatedManual,
                homeScrollsToTop: true
            )
        }
        .modifier(ESPHelpFormSheetPresentationModifier(
            isPad: isPad,
            isPresented: $isHelpPresented,
            initialRecommendedDestination: helpContentsRecommendation,
            isDedicatedManualHandoffPending: shouldPresentManualAfterHelpDismissal,
            onRequestDedicatedManual: requestDedicatedManualPresentation,
            onDismissed: handleHelpFormSheetDismissal
        ))
    }

    private var dedicatedDocumentEditorPresentationOverlay: some View {
        GeometryReader { proxy in
            let presentationFrame = proxy.frame(
                in: .named(SettingsDocumentEditorAnimationGeometry.coordinateSpaceName)
            )

            ZStack {
                if isDedicatedDocumentEditorPresented {
                    Group {
                        if isDedicatedTemplateEditorPresented,
                           let templateEditorFocusTarget {
                            DedicatedTemplateEditorView(
                                templateContents: templateEditingTemplateContentsBinding,
                                description: templateEditingDescriptionBinding,
                                fontSize: templateViewerFontSizeBinding,
                                isTemplateContentsFocused: $isTemplateEditorContentsFocused,
                                isDescriptionFocused: $isTemplateEditorDescriptionFocused,
                                initialFocusTarget: templateEditorFocusTarget,
                                contentWidthFraction: templateEditorContentWidthFraction,
                                focusRequestID: dedicatedDocumentEditorFocusRequestID,
                                hidesTextDuringOpening: hidesDedicatedDocumentEditorText,
                                showsCloseButton: true,
                                initialScrollResetID: dedicatedDocumentEditorInitialScrollResetID,
                                onEditingBegan: dedicatedDocumentEditorDidBeginEditing,
                                onKeyboardFrameReceived: dedicatedDocumentEditorReceivedKeyboardFrame,
                                onKeyboardLayoutReady: dedicatedDocumentEditorKeyboardLayoutBecameReady,
                                onSaveAndClose: dedicatedDocumentEditorSaveAndCloseAction
                            )
                        } else {
                            DedicatedDocumentEditorView(
                                text: $documentEditorText,
                                fontSize: $documentEditorFontSize,
                                isFocused: $isDocumentEditorFocused,
                                focusRequestID: dedicatedDocumentEditorFocusRequestID,
                                hidesTextDuringOpening: hidesDedicatedDocumentEditorText,
                                showsCloseButton: true,
                                initialScrollResetID: dedicatedDocumentEditorInitialScrollResetID,
                                onEditingBegan: dedicatedDocumentEditorDidBeginEditing,
                                onKeyboardFrameReceived: dedicatedDocumentEditorReceivedKeyboardFrame,
                                onKeyboardLayoutReady: dedicatedDocumentEditorKeyboardLayoutBecameReady,
                                onSaveAndClose: dedicatedDocumentEditorSaveAndCloseAction
                            )
                        }
                    }
                    .opacity(dedicatedDocumentEditorOpacity)
                    .onAppear {
                        logEditorTextReveal("Editor presented")
                        logEditorTextReveal("Text initially hidden")
                    }
                }

                if dedicatedDocumentEditorPresentationState == .opening {
                    Rectangle()
                        .fill(Color.black.opacity(0.001))
                        .contentShape(Rectangle())
                        .onTapGesture { }
                        .accessibilityHidden(true)

                    Rectangle()
                        .fill(Color.black)
                        .frame(
                            width: dedicatedDocumentEditorTransitionFrame.width,
                            height: dedicatedDocumentEditorTransitionFrame.height
                        )
                        .overlay {
                            Rectangle()
                                .stroke(Color.white, lineWidth: 1)
                        }
                        .position(
                            x: dedicatedDocumentEditorTransitionFrame.midX,
                            y: dedicatedDocumentEditorTransitionFrame.midY
                        )
                        .opacity(dedicatedDocumentEditorRectangleOpacity)
                        .accessibilityHidden(true)
                }
            }
            .onAppear {
                updateDedicatedDocumentEditorPresentationFrame(presentationFrame)
            }
            .onChange(of: proxy.size) { _, _ in
                updateDedicatedDocumentEditorPresentationFrame(presentationFrame)
            }
        }
    }

    private func requestDedicatedManualPresentation() {
        guard isPad,
              isHelpPresented,
              !isDedicatedManualPresented,
              !shouldPresentManualAfterHelpDismissal else {
            return
        }

        shouldPresentManualAfterHelpDismissal = true
        isHelpPresented = false
    }

    private func handleHelpFormSheetDismissal() {
        guard shouldPresentManualAfterHelpDismissal else {
            helpContentsRecommendation = nil
            return
        }

        shouldPresentManualAfterHelpDismissal = false
        isDedicatedManualPresented = true
    }

    private func returnFromDedicatedManualToHelpContents() {
        guard isDedicatedManualPresented else {
            return
        }

        shouldRestoreHelpAfterManualDismissal = true
        isDedicatedManualPresented = false
    }

    private func closeDedicatedManual() {
        shouldRestoreHelpAfterManualDismissal = false
        shouldPresentManualAfterHelpDismissal = false
        helpContentsRecommendation = nil
        isDedicatedManualPresented = false
        isHelpPresented = false
    }

    private func handleDedicatedManualDismissal() {
        guard shouldRestoreHelpAfterManualDismissal else {
            return
        }

        shouldRestoreHelpAfterManualDismissal = false
        helpContentsRecommendation = .completeUserManual
        isHelpPresented = true
    }

    private var dedicatedDocumentEditorSaveAndCloseAction: () -> Void {
        return {
            if isDedicatedTemplateEditorPresented {
                closeDedicatedTemplateEditor()
            } else {
                closeDedicatedDocumentEditor()
            }
        }
    }

    private var configuredSettingsScreen: some View {
        settingsScreenWithPresentations
        .onChange(of: ble.isConnected) {
            if ble.isConnected {
                sendKeyboardTimingCommand()
            }
        }
        .task {
            normalizeVisibleListMode()
            loadSelectedDocumentText()
            refreshTemplateFiles()
        }
        .task {
            await observeSettingsKeyboardHide()
        }
        .onChange(of: documentFiles.map(\.path)) {
            if saveCurrentDocumentText().allowsDocumentTransition {
                loadSelectedDocumentText()
            }
        }
        .onChange(of: selectedDocumentName) {
            if saveCurrentDocumentText().allowsDocumentTransition {
                loadSelectedDocumentText()
            }
            cancelNameEditing()
        }
        .onChange(of: listModeRawValue) {
            if saveCurrentDocumentText().allowsDocumentTransition {
                loadSelectedDocumentText()
            }
            if !isImagesListActive {
                isIPhoneImagePreviewPresented = false
            }

            prepareSelectedSoundPreviewIfNeeded()
        }
        .onChange(of: selectedSoundURL?.path) {
            prepareSelectedSoundPreviewIfNeeded()
        }
        .onChange(of: documentEditorText) {
            guard !isLoadingDocumentText else { return }
            saveCurrentDocumentText()
        }
        .onChange(of: isDocumentNameFieldFocused) {
            guard isEditingDocumentName, !isDocumentNameFieldFocused else { return }
            if isCancellingDocumentNameFromOutsideTap {
                cancelNameEditing()
            }
        }
        .onChange(of: settingsModeEditResetKey) {
            cancelNameEditing()
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
            documentNameDraft = currentTitleDisplayName
            loadSpeechVoicesIfNeeded(forceRefresh: true)
            prepareSelectedSoundPreviewIfNeeded()
        }
        .onChange(of: keepScreenAwake) {
            UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
        }
        .task(id: isEditingDocumentName) {
            guard isEditingDocumentName else { return }
            isDocumentNameFieldFocused = true
        }
        .modifier(SettingsRenameAlertModifier(
            message: $renameAlertMessage,
            isPresented: renameAlertIsPresented
        ))
        .alert(documentSaveAlertTitle, isPresented: $isDocumentSaveAlertPresented) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(documentSaveAlertMessage)
        }
        .modifier(TemplateGridExpansionAlertModifier(
            pendingExpansion: $pendingTemplateGridExpansion,
            saveExpansion: { expansion, direction in
                saveTemplateEditingSessionAfterGridExpansion(
                    expansion,
                    direction: direction
                )
            }
        ))
        .modifier(DeleteAllDataConfirmationModifier(
            isPresented: $isDeleteAllDataConfirmationPresented,
            deleteAllData: deleteAllData
        ))
        .overlay {
            repairDocumentAlertOverlay
        }
        .alert(
            "Existing Files",
            isPresented: ordinaryFileImportConflictDialogIsPresented
        ) {
            Button("Cancel", role: .cancel) {
                cancelPendingOrdinaryFileImport()
            }
            Button("Continue") {
                continuePendingOrdinaryFileImport()
            }
        } message: {
            Text("Some files already exist and will be overwritten. Do you want to continue?")
        }
        .alert(
            "Restore Conflicts Found",
            isPresented: restoreConflictDialogIsPresented
        ) {
            Button("Replace All") {
                resolvePendingFullRestore(.replaceAll)
            }
            Button("Skip All") {
                resolvePendingFullRestore(.skipAll)
            }
            Button("Cancel", role: .cancel) {
                cancelPendingFullRestore()
            }
        } message: {
            Text("Some filenames already exist. Choose how to handle them.")
        }
        .modifier(TSVImportDialogsModifier(
            isChoicePresented: $isTSVImportChoicePresented,
            isSplitPresetPresented: $isTSVSplitPresetPresented,
            pendingEntryCount: pendingTSVImport?.nonblankEntryCount,
            importAsOneScreen: importPendingTSVAsSingleScreen,
            importAsSplitScreens: { columns, rows in
                importPendingTSVAsSplitScreens(columns: columns, rows: rows)
            },
            cancel: cancelPendingTSVImport
        ))
        .fileImporter(
            isPresented: isImporting,
            allowedContentTypes: activeImportContentTypes,
            allowsMultipleSelection: allowsMultipleImportSelection
        ) { result in
            handleFileImporterResult(result)
        }
        .background {
            archiveExportPresenter
        }
        .onDisappear {
            settingsFeedbackTask?.cancel()
        }
    }

    private var archiveExportPresenter: some View {
        Color.clear
            .fileExporter(
                isPresented: $isExportingArchive,
                document: exportArchiveDocument,
                contentType: archiveExportType,
                defaultFilename: archiveExportDefaultFilename()
            ) { result in
                switch result {
                case .success:
                    showSettingsFeedback("Export Complete")
                case .failure(let error):
                    renameAlertMessage = error.localizedDescription
                }
                exportArchiveDocument = nil
            }
            .fileDialogBrowserOptions(.displayFileExtensions)
    }

    private var listMode: SettingsListMode {
        get {
            let storedListMode = SettingsListMode(rawValue: listModeRawValue) ?? .files
            if storedListMode == .all {
                return .files
            }

            return storedListMode
        }
        nonmutating set {
            if newValue == .all {
                listModeRawValue = SettingsListMode.files.rawValue
            } else {
                listModeRawValue = newValue.rawValue
            }
        }
    }

    // MARK: - BM:🅱️ IPHONE FILE CATEGORY FONT SIZE — Change 13 to adjust the Settings file-category selector label on iPhone; iPad appearance is unchanged.
    private var settingsTableSelectorFont: Font {
        isPad ? .body : .system(size: 13)
    }

    // MARK: - BM:🅱️ IPHONE SETTINGS MENU ITEM FONT SIZE
    // Change 13 to adjust the opened file-category
    // menu text on iPhone.
    // iPad continues using its native menu.
    private var iphoneSettingsMenuItemFont: Font {
        .system(size: 13)
    }

    // MARK: - BM:🅱️ IPHONE SETTINGS MENU ROW HEIGHT
    // Change 36 to adjust the minimum height of
    // the opened iPhone category-menu rows.
    private var iphoneSettingsMenuRowMinimumHeight: CGFloat {
        36
    }

    private var settingsTableSelector: some View {
        Group {
            if isPad {
                settingsTableSelectorNativeMenu
            } else {
                Button {
                    isIPhoneSettingsCategoryPopoverPresented = true
                } label: {
                    settingsTableSelectorLabel
                }
                .buttonStyle(.plain)
                .accessibilityLabel("File category: \(listMode.selectedButtonTitle)")
                .popover(isPresented: $isIPhoneSettingsCategoryPopoverPresented) {
                    iphoneSettingsCategoryPopover
                        .presentationCompactAdaptation(.popover)
                }
            }
        }
    }

    private var settingsTableSelectorNativeMenu: some View {
        Menu {
            ForEach(SettingsListMode.visibleMenuModes, id: \.rawValue) { mode in
                Button {
                    selectSettingsListMode(mode)
                } label: {
                    if listMode == mode {
                        Label(mode.menuItemTitle, systemImage: "checkmark")
                    } else {
                        Text(mode.menuItemTitle)
                    }
                }
            }
        } label: {
            settingsTableSelectorLabel
        }
    }

    private var settingsTableSelectorLabel: some View {
        HStack(spacing: 3) {
            Text(listMode.selectedButtonTitle)
                .lineLimit(1)

            Image(systemName: "chevron.down")
                .font(.caption2)
        }
        .font(settingsTableSelectorFont)
        .foregroundStyle(.white)
        .padding(.horizontal, isPad ? 6 : 4)
        .frame(width: isPad ? 110 : 74)
        .frame(minHeight: 36)
        .background(Color.gray.opacity(0.45))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.gray.opacity(0.5), lineWidth: 1.5)
        }
        .clipShape(.rect(cornerRadius: 12))
        .contentShape(.rect)
    }

    private var iphoneSettingsCategoryPopover: some View {
        VStack(spacing: 0) {
            ForEach(SettingsListMode.visibleMenuModes, id: \.rawValue) { mode in
                Button {
                    isIPhoneSettingsCategoryPopoverPresented = false
                    selectSettingsListMode(mode)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark")
                            .opacity(listMode == mode ? 1 : 0)
                            .frame(width: 14, alignment: .leading)

                        Text(mode.menuItemTitle)
                            .lineLimit(1)

                        Spacer(minLength: 0)
                    }
                    .font(iphoneSettingsMenuItemFont)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: iphoneSettingsMenuRowMinimumHeight, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.menuItemTitle)
                .accessibilityValue(listMode == mode ? "Selected" : "")
            }
        }
        .frame(minWidth: 150)
        .padding(.vertical, 4)
        .background(.regularMaterial)
    }

    private var settingsImportNativeMenu: some View {
        Menu {
            Button("Import Screen(s)") {
                beginScreenImport()
            }
            Button("Import TSV as New Screen") {
                beginTSVNewScreenImport()
            }
            Button("Import File(s)") {
                beginOrdinaryFileImport()
            }
            Button("Restore Full Backup") {
                beginFullBackupRestore()
            }
        } label: {
            settingsImportTriggerLabel
        }
        .contentShape(.rect)
        .accessibilityLabel("Import from iCloud")
    }

    private var settingsIPhoneImportButton: some View {
        Button {
            isIPhoneSettingsImportPopoverPresented = true
        } label: {
            settingsImportTriggerLabel
        }
        .buttonStyle(.plain)
        .contentShape(.rect)
        .accessibilityLabel("Import from iCloud")
        .popover(isPresented: $isIPhoneSettingsImportPopoverPresented) {
            iphoneSettingsImportPopover
                .presentationCompactAdaptation(.popover)
        }
    }

    private var settingsImportTriggerLabel: some View {
        Image(systemName: "square.and.arrow.down")
            .font(.title)
            .foregroundStyle(.white)
    }

    private var iphoneSettingsImportPopover: some View {
        VStack(spacing: 0) {
            iphoneSettingsMenuActionRow(title: "Import Screen(s)") {
                isIPhoneSettingsImportPopoverPresented = false
                beginScreenImport()
            }
            iphoneSettingsMenuActionRow(title: "Import TSV as New Screen") {
                isIPhoneSettingsImportPopoverPresented = false
                beginTSVNewScreenImport()
            }
            iphoneSettingsMenuActionRow(title: "Import File(s)") {
                isIPhoneSettingsImportPopoverPresented = false
                beginOrdinaryFileImport()
            }
            iphoneSettingsMenuActionRow(title: "Restore Full Backup") {
                isIPhoneSettingsImportPopoverPresented = false
                beginFullBackupRestore()
            }
        }
        .frame(minWidth: 180)
        .padding(.vertical, 4)
        .background(.regularMaterial)
    }

    private func iphoneSettingsMenuActionRow(
        title: String,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .font(iphoneSettingsMenuItemFont)
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: iphoneSettingsMenuRowMinimumHeight, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(title)
    }

    private var settingsExportControl: some View {
        Group {
            if isPad {
                settingsExportNativeMenu
            } else {
                settingsIPhoneExportButton
            }
        }
        .alert("Save as Template", isPresented: $isSaveAsTemplateAlertPresented) {
            TextField("Template name", text: $templateNameDraft)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
            TextField("Description (optional)", text: $templateDescriptionDraft)
            Button("Cancel", role: .cancel) {
                cancelSaveAsTemplate()
            }
            Button("Save") {
                saveAsTemplate()
            }
        } message: {
            Text("Save the current screen's contents and settings as a reusable template.")
        }
    }

    private var settingsExportNativeMenu: some View {
        Menu {
            Button("Export 1 Screen") {
                beginSingleScreenExport()
            }
            .disabled(!canExportActiveScreen)
            Button("Save Current Screen as Template") {
                beginTemplateSave()
            }
            .disabled(!canSaveCurrentScreenAsTemplate)
            Button("Create Full Backup") {
                beginFullArchiveExport()
            }
            .disabled(!hasArchiveExportContent)
        } label: {
            settingsExportTriggerLabel
        }
        .contentShape(.rect)
        .accessibilityLabel("Export to iCloud")
        .disabled(!canUseExportMenu)
        .opacity(canUseExportMenu ? 1 : 0.45)
    }

    private var settingsIPhoneExportButton: some View {
        Button {
            isIPhoneSettingsExportPopoverPresented = true
        } label: {
            settingsExportTriggerLabel
        }
        .buttonStyle(.plain)
        .contentShape(.rect)
        .accessibilityLabel("Export to iCloud")
        .disabled(!canUseExportMenu)
        .opacity(canUseExportMenu ? 1 : 0.45)
        .popover(isPresented: $isIPhoneSettingsExportPopoverPresented) {
            iphoneSettingsExportPopover
                .presentationCompactAdaptation(.popover)
        }
    }

    private var settingsExportTriggerLabel: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.title)
            .foregroundStyle(.white)
    }

    private var iphoneSettingsExportPopover: some View {
        VStack(spacing: 0) {
            iphoneSettingsMenuActionRow(
                title: "Export 1 Screen",
                isEnabled: canExportActiveScreen
            ) {
                isIPhoneSettingsExportPopoverPresented = false
                beginSingleScreenExport()
            }
            iphoneSettingsMenuActionRow(
                title: "Save Current Screen as Template",
                isEnabled: canSaveCurrentScreenAsTemplate
            ) {
                isIPhoneSettingsExportPopoverPresented = false
                beginTemplateSave()
            }
            iphoneSettingsMenuActionRow(
                title: "Create Full Backup",
                isEnabled: hasArchiveExportContent
            ) {
                isIPhoneSettingsExportPopoverPresented = false
                beginFullArchiveExport()
            }
        }
        .frame(minWidth: 180)
        .padding(.vertical, 4)
        .background(.regularMaterial)
    }

    private func selectSettingsListMode(_ mode: SettingsListMode) {
        print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS TOOLBAR CATEGORY TAP current=\(listMode.rawValue) requested=\(mode.rawValue)")
        
        if isSoundsListActive, mode != .sounds {
            stopSoundPreviewPlayback()
        }
        listMode = mode
        print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS TOOLBAR CATEGORY APPLIED mode=\(listMode.rawValue)")
    }

    private func beginScreenImport() {
        
        importConflictApplyToAll = false
        activeImportMode = .screen
        pendingImportMode = .screen
    }

    private func beginTSVNewScreenImport() {
        activeImportMode = .tsvNewScreen
        pendingImportMode = .tsvNewScreen
    }

    private func handleFileImporterResult(_ result: Result<[URL], Error>) {
        let importMode = activeImportMode
        let shouldDeferScreenImport = isScreenImportMode(
            importMode,
            pendingMode: pendingImportMode
        )
        pendingImportListMode = nil
        pendingImportMode = nil
        activeImportMode = nil

        if importMode == .tsvNewScreen {
            handleTSVNewScreenImport(result)
            return
        }

        if shouldDeferScreenImport {
            pendingImportedSelection = PendingImportedSelection(
                result: result,
                importMode: importMode
            )
            schedulePendingImportedSelectionProcessing()
        } else {
            handleImportedSelection(result, importMode: importMode)
        }
    }

    private func isScreenImportMode(
        _ importMode: SettingsImportMode?,
        pendingMode: SettingsImportMode?
    ) -> Bool {
        importMode == .screen || pendingMode == .screen
    }

    private func schedulePendingImportedSelectionProcessing() {
        guard let pendingImportedSelection else { return }

        Task { @MainActor in
            await Task.yield()

            guard !Task.isCancelled,
                  self.pendingImportedSelection?.id == pendingImportedSelection.id else {
                return
            }

            self.pendingImportedSelection = nil
            self.handleImportedSelection(
                pendingImportedSelection.result,
                importMode: pendingImportedSelection.importMode
            )
        }
    }

    private func beginOrdinaryFileImport() {
        
        activeImportMode = .files
        pendingImportMode = .files
    }

    private func handleTSVNewScreenImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else {
            if case let .failure(error) = result,
               (error as NSError).code != CocoaError.Code.userCancelled.rawValue {
                renameAlertMessage = "Couldn't import the TSV file: \(error.localizedDescription)"
            }
            return
        }

        guard urls.count == 1, let sourceURL = urls.first else {
            renameAlertMessage = "Select exactly one TSV or text file."
            return
        }

        do {
            let data = try readImportedFileData(from: sourceURL)
            let sourceBaseName = sourceURL.deletingPathExtension().lastPathComponent
            let nonblankEntryCount = try nonblankTSVEntryCount(from: data)
            guard nonblankEntryCount > 0 else {
                throw TSVImportError.emptyFile
            }

            if nonblankEntryCount > 32 {
                pendingTSVImport = PendingTSVImport(
                    data: data,
                    sourceBaseName: sourceBaseName,
                    nonblankEntryCount: nonblankEntryCount
                )
                isTSVImportChoicePresented = true
            } else {
                importTSVAsSingleScreen(data: data, sourceBaseName: sourceBaseName)
            }
        } catch {
            renameAlertMessage = error.localizedDescription
        }
    }

    private func importTSVAsSingleScreen(data: Data, sourceBaseName: String) {
        do {
            let parsedImport = try importedSlotLinesFromTSV(data, maximumEntries: maxFunctionKeyCount)
            let creationResult = createScreensFromImportedTSV(
                parsedImport.slotLines,
                sourceBaseName,
                nil
            )
            if let errorMessage = creationResult.errorMessage {
                renameAlertMessage = errorMessage
            } else if parsedImport.omittedEntryCount > 0 {
                renameAlertMessage = "Imported \(parsedImport.slotLines.count) entries into \(creationResult.createdFileNames.first ?? "the new screen"). Omitted \(parsedImport.omittedEntryCount) additional nonblank entries."
            } else {
                showSettingsFeedback("Imported \(creationResult.createdFileNames.first ?? "new screen")")
            }
        } catch {
            renameAlertMessage = error.localizedDescription
        }
    }

    private func importPendingTSVAsSingleScreen() {
        guard let pendingTSVImport else { return }
        self.pendingTSVImport = nil
        isTSVImportChoicePresented = false
        importTSVAsSingleScreen(
            data: pendingTSVImport.data,
            sourceBaseName: pendingTSVImport.sourceBaseName
        )
    }

    private func importPendingTSVAsSplitScreens(columns: Int, rows: Int) {
        guard let pendingTSVImport else { return }
        self.pendingTSVImport = nil
        isTSVSplitPresetPresented = false

        do {
            let parsedImport = try importedSlotLinesFromTSV(pendingTSVImport.data, maximumEntries: nil)
            let creationResult = createScreensFromImportedTSV(
                parsedImport.slotLines,
                pendingTSVImport.sourceBaseName,
                (columns: columns, rows: rows)
            )
            if let errorMessage = creationResult.errorMessage {
                renameAlertMessage = errorMessage
            } else {
                renameAlertMessage = "Created screens: \(creationResult.createdFileNames.joined(separator: ", "))."
            }
        } catch {
            renameAlertMessage = error.localizedDescription
        }
    }

    private func cancelPendingTSVImport() {
        pendingTSVImport = nil
        isTSVImportChoicePresented = false
        isTSVSplitPresetPresented = false
    }

    private func normalizedTSVText(from data: Data) throws -> String {
        guard !data.isEmpty else {
            throw TSVImportError.emptyFile
        }

        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            throw TSVImportError.unsupportedEncoding
        }

        guard var text = String(data: data, encoding: .utf8) else {
            throw TSVImportError.unsupportedEncoding
        }

        if text.first == "\u{FEFF}" {
            text.removeFirst()
        }

        return text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private func nonblankTSVEntryCount(from data: Data) throws -> Int {
        let normalizedText = try normalizedTSVText(from: data)
        return normalizedText
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .count
    }

    private func importedSlotLinesFromTSV(
        _ data: Data,
        maximumEntries: Int?
    ) throws -> ParsedTSVImport {
        let normalizedText = try normalizedTSVText(from: data)
        let physicalLines = normalizedText.components(separatedBy: "\n")
        var importedLines: [String] = []
        var omittedEntryCount = 0

        for (lineOffset, line) in physicalLines.enumerated() {
            let rowNumber = lineOffset + 1
            guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }

            if let maximumEntries, importedLines.count >= maximumEntries {
                omittedEntryCount += 1
                continue
            }

            let cells = try parseTSVRow(line, rowNumber: rowNumber)
            guard !cells.isEmpty else {
                throw TSVImportError.tooFewColumns(row: rowNumber)
            }

            let importedCells = Array(cells.prefix(3))

            for (columnOffset, cell) in importedCells.enumerated() {
                let columnNumber = columnOffset + 1
                guard !cell.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw TSVImportError.emptyCell(row: rowNumber, column: columnNumber)
                }
                guard !cell.contains(":") else {
                    throw TSVImportError.colonInCell(row: rowNumber, column: columnNumber)
                }
            }

            if importedCells.count == 1 {
                importedLines.append("::\(importedCells[0])")
            } else if importedCells.count == 2 {
                importedLines.append("\(importedCells[0])::\(importedCells[1])")
            } else {
                importedLines.append("\(importedCells[0])::\(importedCells[1]):\(importedCells[2])")
            }

        }

        guard !importedLines.isEmpty else {
            throw TSVImportError.emptyFile
        }

        return ParsedTSVImport(
            slotLines: importedLines,
            omittedEntryCount: omittedEntryCount
        )
    }

    private func parseTSVRow(_ line: String, rowNumber: Int) throws -> [String] {
        let characters = Array(line)
        var cells: [String] = []
        var currentCell = ""
        var isQuoted = false
        var closedQuote = false
        var fieldWasQuoted = false
        var index = 0

        while index < characters.count {
            let character = characters[index]

            if isQuoted {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        currentCell.append("\"")
                        index += 2
                        continue
                    }
                    isQuoted = false
                    closedQuote = true
                } else if character == "\t" {
                    throw TSVImportError.quotedTab(row: rowNumber)
                } else {
                    currentCell.append(character)
                }
            } else if character == "\"" {
                guard currentCell.trimmingCharacters(in: .whitespaces).isEmpty, !closedQuote else {
                    throw TSVImportError.malformedQuotes(row: rowNumber)
                }
                currentCell = ""
                isQuoted = true
                fieldWasQuoted = true
            } else if character == "\t" {
                let normalizedCell = currentCell.trimmingCharacters(in: .whitespaces)
                if fieldWasQuoted || !normalizedCell.isEmpty {
                    cells.append(normalizedCell)
                }
                currentCell = ""
                closedQuote = false
                fieldWasQuoted = false
            } else {
                if closedQuote {
                    guard character.isWhitespace else {
                        throw TSVImportError.malformedQuotes(row: rowNumber)
                    }
                } else {
                    currentCell.append(character)
                }
            }

            index += 1
        }

        guard !isQuoted else {
            throw TSVImportError.multilineQuotedField(row: rowNumber)
        }

        let normalizedCell = currentCell.trimmingCharacters(in: .whitespaces)
        if fieldWasQuoted || !normalizedCell.isEmpty {
            cells.append(normalizedCell)
        }
        return cells
    }

    private func beginFullBackupRestore() {
        
        beginRestoreAllFiles()
    }

    private func beginSingleScreenExport() {
        
        prepareSingleFileExport()
    }

    private func beginTemplateSave() {
        
        beginSaveAsTemplate()
    }

    private func beginFullArchiveExport() {
        
        prepareArchiveExport()
    }

    private func normalizeVisibleListMode() {
        guard SettingsListMode(rawValue: listModeRawValue) == .all else { return }
        listModeRawValue = SettingsListMode.files.rawValue
    }

    private func nextListMode(from mode: SettingsListMode) -> SettingsListMode {
        var nextMode = mode
        nextMode.toggle(developerMode: developerMode)
        return nextMode
    }

    private var screenSelectionPathForTable: Binding<String?> {
        Binding(
            get: { selectedScreenSelectionPath },
            set: { newSelectionPath in
                selectedScreenSelectionPath = newSelectionPath
                screenTitleSelectionPath = newSelectionPath
            }
        )
    }

    private var fileScrollPositionID: Binding<String?> {
        Binding(
            get: { fileScrollPositionIDStorage.isEmpty ? nil : fileScrollPositionIDStorage },
            set: { newScrollPositionID in
                fileScrollPositionIDStorage = newScrollPositionID ?? ""
            }
        )
    }

    private var textScrollPositionID: Binding<String?> {
        Binding(
            get: { textScrollPositionIDStorage.isEmpty ? nil : textScrollPositionIDStorage },
            set: { newScrollPositionID in
                textScrollPositionIDStorage = newScrollPositionID ?? ""
            }
        )
    }

    private var markdownScrollPositionID: Binding<String?> {
        Binding(
            get: { markdownScrollPositionIDStorage.isEmpty ? nil : markdownScrollPositionIDStorage },
            set: { newScrollPositionID in
                markdownScrollPositionIDStorage = newScrollPositionID ?? ""
            }
        )
    }

    private var imageScrollPositionID: Binding<String?> {
        Binding(
            get: { imageScrollPositionIDStorage.isEmpty ? nil : imageScrollPositionIDStorage },
            set: { newScrollPositionID in
                imageScrollPositionIDStorage = newScrollPositionID ?? ""
            }
        )
    }

    private var soundScrollPositionID: Binding<String?> {
        Binding(
            get: { soundScrollPositionIDStorage.isEmpty ? nil : soundScrollPositionIDStorage },
            set: { newScrollPositionID in
                soundScrollPositionIDStorage = newScrollPositionID ?? ""
            }
        )
    }

    private var pdfScrollPositionID: Binding<String?> {
        Binding(
            get: { pdfScrollPositionIDStorage.isEmpty ? nil : pdfScrollPositionIDStorage },
            set: { newScrollPositionID in
                pdfScrollPositionIDStorage = newScrollPositionID ?? ""
            }
        )
    }

    private var allScrollPositionID: Binding<String?> {
        Binding(
            get: { allScrollPositionIDStorage.isEmpty ? nil : allScrollPositionIDStorage },
            set: { newScrollPositionID in
                allScrollPositionIDStorage = newScrollPositionID ?? ""
            }
        )
    }

    private var templateScrollPositionID: Binding<String?> {
        Binding(
            get: { templateScrollPositionIDStorage.isEmpty ? nil : templateScrollPositionIDStorage },
            set: { newScrollPositionID in
                templateScrollPositionIDStorage = newScrollPositionID ?? ""
            }
        )
    }

    private var settingsModeEditResetKey: String {
        let screenPath = selectedScreenSelectionPath ?? ""
        let textPath = selectedTextSelectionPath ?? ""
        let markdownPath = selectedMarkdownSelectionPath ?? ""
        let previewPath = previewImageURL?.path ?? ""
        return "\(listModeRawValue)|\(screenPath)|\(textPath)|\(markdownPath)|\(selectedImagePath)|\(previewPath)|\(selectedSoundPath)|\(selectedPDFPath)"
    }

    private var canExportActiveScreen: Bool {
        canSaveCurrentScreenAsTemplate
    }

    private var canSaveCurrentScreenAsTemplate: Bool {
        guard let selectedDocumentFileURL else { return false }
        return selectedDocumentFileURL.lastPathComponent == selectedDocumentName &&
            isScreenDocumentURL(selectedDocumentFileURL)
    }

    private var canUseExportMenu: Bool {
        canExportActiveScreen || canSaveCurrentScreenAsTemplate || hasArchiveExportContent
    }

    private var isImporting: Binding<Bool> {
        Binding(
            get: { pendingImportMode != nil },
            set: { isPresented in
                if !isPresented {
                    pendingImportListMode = nil
                    pendingImportMode = nil
                }
            }
        )
    }

    private var allowsMultipleImportSelection: Bool {
        pendingImportMode != .allFiles
    }

    private var restoreConflictDialogIsPresented: Binding<Bool> {
        Binding(
            get: { pendingFullRestore != nil },
            set: { isPresented in
                if !isPresented {
                    cancelPendingFullRestore()
                }
            }
        )
    }

    private var ordinaryFileImportConflictDialogIsPresented: Binding<Bool> {
        Binding(
            get: { pendingOrdinaryFileImportSession != nil },
            set: { isPresented in
                if !isPresented {
                    cancelPendingOrdinaryFileImport()
                }
            }
        )
    }

    private func beginRestoreAllFiles() {
        importConflictApplyToAll = false
        activeImportMode = .allFiles
        pendingImportMode = .allFiles
    }

    private var importConflictIsPresented: Binding<Bool> {
        Binding(
            get: { isImportConflictDialogPresented },
            set: { isPresented in
                isImportConflictDialogPresented = isPresented
                guard !isPresented else { return }

                Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled,
                          !isImportConflictDialogPresented,
                          pendingImportConflict != nil || pendingImportSession != nil else {
                        return
                    }

                    cancelPendingImportSession()
                }
            }
        )
    }

    private var activeImportContentTypes: [UTType] {
        switch pendingImportMode {
        case .screen:
            return [screenDocumentImportType, zipImportType]
        case .files:
            return ordinaryFileImportContentTypes
        case .allFiles:
            return [zipImportType]
        case .tsvNewScreen:
            return [tsvImportType, plainTextImportType]
        case nil:
            return [.data]
        }
    }

    private var importConflictDialogTitle: String {
        guard pendingImportSession?.importMode == .allFiles,
              let fileName = pendingImportConflict?.fileName else {
            return "a file with that name already exists."
        }

        return "An item named \(fileName) already exists."
    }

    private func documentTableWidth(for availableWidth: CGFloat) -> CGFloat {
        let safeWidth = availableWidth.isFinite ? max(0, availableWidth) : 0
        let widthRatio = safeWidth > 900 ? 0.184 : 0.16
        let maximumWidth: CGFloat = safeWidth > 900 ? 260 : 220
        return min(max(safeWidth * widthRatio, 140), maximumWidth)
    }

    private func iPhoneDocumentTableWidth(for availableWidth: CGFloat) -> CGFloat {
        let safeWidth = availableWidth.isFinite ? max(0, availableWidth) : 0
        return min(max(safeWidth * 0.2, 170), 190)
    }

    @ViewBuilder
    private var editableDocumentSection: some View {
        if isBluetoothMonitorMode {
            SettingsBluetoothMonitorView(monitorText: ble.bluetoothMonitorText)
        } else {
            SettingsEditorSectionView(
                text: $documentEditorText,
                fontSize: $documentEditorFontSize,
                isFocused: $isDocumentEditorFocused,
                isReadOnly: isDocumentEditorListActive,
                onReadOnlyTap: documentViewerTapAction,
                savedText: savedDocumentEditorText,
                onUndo: { documentEditorText = savedDocumentEditorText }
            )
        }
    }

    // MARK: - BM:🅱️ IPAD TEMPLATE VIEWER

    private var iPadTemplateViewerSection: some View {
        GeometryReader { proxy in
            let contentsWidth = max(0, proxy.size.width * 0.64)
            let descriptionWidth = max(0, proxy.size.width * 0.36)

            HStack(spacing: 0) {
                templateViewerPanel(
                    title: "Template",
                    text: $templateViewerContents,
                    isFocused: $isTemplateViewerContentsFocused,
                    initialScrollResetID: templateViewerContentsScrollResetID,
                    wrapsText: false,
                    textInsets: UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8),
                    onTap: {
                        presentDedicatedTemplateEditor(focusing: .templateContents)
                    }
                )
                .frame(width: contentsWidth)

                templateViewerPanel(
                    title: "Description",
                    text: $templateViewerDescription,
                    isFocused: $isTemplateViewerDescriptionFocused,
                    initialScrollResetID: templateViewerDescriptionScrollResetID,
                    wrapsText: true,
                    textInsets: UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10),
                    showsEmptyPlaceholder: showsTemplateDescriptionPlaceholder,
                    onTap: {
                        presentDedicatedTemplateEditor(focusing: .description)
                    }
                )
                .frame(width: descriptionWidth)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .background(Color.black)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.white)
                    .frame(height: 1)
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 1)
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 1)
                    .padding(.leading, contentsWidth)
            }
            .background {
                GeometryReader { viewerProxy in
                    Color.clear.preference(
                        key: SettingsEditorPreviewFramePreferenceKey.self,
                        value: viewerProxy.frame(
                            in: .named(
                                SettingsDocumentEditorAnimationGeometry.coordinateSpaceName
                            )
                        )
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var iPhoneTemplateViewerSection: some View {
        GeometryReader { proxy in
            let templateHeight = max(0, proxy.size.height * 0.5)
            let descriptionHeight = max(0, proxy.size.height - templateHeight)

            VStack(spacing: 0) {
                templateViewerPanel(
                    title: "Template",
                    text: $templateViewerContents,
                    isFocused: $isTemplateViewerContentsFocused,
                    initialScrollResetID: templateViewerContentsScrollResetID,
                    wrapsText: false,
                    textInsets: UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8),
                    allowsReadOnlySelection: true,
                    showsTitle: false,
                    onTap: {
                        presentDedicatedTemplateEditor(focusing: .templateContents)
                    }
                )
                .frame(height: templateHeight)

                templateViewerPanel(
                    title: "Description",
                    text: $templateViewerDescription,
                    isFocused: $isTemplateViewerDescriptionFocused,
                    initialScrollResetID: templateViewerDescriptionScrollResetID,
                    wrapsText: true,
                    textInsets: UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10),
                    allowsReadOnlySelection: true,
                    showsTitle: false,
                    showsEmptyPlaceholder: showsTemplateDescriptionPlaceholder,
                    onTap: {
                        presentDedicatedTemplateEditor(focusing: .description)
                    }
                )
                .frame(height: descriptionHeight)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .background(Color.black)
            .overlay {
                Rectangle()
                    .stroke(Color.white, lineWidth: 1)
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.white)
                    .frame(height: 1)
                    .padding(.top, templateHeight)
            }
            .background {
                GeometryReader { viewerProxy in
                    Color.clear.preference(
                        key: SettingsEditorPreviewFramePreferenceKey.self,
                        value: viewerProxy.frame(
                            in: .named(
                                SettingsDocumentEditorAnimationGeometry.coordinateSpaceName
                            )
                        )
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func templateViewerPanel(
        title: String,
        text: Binding<String>,
        isFocused: Binding<Bool>,
        initialScrollResetID: UUID,
        wrapsText: Bool,
        textInsets: UIEdgeInsets,
        allowsReadOnlySelection: Bool = false,
        showsTitle: Bool = true,
        showsEmptyPlaceholder: Bool = false,
        onTap: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsTitle {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }

            PlainDocumentEditor(
                text: text,
                fontSize: templateViewerFontSizeBinding,
                isFocused: isFocused,
                isReadOnly: true,
                onReadOnlyTap: onTap,
                focusRequestID: nil,
                initialScrollResetID: initialScrollResetID,
                onEditingBegan: nil,
                wrapsText: wrapsText,
                textInsets: textInsets,
                allowsReadOnlySelection: allowsReadOnlySelection
            )
            .overlay {
                if showsEmptyPlaceholder {
                    Text("No description")
                        .font(.system(size: templateViewerFontSizeBinding.wrappedValue))
                        .foregroundStyle(.gray)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .multilineTextAlignment(.center)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    // MARK: - BM:🅱️ TEMPLATE VIEWER ZOOM

    private var templateViewerFontSizeBinding: Binding<CGFloat> {
        Binding(
            get: {
                min(max(CGFloat(templateViewerFontSizeStorage), 10), 72)
            },
            set: { newValue in
                templateViewerFontSizeStorage = Double(min(max(newValue, 10), 72))
            }
        )
    }

    private var showsTemplateDescriptionPlaceholder: Bool {
        templateViewerDescription
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
    }

    private var templateEditingTemplateContentsBinding: Binding<String> {
        Binding(
            get: { templateEditingSession?.templateContentsDraft ?? "" },
            set: { newValue in
                templateEditingSession?.templateContentsDraft = newValue
            }
        )
    }

    private var templateEditingDescriptionBinding: Binding<String> {
        Binding(
            get: { templateEditingSession?.descriptionDraft ?? "" },
            set: { newValue in
                templateEditingSession?.descriptionDraft = newValue
            }
        )
    }

    private var largeSoundPlayerSection: some View {
        SettingsSoundPlayerView(
            title: selectedSoundFileName,
            playbackPresentation: soundPlaybackPresentation,
            canGoPrevious: canSelectPreviousSound,
            canGoNext: canSelectNextSound,
            backgroundImageURL: selectedSoundBackgroundImageURL,
            backgroundImageOpacity: soundBackgroundOpacity,
            usesCompactLayout: false,
            isPlaybackPrepared: isSoundPreviewPrepared,
            isAutoStartEnabled: isSoundAutoStartEnabled,
            isRepeatEnabled: isSoundRepeatEnabled,
            isRandomEnabled: isSoundRandomEnabled,
            isAutoRandomBackgroundEnabled: isSoundAutoRandomBackgroundEnabled,
            onSeek: seekSoundPreview,
            onPrevious: selectPreviousSound,
            onTogglePlayback: toggleSoundPreviewPlayback,
            onNext: selectNextSound,
            onSetAutoStart: { isSoundAutoStartEnabled = $0 },
            onToggleRepeat: { isSoundRepeatEnabled.toggle() },
            onToggleRandom: { isSoundRandomEnabled.toggle() },
            onToggleAutoRandomBackground: { isSoundAutoRandomBackgroundEnabled.toggle() }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var iPhoneSoundPlayerSection: some View {
        SettingsSoundPlayerView(
            title: selectedSoundDisplayName,
            playbackPresentation: soundPlaybackPresentation,
            canGoPrevious: canSelectPreviousSound,
            canGoNext: canSelectNextSound,
            backgroundImageURL: selectedSoundBackgroundImageURL,
            backgroundImageOpacity: soundBackgroundOpacity,
            usesCompactLayout: true,
            isPlaybackPrepared: isSoundPreviewPrepared,
            isAutoStartEnabled: isSoundAutoStartEnabled,
            isRepeatEnabled: isSoundRepeatEnabled,
            isRandomEnabled: isSoundRandomEnabled,
            isAutoRandomBackgroundEnabled: isSoundAutoRandomBackgroundEnabled,
            onSeek: seekSoundPreview,
            onPrevious: selectPreviousSound,
            onTogglePlayback: toggleSoundPreviewPlayback,
            onNext: selectNextSound,
            onSetAutoStart: { isSoundAutoStartEnabled = $0 },
            onToggleRepeat: { isSoundRepeatEnabled.toggle() },
            onToggleRandom: { isSoundRandomEnabled.toggle() },
            onToggleAutoRandomBackground: { isSoundAutoRandomBackgroundEnabled.toggle() }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var selectedSoundBackgroundImageURL: URL? {
        let imageURLs = availableImageURLs
        guard let imageIndex = resolvedSoundBackgroundImageIndex(in: imageURLs) else {
            return nil
        }

        return imageURLs[imageIndex]
    }

    private func resolvedSoundBackgroundImageIndex(in imageURLs: [URL]) -> Int? {
        guard !imageURLs.isEmpty else { return nil }
        return min(max(settingsSoundBackgroundImageIndex, 0), imageURLs.count - 1)
    }

    private var soundBackgroundOpacity: Double {
        min(max(settingsSoundBackgroundOpacity, 0), 1)
    }

    private func selectSoundBackgroundImage(at imageIndex: Int, from imageURLs: [URL]? = nil) {
        let availableURLs = imageURLs ?? availableImageURLs
        guard !availableURLs.isEmpty else { return }

        settingsSoundBackgroundImageIndex = min(max(imageIndex, 0), availableURLs.count - 1)
    }

    private func normalizeSoundBackgroundImageIndex() {
        let imageURLs = availableImageURLs
        migrateSoundBackgroundImageIndexForPrefixSortIfNeeded(
            currentImageURLs: imageURLs
        )

        guard let imageIndex = resolvedSoundBackgroundImageIndex(in: imageURLs) else {
            settingsSoundBackgroundImageIndex = 0
            return
        }

        if settingsSoundBackgroundImageIndex != imageIndex {
            settingsSoundBackgroundImageIndex = imageIndex
        }
    }

    private func migrateSoundBackgroundImageIndexForPrefixSortIfNeeded(
        currentImageURLs: [URL]
    ) {
        guard !hasMigratedSoundBackgroundImagePrefixSort else { return }
        defer { hasMigratedSoundBackgroundImagePrefixSort = true }

        let legacyImageURLs = documentDirectorySnapshot
            .filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile == true && supportedImportedImageExtensions.contains(url.pathExtension.lowercased())
            }
            .sorted(by: legacyNaturalFileURLAscending)

        guard legacyImageURLs.indices.contains(settingsSoundBackgroundImageIndex) else {
            return
        }

        let legacySelectedURL = legacyImageURLs[settingsSoundBackgroundImageIndex]
        guard let currentImageIndex = currentImageURLs.firstIndex(where: {
                  $0.standardizedFileURL == legacySelectedURL.standardizedFileURL
              }) else {
            return
        }

        guard settingsSoundBackgroundImageIndex != currentImageIndex else { return }

        let legacyImageIndex = settingsSoundBackgroundImageIndex
        settingsSoundBackgroundImageIndex = currentImageIndex
        print("🐞 \(ISO8601DateFormatter().string(from: Date())) SOUND BACKGROUND IMAGE PREFIX SORT MIGRATED oldIndex=\(legacyImageIndex) newIndex=\(currentImageIndex)")
    }

    private func randomSoundBackgroundImageIndex(in imageURLs: [URL]) -> Int? {
        guard !imageURLs.isEmpty else { return nil }
        guard imageURLs.count > 1 else { return 0 }

        guard let currentIndex = resolvedSoundBackgroundImageIndex(in: imageURLs) else {
            return Int.random(in: 0..<imageURLs.count)
        }

        let randomIndex = Int.random(in: 0..<(imageURLs.count - 1))
        return randomIndex >= currentIndex ? randomIndex + 1 : randomIndex
    }

    private var documentViewerTapAction: (() -> Void)? {
        guard isDocumentEditorListActive else { return nil }
        return {
            presentDedicatedDocumentEditor()
        }
    }

    private func presentDedicatedDocumentEditor() {
        guard dedicatedDocumentEditorPresentationState == .viewing,
              isDocumentEditorListActive,
              loadedDocumentURL != nil,
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorPreviewFrame),
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorPresentationFrame) else {
            return
        }

        let sourceFrame = dedicatedDocumentEditorPreviewFrame
        let destinationFrame = openingAnimationDestinationFrame(
            in: dedicatedDocumentEditorPresentationFrame
        )
        guard isValidDedicatedDocumentEditorAnimationFrame(destinationFrame) else {
            return
        }

        dedicatedDocumentEditorKeyboardFocusTask?.cancel()
        let openingID = UUID()

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isDocumentEditorFocused = false
            dedicatedDocumentEditorFocusRequestID = nil
            dedicatedDocumentEditorOpeningID = openingID
            dedicatedDocumentEditorTransitionFrame = sourceFrame
            dedicatedDocumentEditorDestinationFrame = destinationFrame
            dedicatedDocumentEditorRectangleOpacity = 0
            dedicatedDocumentEditorOpacity = 0
            hidesDedicatedDocumentEditorText = true
            dedicatedDocumentEditorInitialScrollResetID = nil
            isDedicatedDocumentEditorOpeningAnimationComplete = false
            isDedicatedDocumentEditorKeyboardLayoutReady = false
            hasDedicatedDocumentEditorKeyboardFrame = false
            hasDedicatedDocumentEditorTextInputFocus = false
            isDedicatedDocumentEditorPresented = true
            dedicatedDocumentEditorPresentationState = .opening
        }
        logEditorOpeningAnimation("Preview tapped")
        logEditorOpeningAnimation("Source rectangle captured source=\(sourceFrame)")
        logEditorOpeningAnimation("Destination calculated destination=\(destinationFrame)")
        beginDedicatedDocumentEditorOpeningFadeIn(openingID)
    }

    private func presentDedicatedTemplateEditor(focusing target: TemplateEditorFocusTarget) {
        guard isTemplatesListActive,
              dedicatedDocumentEditorPresentationState == .viewing,
              let selectedTemplateURL,
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorPreviewFrame),
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorPresentationFrame),
              prepareTemplateEditingSession(for: selectedTemplateURL) else {
            return
        }

        let sourceFrame = dedicatedDocumentEditorPreviewFrame
        let destinationFrame = openingAnimationDestinationFrame(
            in: dedicatedDocumentEditorPresentationFrame
        )
        guard isValidDedicatedDocumentEditorAnimationFrame(destinationFrame) else {
            return
        }

        dedicatedDocumentEditorKeyboardFocusTask?.cancel()
        let openingID = UUID()

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isDocumentEditorFocused = false
            isTemplateEditorContentsFocused = false
            isTemplateEditorDescriptionFocused = false
            isTemplateEditorSaveInProgress = false
            dedicatedDocumentEditorFocusRequestID = nil
            templateEditorFocusTarget = target
            isDedicatedTemplateEditorPresented = true
            dedicatedDocumentEditorOpeningID = openingID
            dedicatedDocumentEditorTransitionFrame = sourceFrame
            dedicatedDocumentEditorDestinationFrame = destinationFrame
            dedicatedDocumentEditorRectangleOpacity = 0
            dedicatedDocumentEditorOpacity = 0
            hidesDedicatedDocumentEditorText = true
            dedicatedDocumentEditorInitialScrollResetID = nil
            isDedicatedDocumentEditorOpeningAnimationComplete = false
            isDedicatedDocumentEditorKeyboardLayoutReady = false
            hasDedicatedDocumentEditorKeyboardFrame = false
            hasDedicatedDocumentEditorTextInputFocus = false
            isDedicatedDocumentEditorPresented = true
            dedicatedDocumentEditorPresentationState = .opening
        }
        print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDITOR OPENING template=\(selectedTemplateURL.lastPathComponent) focus=\(target.diagnosticName)")
        beginDedicatedDocumentEditorOpeningFadeIn(openingID)
    }

    private func closeDedicatedTemplateEditor() {
        guard !isTemplateEditorSaveInProgress else { return }
        guard isDedicatedTemplateEditorPresented else { return }

        if let expansion = pendingTemplateGridExpansionIfNeeded() {
            guard expansion.rowCandidate != nil || expansion.columnCandidate != nil else {
                let message = "This template contains \(expansion.buttonCount) buttons, but its \(expansion.currentColumns)×\(expansion.currentRows) grid cannot be expanded by rows or columns within the 50×50 grid limit."
                templateEditingSaveError = message
                presentDocumentSaveAlert(title: "Template Grid Cannot Expand", message: message)
                return
            }

            pendingTemplateGridExpansion = expansion
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE GRID EXPANSION REQUIRED template=\(expansion.templateURL.lastPathComponent) buttons=\(expansion.buttonCount) grid=\(expansion.currentColumns)x\(expansion.currentRows)")
            return
        }

        isTemplateEditorSaveInProgress = true
        defer { isTemplateEditorSaveInProgress = false }

        print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDITOR SAVE AND CLOSE REQUESTED")
        guard saveTemplateEditingSession() else {
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDITOR SAVE AND CLOSE FAILED")
            return
        }

        print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDITOR SAVE AND CLOSE SUCCEEDED")
        dismissDedicatedTemplateEditor()
    }

    private func dismissDedicatedTemplateEditor() {
        dedicatedDocumentEditorKeyboardFocusTask?.cancel()
        dedicatedDocumentEditorKeyboardFocusTask = nil
        dedicatedDocumentEditorOpeningID = UUID()
        isTemplateEditorContentsFocused = false
        isTemplateEditorDescriptionFocused = false
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
        dedicatedDocumentEditorFocusRequestID = nil
        templateEditorFocusTarget = nil
        isDedicatedTemplateEditorPresented = false
        isDedicatedDocumentEditorPresented = false
        dedicatedDocumentEditorPresentationState = .viewing
        dedicatedDocumentEditorTransitionFrame = .zero
        dedicatedDocumentEditorDestinationFrame = .zero
        dedicatedDocumentEditorRectangleOpacity = 0
        dedicatedDocumentEditorOpacity = 0
        hidesDedicatedDocumentEditorText = true
        dedicatedDocumentEditorInitialScrollResetID = nil
        isDedicatedDocumentEditorOpeningAnimationComplete = false
        isDedicatedDocumentEditorKeyboardLayoutReady = false
        hasDedicatedDocumentEditorKeyboardFrame = false
        hasDedicatedDocumentEditorTextInputFocus = false
        print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDITOR DISMISSED")
    }

    private func closeDedicatedDocumentEditor() {
        guard saveCurrentDocumentText().allowsDocumentTransition else {
            return
        }

        logEditorOpeningAnimation("Close requested")
        logEditorTextReveal("Close requested")
        dedicatedDocumentEditorKeyboardFocusTask?.cancel()
        dedicatedDocumentEditorKeyboardFocusTask = nil
        dedicatedDocumentEditorOpeningID = UUID()
        isDocumentEditorFocused = false
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
        dedicatedDocumentEditorFocusRequestID = nil
        isDedicatedDocumentEditorPresented = false
        dedicatedDocumentEditorPresentationState = .viewing
        dedicatedDocumentEditorTransitionFrame = .zero
        dedicatedDocumentEditorDestinationFrame = .zero
        dedicatedDocumentEditorRectangleOpacity = 0
        dedicatedDocumentEditorOpacity = 0
        hidesDedicatedDocumentEditorText = true
        dedicatedDocumentEditorInitialScrollResetID = nil
        isDedicatedDocumentEditorOpeningAnimationComplete = false
        isDedicatedDocumentEditorKeyboardLayoutReady = false
        hasDedicatedDocumentEditorKeyboardFrame = false
        hasDedicatedDocumentEditorTextInputFocus = false
    }

    #if false
    private func dismissDedicatedDocumentEditorDestinationDiagnostic() {
        guard dedicatedDocumentEditorPresentationState == .destinationPreview else {
            return
        }

        logDedicatedDocumentEditorRectangleDiagnostic(
            category: "close",
            message: "diagnostic Close requested"
        )

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isDocumentEditorFocused = false
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
            dedicatedDocumentEditorFocusRequestID = nil
            isDedicatedDocumentEditorPresented = false
            dedicatedDocumentEditorDestinationSurfaceFrame = .zero
            dedicatedDocumentEditorDestinationRectangleFrame = .zero
            dedicatedDocumentEditorKeyboardMeasurement = .unavailable
            hasLoggedDedicatedDocumentEditorDestinationGeometry = false
            hasLoggedMissingDedicatedDocumentEditorDestinationSurfaceFrame = false
            hasLoggedMissingDedicatedDocumentEditorDestinationRectangleFrame = false
            dedicatedDocumentEditorPresentationState = .viewing
        }
    }

    private func updateDedicatedDocumentEditorPreviewFrame(_ frame: CGRect) {
        guard isValidDedicatedDocumentEditorAnimationFrame(frame),
              dedicatedDocumentEditorPreviewFrame != frame else {
            return
        }

        dedicatedDocumentEditorPreviewFrame = frame
    }

    private func updateDedicatedDocumentEditorDestinationSurfaceFrame(_ frame: CGRect) {
        guard dedicatedDocumentEditorPresentationState == .destinationPreview else {
            return
        }

        guard isValidDedicatedDocumentEditorAnimationFrame(frame) else {
            logDedicatedDocumentEditorDestinationGeometryAvailability()
            return
        }

        dedicatedDocumentEditorDestinationSurfaceFrame = frame
        logDedicatedDocumentEditorDestinationGeometryAvailability()
        logDedicatedDocumentEditorDestinationGeometryIfReady()
    }

    private func updateDedicatedDocumentEditorDestinationRectangleFrame(_ frame: CGRect) {
        guard dedicatedDocumentEditorPresentationState == .destinationPreview else {
            return
        }

        guard isValidDedicatedDocumentEditorAnimationFrame(frame) else {
            logDedicatedDocumentEditorDestinationGeometryAvailability()
            return
        }

        dedicatedDocumentEditorDestinationRectangleFrame = frame
        logDedicatedDocumentEditorDestinationGeometryAvailability()
        logDedicatedDocumentEditorDestinationGeometryIfReady()
    }

    private func updateDedicatedDocumentEditorKeyboardMeasurement(
        _ measurement: SettingsDedicatedDocumentEditorKeyboardMeasurement
    ) {
        guard dedicatedDocumentEditorPresentationState == .destinationPreview,
              dedicatedDocumentEditorKeyboardMeasurement != measurement else {
            return
        }

        dedicatedDocumentEditorKeyboardMeasurement = measurement
        hasLoggedDedicatedDocumentEditorDestinationGeometry = false
        logDedicatedDocumentEditorDestinationGeometryAvailability()
        logDedicatedDocumentEditorDestinationGeometryIfReady()
    }

    private func logDedicatedDocumentEditorDestinationGeometryAvailability() {
        guard dedicatedDocumentEditorPresentationState == .destinationPreview else {
            return
        }

        if !isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorDestinationSurfaceFrame),
           !hasLoggedMissingDedicatedDocumentEditorDestinationSurfaceFrame {
            logDedicatedDocumentEditorRectangleDiagnostic(
                category: "destination-availability",
                message: "missing destinationSurfaceFrameNamed=\(dedicatedDocumentEditorDestinationSurfaceFrame) " +
                    "coordinateSpace=\(SettingsDocumentEditorAnimationGeometry.coordinateSpaceName)"
            )
            hasLoggedMissingDedicatedDocumentEditorDestinationSurfaceFrame = true
        }

        if !isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorDestinationRectangleFrame),
           !hasLoggedMissingDedicatedDocumentEditorDestinationRectangleFrame {
            logDedicatedDocumentEditorRectangleDiagnostic(
                category: "destination-availability",
                message: "missing destinationRectangleFrameNamed=\(dedicatedDocumentEditorDestinationRectangleFrame) " +
                    "coordinateSpace=\(SettingsDocumentEditorAnimationGeometry.coordinateSpaceName) " +
                    "keyboardBoundary=waitingForValidatedGeometry"
            )
            hasLoggedMissingDedicatedDocumentEditorDestinationRectangleFrame = true
        }
    }

    private func logDedicatedDocumentEditorDestinationGeometryIfReady() {
        guard !hasLoggedDedicatedDocumentEditorDestinationGeometry,
              dedicatedDocumentEditorPresentationState == .destinationPreview,
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorDestinationSurfaceFrame),
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorDestinationRectangleFrame),
              let keyboardFrame = dedicatedDocumentEditorKeyboardMeasurement.frameInWindow,
              let windowBounds = dedicatedDocumentEditorKeyboardMeasurement.windowBounds,
              let keyboardTop = dedicatedDocumentEditorKeyboardMeasurement.keyboardTopInObserver else {
            return
        }

        let surface = dedicatedDocumentEditorDestinationSurfaceFrame
        let rectangle = dedicatedDocumentEditorDestinationRectangleFrame
        let idiom = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        logDedicatedDocumentEditorRectangleDiagnostic(
            category: "destination-geometry",
            message: "idiom=\(idiom) windowBounds=\(windowBounds) " +
                "editorSurfaceFrameNamed=\(surface) " +
                "destinationRectangleFrameNamed=\(rectangle) " +
                "coordinateSpace=\(SettingsDocumentEditorAnimationGeometry.coordinateSpaceName) " +
                "keyboardFrameInWindow=\(keyboardFrame) " +
                "keyboardBoundary=\(dedicatedDocumentEditorKeyboardMeasurement.source) " +
                "keyboardVisible=\(dedicatedDocumentEditorKeyboardMeasurement.source == .live) " +
                "keyboardTopNamed=\(rectangle.maxY) " +
                "keyboardTopInObserver=\(keyboardTop) " +
                "deltaMinX=\(rectangle.minX - surface.minX) " +
                "deltaMaxX=\(rectangle.maxX - surface.maxX) " +
                "deltaWidth=\(rectangle.width - surface.width) " +
                "deltaMidX=\(rectangle.midX - surface.midX) " +
                "deltaMinY=\(rectangle.minY - surface.minY) " +
                "deltaMaxY=\(rectangle.maxY - surface.maxY) " +
                "deltaHeight=\(rectangle.height - surface.height) " +
                "deltaMidY=\(rectangle.midY - surface.midY) " +
                "topAlignmentDelta=\(rectangle.minY - surface.minY) " +
                "bottomBoundaryDelta=0.0"
        )
        hasLoggedDedicatedDocumentEditorDestinationGeometry = true
    }

    private func updateDedicatedDocumentEditorDisplayedRectangleFrame(_ frame: CGRect) {
        guard dedicatedDocumentEditorPresentationState == .opening else {
            return
        }

        guard isValidDedicatedDocumentEditorAnimationFrame(frame) else {
            logDedicatedDocumentEditorRectangleGeometryAvailability()
            return
        }

        dedicatedDocumentEditorDisplayedRectangleFrame = frame
        logDedicatedDocumentEditorRectangleGeometryAvailability()
        logDedicatedDocumentEditorRectangleGeometryIfReady()
    }

    private func updateDedicatedDocumentEditorPresentationGeometry(
        frame: CGRect,
        safeAreaInsets: EdgeInsets
    ) {
        guard isValidDedicatedDocumentEditorAnimationFrame(frame) else {
            logDedicatedDocumentEditorRectangleGeometryAvailability()
            return
        }

        dedicatedDocumentEditorPresentationFrame = frame
        dedicatedDocumentEditorPresentationSafeAreaInsets = safeAreaInsets
        logDedicatedDocumentEditorRectangleGeometryAvailability()
        logDedicatedDocumentEditorRectangleGeometryIfReady()
    }

    private func logDedicatedDocumentEditorRectangleGeometryAvailability() {
        guard dedicatedDocumentEditorPresentationState == .opening else { return }

        if !isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorPreviewFrame),
           !hasLoggedMissingDedicatedDocumentEditorPreviewFrame {
            logDedicatedDocumentEditorRectangleDiagnostic(
                category: "availability",
                message: "missing previewFrameNamed=\(dedicatedDocumentEditorPreviewFrame) " +
                    "coordinateSpace=\(SettingsDocumentEditorAnimationGeometry.coordinateSpaceName)"
            )
            hasLoggedMissingDedicatedDocumentEditorPreviewFrame = true
        }

        if !isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorDisplayedRectangleFrame),
           !hasLoggedMissingDedicatedDocumentEditorRectangleFrame {
            logDedicatedDocumentEditorRectangleDiagnostic(
                category: "availability",
                message: "missing greyFrameNamed=\(dedicatedDocumentEditorDisplayedRectangleFrame) " +
                    "coordinateSpace=\(SettingsDocumentEditorAnimationGeometry.coordinateSpaceName)"
            )
            hasLoggedMissingDedicatedDocumentEditorRectangleFrame = true
        }

        if !isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorPresentationFrame),
           !hasLoggedMissingDedicatedDocumentEditorPresentationFrame {
            logDedicatedDocumentEditorRectangleDiagnostic(
                category: "availability",
                message: "missing presentationFrameNamed=\(dedicatedDocumentEditorPresentationFrame) " +
                    "coordinateSpace=\(SettingsDocumentEditorAnimationGeometry.coordinateSpaceName)"
            )
            hasLoggedMissingDedicatedDocumentEditorPresentationFrame = true
        }
    }

    private func logDedicatedDocumentEditorRectangleDiagnostic(
        category: String,
        message: String
    ) {
        print(
            "🐞 [EDITOR-ANIMATION-RECT] timestamp=\(Date().timeIntervalSince1970) " +
                "category=\(category) \(message)"
        )
    }

    private func logDedicatedDocumentEditorRectangleGeometryIfReady() {
        guard !hasLoggedDedicatedDocumentEditorRectangleGeometry,
              dedicatedDocumentEditorPresentationState == .opening,
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorPreviewFrame),
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorDisplayedRectangleFrame),
              isValidDedicatedDocumentEditorAnimationFrame(dedicatedDocumentEditorPresentationFrame) else {
            return
        }

        let preview = dedicatedDocumentEditorPreviewFrame
        let rectangle = dedicatedDocumentEditorDisplayedRectangleFrame
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        let idiom = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        let windowBounds = window.map { String(describing: $0.bounds) } ?? "unavailable"
        let windowSafeAreaInsets = window.map { String(describing: $0.safeAreaInsets) } ?? "unavailable"

        logDedicatedDocumentEditorRectangleDiagnostic(
            category: "geometry",
            message: "device=\(UIDevice.current.name) idiom=\(idiom) " +
            "windowBounds=\(windowBounds) " +
            "windowSafeArea=\(windowSafeAreaInsets) " +
            "presentationFrameNamed=\(dedicatedDocumentEditorPresentationFrame) " +
            "presentationSafeArea=\(dedicatedDocumentEditorPresentationSafeAreaInsets) " +
            "previewFrameNamed=\(preview) greyFrameNamed=\(rectangle) " +
            "deltaMinX=\(rectangle.minX - preview.minX) " +
            "deltaMaxX=\(rectangle.maxX - preview.maxX) " +
            "deltaWidth=\(rectangle.width - preview.width) " +
            "deltaMidX=\(rectangle.midX - preview.midX) " +
            "deltaMinY=\(rectangle.minY - preview.minY) " +
            "deltaMaxY=\(rectangle.maxY - preview.maxY) " +
            "deltaHeight=\(rectangle.height - preview.height) " +
            "deltaMidY=\(rectangle.midY - preview.midY)"
        )
        hasLoggedDedicatedDocumentEditorRectangleGeometry = true
    }

    private func cancelDedicatedDocumentEditorOpeningIfNeeded() {
        guard dedicatedDocumentEditorPresentationState == .opening else { return }

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dedicatedDocumentEditorTransitionFrame = .zero
            dedicatedDocumentEditorDisplayedRectangleFrame = .zero
            hasLoggedDedicatedDocumentEditorRectangleGeometry = false
            hasLoggedMissingDedicatedDocumentEditorPreviewFrame = false
            hasLoggedMissingDedicatedDocumentEditorRectangleFrame = false
            hasLoggedMissingDedicatedDocumentEditorPresentationFrame = false
            dedicatedDocumentEditorFocusRequestID = nil
            isDedicatedDocumentEditorPresented = false
            dedicatedDocumentEditorPresentationState = .viewing
        }
    }

    #endif

    private func openingAnimationDestinationFrame(in presentationFrame: CGRect) -> CGRect {
        let topInset = isPad
            ? SettingsEditorOpeningAnimation.iPadDestinationTopInsetFraction
            : SettingsEditorOpeningAnimation.iPhoneDestinationTopInsetFraction
        let bottomInset = isPad
            ? SettingsEditorOpeningAnimation.iPadDestinationBottomInsetFraction
            : SettingsEditorOpeningAnimation.iPhoneDestinationBottomInsetFraction
        let leadingInset = isPad
            ? SettingsEditorOpeningAnimation.iPadDestinationLeadingInsetFraction
            : SettingsEditorOpeningAnimation.iPhoneDestinationLeadingInsetFraction
        let trailingInset = isPad
            ? SettingsEditorOpeningAnimation.iPadDestinationTrailingInsetFraction
            : SettingsEditorOpeningAnimation.iPhoneDestinationTrailingInsetFraction
        let width = presentationFrame.width * max(0, 1 - leadingInset - trailingInset)
        let height = presentationFrame.height * max(0, 1 - topInset - bottomInset)

        return CGRect(
            x: presentationFrame.minX + (presentationFrame.width * leadingInset),
            y: presentationFrame.minY + (presentationFrame.height * topInset),
            width: width,
            height: height
        )
    }

    private func beginDedicatedDocumentEditorOpeningFadeIn(_ openingID: UUID) {
        guard dedicatedDocumentEditorPresentationState == .opening,
              dedicatedDocumentEditorOpeningID == openingID else {
            return
        }

        logEditorOpeningAnimation("Fade-in started")
        scheduleDedicatedDocumentEditorKeyboardFocus(openingID)
        withAnimation(.easeInOut(duration: SettingsEditorOpeningAnimation.previewFadeOutDuration)) {
            dedicatedDocumentEditorOpacity = 1
        }
        withAnimation(.easeInOut(duration: SettingsEditorOpeningAnimation.rectangleFadeInDuration)) {
            dedicatedDocumentEditorRectangleOpacity = 1
        } completion: {
            beginDedicatedDocumentEditorExpansion(openingID)
        }
    }

    private func beginDedicatedDocumentEditorExpansion(_ openingID: UUID) {
        guard dedicatedDocumentEditorPresentationState == .opening,
              dedicatedDocumentEditorOpeningID == openingID else {
            return
        }

        logEditorOpeningAnimation("Expansion started")
        withAnimation(.easeInOut(duration: SettingsEditorOpeningAnimation.rectangleMovementDuration)) {
            dedicatedDocumentEditorTransitionFrame = dedicatedDocumentEditorDestinationFrame
        } completion: {
            beginDedicatedDocumentEditorFinalAdjustment(openingID)
        }
    }

    private func beginDedicatedDocumentEditorFinalAdjustment(_ openingID: UUID) {
        guard dedicatedDocumentEditorPresentationState == .opening,
              dedicatedDocumentEditorOpeningID == openingID else {
            return
        }

        logEditorOpeningAnimation("Final adjustment started")
        guard SettingsEditorOpeningAnimation.finalSizeAdjustmentDuration > 0 else {
            beginDedicatedDocumentEditorFadeOut(openingID)
            return
        }

        withAnimation(
            .easeInOut(duration: SettingsEditorOpeningAnimation.finalSizeAdjustmentDuration)
        ) {
            dedicatedDocumentEditorTransitionFrame = dedicatedDocumentEditorDestinationFrame
        } completion: {
            beginDedicatedDocumentEditorFadeOut(openingID)
        }
    }

    private func beginDedicatedDocumentEditorFadeOut(_ openingID: UUID) {
        guard dedicatedDocumentEditorPresentationState == .opening,
              dedicatedDocumentEditorOpeningID == openingID else {
            return
        }

        logEditorOpeningAnimation("Fade-out started")
        withAnimation(.easeInOut(duration: SettingsEditorOpeningAnimation.rectangleFadeOutDuration)) {
            dedicatedDocumentEditorRectangleOpacity = 0
        } completion: {
            completeDedicatedDocumentEditorOpening(openingID)
        }
    }

    private func completeDedicatedDocumentEditorOpening(_ openingID: UUID) {
        guard dedicatedDocumentEditorPresentationState == .opening,
              dedicatedDocumentEditorOpeningID == openingID else {
            return
        }

        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dedicatedDocumentEditorTransitionFrame = .zero
            dedicatedDocumentEditorDestinationFrame = .zero
            dedicatedDocumentEditorRectangleOpacity = 0
            dedicatedDocumentEditorPresentationState = .editing
            isDedicatedDocumentEditorOpeningAnimationComplete = true
        }
        logEditorOpeningAnimation("Animation completed")
        logEditorOpeningAnimation("Overlay removed")
        logEditorTextReveal("Opening animation completed")
        logEditorTextReveal("Grey overlay removed")
        revealDedicatedDocumentEditorTextIfReady()
    }

    private func scheduleDedicatedDocumentEditorKeyboardFocus(_ openingID: UUID) {
        dedicatedDocumentEditorKeyboardFocusTask?.cancel()
        dedicatedDocumentEditorKeyboardFocusTask = Task { @MainActor in
            if SettingsEditorOpeningAnimation.keyboardActivationDelay > 0 {
                try? await Task.sleep(
                    for: .seconds(SettingsEditorOpeningAnimation.keyboardActivationDelay)
                )
            }

            guard !Task.isCancelled,
                  dedicatedDocumentEditorPresentationState == .opening,
                  dedicatedDocumentEditorOpeningID == openingID,
                  isDedicatedDocumentEditorPresented else {
                return
            }

            logEditorOpeningAnimation("Keyboard focus requested")
            logEditorTextReveal("Keyboard focus requested")
            dedicatedDocumentEditorFocusRequestID = UUID()
            dedicatedDocumentEditorKeyboardFocusTask = nil
        }
    }

    private func updateDedicatedDocumentEditorPreviewFrame(_ frame: CGRect) {
        guard isValidDedicatedDocumentEditorAnimationFrame(frame),
              dedicatedDocumentEditorPreviewFrame != frame else {
            return
        }

        dedicatedDocumentEditorPreviewFrame = frame
    }

    private func updateDedicatedDocumentEditorPresentationFrame(_ frame: CGRect) {
        guard isValidDedicatedDocumentEditorAnimationFrame(frame),
              dedicatedDocumentEditorPresentationFrame != frame else {
            return
        }

        dedicatedDocumentEditorPresentationFrame = frame
    }

    private func cancelDedicatedDocumentEditorOpeningIfNeeded() {
        guard dedicatedDocumentEditorPresentationState == .opening else { return }

        dedicatedDocumentEditorKeyboardFocusTask?.cancel()
        dedicatedDocumentEditorKeyboardFocusTask = nil
        dedicatedDocumentEditorOpeningID = UUID()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isDocumentEditorFocused = false
            isTemplateEditorContentsFocused = false
            isTemplateEditorDescriptionFocused = false
            dedicatedDocumentEditorFocusRequestID = nil
            templateEditorFocusTarget = nil
            isDedicatedTemplateEditorPresented = false
            dedicatedDocumentEditorTransitionFrame = .zero
            dedicatedDocumentEditorDestinationFrame = .zero
            dedicatedDocumentEditorRectangleOpacity = 0
            dedicatedDocumentEditorOpacity = 0
            hidesDedicatedDocumentEditorText = true
            dedicatedDocumentEditorInitialScrollResetID = nil
            isDedicatedDocumentEditorOpeningAnimationComplete = false
            isDedicatedDocumentEditorKeyboardLayoutReady = false
            hasDedicatedDocumentEditorKeyboardFrame = false
            hasDedicatedDocumentEditorTextInputFocus = false
            isDedicatedDocumentEditorPresented = false
            dedicatedDocumentEditorPresentationState = .viewing
        }
    }

    private func dedicatedDocumentEditorDidBeginEditing() {
        guard isDedicatedDocumentEditorPresented,
              dedicatedDocumentEditorPresentationState != .viewing else {
            return
        }

        hasDedicatedDocumentEditorTextInputFocus = true
        if isDedicatedTemplateEditorPresented {
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDITOR INITIAL FOCUS ACTIVE")
        }
        revealDedicatedDocumentEditorTextIfReady()
    }

    private func dedicatedDocumentEditorReceivedKeyboardFrame(
        _ layout: DedicatedDocumentEditorKeyboardLayout
    ) {
        guard isDedicatedDocumentEditorPresented,
              dedicatedDocumentEditorPresentationState != .viewing else {
            return
        }

        hasDedicatedDocumentEditorKeyboardFrame = true
        logEditorTextReveal(
            "Keyboard frame received frame=\(layout.frameInWindow) docked=\(layout.isDocked)"
        )
    }

    private func dedicatedDocumentEditorKeyboardLayoutBecameReady(
        _ layout: DedicatedDocumentEditorKeyboardLayout
    ) {
        guard isDedicatedDocumentEditorPresented,
              dedicatedDocumentEditorPresentationState != .viewing else {
            return
        }

        isDedicatedDocumentEditorKeyboardLayoutReady = true
        if isDedicatedTemplateEditorPresented {
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDITOR KEYBOARD READY")
        }
        logEditorTextReveal(
            "Keyboard layout adjustment observed frame=\(layout.frameInWindow) dockedHeight=\(layout.dockedHeight)"
        )
        logEditorTextReveal("Keyboard layout ready")
        revealDedicatedDocumentEditorTextIfReady()
    }

    private func revealDedicatedDocumentEditorTextIfReady() {
        guard isDedicatedDocumentEditorPresented,
              dedicatedDocumentEditorPresentationState == .editing,
              isDedicatedDocumentEditorOpeningAnimationComplete,
              hidesDedicatedDocumentEditorText else {
            return
        }

        if isDedicatedDocumentEditorKeyboardLayoutReady {
            dedicatedDocumentEditorInitialScrollResetID = UUID()
            hidesDedicatedDocumentEditorText = false
            logEditorTextReveal("Text revealed")
            return
        }

        guard hasDedicatedDocumentEditorTextInputFocus,
              !hasDedicatedDocumentEditorKeyboardFrame else {
            return
        }

        // MARK: - BM:🅱️ A first-responder callback is the event-driven fallback for hardware keyboards.
        dedicatedDocumentEditorInitialScrollResetID = UUID()
        hidesDedicatedDocumentEditorText = false
        logEditorTextReveal("Fallback used: first responder active without a software keyboard frame")
        logEditorTextReveal("Text revealed")
    }

    private func logEditorTextReveal(_ message: String) {
        print(
            "🐞 [EDITOR-TEXT-REVEAL] timestamp=\(Date().timeIntervalSince1970) \(message)"
        )
    }

    private func logEditorOpeningAnimation(_ message: String) {
        print(
            "🐞 [EDITOR-OPEN-ANIMATION] timestamp=\(Date().timeIntervalSince1970) \(message)"
        )
    }

    private func isValidDedicatedDocumentEditorAnimationFrame(_ frame: CGRect) -> Bool {
        frame.origin.x.isFinite &&
            frame.origin.y.isFinite &&
            frame.width.isFinite &&
            frame.height.isFinite &&
            frame.width > 0 &&
            frame.height > 0
    }

    @ViewBuilder
    private var repairDocumentAlertOverlay: some View {
        if let repairAlertMessage {
            GeometryReader { proxy in
                ZStack {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()

                    VStack(spacing: 16) {
                        VStack(spacing: 8) {
                            Text("repair document")
                                .font(.title2.bold())
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .multilineTextAlignment(.center)

                            Text(repairAlertMessage)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.green)
                                .frame(maxWidth: .infinity)
                                .multilineTextAlignment(.center)
                        }

                        Button {
                            self.repairAlertMessage = nil
                        } label: {
                            Text("OK")
                                .font(.headline.bold())
                                .foregroundStyle(.green)
                                .frame(width: 100)
                                .padding(.vertical, 11)
                                .padding(.horizontal, 50)
                                .background(Color.green.opacity(0.2), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
					.frame(width: 300, height:140)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private func settingsTitleControl(availableWidth: CGFloat) -> some View {
		let titleWidth = settingsTitleWidth(for: availableWidth)
		// MARK: - BM:🔠🔢 Settings: Top title
        Group {
            if isEditingDocumentName {
                TextField("", text: $documentNameDraft)
                    .textFieldStyle(.roundedBorder)
                    //.font(.headline)
                    .foregroundStyle(.white)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.center)
                    .frame(width: titleWidth, height: 36)
                    .focused($isDocumentNameFieldFocused)
                    .onSubmit {
                        commitNameEdit()
                    }
				} else {
					if #available(iOS 18, *) {
						Button {
							guard canEditCurrentTitle else { return }
							
							documentNameDraft = currentTitleDisplayName
							isEditingDocumentName = true
						} label: {
							Text(currentTitleDisplayName)
								.lineLimit(1)
								.minimumScaleFactor(0.7)
								.frame(maxWidth: .infinity)
						}
						.disabled(!canEditCurrentTitle)
						//.font(.headline)
						.foregroundStyle(canEditCurrentTitle ? .white : Color(white: 0.8))
						.frame(width: titleWidth, height: 36)
						.background(Color.gray.opacity(0.45))
						.overlay {
							RoundedRectangle(cornerRadius: 12)
								.stroke(Color.gray.opacity(0.5), lineWidth: 1.5)
						}
						.clipShape(.rect(cornerRadius: 12))
						.contentShape(.rect)
					} else {
						SettingsUIKitVisualButton(
							title: currentTitleDisplayName,
							backgroundColor: Color.gray.opacity(0.45),
							width: titleWidth,
							height: 36,
							isEnabled: canEditCurrentTitle,
							fontStyle: .headline,
							titleColor: canEditCurrentTitle ? .white : UIColor(white: 0.8, alpha: 1),
							adjustsFontSizeToFitWidth: true,
							contentInsets: .zero
						) {
							guard canEditCurrentTitle else { return }
							
							documentNameDraft = currentTitleDisplayName
							isEditingDocumentName = true
						}
					}
	            }
        }
    }

    private func settingsTitleWidth(for availableWidth: CGFloat) -> CGFloat {
        let safeWidth = availableWidth.isFinite ? max(0, availableWidth) : 0
        let preferredWidth = safeWidth * 0.22

        if isPad {
            return min(max(preferredWidth, 300), 500)
        }

        return 140
    }

    private var textToSpeechVoiceMenu: some View {
        Menu {
            if isSavedSpeechVoiceUnavailable {
                Text(selectedSpeechVoiceDisplayName)
                Divider()
            }

            ForEach(menuSpeechVoices, id: \.identifier) { voice in
                Button {
                    guard saveSelectedTextToSpeechVoiceIdentifier(voice.identifier) else {
                        renameAlertMessage = "Couldn't save the voice for this screen."
                        return
                    }

                    previewSpeechVoice(voice)
                } label: {
                    if voice.identifier == resolvedTextToSpeechVoiceIdentifier {
                        Label(voice.menuTitle, systemImage: "checkmark")
                    } else {
                        Text(voice.menuTitle)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.headline)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minWidth: 60, minHeight: 36)
            .background(ttsControlColor)
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(ttsControlColor, lineWidth: 1.5)
            }
            .clipShape(.rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .accessibilityLabel("Text to speech voice")
        .accessibilityValue(selectedSpeechVoiceDisplayName)
    }

    private var menuSpeechVoices: [SpeechVoiceOption] {
        guard let selectedIndex = availableSpeechVoices.firstIndex(
            where: { $0.identifier == resolvedTextToSpeechVoiceIdentifier }
        ) else {
            return availableSpeechVoices
        }

        var voices = availableSpeechVoices
        let selectedVoice = voices.remove(at: selectedIndex)
        voices.insert(selectedVoice, at: 0)
        return voices
    }

    private func saveSelectedTextToSpeechVoiceIdentifier(_ identifier: String) -> Bool {
        guard let documentURL = selectedDocumentFileURL else {
            return false
        }

        let requiredBoxCount = requiredBoxCountForImportedDocument(at: documentURL)
        var config = loadScreenConfig(for: documentURL) ?? defaultScreenConfig(
            for: documentURL.lastPathComponent,
            requiredBoxCount: requiredBoxCount
        )
        config.speechVoiceIdentifier = identifier
        guard saveScreenConfig(config, for: documentURL) else {
            return false
        }

        savedSpeechVoiceIdentifier = identifier
        updateResolvedSpeechVoiceSelection()
        return true
    }

    private var textToSpeechRateControl: some View {
        VStack(alignment: .leading, spacing: -2) {
            Text("spd:\(textToSpeechRateLabel)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.8))
                .offset(y: 1.5)

            Slider(
                value: speechRatePercentageBinding,
                in: minimumTextToSpeechPercentage...maximumTextToSpeechPercentage,
                step: textToSpeechPercentageStep,
                onEditingChanged: { isEditing in
                    guard !isEditing else { return }
                    previewCurrentSpeechVoice()
                }
            )
            .tint(ttsControlColor)
            .frame(width: 110)
        }
        .padding(.leading, 4)
    }

    private func availableDevicesContent(iPhoneEditorLeadingInset: CGFloat = 0) -> some View {
        SettingsBottomControlsSection(
            ble: ble,
            macConnection: macConnection,
            outputModeRawValue: $outputModeRawValue,
            keepScreenAwake: $keepScreenAwake,
            keypressSounds: keypressSounds,
            isBluetoothMonitorMode: $isBluetoothMonitorMode,
            isStatusBarVisible: $isStatusBarVisible,
            opacitySliderValue: imageOpacitySliderBinding,
            documentEditorFontSize: $documentEditorFontSize,
            templateViewerFontSize: templateViewerFontSizeBinding,
            imageControlButtons: AnyView(imageControlButtons),
            isImageControlsActive: isBackgroundImageControlsActive,
            isDocumentEditorControlsActive: isDocumentEditorListActive,
            isTemplateViewerControlsActive: isTemplatesListActive,
            onImageOpacityEditingChanged: handleImageOpacityEditingChanged,
            isIPhoneImageEditorPresented: isIPhoneContentPreviewPresented,
            iPhoneEditorLeadingInset: iPhoneEditorLeadingInset,
            iPhoneImageEditor: AnyView(iPhoneLargeContentPreview),
            isIPhoneSoundPlayerPresented: isSoundsListActive && isIPhoneSoundPlayerPresented,
            iPhoneSoundPlayer: AnyView(iPhoneSoundPlayerSection),
            onHideIPhonePreview: hideIPhonePreview,
            presentDeleteAllDataConfirmation: presentDeleteAllDataConfirmation,
            presentHelp: {
                isHelpPresented = true
            }
        )
    }

    private var imagePreviewSection: some View {
        SettingsImagePreviewPanel(
            imageURL: previewImageURL,
            opacitySliderValue: imageOpacityPreviewValue,
            usesSinglePixelBorder: !isPad,
            usesAspectFill: !isPad
        )
    }

    // MARK: - BM:🅱️ IMAGE OPACITY PREVIEW PRESENTATION

    private var imageOpacitySliderBinding: Binding<Double> {
        Binding(
            get: {
                imageOpacitySliderPosition
            },
            set: { newValue in
                imageOpacitySliderPosition = clampedImageOpacity(newValue)
                updateImageOpacityPreviewWhileDragging()
            }
        )
    }

    private func handleImageOpacityEditingChanged(_ isEditing: Bool) {
        if isEditing {
            isImageOpacitySliderEditing = true
            cancelImageOpacityPreviewUpdate()
            imageOpacitySliderPosition = activeBackgroundOpacity
            imageOpacityPreviewValue = imageOpacitySliderPosition
            lastImageOpacityPreviewUpdate = Date()
            return
        }

        let finalOpacity = clampedImageOpacity(imageOpacitySliderPosition)
        cancelImageOpacityPreviewUpdate()
        isImageOpacitySliderEditing = false
        imageOpacityPreviewValue = finalOpacity
        if isSoundsListActive {
            settingsSoundBackgroundOpacity = finalOpacity
        } else {
            opacitySliderValue = finalOpacity
        }
    }

    private func updateImageOpacityPreviewWhileDragging() {
        guard isImageOpacitySliderEditing else {
            applyImageOpacityPreview(imageOpacitySliderPosition)
            return
        }

        let elapsed = Date().timeIntervalSince(lastImageOpacityPreviewUpdate)
        guard elapsed < imageOpacityPreviewInterval else {
            cancelImageOpacityPreviewUpdate()
            applyImageOpacityPreview(imageOpacitySliderPosition)
            lastImageOpacityPreviewUpdate = Date()
            return
        }

        guard imageOpacityPreviewTask == nil else {
            return
        }

        let remainingInterval = imageOpacityPreviewInterval - elapsed
        let sessionID = imageOpacityPreviewSessionID
        imageOpacityPreviewTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(remainingInterval))
            } catch {
                return
            }

            guard !Task.isCancelled,
                  sessionID == imageOpacityPreviewSessionID,
                  isImageOpacitySliderEditing else {
                return
            }

            imageOpacityPreviewTask = nil
            applyImageOpacityPreview(imageOpacitySliderPosition)
            lastImageOpacityPreviewUpdate = Date()
        }
    }

    private func applyImageOpacityPreview(_ opacity: Double) {
        let clampedOpacity = clampedImageOpacity(opacity)
        imageOpacityPreviewValue = clampedOpacity

        if isSoundsListActive {
            settingsSoundBackgroundOpacity = clampedOpacity
        }
    }

    private func synchronizeImageOpacityPresentation() {
        let persistedOpacity = activeBackgroundOpacity
        imageOpacitySliderPosition = persistedOpacity
        imageOpacityPreviewValue = persistedOpacity
    }

    private var activeBackgroundOpacity: Double {
        if isSoundsListActive {
            return soundBackgroundOpacity
        }

        return clampedImageOpacity(opacitySliderValue)
    }

    private func cancelImageOpacityPreviewUpdate() {
        imageOpacityPreviewTask?.cancel()
        imageOpacityPreviewTask = nil
        imageOpacityPreviewSessionID = UUID()
    }

    private func clampedImageOpacity(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private var largeImagePreviewSection: some View {
        imagePreviewSection
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var largePDFPreviewSection: some View {
        pdfPreviewSection
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var iPhoneLargeImagePreview: some View {
        imagePreviewSection
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var iPhoneLargePDFPreview: some View {
        pdfPreviewSection
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var iPhoneLargeContentPreview: some View {
        if isTemplatesListActive {
            iPhoneTemplateViewerSection
        } else if isPDFsListActive {
            iPhoneLargePDFPreview
        } else if isImagesListActive {
            iPhoneLargeImagePreview
        } else {
            editableDocumentSection
        }
    }

    private var isIPhoneContentPreviewPresented: Bool {
        (isImagesListActive && isIPhoneImagePreviewPresented) ||
            (isPDFsListActive && isIPhonePDFPreviewPresented) ||
            (isDocumentEditorListActive && isIPhoneDocumentEditorPresented) ||
            (isTemplatesListActive && isIPhoneTemplatePreviewPresented)
    }

    private func hideIPhonePreview() {
        guard !isPad else { return }

        if isSoundsListActive {
            isIPhoneSoundPlayerPresented = false
        } else if isPDFsListActive {
            isIPhonePDFPreviewPresented = false
        } else if isImagesListActive {
            isIPhoneImagePreviewPresented = false
        } else if isDocumentEditorListActive {
            isIPhoneDocumentEditorPresented = false
        } else if isTemplatesListActive {
            isIPhoneTemplatePreviewPresented = false
        }
    }

    private var pdfPreviewSection: some View {
        SettingsPDFPreviewPanel(
            pdfURL: selectedPDFURL,
            usesSinglePixelBorder: !isPad,
            usesWidthFit: !isPad
        )
    }

    private var imageControlButtons: some View {
        SettingsImageControlsSection(
            title: navigationControlsTitle,
            isControlsActive: isFileNavigationControlsActive,
            canReset: isTemplatesListActive ? canSelectFirstTemplate : (isSoundsListActive ? canSelectFirstSoundBackgroundImage : !navigationFileURLs.isEmpty),
            canRandom: isTemplatesListActive ? !templateURLs.isEmpty : (isSoundsListActive ? !availableImageURLs.isEmpty : !navigationFileURLs.isEmpty),
            canGoPrevious: isTemplatesListActive ? canSelectPreviousTemplate : (isSoundsListActive ? canSelectPreviousSoundBackgroundImage : canNavigateToPreviousFile),
            canGoNext: isTemplatesListActive ? canSelectNextTemplate : (isSoundsListActive ? canSelectNextSoundBackgroundImage : canNavigateToNextFile),
            onReset: {
                if isTemplatesListActive {
                    guard let firstTemplateURL = templateURLs.first else { return }
                    selectTemplateForNavigation(firstTemplateURL)
                } else if isSoundsListActive {
                    let imageURLs = availableImageURLs
                    guard !imageURLs.isEmpty else { return }
                    selectSoundBackgroundImage(at: 0, from: imageURLs)
                } else if isImagesListActive {
                    guard let firstImageURL = availableImageURLs.first else { return }
                    selectPreviewImageForNavigation(firstImageURL, alignsToTop: true, forcesScroll: true)
                } else if isPDFsListActive {
                    guard let firstPDFURL = availablePDFURLs.first else { return }
                    selectPDFForNavigation(firstPDFURL, alignsToTop: true)
                } else {
                    let fileURLs = navigationFileURLs
                    guard let firstDocumentURL = fileURLs.first else { return }
                    selectDocumentForNavigation(firstDocumentURL, alignsToTop: true)
                }
            },
            onRandom: {
                if isTemplatesListActive {
                    let selectedURL = selectedTemplateURL?.standardizedFileURL
                    let candidateURLs = templateURLs.filter {
                        $0.standardizedFileURL != selectedURL
                    }
                    guard let templateURL = candidateURLs.randomElement() ?? templateURLs.first else { return }
                    selectTemplateForNavigation(templateURL)
                } else if isSoundsListActive {
                    let actionStart = Date()
                    let imageURLs = availableImageURLs
                    guard let imageIndex = randomSoundBackgroundImageIndex(in: imageURLs) else { return }
                    selectSoundBackgroundImage(at: imageIndex, from: imageURLs)
                    let elapsedMilliseconds = Int(Date().timeIntervalSince(actionStart) * 1_000)
                    let candidateCount = imageURLs.count > 1 ? imageURLs.count - 1 : imageURLs.count
                    print("🐞 \(ISO8601DateFormatter().string(from: Date())) SOUND IMAGE RANDOM SELECTED filename=\(imageURLs[imageIndex].lastPathComponent) candidates=\(candidateCount) elapsedMs=\(elapsedMilliseconds)")
                } else if isImagesListActive {
                    let candidateURLs = availableImageURLs.filter { imageURL in
                        imageURL.path != previewImageURL?.path
                    }
                    guard let imageURL = candidateURLs.randomElement() ?? availableImageURLs.first else { return }
                    selectPreviewImageForNavigation(imageURL)
                } else if isPDFsListActive {
                    let candidateURLs = availablePDFURLs.filter { pdfURL in
                        guard let selectedPDFURL else { return true }
                        return pdfURL.standardizedFileURL != selectedPDFURL.standardizedFileURL
                    }
                    guard let pdfURL = candidateURLs.randomElement() ?? availablePDFURLs.first else { return }
                    selectPDFForNavigation(pdfURL)
                } else {
                    let fileURLs = navigationFileURLs
                    let selectedURL = selectedNavigationFileURL(in: fileURLs)
                    let candidateURLs = fileURLs.filter {
                        $0.standardizedFileURL != selectedURL?.standardizedFileURL
                    }
                    guard let documentURL = candidateURLs.randomElement() ?? fileURLs.first else { return }
                    selectDocumentForNavigation(documentURL)
                }
            },
            onPrevious: {
                if isTemplatesListActive {
                    guard let templatePosition,
                          templatePosition > 1 else { return }
                    selectTemplateForNavigation(templateURLs[templatePosition - 2])
                } else if isSoundsListActive {
                    let imageURLs = availableImageURLs
                    guard let imageIndex = resolvedSoundBackgroundImageIndex(in: imageURLs),
                          imageIndex > 0 else { return }
                    selectSoundBackgroundImage(at: imageIndex - 1, from: imageURLs)
                } else if isImagesListActive {
                    guard let previewImagePosition,
                          previewImagePosition > 1 else { return }
                    selectPreviewImageForNavigation(availableImageURLs[previewImagePosition - 2])
                } else if isPDFsListActive {
                    guard let previewPDFPosition,
                          previewPDFPosition > 1 else { return }
                    selectPDFForNavigation(availablePDFURLs[previewPDFPosition - 2])
                } else {
                    guard let navigationFilePosition,
                          navigationFilePosition > 1 else { return }
                    let fileURLs = navigationFileURLs
                    let documentURL = fileURLs[navigationFilePosition - 2]
                    selectDocumentForNavigation(documentURL)
                }
            },
            onNext: {
                if isTemplatesListActive {
                    guard let templatePosition else { return }
                    let nextIndex = templatePosition
                    guard templateURLs.indices.contains(nextIndex) else { return }
                    selectTemplateForNavigation(templateURLs[nextIndex])
                } else if isSoundsListActive {
                    let imageURLs = availableImageURLs
                    guard let imageIndex = resolvedSoundBackgroundImageIndex(in: imageURLs),
                          imageIndex < imageURLs.count - 1 else { return }
                    selectSoundBackgroundImage(at: imageIndex + 1, from: imageURLs)
                } else if isImagesListActive {
                    guard !availableImageURLs.isEmpty else { return }
                    let nextIndex = previewImagePosition ?? 0
                    guard availableImageURLs.indices.contains(nextIndex) else { return }
                    selectPreviewImageForNavigation(availableImageURLs[nextIndex])
                } else if isPDFsListActive {
                    guard !availablePDFURLs.isEmpty else { return }
                    let nextIndex = previewPDFPosition ?? 0
                    guard availablePDFURLs.indices.contains(nextIndex) else { return }
                    selectPDFForNavigation(availablePDFURLs[nextIndex])
                } else {
                    let nextIndex = navigationFilePosition ?? 0
                    let fileURLs = navigationFileURLs
                    guard fileURLs.indices.contains(nextIndex) else { return }
                    selectDocumentForNavigation(fileURLs[nextIndex])
                }
            }
        )
    }

    private var previewImagePosition: Int? {
        guard let previewImageURL,
              let imageIndex = availableImageURLs.firstIndex(where: { $0.path == previewImageURL.path }) else {
            return nil
        }

        return imageIndex + 1
    }

    private var soundBackgroundImagePosition: Int? {
        resolvedSoundBackgroundImageIndex(in: availableImageURLs).map { $0 + 1 }
    }

    private var canSelectFirstSoundBackgroundImage: Bool {
        guard let soundBackgroundImagePosition else { return false }
        return soundBackgroundImagePosition > 1
    }

    private var canSelectPreviousSoundBackgroundImage: Bool {
        guard let soundBackgroundImagePosition else { return false }
        return soundBackgroundImagePosition > 1
    }

    private var canSelectNextSoundBackgroundImage: Bool {
        guard !availableImageURLs.isEmpty else { return false }
        guard let soundBackgroundImagePosition else { return true }
        return soundBackgroundImagePosition < availableImageURLs.count
    }

    private var isImagesListActive: Bool {
        listMode == .images
    }

    private var isPDFsListActive: Bool {
        listMode == .pdfs
    }

    private var isSoundsListActive: Bool {
        listMode == .sounds
    }

    private var isTemplatesListActive: Bool {
        listMode == .templates
    }

    private var isIpadTemplatesListActive: Bool {
        isPad && isTemplatesListActive
    }

    private var isDocumentEditorListActive: Bool {
        listMode == .files || listMode == .text || listMode == .markdown
    }

    private var navigationControlsTitle: String {
        if isTemplatesListActive {
            return isPad ? "Template" : "Plate"
        }

        switch listMode {
        case .files:
            return "Screen"
        case .text:
            return "Text"
        case .markdown:
            return "MD"
        case .pdfs:
            return "PDF"
        case .sounds:
            return "Back"
        default:
            return "Image"
        }
    }

    private var isFileNavigationControlsActive: Bool {
        isImagesListActive || isSoundsListActive || isPDFsListActive || isDocumentEditorListActive || isTemplatesListActive
    }

    private var isBackgroundImageControlsActive: Bool {
        isImagesListActive || isSoundsListActive
    }

    private var navigationFileURLs: [URL] {
        switch listMode {
        case .files:
            availableDocumentURLs
        case .text:
            availableTextURLs
        case .markdown:
            availableMarkdownURLs
        case .images:
            availableImageURLs
        case .pdfs:
            availablePDFURLs
        default:
            []
        }
    }

    private var selectedNavigationFileURL: URL? {
        selectedNavigationFileURL(in: navigationFileURLs)
    }

    private func selectedNavigationFileURL(in fileURLs: [URL]) -> URL? {
        switch listMode {
        case .files:
            guard let selectedScreenSelectionPath else { return nil }
            return fileURLs.first {
                $0.standardizedFileURL == URL(fileURLWithPath: selectedScreenSelectionPath).standardizedFileURL
            }
        case .text:
            guard let selectedTextSelectionPath else { return nil }
            return fileURLs.first { $0.path == selectedTextSelectionPath }
        case .markdown:
            guard let selectedMarkdownSelectionPath else { return nil }
            return fileURLs.first { $0.path == selectedMarkdownSelectionPath }
        case .images:
            return previewImageURL
        case .pdfs:
            return selectedPDFURL
        default:
            return nil
        }
    }

    private var navigationFilePosition: Int? {
        guard let selectedNavigationFileURL,
              let index = navigationFileURLs.firstIndex(where: {
                  $0.standardizedFileURL == selectedNavigationFileURL.standardizedFileURL
              }) else {
            return nil
        }

        return index + 1
    }

    private var canNavigateToPreviousFile: Bool {
        if isImagesListActive {
            return canPreviewPreviousImage
        }
        if isPDFsListActive {
            return canPreviewPreviousPDF
        }
        guard let navigationFilePosition else { return false }
        return navigationFilePosition > 1
    }

    private var templatePosition: Int? {
        guard let selectedTemplateURL,
              let index = templateURLs.firstIndex(where: {
                  $0.standardizedFileURL == selectedTemplateURL.standardizedFileURL
              }) else {
            return nil
        }

        return index + 1
    }

    private var canSelectFirstTemplate: Bool {
        guard !templateURLs.isEmpty else { return false }
        guard let templatePosition else { return true }
        return templatePosition > 1
    }

    private var canSelectPreviousTemplate: Bool {
        guard let templatePosition else { return false }
        return templatePosition > 1
    }

    private var canSelectNextTemplate: Bool {
        guard let templatePosition else { return false }
        return templatePosition < templateURLs.count
    }

    private func selectTemplateForNavigation(_ candidateTemplateURL: URL) {
        guard isTemplatesListActive else { return }

        guard let selectedTemplateURL = templateURL(
            matchingSelectionPath: candidateTemplateURL.standardizedFileURL.path,
            in: templateURLs
        ) else {
            return
        }

        selectTemplateForDescription(selectedTemplateURL)
        templateScrollPositionIDStorage = selectedTemplateURL.path
        print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE NAVIGATION SELECTED template=\(selectedTemplateURL.lastPathComponent)")
    }

    private var canNavigateToNextFile: Bool {
        if isImagesListActive {
            return canPreviewNextImage
        }
        if isPDFsListActive {
            return canPreviewNextPDF
        }
        guard !navigationFileURLs.isEmpty else { return false }
        guard let navigationFilePosition else { return true }
        return navigationFilePosition < navigationFileURLs.count
    }

    private var canPreviewPreviousImage: Bool {
        guard let previewImagePosition else { return false }
        return previewImagePosition > 1
    }

    private var canPreviewNextImage: Bool {
        guard !availableImageURLs.isEmpty else { return false }
        guard let previewImagePosition else { return true }
        return previewImagePosition < availableImageURLs.count
    }

    private var previewPDFPosition: Int? {
        guard let selectedPDFURL,
              let pdfIndex = availablePDFURLs.firstIndex(where: {
                  $0.standardizedFileURL == selectedPDFURL.standardizedFileURL
              }) else {
            return nil
        }

        return pdfIndex + 1
    }

    private var canPreviewPreviousPDF: Bool {
        guard let previewPDFPosition else { return false }
        return previewPDFPosition > 1
    }

    private var canPreviewNextPDF: Bool {
        guard !availablePDFURLs.isEmpty else { return false }
        guard let previewPDFPosition else { return true }
        return previewPDFPosition < availablePDFURLs.count
    }

    private func selectPreviewImage(
        _ imageURL: URL?,
        cancelsPendingRestore: Bool = true,
        updatesScrollPosition: Bool = true
    ) {
        if cancelsPendingRestore {
            isImagePreviewRestorePending = false
        }
        previewImageURL = imageURL
        if updatesScrollPosition {
            imageScrollPositionIDStorage = imageURL?.path ?? ""
        }
    }

    private func reconcilePendingImageRenameSelection() {
        guard let pendingImageRenameDestinationURL else {
            return
        }

        guard let matchingImageURL = availableImageURLs.first(where: {
            $0.standardizedFileURL == pendingImageRenameDestinationURL.standardizedFileURL
        }) else {
            return
        }

        previewImageURL = matchingImageURL
        imageScrollPositionID.wrappedValue = matchingImageURL.path
        imageNavigationScrollRequest = SettingsImageNavigationScrollRequest(
            targetPath: matchingImageURL.path,
            id: UUID(),
            alignsToTop: false
        )
        self.pendingImageRenameDestinationURL = nil
    }

    private func selectPreviewImageForNavigation(
        _ imageURL: URL,
        alignsToTop: Bool = false,
        forcesScroll: Bool = false
    ) {
        let hasPreviewChanged = previewImageURL?.path != imageURL.path
        guard hasPreviewChanged || forcesScroll else { return }

        selectPreviewImage(imageURL, updatesScrollPosition: false)
        if !isPad {
            isIPhoneImagePreviewPresented = true
        }
        imageNavigationScrollRequest = SettingsImageNavigationScrollRequest(
            targetPath: imageURL.path,
            id: UUID(),
            alignsToTop: alignsToTop
        )
    }

    private func selectPDFForNavigation(
        _ pdfURL: URL,
        alignsToTop: Bool = false
    ) {
        guard let matchingPDFURL = availablePDFURLs.first(where: {
            $0.standardizedFileURL == pdfURL.standardizedFileURL
        }) else {
            return
        }

        selectPDF(matchingPDFURL)
        pdfNavigationScrollRequest = SettingsPDFNavigationScrollRequest(
            targetPath: matchingPDFURL.path,
            id: UUID(),
            alignsToTop: alignsToTop
        )
    }

    private func selectDocumentForNavigation(
        _ fileURL: URL,
        alignsToTop: Bool = false
    ) {
        guard let matchingURL = navigationFileURLs.first(where: {
            $0.standardizedFileURL == fileURL.standardizedFileURL
        }) else {
            return
        }

        switch listMode {
        case .files:
            previewScreenDocument(matchingURL)
        case .text:
            selectTextFileForEditing(matchingURL)
        case .markdown:
            selectMarkdownFileForEditing(matchingURL)
        default:
            return
        }

        guard loadedDocumentURL?.standardizedFileURL == matchingURL.standardizedFileURL else {
            return
        }

        let scrollRequest = SettingsDocumentNavigationScrollRequest(
            targetPath: matchingURL.path,
            id: UUID(),
            alignsToTop: alignsToTop
        )
        documentNavigationScrollRequest = scrollRequest
    }

    private func restorePreviewFromAppliedBackground() {
        selectPreviewImage(selectedImageURL, cancelsPendingRestore: false)
    }

    private var isCurrentDocumentAvailableForImagePreviewRestoration: Bool {
        documentDirectorySnapshot.contains { $0.lastPathComponent == selectedDocumentName }
    }

    private func beginImagePreviewRestoration() {
        isImagePreviewRestorePending = true
        restorePendingImagePreviewIfPossible()
    }

    private func restorePendingImagePreviewIfPossible() {
        guard isImagePreviewRestorePending,
              isCurrentDocumentAvailableForImagePreviewRestoration else {
            return
        }

        restorePreviewFromAppliedBackground()
        isImagePreviewRestorePending = false
    }

    private func settingsBluePlaceholderButton(_ title: String) -> some View {
        Button(title) { }
            .simultaneousGesture(TapGesture().onEnded {  })
            .buttonStyle(.plain)
            .font(.headline)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.blue)
            .clipShape(.rect(cornerRadius: 18))
    }

    private var simplifiedConnectionStatus: String {
        if ble.isConnected {
            return "connected"
        }

        let status = ble.connectionText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if status.hasPrefix("connecting") || status.contains("discovering") {
            return "connecting..."
        }

        return "disconnected"
    }

    private var keyboardSettingsContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            customKeyboardTimingSection
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var combinedBottomPanelSection: some View {
		VStack(spacing:0) {
			HStack(alignment: .top, spacing: 20) {
				availableDevicesContent()
					.frame(maxWidth: .infinity, alignment: .topLeading)

				keyboardSettingsContent
					.frame(maxWidth: .infinity, alignment: .topLeading)
			}
			
                if isPad {
                    Spacer()
                        HStack(alignment: .top, spacing: 20) {
                            Spacer()
                            Button {
                                
                                presentDeleteAllDataConfirmation()
                            } label: {
                                Text("delete all data")
                                    .frame(width: 150, height:60)
                                .padding(.all,5)
                                .foregroundColor(Color.white)
                                .background(Color.red.opacity(0.5))
                                .cornerRadius(5)
                                .overlay(
                                    RoundedRectangle(cornerRadius:5)
                                        .stroke(Color.white, lineWidth:1)
                                )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
			}
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding()
        .background(Color.black)
        .overlay {
            if isPad {
                Rectangle()
                    .strokeBorder(Color.white, lineWidth: 1)
            } else {
                Rectangle()
                    .stroke(Color.white, lineWidth: 1)
            }
        }
        .clipShape(.rect(cornerRadius: 0))
    }

    private var documentTableSection: some View {
        let screenFiles = availableDocumentURLs
        let activeScreenURL = screenFiles.first {
            $0.lastPathComponent == selectedDocumentName
        }

        return SettingsDocumentTableSection(
            listMode: settingsDocumentTableListMode,
            documentFiles: screenFiles,
            activeScreenURL: activeScreenURL,
            loadedDocumentURL: loadedDocumentURL,
            selectedScreenSelectionPath: screenSelectionPathForTable,
            textURLs: availableTextURLs,
            selectedTextSelectionPath: $selectedTextSelectionPath,
            markdownURLs: availableMarkdownURLs,
            selectedMarkdownSelectionPath: $selectedMarkdownSelectionPath,
            imageURLs: availableImageURLs,
            previewedImageURL: previewImageURL,
            appliedImageURL: selectedImageURL,
            backgroundChangeFeedbackID: backgroundChangeFeedbackID,
            soundURLs: availableSoundURLs,
            selectedSoundURL: selectedSoundURL,
            pdfURLs: availablePDFURLs,
            selectedPDFURL: selectedPDFURL,
            templateURLs: templateURLs,
            selectedTemplateURL: selectedTemplateURL,
            templateDescription: !isPad && isIPhoneTemplatePreviewPresented
                ? nil
                : templateDescriptionState?.displayText,
            allFileURLs: availableAllFileURLs,
            fileScrollPositionID: fileScrollPositionID,
            textScrollPositionID: textScrollPositionID,
            markdownScrollPositionID: markdownScrollPositionID,
            imageScrollPositionID: imageScrollPositionID,
            imageNavigationScrollRequest: $imageNavigationScrollRequest,
            pdfNavigationScrollRequest: $pdfNavigationScrollRequest,
            documentNavigationScrollRequest: $documentNavigationScrollRequest,
            soundScrollPositionID: soundScrollPositionID,
            pdfScrollPositionID: pdfScrollPositionID,
            templateScrollPositionID: templateScrollPositionID,
            allScrollPositionID: allScrollPositionID,
            refreshFiles: refreshSettingsFileCollections,
            canDeleteDocuments: canDeleteDocuments,
            loadFunctionKeys: handleSettingsDocumentSelection,
            previewScreenDocument: { previewScreenDocument($0) },
            loadTextFile: { selectTextFileForEditing($0) },
            loadMarkdownFile: { selectMarkdownFileForEditing($0) },
            deleteDocument: deleteDocument,
            duplicateDocument: duplicateDocument,
            deleteTextFile: deleteTextFile,
            deleteMarkdownFile: deleteMarkdownFile,
            previewImage: { imageURL in
                isImagePreviewRestorePending = false
                previewImageURL = imageURL
                isIPhoneImagePreviewPresented = !isPad
            },
            applyImageBackground: applySettingsBackground,
            deleteImage: deleteImage,
            selectSound: { soundURL in
                if !isPad {
                    isIPhoneSoundPlayerPresented = true
                }
                selectSound(soundURL)
            },
            deleteSound: deleteSound,
            selectPDF: selectPDF,
            deletePDF: deletePDF,
            deleteAllFile: deleteAllFile,
            selectTemplate: { selectTemplateForDescription($0) },
            applyTemplate: prepareTemplateApplication,
            deleteTemplate: deleteTemplate,
            showsOuterBorder: isPad
        )
        .id(importRefreshID)
        .overlay(alignment: .top) {
            if let settingsFeedbackMessage {
                Text(settingsFeedbackMessage)
                    .font(.subheadline)
                    .foregroundStyle(.green)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 6)
                    .background(
                        Color.black.opacity(0.9),
                        in: .rect(cornerRadius: 10)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(.white, lineWidth: 1)
                    }
                    .padding(.top, 8)
                    .allowsHitTesting(false)
            }
        }
        .alert(
            "Apply Template?",
            isPresented: $isTemplateApplicationAlertPresented
        ) {
            Button("Cancel", role: .cancel) {
                pendingTemplateApplication = nil
            }
            Button("Apply", role: .destructive) {
                applyPendingTemplate()
            }
        } message: {
            Text(templateApplicationMessage)
        }
    }

    private var templateApplicationMessage: String {
        guard let pendingTemplateApplication else { return "" }

        var lines = [
            "Template: \(pendingTemplateApplication.templateName)",
            "Target: \(pendingTemplateApplication.targetName)"
        ]
        lines.append("This will replace the target screen's buttons and configuration.")
        return lines.joined(separator: "\n\n")
    }

    private func selectTemplateForDescription(
        _ templateURL: URL,
        presentsIPhonePreview: Bool = true
    ) {
        let normalizedTemplateURL = templateURL.standardizedFileURL
        selectedTemplateSelectionPath = normalizedTemplateURL.path
        if !isPad, presentsIPhonePreview {
            isIPhoneTemplatePreviewPresented = true
        }

        do {
            let templateData = try Data(contentsOf: normalizedTemplateURL)
            guard let templateContents = String(data: templateData, encoding: .utf8) else {
                throw TemplateUpdateError.invalidTemplateUTF8(normalizedTemplateURL)
            }
            let configuration = try loadTemplateConfiguration(for: normalizedTemplateURL)
            let description = configuration.description?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let description, !description.isEmpty {
                templateDescriptionState = .description(description)
            } else {
                templateDescriptionState = .noDescription
            }
            templateViewerContents = templateContents
            templateViewerDescription = description ?? ""
            templateViewerContentsScrollResetID = UUID()
            templateViewerDescriptionScrollResetID = UUID()
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE VIEWER LOADED template=\(normalizedTemplateURL.lastPathComponent)")
        } catch {
            templateDescriptionState = .unavailable
            let message = error.localizedDescription
            templateViewerContents = "Template unavailable\n\(message)"
            templateViewerDescription = "Description unavailable\n\(message)"
            templateViewerContentsScrollResetID = UUID()
            templateViewerDescriptionScrollResetID = UUID()
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE VIEWER LOAD FAILED template=\(normalizedTemplateURL.lastPathComponent) error=\(message)")
        }
    }

    private func clearTemplateSelection() {
        selectedTemplateSelectionPath = nil
        templateDescriptionState = nil
        templateViewerContents = "Select a template to view its contents."
        templateViewerDescription = "Select a template to view its description."
        templateViewerContentsScrollResetID = UUID()
        templateViewerDescriptionScrollResetID = UUID()
    }

    @discardableResult
    private func prepareTemplateEditingSession(for templateURL: URL) -> Bool {
        templateEditingLoadError = nil
        templateEditingSaveError = nil

        let normalizedTemplateURL = templateURL.standardizedFileURL
        guard templateURLs.contains(where: {
            $0.standardizedFileURL == normalizedTemplateURL
        }) else {
            let message = "The selected template is no longer available."
            templateEditingLoadError = message
            presentDocumentSaveAlert(title: "Template Could Not Be Opened", message: message)
            return false
        }

        guard FileManager.default.fileExists(atPath: normalizedTemplateURL.path) else {
            let message = TemplateUpdateError.templateNotFound(normalizedTemplateURL).localizedDescription
            templateEditingLoadError = message
            presentDocumentSaveAlert(title: "Template Could Not Be Opened", message: message)
            return false
        }

        let configurationURL = templateConfigURL(forTemplateDocumentURL: normalizedTemplateURL)
        do {
            let templateData = try Data(contentsOf: normalizedTemplateURL)
            guard let templateContents = String(data: templateData, encoding: .utf8) else {
                throw TemplateUpdateError.invalidTemplateUTF8(normalizedTemplateURL)
            }
            let configurationData = try Data(contentsOf: configurationURL)
            let configuration = try loadTemplateConfiguration(for: normalizedTemplateURL)
            let storedDescription = configuration.description ?? ""
            let description = storedDescription
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
                ? ""
                : storedDescription

            templateEditingSession = TemplateEditingSession(
                templateURL: normalizedTemplateURL,
                originalTemplateData: templateData,
                originalConfigurationData: configurationData,
                originalTemplateContents: templateContents,
                originalDescription: description,
                templateContentsDraft: templateContents,
                descriptionDraft: description
            )
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDIT SESSION INITIALIZED template=\(normalizedTemplateURL.lastPathComponent)")
            return true
        } catch {
            let message = error.localizedDescription
            templateEditingLoadError = message
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDIT SESSION LOAD FAILED template=\(normalizedTemplateURL.lastPathComponent) error=\(message)")
            presentDocumentSaveAlert(title: "Template Could Not Be Opened", message: message)
            return false
        }
    }

    @discardableResult
    private func saveTemplateEditingSession(
        proposedGrid: ScreenConfig.Grid? = nil
    ) -> Bool {
        guard let session = templateEditingSession, session.isValid else {
            let message = "There is no valid template editing session to save."
            templateEditingSaveError = message
            presentDocumentSaveAlert(title: "Template Could Not Be Saved", message: message)
            return false
        }

        let normalizedTemplateURL = session.templateURL.standardizedFileURL
        guard selectedTemplateURL?.standardizedFileURL == normalizedTemplateURL else {
            let message = "The selected template changed while this template was being edited."
            templateEditingSaveError = message
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDIT SAVE REJECTED selectionMismatch template=\(normalizedTemplateURL.lastPathComponent)")
            presentDocumentSaveAlert(title: "Template Could Not Be Saved", message: message)
            return false
        }
        guard templateURLs.contains(where: {
            $0.standardizedFileURL == normalizedTemplateURL
        }) else {
            let message = "The template being edited is no longer available."
            templateEditingSaveError = message
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDIT SAVE REJECTED unavailable template=\(normalizedTemplateURL.lastPathComponent)")
            presentDocumentSaveAlert(title: "Template Could Not Be Saved", message: message)
            return false
        }

        templateEditingSaveError = nil
        print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDIT SAVE BEGIN template=\(normalizedTemplateURL.lastPathComponent)")
        do {
            _ = try updateTemplateDocument(
                at: normalizedTemplateURL,
                expectedTemplateData: session.originalTemplateData,
                expectedConfigurationData: session.originalConfigurationData,
                templateContents: session.templateContentsDraft,
                description: session.descriptionDraft,
                maximumButtonCount: maxFunctionKeyCount,
                effectiveButtonLineCount: effectiveTemplateButtonLineCount,
                proposedGrid: proposedGrid
            )

            let savedTemplateData = try Data(contentsOf: normalizedTemplateURL)
            guard let savedTemplateContents = String(data: savedTemplateData, encoding: .utf8) else {
                throw TemplateUpdateError.invalidTemplateUTF8(normalizedTemplateURL)
            }
            let configurationURL = templateConfigURL(forTemplateDocumentURL: normalizedTemplateURL)
            let savedConfigurationData = try Data(contentsOf: configurationURL)
            let savedConfiguration = try loadTemplateConfiguration(for: normalizedTemplateURL)

            templateEditingSession = TemplateEditingSession(
                templateURL: normalizedTemplateURL,
                originalTemplateData: savedTemplateData,
                originalConfigurationData: savedConfigurationData,
                originalTemplateContents: savedTemplateContents,
                originalDescription: savedConfiguration.description ?? "",
                templateContentsDraft: savedTemplateContents,
                descriptionDraft: savedConfiguration.description ?? "",
                isSaved: true
            )
            selectedTemplateSelectionPath = normalizedTemplateURL.path
            let savedDescription = savedConfiguration.description ?? ""
            let trimmedSavedDescription = savedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            templateDescriptionState = trimmedSavedDescription.isEmpty
                ? .noDescription
                : .description(savedDescription)
            templateViewerContents = savedTemplateContents
            templateViewerDescription = savedDescription
            templateViewerContentsScrollResetID = UUID()
            templateViewerDescriptionScrollResetID = UUID()
            refreshTemplateFiles()
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDIT SAVE SUCCEEDED template=\(normalizedTemplateURL.lastPathComponent)")
            return true
        } catch {
            let message = error.localizedDescription
            templateEditingSaveError = message
            print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE EDIT SAVE FAILED template=\(normalizedTemplateURL.lastPathComponent) error=\(message)")
            presentDocumentSaveAlert(title: "Template Could Not Be Saved", message: message)
            return false
        }
    }

    private func effectiveTemplateButtonLineCount(_ contents: String) -> Int {
        contents
            .components(separatedBy: CharacterSet.newlines.union(.init(charactersIn: "\t")))
            .filter { line in
                let normalizedLine = line.replacingOccurrences(of: "\r", with: "")
                let trimmedLine = normalizedLine.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmedLine.isEmpty && !trimmedLine.hasPrefix("//")
            }
            .count
    }

    private func pendingTemplateGridExpansionIfNeeded() -> PendingTemplateGridExpansion? {
        guard let session = templateEditingSession,
              let configuration = try? JSONDecoder().decode(
                TemplateConfiguration.self,
                from: session.originalConfigurationData
              ) else {
            return nil
        }

        let columns = configuration.screenConfig.grid.columns
        let rows = configuration.screenConfig.grid.rows
        guard let capacity = templateGridCapacity(columns: columns, rows: rows) else {
            return nil
        }

        let buttonCount = effectiveTemplateButtonLineCount(session.templateContentsDraft)
        guard buttonCount > capacity else {
            return nil
        }

        return PendingTemplateGridExpansion(
            templateURL: session.templateURL,
            originalTemplateData: session.originalTemplateData,
            originalConfigurationData: session.originalConfigurationData,
            buttonCount: buttonCount,
            currentColumns: columns,
            currentRows: rows,
            rowCandidate: expandedTemplateGrid(
                buttonCount: buttonCount,
                columns: columns,
                rows: rows,
                direction: .rows
            ),
            columnCandidate: expandedTemplateGrid(
                buttonCount: buttonCount,
                columns: columns,
                rows: rows,
                direction: .columns
            )
        )
    }

    private func saveTemplateEditingSessionAfterGridExpansion(
        _ expansion: PendingTemplateGridExpansion,
        direction: TemplateGridExpansionDirection
    ) {
        guard !isTemplateEditorSaveInProgress,
              let session = templateEditingSession,
              session.templateURL.standardizedFileURL == expansion.templateURL.standardizedFileURL,
              session.originalTemplateData == expansion.originalTemplateData,
              session.originalConfigurationData == expansion.originalConfigurationData else {
            pendingTemplateGridExpansion = nil
            return
        }

        let candidateGrid: ScreenConfig.Grid?
        switch direction {
        case .rows:
            candidateGrid = expansion.rowCandidate
        case .columns:
            candidateGrid = expansion.columnCandidate
        }
        guard let candidateGrid else {
            pendingTemplateGridExpansion = nil
            return
        }

        pendingTemplateGridExpansion = nil
        isTemplateEditorSaveInProgress = true
        defer { isTemplateEditorSaveInProgress = false }

        print("🐞 \(ISO8601DateFormatter().string(from: Date())) TEMPLATE GRID EXPANSION SELECTED template=\(expansion.templateURL.lastPathComponent) direction=\(direction.diagnosticName) proposed=\(candidateGrid.columns)x\(candidateGrid.rows)")
        guard saveTemplateEditingSession(proposedGrid: candidateGrid) else {
            return
        }

        dismissDedicatedTemplateEditor()
    }

    private func expandedTemplateGrid(
        buttonCount: Int,
        columns: Int,
        rows: Int,
        direction: TemplateGridExpansionDirection
    ) -> ScreenConfig.Grid? {
        guard buttonCount > 0,
              buttonCount <= maxFunctionKeyCount,
              (1...maxGridDimension).contains(columns),
              (1...maxGridDimension).contains(rows) else {
            return nil
        }

        switch direction {
        case .rows:
            let requiredRows = maximumRequiredTemplateDimension(
                buttonCount: buttonCount,
                fixedDimension: columns,
                currentDimension: rows
            )
            guard requiredRows <= maxGridDimension,
                  templateGridCapacity(columns: columns, rows: requiredRows) != nil else {
                return nil
            }
            return ScreenConfig.Grid(rows: requiredRows, columns: columns)
        case .columns:
            let requiredColumns = maximumRequiredTemplateDimension(
                buttonCount: buttonCount,
                fixedDimension: rows,
                currentDimension: columns
            )
            guard requiredColumns <= maxGridDimension,
                  templateGridCapacity(columns: requiredColumns, rows: rows) != nil else {
                return nil
            }
            return ScreenConfig.Grid(rows: rows, columns: requiredColumns)
        }
    }

    private func maximumRequiredTemplateDimension(
        buttonCount: Int,
        fixedDimension: Int,
        currentDimension: Int
    ) -> Int {
        guard fixedDimension > 0 else { return Int.max }

        let quotient = buttonCount / fixedDimension
        let remainder = buttonCount % fixedDimension
        let requiredDimension = quotient + (remainder == 0 ? 0 : 1)
        return max(currentDimension, requiredDimension)
    }

    private func templateGridCapacity(columns: Int, rows: Int) -> Int? {
        guard columns > 0, rows > 0 else { return nil }

        let (capacity, overflow) = columns.multipliedReportingOverflow(by: rows)
        guard !overflow,
              capacity <= maxFunctionKeyCount else {
            return nil
        }
        return capacity
    }

    private func deleteTemplate(_ templateURL: URL) {
        do {
            try deleteTemplateDocument(at: templateURL)
            refreshTemplateFiles()
        } catch {
            refreshTemplateFiles()
            let title: String
            if case .rollbackFailed = error as? TemplateDeletionError {
                title = "Critical Template Deletion Error"
            } else {
                title = "Template Could Not Be Deleted"
            }
            presentDocumentSaveAlert(title: title, message: error.localizedDescription)
        }
    }

    private func prepareTemplateApplication(_ templateURL: URL) {
        do {
            let values = try templateURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else {
                throw TemplateConfigurationError.templateDocumentNotFound(templateURL)
            }
            _ = try loadTemplateConfiguration(for: templateURL)
            guard let targetURL = selectedDocumentFileURL,
                  targetURL.lastPathComponent == selectedDocumentName,
                  isScreenDocumentURL(targetURL),
                  FileManager.default.fileExists(atPath: targetURL.path) else {
                throw TemplateApplicationError.targetNotFound(
                    selectedDocumentFileURL ?? URL(fileURLWithPath: selectedDocumentName)
                )
            }
            let targetValues = try targetURL.resourceValues(forKeys: [.isRegularFileKey])
            guard targetValues.isRegularFile == true else {
                throw TemplateApplicationError.targetIsNotRegularFile(targetURL)
            }

            let saveResult = saveCurrentDocumentText()
            switch saveResult {
            case .unchanged, .saved, .reloadedFromDisk:
                break
            case .missing:
                presentDocumentSaveAlert(for: .missing)
                return
            case .conflict, .failed:
                return
            }

            pendingTemplateApplication = PendingTemplateApplication(
                templateURL: templateURL,
                templateName: templateURL.lastPathComponent,
                targetName: selectedDocumentName
            )
            isTemplateApplicationAlertPresented = true
        } catch {
            presentDocumentSaveAlert(
                title: "Template Could Not Be Opened",
                message: error.localizedDescription
            )
        }
    }

    private func applyPendingTemplate() {
        guard let pendingApplication = pendingTemplateApplication else { return }
        pendingTemplateApplication = nil

        guard selectedDocumentName == pendingApplication.targetName else {
            presentDocumentSaveAlert(
                title: "Template Could Not Be Applied",
                message: TemplateApplicationError.targetSelectionChanged(
                    expected: pendingApplication.targetName,
                    actual: selectedDocumentName
                ).localizedDescription
            )
            return
        }

        do {
            _ = try applyTemplate(
                pendingApplication.templateURL,
                pendingApplication.targetName
            )
            loadSelectedDocumentText()
            showSettingsFeedback("Template applied")
        } catch {
            let title: String
            if case .rollbackFailed = error as? TemplateApplicationError {
                title = "Critical Template Error"
            } else {
                title = "Template Could Not Be Applied"
            }
            presentDocumentSaveAlert(title: title, message: error.localizedDescription)
        }
    }

    private func showSettingsFeedback(_ message: String) {
        settingsFeedbackTask?.cancel()
        settingsFeedbackMessage = message
        settingsFeedbackTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            settingsFeedbackMessage = nil
        }
    }

    private func handleSettingsDocumentSelection(_ fileURL: URL) {
        loadFunctionKeys(fileURL)
    }

    private var settingsDocumentTableListMode: SettingsDocumentTableSection.ListMode {
        switch listMode {
        case .files:
            return .files
        case .text:
            return .text
        case .images:
            return .images
        case .markdown:
            return .markdown
        case .sounds:
            return .sounds
        case .pdfs:
            return .pdfs
        case .templates:
            return .templates
        case .all:
            return .all
        }
    }

    private var customKeyboardTimingSection: some View {
        SettingsKeyboardTimingSection(
            timingLabelWidth: timingLabelWidth,
            keyboardTimingOnMs: $keyboardTimingOnMs,
            keyboardTimingOffMs: $keyboardTimingOffMs,
            speechRecognitionAutoOffMinutes: $speechRecognitionAutoOffMinutes,
            opacitySliderValue: imageOpacitySliderBinding,
            documentEditorFontSize: $documentEditorFontSize,
            templateViewerFontSize: templateViewerFontSizeBinding,
            imageControlButtons: AnyView(imageControlButtons),
            navigationControlsTitle: navigationControlsTitle,
            isNavigationControlsActive: isFileNavigationControlsActive,
            isImageControlsActive: isBackgroundImageControlsActive,
            isDocumentEditorControlsActive: isDocumentEditorListActive,
            isTemplateViewerControlsActive: !isPad && isTemplatesListActive,
            onImageOpacityEditingChanged: handleImageOpacityEditingChanged,
            isMacMode: isMacKeyboardTestMode,
            isTimingControlsEnabled: isCustomKeyboardTimingEnabled,
            isTestEnabled: isMacKeyboardTestMode
                ? macConnection.canSend
                : isCustomKeyboardTimingEnabled,
            onSetAndTest: {
                guard !isMacKeyboardTestMode else {
                    guard macConnection.canSend else { return }
                    _ = macConnection.sendKeyboardTokens(
                        ["Hello World! ABC abc 123 456 aa BB 11 !! ?? -- .."]
                    )
                    return
                }

                guard ble.isConnected else { return }
                sendKeyboardTimingCommand()
                ble.sendString("Hello World! ABC abc 123 456 aa BB 11 !! ?? -- ..")
            }
        )
    }

    private var isMacKeyboardTestMode: Bool {
        OutputMode(persistedValue: outputModeRawValue) == .mac
    }

    private var isCustomKeyboardTimingEnabled: Bool {
        !isMacKeyboardTestMode && ble.isConnected
    }

    private func presentDeleteAllDataConfirmation() {
        isDeleteAllDataConfirmationPresented = true
    }

    private func sliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(alignment: .sliderTrackCenter, spacing: 4) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
                .frame(width: timingLabelWidth, alignment: .trailing)
                .alignmentGuide(.sliderTrackCenter) { dimensions in
                    dimensions[VerticalAlignment.center]
                }

            Button {
                
                value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1)
            } label: {
                Image(systemName: "triangle.fill")
						.font(.system(size: 26))
						.rotationEffect(.degrees(-90))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(value.wrappedValue <= range.lowerBound)
            .alignmentGuide(.sliderTrackCenter) { dimensions in
                dimensions[VerticalAlignment.center]
            }

            VStack(spacing: -10) {
                Text("\(Int(value.wrappedValue)) ms")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)

                Slider(value: value, in: range, step: 10)
                    .tint(.white)
                    .alignmentGuide(.sliderTrackCenter) { dimensions in
                        dimensions[VerticalAlignment.center]
                    }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)

            Button {
                
                value.wrappedValue = min(range.upperBound, value.wrappedValue + 1)
            } label: {
                Image(systemName: "triangle.fill")
						.font(.system(size: 26))
						.rotationEffect(.degrees(90))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(value.wrappedValue >= range.upperBound)
            .alignmentGuide(.sliderTrackCenter) { dimensions in
                dimensions[VerticalAlignment.center]
            }
        }
    }

    private var speechRecognitionAutoOffRow: some View {
        HStack(alignment: .sliderTrackCenter, spacing: 4) {
            Text("rec off")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: timingLabelWidth, alignment: .trailing)
                .alignmentGuide(.sliderTrackCenter) { dimensions in
                    dimensions[VerticalAlignment.center]
                }

            Button {
                
                speechRecognitionAutoOffMinutes = max(1, speechRecognitionAutoOffMinutes - 1)
            } label: {
                Image(systemName: "triangle.fill")
                    .font(.system(size: 26))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(speechRecognitionAutoOffMinutes <= 1)
            .alignmentGuide(.sliderTrackCenter) { dimensions in
                dimensions[VerticalAlignment.center]
            }

            VStack(spacing: -10) {
                Text(speechRecognitionAutoOffDisplayText)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)

                Slider(
                    value: Binding(
                        get: { Double(speechRecognitionAutoOffMinutes) },
                        set: { speechRecognitionAutoOffMinutes = Int($0.rounded()) }
                    ),
                    in: 1...Double(maximumSpeechRecognitionAutoOffMinutes),
                    step: 1
                )
                .tint(.white)
                .alignmentGuide(.sliderTrackCenter) { dimensions in
                    dimensions[VerticalAlignment.center]
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)

            Button {
                
                speechRecognitionAutoOffMinutes = min(maximumSpeechRecognitionAutoOffMinutes, speechRecognitionAutoOffMinutes + 1)
            } label: {
                Image(systemName: "triangle.fill")
                    .font(.system(size: 26))
                    .rotationEffect(.degrees(90))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(speechRecognitionAutoOffMinutes >= maximumSpeechRecognitionAutoOffMinutes)
            .alignmentGuide(.sliderTrackCenter) { dimensions in
                dimensions[VerticalAlignment.center]
            }
        }
    }

    private var speechRecognitionAutoOffDisplayText: String {
        speechRecognitionAutoOffMinutes >= maximumSpeechRecognitionAutoOffMinutes
            ? "Never"
            : "\(speechRecognitionAutoOffMinutes) min"
    }

    private func documentRow(for fileURL: URL) -> some View {
        let isSelected = selectedDocumentName == fileURL.lastPathComponent

        return Button {
            
            loadFunctionKeys(fileURL)
        } label: {
            HStack {
                Text(fileURL.lastPathComponent)
                    .fontWeight(isSelected ? .bold : .regular)
                    .foregroundStyle(isSelected ? Color.green : .white)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer()
            }
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Color.black)
            .overlay {
                Rectangle()
                    .fill(Color.gray.opacity(0.6))
                    .frame(height: 1)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                duplicateDocument(fileURL)
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            .tint(.blue)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            if canDeleteDocuments {
                Button(role: .destructive) {
                    deleteDocument(fileURL)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func loadSelectedDocumentText() {
        isLoadingDocumentText = true
        defer { isLoadingDocumentText = false }

        let fileURL: URL?
        switch listMode {
        case .text:
            fileURL = selectedTextFileURL
        case .markdown:
            fileURL = selectedMarkdownFileURL
        default:
            fileURL = selectedDocumentFileURL
        }

        guard let fileURL else {
            documentEditorText = ""
            savedDocumentEditorText = ""
            loadedDocumentName = ""
            loadedDocumentURL = nil
            blockedDocumentSaveResult = nil
            return
        }

        do {
            let loadedText = try String(contentsOf: fileURL, encoding: .utf8)
            documentEditorText = loadedText
            savedDocumentEditorText = loadedText
            loadedDocumentName = fileURL.lastPathComponent
            loadedDocumentURL = fileURL
            blockedDocumentSaveResult = nil
            documentNameDraft = currentTitleDisplayName
        } catch {
            presentDocumentSaveAlert(
                title: "File Could Not Be Opened",
                message: "The file could not be read. The current editor contents have been preserved."
            )
        }
    }

    private func previewScreenDocument(_ fileURL: URL) {
        guard saveCurrentDocumentText().allowsDocumentTransition else {
            return
        }

        isLoadingDocumentText = true
        defer { isLoadingDocumentText = false }

        do {
            let loadedText = try String(contentsOf: fileURL, encoding: .utf8)
            selectedScreenSelectionPath = fileURL.path
            documentEditorText = loadedText
            savedDocumentEditorText = loadedText
            loadedDocumentName = fileURL.lastPathComponent
            loadedDocumentURL = fileURL
            blockedDocumentSaveResult = nil
            documentNameDraft = fileURL.deletingPathExtension().lastPathComponent
            if !isPad {
                isIPhoneDocumentEditorPresented = true
            }
        } catch {
            presentDocumentSaveAlert(
                title: "File Could Not Be Opened",
                message: "The file could not be read. The current editor contents have been preserved."
            )
        }
    }

    private func selectTextFileForEditing(_ fileURL: URL) {
        guard saveCurrentDocumentText().allowsDocumentTransition else {
            return
        }

        loadTextFile(fileURL)
        guard loadedDocumentURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            return
        }

        if !isPad {
            isIPhoneDocumentEditorPresented = true
        }
    }

    private func selectMarkdownFileForEditing(_ fileURL: URL) {
        loadMarkdownFile(fileURL)
        guard loadedDocumentURL?.standardizedFileURL == fileURL.standardizedFileURL else {
            return
        }

        if !isPad {
            isIPhoneDocumentEditorPresented = true
        }
    }

    private func loadTextFile(_ fileURL: URL) {
        selectedTextSelectionPath = fileURL.path
        isLoadingDocumentText = true
        defer { isLoadingDocumentText = false }

        do {
            let loadedText = try String(contentsOf: fileURL, encoding: .utf8)
            documentEditorText = loadedText
            savedDocumentEditorText = loadedText
            loadedDocumentName = fileURL.lastPathComponent
            loadedDocumentURL = fileURL
            blockedDocumentSaveResult = nil
            documentNameDraft = currentTitleDisplayName
        } catch {
            presentDocumentSaveAlert(
                title: "File Could Not Be Opened",
                message: "The file could not be read. The current editor contents have been preserved."
            )
        }
    }

    private func loadMarkdownFile(_ fileURL: URL) {
        guard saveCurrentDocumentText().allowsDocumentTransition else {
            return
        }

        selectedMarkdownSelectionPath = fileURL.path
        isLoadingDocumentText = true
        defer { isLoadingDocumentText = false }

        do {
            let loadedText = try String(contentsOf: fileURL, encoding: .utf8)
            documentEditorText = loadedText
            savedDocumentEditorText = loadedText
            loadedDocumentName = fileURL.lastPathComponent
            loadedDocumentURL = fileURL
            blockedDocumentSaveResult = nil
            documentNameDraft = currentTitleDisplayName
        } catch {
            presentDocumentSaveAlert(
                title: "File Could Not Be Opened",
                message: "The file could not be read. The current editor contents have been preserved."
            )
        }
    }

    @discardableResult
    private func saveSelectedDocumentText() -> DocumentSaveResult {
        guard let fileURL = selectedDocumentFileURL else {
            return .failed
        }

        return saveDocumentText(documentEditorText, to: fileURL)
    }

    @discardableResult
    private func saveCurrentDocumentText() -> DocumentSaveResult {
        guard !loadedDocumentName.isEmpty,
              let fileURL = fileURLForLoadedDocumentName() else {
            return .unchanged
        }

        return saveDocumentText(documentEditorText, to: fileURL)
    }

    @discardableResult
    private func saveCurrentDocumentText(_ text: String) -> DocumentSaveResult {
        guard !loadedDocumentName.isEmpty,
              let fileURL = fileURLForLoadedDocumentName() else {
            return .unchanged
        }

        return saveDocumentText(text, to: fileURL)
    }

    private func fileURLForLoadedDocumentName() -> URL? {
        guard loadedDocumentURL?.lastPathComponent == loadedDocumentName else {
            return nil
        }

        return loadedDocumentURL
    }

    private func saveAndReturnToMain(using text: String? = nil) {
        let textToSave = text ?? documentEditorText
        if let text {
            documentEditorText = text
        }

        let saveResult = saveCurrentDocumentText(textToSave)
        guard saveResult.allowsDocumentTransition else {
            return
        }

        do {
            guard try hasScreenDocumentsOnDisk() else {
                presentDocumentSaveAlert(
                    title: "No Screens Available",
                    message: "Please create a new screen or import a screen before going to Main."
                )
                return
            }
        } catch {
            presentDocumentSaveAlert(
                title: "File Could Not Be Saved",
                message: "The Documents folder could not be accessed. Please try again."
            )
            return
        }

        stopSoundPreviewPlayback()
        returnToMain()
    }

    private func hasScreenDocumentsOnDisk() throws -> Bool {
        guard let directoryURL = currentDocumentsDirectoryURL else {
            throw CocoaError(.fileReadUnknown)
        }

        let fileURLs = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        let regularFileURLs = try fileURLs.filter { fileURL in
            try fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        }

        return !preferredScreenDocumentURLs(from: regularFileURLs).isEmpty
    }

    private func clearLoadedDocumentAfterConfirmedDeletion() {
        let deletedDocumentName = loadedDocumentName
        let deletedDocumentDisplayName = URL(fileURLWithPath: deletedDocumentName)
            .deletingPathExtension()
            .lastPathComponent

        isLoadingDocumentText = true
        loadedDocumentName = ""
        loadedDocumentURL = nil
        blockedDocumentSaveResult = nil
        savedDocumentEditorText = ""
        documentEditorText = ""
        if documentNameDraft == deletedDocumentName || documentNameDraft == deletedDocumentDisplayName {
            documentNameDraft = ""
        }
        isLoadingDocumentText = false
    }

    private func isConfirmedMissingDocument(at fileURL: URL) throws -> Bool {
        do {
            _ = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            return false
        } catch {
            guard isConfirmedMissingDocument(
                error,
                at: fileURL,
                stage: "resource check"
            ) else {
                throw error
            }

            return true
        }
    }

    private func isConfirmedMissingDocument(
        _ error: Error,
        at fileURL: URL,
        stage: String
    ) -> Bool {
        let fileError = error as NSError
        if isMissingFileError(fileError) {
            logDocumentFileError(fileError, stage: stage, fileURL: fileURL, classification: "confirmed missing")
            return true
        }

        let parentDirectoryURL = fileURL.deletingLastPathComponent()
        guard let directoryContents = try? FileManager.default.contentsOfDirectory(
            at: parentDirectoryURL,
            includingPropertiesForKeys: nil
        ) else {
            logDocumentFileError(fileError, stage: stage, fileURL: fileURL, classification: "genuine failure")
            return false
        }

        let targetURL = fileURL.standardizedFileURL
        let documentExists = directoryContents.contains { $0.standardizedFileURL == targetURL }
        let classification = documentExists ? "genuine failure" : "confirmed missing"
        logDocumentFileError(fileError, stage: stage, fileURL: fileURL, classification: classification)
        return !documentExists
    }

    private func isMissingFileError(_ error: NSError) -> Bool {
        let missingCocoaErrorCodes = [
            CocoaError.Code.fileNoSuchFile.rawValue,
            CocoaError.Code.fileReadNoSuchFile.rawValue
        ]
        if error.domain == NSCocoaErrorDomain,
           missingCocoaErrorCodes.contains(error.code) {
            return true
        }

        if error.domain == NSPOSIXErrorDomain, error.code == ENOENT {
            return true
        }

        if let underlyingError = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isMissingFileError(underlyingError)
        }

        return false
    }

    private func logDocumentFileError(
        _ error: NSError,
        stage: String,
        fileURL: URL,
        classification: String
    ) {
        print("🐞 [SET-001] stage=\(stage) filename=\(fileURL.lastPathComponent) domain=\(error.domain) code=\(error.code) classification=\(classification)")
    }

    private func handleConfirmedMissingDocument(_ text: String) -> DocumentSaveResult {
        guard text == savedDocumentEditorText else {
            blockedDocumentSaveResult = .missing
            presentDocumentSaveAlert(for: .missing)
            return .failed
        }

        clearLoadedDocumentAfterConfirmedDeletion()
        return .missing
    }

    private func saveDocumentText(_ text: String, to fileURL: URL) -> DocumentSaveResult {
        guard fileURL.lastPathComponent == loadedDocumentName,
              fileURL == loadedDocumentURL else {
            presentDocumentSaveAlert(
                title: "File Could Not Be Saved",
                message: "The editor baseline does not match this file. Your changes have not been saved."
            )
            return .failed
        }

        if let blockedDocumentSaveResult {
            if blockedDocumentSaveResult == .missing {
                do {
                    if try isConfirmedMissingDocument(at: fileURL) {
                        return handleConfirmedMissingDocument(text)
                    }
                    self.blockedDocumentSaveResult = nil
                } catch {
                    presentDocumentSaveAlert(for: .failed)
                    return .failed
                }
            } else {
                presentDocumentSaveAlert(for: blockedDocumentSaveResult)
                return blockedDocumentSaveResult
            }
        }

        do {
            if try isConfirmedMissingDocument(at: fileURL) {
                return handleConfirmedMissingDocument(text)
            }
        } catch {
            presentDocumentSaveAlert(for: .failed)
            return .failed
        }

        let diskText: String
        do {
            diskText = try String(contentsOf: fileURL, encoding: .utf8)
        } catch {
            if isConfirmedMissingDocument(error, at: fileURL, stage: "read") {
                return handleConfirmedMissingDocument(text)
            }
            presentDocumentSaveAlert(
                title: "File Could Not Be Saved",
                message: "The file could not be read or saved. Your changes have not been saved."
            )
            return .failed
        }

        if diskText == text {
            savedDocumentEditorText = diskText
            return .unchanged
        }

        if text == savedDocumentEditorText {
            isLoadingDocumentText = true
            documentEditorText = diskText
            savedDocumentEditorText = diskText
            isLoadingDocumentText = false
            return .reloadedFromDisk
        }

        guard diskText == savedDocumentEditorText else {
            blockedDocumentSaveResult = .conflict
            presentDocumentSaveAlert(for: .conflict)
            return .conflict
        }

        do {
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            savedDocumentEditorText = text
            loadedDocumentName = fileURL.lastPathComponent
            loadedDocumentURL = fileURL
            return .saved
        } catch {
            if isConfirmedMissingDocument(error, at: fileURL, stage: "write") {
                return handleConfirmedMissingDocument(text)
            }
            presentDocumentSaveAlert(
                title: "File Could Not Be Saved",
                message: "The file could not be read or saved. Your changes have not been saved."
            )
            return .failed
        }
    }

    private func presentDocumentSaveAlert(title: String, message: String) {
        documentSaveAlertTitle = title
        documentSaveAlertMessage = message
        isDocumentSaveAlertPresented = true
    }

    private func presentDocumentSaveAlert(for result: DocumentSaveResult) {
        switch result {
        case .conflict:
            presentDocumentSaveAlert(
                title: "File Changed Externally",
                message: "The file on disk has changed since it was opened. Your changes have not been saved."
            )
        case .missing:
            presentDocumentSaveAlert(
                title: "File Removed",
                message: "The file was removed outside ESP. Your unsaved changes have not been saved."
            )
        case .failed:
            presentDocumentSaveAlert(
                title: "File Could Not Be Saved",
                message: "The file could not be read or saved. Your changes have not been saved."
            )
        case .unchanged, .saved, .reloadedFromDisk:
            break
        }
    }

    // MARK: - BM:🅱️
    // MARK: - Legacy Screen Repair (Retained for Future Recovery)
    //
    // This repair utility was introduced during development of multi-cell
    // screen buttons to reconstruct malformed @@wide and @@block continuation
    // markers and normalize damaged .screen grid data.
    //
    // The Settings toolbar Repair button was intentionally removed before
    // public release because this operation is rarely needed and can
    // overwrite the selected screen without creating a backup or undo.
    //
    // Keep this function and its supporting helpers for possible future
    // recovery or migration work. It is intentionally not exposed in the
    // normal Settings interface.
    //
    // IMPORTANT: Do not call this automatically during app startup,
    // screen loading, import, or backup restoration. Any future user-facing
    // repair operation should provide clear confirmation and appropriate
    // protection of the original screen data.
    private func repairDocument() {
        guard listMode == .files, let fileURL = selectedDocumentFileURL else {
            repairAlertMessage = "Select a text file to repair"
            return
        }

        guard saveCurrentDocumentText().allowsDocumentTransition else {
            return
        }
        let repairedText = repairedDocumentText(from: documentEditorText, documentName: fileURL.lastPathComponent)
        let didRepair = repairedText != documentEditorText

        let saveResult = saveDocumentText(repairedText, to: fileURL)
        switch saveResult {
        case .saved, .unchanged:
            isLoadingDocumentText = true
            documentEditorText = repairedText
            savedDocumentEditorText = repairedText
            loadedDocumentName = fileURL.lastPathComponent
            loadedDocumentURL = fileURL
            isLoadingDocumentText = false
            loadFunctionKeys(fileURL)
            repairAlertMessage = didRepair ? "Document repaired" : "Document checked"
        case .reloadedFromDisk:
            repairAlertMessage = "The file changed outside ESP and was reloaded. Check it before repairing."
        case .conflict, .missing, .failed:
            break
        }
    }

    private func repairedDocumentText(from text: String, documentName: String) -> String {
        let lines = normalizedRepairLines(from: text)
        let gridDimensions = repairGridDimensions(for: documentName, requiredBoxCount: lines.count)
        var repairedLines = Array(repeating: "_", count: lines.count)
        var claimedIndexes = Set<Int>()

        for index in lines.indices {
            guard !claimedIndexes.contains(index),
                  !isRepairBlankLine(lines[index]),
                  !isRepairContinuationLine(lines[index]) else {
                continue
            }

            let shape = validRepairShape(
                startingAt: index,
                in: lines,
                gridDimensions: gridDimensions,
                claimedIndexes: claimedIndexes
            )
            let indexes = repairIndexes(startingAt: index, shape: shape, gridDimensions: gridDimensions)

            repairedLines[index] = lines[index]
            claimedIndexes.formUnion(indexes)

            for assignment in repairContinuationAssignments(
                startingAt: index,
                shape: shape,
                gridDimensions: gridDimensions
            ) where repairedLines.indices.contains(assignment.index) {
                repairedLines[assignment.index] = assignment.token
            }
        }

        return repairedLines.joined(separator: "\n")
    }

    private func normalizedRepairLines(from text: String) -> [String] {
        let normalizedText = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedText
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        let boundedLines = Array(lines.prefix(maxFunctionKeyCount))
        return boundedLines.isEmpty ? ["_"] : boundedLines
    }

    private func repairGridDimensions(for documentName: String, requiredBoxCount: Int) -> GridDimensions {
        let minimumRequiredCount = max(requiredBoxCount, 1)
        let trimmedDocumentName = documentName.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedDocumentName.isEmpty,
           let documentURL = currentDocumentsDirectoryURL?.appendingPathComponent(trimmedDocumentName),
           let config = loadScreenConfig(for: documentURL) {
            let columns = max(config.grid.columns, 1)
            let rows = max(config.grid.rows, 1)
            if columns * rows >= minimumRequiredCount, columns * rows <= maxFunctionKeyCount {
                return (columns: columns, rows: rows)
            }
        }

        if !trimmedDocumentName.isEmpty,
           let data = documentGridDimensionsData.data(using: .utf8),
           let mappings = try? JSONDecoder().decode([String: SettingsStoredGridDimensions].self, from: data),
           let storedDimensions = mappings[trimmedDocumentName] {
            let columns = max(storedDimensions.columns, 1)
            let rows = max(storedDimensions.rows, 1)
            if columns * rows >= minimumRequiredCount, columns * rows <= maxFunctionKeyCount {
                return (columns: columns, rows: rows)
            }
        }

        return functionKeyGridDimensions(for: minimumRequiredCount)
    }

    private func validRepairShape(
        startingAt index: Int,
        in lines: [String],
        gridDimensions: GridDimensions,
        claimedIndexes: Set<Int>
    ) -> SettingsButtonStorageShape {
        let candidateShapes = [
            SettingsButtonStorageShape(width: 3, height: 3),
            SettingsButtonStorageShape(width: 3, height: 2),
            SettingsButtonStorageShape(width: 2, height: 2),
            SettingsButtonStorageShape(width: 1, height: 3),
            SettingsButtonStorageShape(width: 3, height: 1),
            SettingsButtonStorageShape(width: 1, height: 2),
            SettingsButtonStorageShape(width: 2, height: 1),
            SettingsButtonStorageShape(width: 1, height: 1)
        ]

        for shape in candidateShapes where repairShapeTokensMatch(
            startingAt: index,
            shape: shape,
            in: lines,
            gridDimensions: gridDimensions
        ) && canPlaceRepairShape(
            startingAt: index,
            shape: shape,
            lineCount: lines.count,
            gridDimensions: gridDimensions,
            claimedIndexes: claimedIndexes
        ) {
            return shape
        }

        return SettingsButtonStorageShape(width: 1, height: 1)
    }

    private func repairShapeTokensMatch(
        startingAt index: Int,
        shape: SettingsButtonStorageShape,
        in lines: [String],
        gridDimensions: GridDimensions
    ) -> Bool {
        repairContinuationAssignments(startingAt: index, shape: shape, gridDimensions: gridDimensions)
            .allSatisfy { assignment in
                lines.indices.contains(assignment.index) &&
                    lines[assignment.index].trimmingCharacters(in: .whitespacesAndNewlines) == assignment.token
            }
    }

    private func canPlaceRepairShape(
        startingAt index: Int,
        shape: SettingsButtonStorageShape,
        lineCount: Int,
        gridDimensions: GridDimensions,
        claimedIndexes: Set<Int>
    ) -> Bool {
        let columns = max(gridDimensions.columns, 1)
        let startColumn = index % columns
        let startRow = index / columns
        guard startColumn + shape.width <= columns,
              startRow + shape.height <= max(gridDimensions.rows, 1) else {
            return false
        }

        return repairIndexes(startingAt: index, shape: shape, gridDimensions: gridDimensions)
            .allSatisfy { slotIndex in
                slotIndex < lineCount && !claimedIndexes.contains(slotIndex)
            }
    }

    private func repairIndexes(
        startingAt index: Int,
        shape: SettingsButtonStorageShape,
        gridDimensions: GridDimensions
    ) -> [Int] {
        let columns = max(gridDimensions.columns, 1)
        var indexes: [Int] = []

        for rowOffset in 0..<shape.height {
            for columnOffset in 0..<shape.width {
                indexes.append(index + (rowOffset * columns) + columnOffset)
            }
        }

        return indexes
    }

    private func repairContinuationAssignments(
        startingAt index: Int,
        shape: SettingsButtonStorageShape,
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

    private func isRepairBlankLine(_ line: String) -> Bool {
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedLine.isEmpty || trimmedLine == "_"
    }

    private func isRepairContinuationLine(_ line: String) -> Bool {
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedLine == wideButtonContinuationToken || trimmedLine == blockButtonContinuationToken
    }

    private var selectedDocumentFileURL: URL? {
        availableDocumentURLs.first(where: { $0.lastPathComponent == selectedDocumentName })
    }

    private var selectedScreenFileURL: URL? {
        guard let selectedScreenSelectionPath else {
            return nil
        }

        return availableDocumentURLs.first(where: { $0.path == selectedScreenSelectionPath })
    }

    private var titleScreenFileURL: URL? {
        guard screenTitleSelectionPath == selectedScreenSelectionPath,
              let selectedScreenFileURL else {
            return selectedDocumentFileURL
        }

        return selectedScreenFileURL
    }

    private var selectedTextFileURL: URL? {
        guard let selectedTextSelectionPath else {
            return availableTextURLs.first
        }

        return availableTextURLs.first(where: { $0.path == selectedTextSelectionPath }) ?? availableTextURLs.first
    }

    private var explicitlySelectedTextFileURL: URL? {
        guard let selectedTextSelectionPath else {
            return nil
        }

        return availableTextURLs.first(where: { $0.path == selectedTextSelectionPath })
    }

    private var selectedMarkdownFileURL: URL? {
        guard let selectedMarkdownSelectionPath else {
            return availableMarkdownURLs.first
        }

        return availableMarkdownURLs.first(where: { $0.path == selectedMarkdownSelectionPath }) ?? availableMarkdownURLs.first
    }

    private var explicitlySelectedMarkdownFileURL: URL? {
        guard let selectedMarkdownSelectionPath else {
            return nil
        }

        return availableMarkdownURLs.first(where: { $0.path == selectedMarkdownSelectionPath })
    }

    private var selectedTextFileName: String {
        guard let selectedTextSelectionPath,
              let selectedTextURL = availableTextURLs.first(where: { $0.path == selectedTextSelectionPath }) else {
            return ""
        }

        return selectedTextURL.lastPathComponent
    }

    private var selectedTemplateURL: URL? {
        guard let selectedTemplateSelectionPath else {
            return nil
        }

        return templateURL(
            matchingSelectionPath: selectedTemplateSelectionPath,
            in: templateURLs
        )
    }

    private func templateURL(
        matchingSelectionPath selectionPath: String,
        in templateURLs: [URL]
    ) -> URL? {
        let selectedURL = URL(fileURLWithPath: selectionPath).standardizedFileURL
        return templateURLs.first { templateURL in
            templateURL.standardizedFileURL == selectedURL
        }
    }

    private var availableDocumentURLs: [URL] {
        return preferredScreenDocumentURLs(
            from: documentDirectorySnapshot.filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile == true
            }
        )
    }

    private var availableTextURLs: [URL] {
        return documentDirectorySnapshot
            .filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile == true && url.pathExtension.lowercased() == legacyScreenDocumentFileExtension
            }
            .sorted(by: naturalFileURLAscending)
    }

    private var availableMarkdownURLs: [URL] {
        return documentDirectorySnapshot
            .filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile == true && url.pathExtension.lowercased() == "md"
            }
            .sorted(by: naturalFileURLAscending)
    }

    private var selectedDocumentDisplayName: String {
        URL(fileURLWithPath: selectedDocumentName).deletingPathExtension().lastPathComponent
    }

    private var selectedTextDisplayName: String {
        guard let explicitlySelectedTextFileURL else {
            return "text"
        }

        return explicitlySelectedTextFileURL.deletingPathExtension().lastPathComponent
    }

    private var selectedMarkdownDisplayName: String {
        guard let explicitlySelectedMarkdownFileURL else {
            return "MDs"
        }

        return explicitlySelectedMarkdownFileURL.deletingPathExtension().lastPathComponent
    }

    private var singleFileExportDisplayName: String {
        if let selectedDocumentFileURL {
            return selectedDocumentFileURL.deletingPathExtension().lastPathComponent
        }

        if !loadedDocumentName.isEmpty {
            return URL(fileURLWithPath: loadedDocumentName).deletingPathExtension().lastPathComponent
        }

        return "Document"
    }

    private var selectedImageDisplayName: String {
        guard let imageURL = previewImageURL ?? selectedImageURL else {
            return "black bg"
        }

        return imageURL.deletingPathExtension().lastPathComponent
    }

    private var availableSoundURLs: [URL] {
        let supportedExtensions = supportedImportedSoundExtensions

        return documentDirectorySnapshot
            .filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile == true && supportedExtensions.contains(url.pathExtension.lowercased())
            }
            .sorted(by: naturalFileURLAscending)
    }

    private var availablePDFURLs: [URL] {
        return documentDirectorySnapshot
            .filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile == true && url.pathExtension.lowercased() == "pdf"
            }
            .sorted(by: naturalFileURLAscending)
    }

    private func refreshSettingsFileCollections() {
        refreshDocumentFiles()
        refreshTemplateFiles()
    }

    private func refreshTemplateFiles() {
        guard let documentsDirectoryURL = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first else {
            templateURLs = []
            clearTemplateSelection()
            return
        }

        let refreshedTemplateURLs = discoverTemplateDocumentURLs(in: documentsDirectoryURL)
        templateURLs = refreshedTemplateURLs

        guard let selectedTemplateSelectionPath else {
            templateDescriptionState = nil
            return
        }
        guard let selectedTemplateURL = templateURL(
            matchingSelectionPath: selectedTemplateSelectionPath,
            in: refreshedTemplateURLs
        ) else {
            clearTemplateSelection()
            return
        }

        selectTemplateForDescription(selectedTemplateURL, presentsIPhonePreview: false)
    }

    private func validateRememberedTableSelections() {
        if let selectedScreenSelectionPath,
           let matchingScreenURL = availableDocumentURLs.first(where: {
               $0.standardizedFileURL == URL(fileURLWithPath: selectedScreenSelectionPath).standardizedFileURL
           }) {
            if matchingScreenURL.path != selectedScreenSelectionPath {
                if fileScrollPositionID.wrappedValue.map({
                    URL(fileURLWithPath: $0).standardizedFileURL == matchingScreenURL.standardizedFileURL
                }) == true {
                    fileScrollPositionID.wrappedValue = matchingScreenURL.path
                }
                self.selectedScreenSelectionPath = matchingScreenURL.path
            }
        } else if selectedScreenSelectionPath != nil {
            self.selectedScreenSelectionPath = nil
        }

        if let selectedTextSelectionPath,
           !availableTextURLs.contains(where: { $0.path == selectedTextSelectionPath }) {
            self.selectedTextSelectionPath = nil
        }

        if let selectedMarkdownSelectionPath,
           !availableMarkdownURLs.contains(where: { $0.path == selectedMarkdownSelectionPath }) {
            self.selectedMarkdownSelectionPath = nil
        }

        if !selectedSoundPath.isEmpty, selectedSoundURL == nil {
            persistSelectedSound(nil)
        }

        if !selectedPDFPath.isEmpty, selectedPDFURL == nil {
            persistSelectedPDF(nil)
        }

        refreshTemplateFiles()
    }

    private var availableAllFileURLs: [URL] {
        return documentDirectorySnapshot
            .filter { url in
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile == true &&
                    !isTemplateDocumentURL(url) &&
                    !isTemplateConfigurationURL(url) &&
                    (developerMode || !isInternalFile(url))
            }
            .sorted(by: naturalFileURLAscending)
    }

    private func isInternalFile(_ url: URL) -> Bool {
        url.lastPathComponent.lowercased().hasSuffix(".config.json")
    }

    private var selectedSoundURL: URL? {
        if !selectedSoundPath.isEmpty,
           let soundURL = availableSoundURLs.first(where: { $0.path == selectedSoundPath }) {
            return soundURL
        }

        if !selectedSoundName.isEmpty,
           let soundURL = availableSoundURLs.first(where: {
               $0.lastPathComponent.caseInsensitiveCompare(selectedSoundName) == .orderedSame
           }) {
            return soundURL
        }

        return nil
    }

    private var selectedPDFURL: URL? {
        if !selectedPDFPath.isEmpty,
           let pdfURL = availablePDFURLs.first(where: { $0.path == selectedPDFPath }) {
            return pdfURL
        }

        if !selectedPDFName.isEmpty,
           let pdfURL = availablePDFURLs.first(where: {
               $0.lastPathComponent.caseInsensitiveCompare(selectedPDFName) == .orderedSame
           }) {
            return pdfURL
        }

        return nil
    }

    private func persistSelectedSound(_ soundURL: URL?) {
        selectedSoundPath = soundURL?.path ?? ""
        selectedSoundName = soundURL?.lastPathComponent ?? ""
    }

    private func persistSelectedPDF(_ pdfURL: URL?) {
        selectedPDFPath = pdfURL?.path ?? ""
        selectedPDFName = pdfURL?.lastPathComponent ?? ""
    }

    private var selectedSoundDisplayName: String {
        guard let selectedSoundURL else {
            return "sound"
        }

        return selectedSoundURL.deletingPathExtension().lastPathComponent
    }

    private var selectedSoundFileName: String {
        selectedSoundURL?.lastPathComponent ?? "sound"
    }

    private var selectedPDFDisplayName: String {
        guard let selectedPDFURL else {
            return "pdf"
        }

        return selectedPDFURL.deletingPathExtension().lastPathComponent
    }

    private var currentTitleDisplayName: String {
        switch listMode {
        case .files:
            return titleScreenFileURL?.deletingPathExtension().lastPathComponent ?? selectedDocumentDisplayName
        case .text:
            return selectedTextDisplayName
        case .images:
            return selectedImageDisplayName
        case .markdown:
            return selectedMarkdownDisplayName
        case .sounds:
            return selectedSoundDisplayName
        case .pdfs:
            return selectedPDFDisplayName
        case .templates:
            return selectedDocumentDisplayName
        case .all:
            return "all files"
        }
    }

    private var canEditCurrentTitle: Bool {
        switch listMode {
        case .files:
            return titleScreenFileURL != nil
        case .text:
            return explicitlySelectedTextFileURL != nil
        case .images:
            return previewImageURL != nil || selectedImageURL != nil
        case .markdown:
            return explicitlySelectedMarkdownFileURL != nil
        case .sounds:
            return selectedSoundURL != nil
        case .pdfs:
            return selectedPDFURL != nil
        case .templates:
            return false
        case .all:
            return false
        }
    }

    private var renameAlertIsPresented: Binding<Bool> {
        Binding(
            get: { renameAlertMessage != nil },
            set: { newValue in
                if !newValue {
                    renameAlertMessage = nil
                }
            }
        )
    }

    private func renameSelectedScreenFile(to proposedName: String) -> String? {
        guard let sourceURL = titleScreenFileURL else {
            return "Select a screen first."
        }

        let wasSelectedScreen = selectedScreenSelectionPath == sourceURL.path
        let result = renameScreenDocument(sourceURL, proposedName)
        if let errorMessage = result.errorMessage {
            return errorMessage
        }

        guard let targetURL = result.targetURL else {
            return "Couldn't rename the screen."
        }

        if wasSelectedScreen {
            selectedScreenSelectionPath = targetURL.path
            screenTitleSelectionPath = nil
            fileScrollPositionID.wrappedValue = targetURL.path
        } else if fileScrollPositionID.wrappedValue == sourceURL.path {
            fileScrollPositionID.wrappedValue = targetURL.path
        }

        refreshDocumentFiles()
        return nil
    }

    private func commitNameEdit() {
        let proposedName = documentNameDraft
        let alertMessage: String?

        switch listMode {
        case .files:
            alertMessage = renameSelectedScreenFile(to: proposedName)
        case .text:
            alertMessage = renameSelectedTextFile(to: proposedName)
        case .images:
            alertMessage = renameSelectedImage(to: proposedName)
        case .markdown:
            alertMessage = renameSelectedMarkdownFile(to: proposedName)
        case .sounds:
            alertMessage = renameSelectedSound(to: proposedName)
        case .pdfs:
            alertMessage = renameSelectedPDF(to: proposedName)
        case .templates:
            return
        case .all:
            return
        }

        if let alertMessage {
            renameAlertMessage = alertMessage
            cancelNameEditing()
            return
        }

        isCancellingDocumentNameFromOutsideTap = false
        documentNameDraft = currentTitleDisplayName
        isEditingDocumentName = false
        isDocumentNameFieldFocused = false
    }

    private func cancelNameEditing() {
        isCancellingDocumentNameFromOutsideTap = false
        documentNameDraft = currentTitleDisplayName
        isEditingDocumentName = false
        isDocumentNameFieldFocused = false
    }

    private func handleSettingsBackgroundTap() {
        if isEditingDocumentName {
            isCancellingDocumentNameFromOutsideTap = true
            isDocumentNameFieldFocused = false
        }

        focusedField = nil
        isDocumentEditorFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func handleSettingsKeyboardWillHide() {
        guard isEditingDocumentName else {
            return
        }

        guard !isCancellingDocumentNameFromOutsideTap else {
            return
        }

        commitNameEdit()
    }

    private func observeSettingsKeyboardHide() async {
        let notificationCenter = NotificationCenter.default

        for await _ in notificationCenter.notifications(named: UIResponder.keyboardWillHideNotification) {
            await MainActor.run {
                handleSettingsKeyboardWillHide()
            }
        }
    }

    private func createNewDocument() {
        saveCurrentDocumentText()

        guard let fileURL = nextAvailableNewDocumentURL() else {
            return
        }

        let newDocumentContents = Array(repeating: "_", count: 16).joined(separator: "\n")

        do {
            try newDocumentContents.write(to: fileURL, atomically: true, encoding: .utf8)
            refreshDocumentFiles()
            loadFunctionKeys(fileURL)
        } catch {
            db("Failed to create document: \(fileURL.lastPathComponent)")
        }
    }

    private func beginSaveAsTemplate() {
        guard canSaveCurrentScreenAsTemplate else {
            presentDocumentSaveAlert(
                title: "Template Could Not Be Saved",
                message: "The selected screen is not available."
            )
            return
        }

        saveAsTemplateSourceName = selectedDocumentName
        templateNameDraft = URL(fileURLWithPath: selectedDocumentName)
            .deletingPathExtension()
            .lastPathComponent
        templateDescriptionDraft = ""
        isSaveAsTemplateAlertPresented = true
    }

    private func cancelSaveAsTemplate() {
        saveAsTemplateSourceName = nil
        templateNameDraft = ""
        templateDescriptionDraft = ""
    }

    private func saveAsTemplate() {
        guard let expectedSourceName = saveAsTemplateSourceName else { return }
        let requestedName = templateNameDraft
        let requestedDescription = templateDescriptionDraft
        saveAsTemplateSourceName = nil

        guard selectedDocumentName == expectedSourceName else {
            presentDocumentSaveAlert(
                title: "Template Could Not Be Saved",
                message: TemplateCreationError.sourceSelectionChanged(
                    expected: expectedSourceName,
                    actual: selectedDocumentName
                ).localizedDescription
            )
            return
        }

        let saveResult = saveCurrentDocumentText()
        switch saveResult {
        case .unchanged, .saved, .reloadedFromDisk:
            break
        case .missing:
            presentDocumentSaveAlert(for: .missing)
            return
        case .conflict, .failed:
            return
        }

        guard let sourceURL = selectedDocumentFileURL,
              sourceURL.lastPathComponent == expectedSourceName,
              isScreenDocumentURL(sourceURL) else {
            presentDocumentSaveAlert(
                title: "Template Could Not Be Saved",
                message: "The selected screen is no longer available."
            )
            return
        }

        do {
            _ = try createTemplate(
                requestedName,
                requestedDescription,
                expectedSourceName
            )
            refreshTemplateFiles()
            showSettingsFeedback("Template saved")
            templateNameDraft = ""
            templateDescriptionDraft = ""
        } catch {
            let title: String
            if case .cleanupFailed = error as? TemplateCreationError {
                title = "Critical Template Error"
            } else {
                title = "Template Could Not Be Saved"
            }
            presentDocumentSaveAlert(title: title, message: error.localizedDescription)
        }
    }

    private func prepareSingleFileExport() {
        saveCurrentDocumentText()
        do {
            let exportURL = try makeSingleFileExportURL()
            singleFileExportURL = exportURL
        } catch {
            cleanupSingleFileExportTemporaryURLIfNeeded()
            renameAlertMessage = "Couldn't prepare the screen export."
        }
    }

    private func prepareArchiveExport() {
        saveCurrentDocumentText()

        guard hasArchiveExportContent else {
            renameAlertMessage = "There are no files to export."
            return
        }

        do {
            let archiveData = try makeFullArchiveData()
            exportArchiveDocument = SettingsArchiveFileDocument(data: archiveData)
            isExportingArchive = true
        } catch {
            renameAlertMessage = "Couldn't create Archive.zip."
        }
    }

    private func makeSingleFileExportURL() throws -> URL {
        cleanupSingleFileExportTemporaryURLIfNeeded()

        let documentFileName: String
        let documentData: Data
        let configData: Data

        if let selectedDocumentFileURL,
           isScreenDocumentURL(selectedDocumentFileURL) {
            documentFileName = selectedDocumentFileURL.lastPathComponent
            documentData = try Data(contentsOf: selectedDocumentFileURL)
            configData = try screenPackageConfigData(
                for: selectedDocumentFileURL,
                documentFileName: documentFileName
            )
        } else {
            documentFileName = screenDocumentFileName(forBaseName: singleFileExportDisplayName)
            documentData = Data(documentEditorText.utf8)
            configData = try defaultScreenPackageConfigData(
                forDocumentName: documentFileName,
                requiredBoxCount: requiredBoxCountForDocumentText(documentEditorText)
            )
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(singleFileExportDisplayName).zip")
        let archiveData = try SettingsArchiveFileDocument.makeArchiveData(
            with: [
                SettingsArchiveFileDocument.ArchiveEntry(
                    fileName: documentFileName,
                    data: documentData
                ),
                SettingsArchiveFileDocument.ArchiveEntry(
                    fileName: configFileName(forDocumentName: documentFileName),
                    data: configData
                )
            ]
        )

        try archiveData.write(to: temporaryURL, options: [.atomic])
        singleFileExportTemporaryURL = temporaryURL
        return temporaryURL
    }

    private func screenPackageConfigData(for documentURL: URL, documentFileName: String) throws -> Data {
        let screenConfigURL = configURL(forDocumentURL: documentURL)
        if FileManager.default.fileExists(atPath: screenConfigURL.path),
           let existingConfigData = try? Data(contentsOf: screenConfigURL),
           !existingConfigData.isEmpty,
           (try? JSONDecoder().decode(ScreenConfig.self, from: existingConfigData)) != nil {
            return existingConfigData
        }

        return try defaultScreenPackageConfigData(
            forDocumentName: documentFileName,
            requiredBoxCount: requiredBoxCountForImportedDocument(at: documentURL)
        )
    }

    private func defaultScreenPackageConfigData(forDocumentName documentFileName: String, requiredBoxCount: Int) throws -> Data {
        let config = defaultScreenConfig(for: documentFileName, requiredBoxCount: requiredBoxCount)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(config)
    }

    private func cleanupSingleFileExportTemporaryURLIfNeeded() {
        guard let singleFileExportTemporaryURL else {
            return
        }

        try? FileManager.default.removeItem(at: singleFileExportTemporaryURL)
        self.singleFileExportTemporaryURL = nil
    }

    private func applySettingsBackground(_ imageURL: URL?) {
        isImagePreviewRestorePending = false
        persistSelectedImage(imageURL)
        if imageURL == nil {
            selectPreviewImage(nil)
        } else {
            previewImageURL = imageURL
        }
        backgroundChangeFeedbackID = UUID()
    }

    private func selectSound(_ soundURL: URL, shouldStartPlayback: Bool = true) {
        persistSelectedSound(soundURL)
        prepareSoundPreview(from: soundURL, shouldStartPlayback: shouldStartPlayback)
    }

    private func selectPDF(_ pdfURL: URL) {
        persistSelectedPDF(pdfURL)
        isIPhonePDFPreviewPresented = true
    }

    private var isSoundPreviewPrepared: Bool {
        guard let soundPreviewPlayer else { return false }
        return soundPreviewPlayer.duration.isFinite && soundPreviewPlayer.duration > 0
    }

    private func prepareSelectedSoundPreviewIfNeeded() {
        guard isSoundsListActive,
              let selectedSoundURL,
              FileManager.default.fileExists(atPath: selectedSoundURL.path) else {
            return
        }

        if let soundPreviewPlayer,
           let preparedSoundURL = soundPreviewPlayer.url,
           preparedSoundURL.standardizedFileURL == selectedSoundURL.standardizedFileURL,
           isSoundPreviewPrepared {
            return
        }

        guard soundPreparationURLPath != selectedSoundURL.path else {
            return
        }

        prepareSoundPreview(from: selectedSoundURL, shouldStartPlayback: false)
    }

    private func prepareSoundPreview(from soundURL: URL, shouldStartPlayback: Bool) {
        let requestID = UUID()
        soundPreparationTask?.cancel()
        soundPreparationTask = nil
        soundPreparationRequestID = requestID
        soundPreparationURLPath = soundURL.path
        stopSoundPreviewPlayback(cancellingPendingPreparation: false)

        print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS SOUND PREPARATION REQUESTED id=\(requestID.uuidString.prefix(8)) file=\(soundURL.lastPathComponent) play=\(shouldStartPlayback)")

        soundPreparationTask = Task { @MainActor [soundURL, requestID, shouldStartPlayback] in
            do {
                let player = try await AudioSessionOperationCoordinator.shared.prepareSettingsSoundPlayer(at: soundURL)

                guard !Task.isCancelled,
                      soundPreparationRequestID == requestID,
                      selectedSoundURL?.standardizedFileURL == soundURL.standardizedFileURL else {
                    print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS SOUND PREPARATION SUPERSEDED id=\(requestID.uuidString.prefix(8)) file=\(soundURL.lastPathComponent)")
                    return
                }

                let playbackID = UUID()
                let completionDelegate = SoundPreviewCompletionDelegate(
                    playbackID: playbackID,
                    completedPlaybackID: $completedSoundPlaybackID
                )
                player.delegate = completionDelegate
                soundPreviewPlayer = player
                soundPreviewDelegate = completionDelegate
                soundPlaybackID = playbackID
                soundPlaybackPresentation.duration = max(player.duration, 0)
                soundPlaybackPresentation.position = 0
                soundPlaybackPresentation.isPlaying = false
                hasSoundPreviewCompleted = false
                soundPreparationURLPath = nil
                soundPreparationTask = nil

                print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS SOUND PREPARATION INSTALLED id=\(requestID.uuidString.prefix(8)) file=\(soundURL.lastPathComponent)")

                if shouldStartPlayback {
                    startPreparedSoundPreview()
                }
            } catch {
                guard soundPreparationRequestID == requestID else {
                    print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS SOUND PREPARATION SUPERSEDED id=\(requestID.uuidString.prefix(8)) file=\(soundURL.lastPathComponent)")
                    return
                }

                soundPreparationURLPath = nil
                soundPreparationTask = nil
                print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS SOUND PREPARATION FAILED id=\(requestID.uuidString.prefix(8)) file=\(soundURL.lastPathComponent)")
            }
        }
    }

    private func startPreparedSoundPreview() {
        guard let soundPreviewPlayer else { return }

        if hasSoundPreviewCompleted {
            guard let selectedSoundURL else { return }

            print("🐞 \(ISO8601DateFormatter().string(from: Date())) SETTINGS SOUND COMPLETED REPREPARATION file=\(selectedSoundURL.lastPathComponent)")
            prepareSoundPreview(from: selectedSoundURL, shouldStartPlayback: true)
            return
        }

        soundPlaybackPresentation.isPlaying = soundPreviewPlayer.play()
        if soundPlaybackPresentation.isPlaying {
            startSoundProgressUpdates()
        }
    }

    private var selectedSoundIndex: Int? {
        guard let selectedSoundURL else { return nil }
        return availableSoundURLs.firstIndex { $0.path == selectedSoundURL.path }
    }

    private var canSelectPreviousSound: Bool {
        if isSoundRandomEnabled {
            return !availableSoundURLs.isEmpty
        }

        guard let selectedSoundIndex else { return false }
        return selectedSoundIndex > availableSoundURLs.startIndex
    }

    private var canSelectNextSound: Bool {
        if isSoundRandomEnabled {
            return !availableSoundURLs.isEmpty
        }

        guard let selectedSoundIndex else { return false }
        return selectedSoundIndex < availableSoundURLs.index(before: availableSoundURLs.endIndex)
    }

    private func selectPreviousSound() {
        guard selectNavigatedSound(direction: -1) else { return }
        selectAutomaticRandomSoundBackgroundIfEnabled(trigger: "previous")
    }

    private func selectNextSound() {
        guard selectNavigatedSound(direction: 1) else { return }
        selectAutomaticRandomSoundBackgroundIfEnabled(trigger: "next")
    }

    @discardableResult
    private func selectNavigatedSound(direction: Int) -> Bool {
        guard let soundURL = navigationSoundURL(direction: direction) else { return false }
        selectSound(soundURL, shouldStartPlayback: isSoundAutoStartEnabled)
        return true
    }

    private func navigationSoundURL(direction: Int) -> URL? {
        guard !availableSoundURLs.isEmpty else { return nil }

        if isSoundRandomEnabled {
            let candidates = availableSoundURLs.filter { $0.path != selectedSoundURL?.path }
            return (candidates.isEmpty ? availableSoundURLs : candidates).randomElement()
        }

        guard let selectedSoundIndex else { return nil }
        let targetIndex = selectedSoundIndex + direction
        guard availableSoundURLs.indices.contains(targetIndex) else { return nil }
        return availableSoundURLs[targetIndex]
    }

    private func toggleSoundPreviewPlayback() {
        guard let soundPreviewPlayer else { return }

        if soundPreviewPlayer.isPlaying {
            soundPreviewPlayer.pause()
            soundPlaybackPresentation.isPlaying = false
            soundPlaybackPresentation.position = soundPreviewPlayer.currentTime
            return
        }

        startPreparedSoundPreview()
    }

    private func seekSoundPreview(to position: TimeInterval) {
        guard let soundPreviewPlayer else { return }
        let clampedPosition = min(max(position, 0), max(soundPreviewPlayer.duration, 0))
        soundPreviewPlayer.currentTime = clampedPosition
        soundPlaybackPresentation.position = clampedPosition
        hasSoundPreviewCompleted = false
    }

    private func startSoundProgressUpdates() {
        guard soundProgressTask == nil else { return }

        soundProgressTask = Task { @MainActor in
            while !Task.isCancelled {
                updateSoundPlaybackProgress()
                guard soundPreviewPlayer != nil else { break }

                do {
                    try await Task.sleep(for: .milliseconds(100))
                } catch {
                    break
                }
            }
        }
    }

    private func updateSoundPlaybackProgress() {
        guard let soundPreviewPlayer else {
            soundPlaybackPresentation.position = 0
            soundPlaybackPresentation.duration = 0
            soundPlaybackPresentation.isPlaying = false
            return
        }

        soundPlaybackPresentation.duration = max(soundPreviewPlayer.duration, 0)
        soundPlaybackPresentation.position = min(
            max(soundPreviewPlayer.currentTime, 0),
            soundPlaybackPresentation.duration
        )
        soundPlaybackPresentation.isPlaying = soundPreviewPlayer.isPlaying
    }

    private func stopSoundProgressUpdates() {
        soundProgressTask?.cancel()
        soundProgressTask = nil
    }

    private func stopSoundPreviewPlayback(cancellingPendingPreparation: Bool = true) {
        if cancellingPendingPreparation {
            soundPreparationTask?.cancel()
            soundPreparationTask = nil
            soundPreparationRequestID = UUID()
            soundPreparationURLPath = nil
        }

        stopSoundProgressUpdates()
        soundPreviewPlayer?.delegate = nil
        soundPreviewPlayer?.stop()
        soundPreviewPlayer = nil
        soundPreviewDelegate = nil
        soundPlaybackID = nil
        completedSoundPlaybackID = nil
        soundPlaybackPresentation.position = 0
        soundPlaybackPresentation.duration = 0
        soundPlaybackPresentation.isPlaying = false
        hasSoundPreviewCompleted = false
    }

    private func handleNaturalSoundPlaybackCompletion(playbackID: UUID) {
        guard playbackID == soundPlaybackID else { return }

        stopSoundProgressUpdates()
        soundPlaybackPresentation.isPlaying = false
        soundPlaybackPresentation.position = soundPlaybackPresentation.duration
        hasSoundPreviewCompleted = true

        selectAutomaticRandomSoundBackgroundIfEnabled(
            trigger: "completion",
            playbackID: playbackID
        )

        if isSoundRepeatEnabled, isSoundPreviewPrepared {
            startPreparedSoundPreview()
            return
        }

        guard isSoundAutoStartEnabled,
              let nextSoundURL = navigationSoundURL(direction: 1) else {
            return
        }

        selectSound(nextSoundURL, shouldStartPlayback: true)
    }

    private func selectAutomaticRandomSoundBackgroundIfEnabled(
        trigger: String,
        playbackID: UUID? = nil
    ) {
        guard isSoundAutoRandomBackgroundEnabled else { return }

        let imageURLs = availableImageURLs
        guard let imageIndex = randomSoundBackgroundImageIndex(in: imageURLs) else { return }

        selectSoundBackgroundImage(at: imageIndex, from: imageURLs)
        let timestamp = ISO8601DateFormatter().string(from: Date())
        if let playbackID {
            print("🐞 \(timestamp) SOUND AUTO PHOTO completion=\(playbackID.uuidString) imageIndex=\(imageIndex)")
        }
        print("🐞 \(timestamp) PHOTO RANDOM trigger=\(trigger) imageIndex=\(imageIndex)")
    }

    private enum RenameableDocumentKind {
        case text
        case markdown

        var displayName: String {
            switch self {
            case .text:
                return "text file"
            case .markdown:
                return "Markdown file"
            }
        }
    }

    private func renameSelectedTextFile(to proposedName: String) -> String? {
        guard let sourceURL = explicitlySelectedTextFileURL else {
            return "Select a text file first."
        }

        return renameSelectedDocumentFile(sourceURL, to: proposedName, kind: .text)
    }

    private func renameSelectedMarkdownFile(to proposedName: String) -> String? {
        guard let sourceURL = explicitlySelectedMarkdownFileURL else {
            return "Select a Markdown file first."
        }

        return renameSelectedDocumentFile(sourceURL, to: proposedName, kind: .markdown)
    }

    private func renameSelectedDocumentFile(
        _ sourceURL: URL,
        to proposedName: String,
        kind: RenameableDocumentKind
    ) -> String? {
        let fileManager = FileManager.default

        guard fileManager.fileExists(atPath: sourceURL.path) else {
            return "The selected \(kind.displayName) is no longer available."
        }

        let originalExtension = sourceURL.pathExtension
        guard !originalExtension.isEmpty else {
            return "The selected \(kind.displayName) has no filename extension."
        }

        let validatedName = validatedRenameFileName(
            from: proposedName,
            preserving: originalExtension
        )
        guard let targetFileName = validatedName.fileName else {
            return validatedName.errorMessage
        }

        if targetFileName == sourceURL.lastPathComponent {
            return nil
        }

        let targetURL = sourceURL.deletingLastPathComponent().appendingPathComponent(targetFileName)
        let isCaseOnlyRename = targetFileName.caseInsensitiveCompare(sourceURL.lastPathComponent) == .orderedSame
        let categoryURLs = kind == .text ? availableTextURLs : availableMarkdownURLs

        if categoryURLs.contains(where: {
            $0.standardizedFileURL != sourceURL.standardizedFileURL &&
                $0.lastPathComponent.caseInsensitiveCompare(targetFileName) == .orderedSame
        }) {
            return "A file with that name already exists."
        }

        if !isCaseOnlyRename, fileManager.fileExists(atPath: targetURL.path) {
            return "A file with that name already exists."
        }

        let wasLoaded = loadedDocumentURL?.standardizedFileURL == sourceURL.standardizedFileURL
        if wasLoaded {
            switch saveCurrentDocumentText() {
            case .unchanged, .saved, .reloadedFromDisk:
                break
            case .conflict, .missing, .failed:
                return "The \(kind.displayName) could not be saved, so it was not renamed."
            }
        }

        do {
            if isCaseOnlyRename {
                let temporaryURL = sourceURL
                    .deletingLastPathComponent()
                    .appendingPathComponent(".esp-rename-\(UUID().uuidString).\(originalExtension)")

                guard !fileManager.fileExists(atPath: temporaryURL.path) else {
                    return "Couldn't prepare the \(kind.displayName) for renaming."
                }

                try fileManager.moveItem(at: sourceURL, to: temporaryURL)
                do {
                    try fileManager.moveItem(at: temporaryURL, to: targetURL)
                } catch {
                    try? fileManager.moveItem(at: temporaryURL, to: sourceURL)
                    throw error
                }
            } else {
                try fileManager.moveItem(at: sourceURL, to: targetURL)
            }
        } catch {
            return "Couldn't rename the \(kind.displayName)."
        }

        switch kind {
        case .text:
            selectedTextSelectionPath = targetURL.path
            if textScrollPositionIDStorage == sourceURL.path {
                textScrollPositionIDStorage = targetURL.path
            }
        case .markdown:
            selectedMarkdownSelectionPath = targetURL.path
            if markdownScrollPositionIDStorage == sourceURL.path {
                markdownScrollPositionIDStorage = targetURL.path
            }
        }

        if wasLoaded {
            loadedDocumentURL = targetURL
            loadedDocumentName = targetURL.lastPathComponent
            blockedDocumentSaveResult = nil
        }

        markImportedContentChanged()
        return nil
    }

    private func validatedRenameFileName(
        from proposedName: String,
        preserving fileExtension: String
    ) -> (fileName: String?, errorMessage: String?) {
        var baseName = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let extensionSuffix = ".\(fileExtension)"

        if baseName.lowercased().hasSuffix(extensionSuffix.lowercased()) {
            baseName = String(baseName.dropLast(extensionSuffix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard !baseName.isEmpty else {
            return (nil, "Filename can't be blank.")
        }

        guard baseName != ".", baseName != ".." else {
            return (nil, "Filename isn't valid.")
        }

        guard !baseName.contains("/"),
              !baseName.contains("\\\\"),
              !baseName.unicodeScalars.contains(where: { $0.value == 0 }),
              URL(fileURLWithPath: baseName).lastPathComponent == baseName else {
            return (nil, "Filename isn't valid.")
        }

        return ("\(baseName).\(fileExtension)", nil)
    }

    private func renameSelectedImage(to proposedName: String) -> String? {
        let fileManager = FileManager.default
        guard let sourceURL = previewImageURL ?? selectedImageURL else {
            return "Select an image first."
        }

        guard fileManager.fileExists(atPath: sourceURL.path) else {
            return "The selected image is no longer available."
        }

        let originalExtension = sourceURL.pathExtension
        guard !originalExtension.isEmpty else {
            return "The selected image has no filename extension."
        }

        let validatedName = validatedRenameFileName(
            from: proposedName,
            preserving: originalExtension
        )
        guard let targetFileName = validatedName.fileName else {
            return validatedName.errorMessage
        }

        if targetFileName == sourceURL.lastPathComponent {
            return nil
        }

        let targetURL = sourceURL.deletingLastPathComponent().appendingPathComponent(targetFileName)
        let isCaseOnlyRename = targetFileName.caseInsensitiveCompare(sourceURL.lastPathComponent) == .orderedSame

        if availableImageURLs.contains(where: {
            $0.standardizedFileURL != sourceURL.standardizedFileURL &&
                $0.lastPathComponent.caseInsensitiveCompare(targetFileName) == .orderedSame
        }) {
            return "A file with that name already exists."
        }

        if !isCaseOnlyRename, fileManager.fileExists(atPath: targetURL.path) {
            return "A file with that name already exists."
        }

        let sourceFileName = sourceURL.lastPathComponent
        let referenceUpdates = backgroundImageReferenceUpdates(
            replacing: sourceFileName,
            with: targetFileName
        )

        do {
            try moveImageForRename(from: sourceURL, to: targetURL)
        } catch {
            return "Couldn't rename the image."
        }

        for update in referenceUpdates {
            guard saveScreenConfig(update.updatedConfiguration, for: update.documentURL) else {
                restoreBackgroundImageReferences(referenceUpdates)
                try? moveImageForRename(from: targetURL, to: sourceURL)
                return "Couldn't update the screen backgrounds, so the image was not renamed."
            }
        }

        let renamedAppliedImage = selectedImageURL.map {
            $0.standardizedFileURL == sourceURL.standardizedFileURL
        } ?? false
        if renamedAppliedImage {
            persistSelectedImage(targetURL)
        }

        isImagePreviewRestorePending = false
        previewImageURL = targetURL
        pendingImageRenameDestinationURL = targetURL
        imageScrollPositionID.wrappedValue = targetURL.path
        refreshDocumentFiles()
        return nil
    }

    private func backgroundImageReferenceUpdates(
        replacing sourceFileName: String,
        with targetFileName: String
    ) -> [BackgroundImageReferenceUpdate] {
        availableDocumentURLs.compactMap { documentURL in
            let configurationURL = configURL(forDocumentURL: documentURL)
            guard let originalConfigurationData = try? Data(contentsOf: configurationURL),
                  var updatedConfiguration = try? JSONDecoder().decode(ScreenConfig.self, from: originalConfigurationData),
                  updatedConfiguration.backgroundImageName?.caseInsensitiveCompare(sourceFileName) == .orderedSame else {
                return nil
            }

            updatedConfiguration.backgroundImageName = targetFileName
            return BackgroundImageReferenceUpdate(
                documentURL: documentURL,
                configurationURL: configurationURL,
                originalConfigurationData: originalConfigurationData,
                updatedConfiguration: updatedConfiguration
            )
        }
    }

    private func restoreBackgroundImageReferences(_ updates: [BackgroundImageReferenceUpdate]) {
        for update in updates {
            try? update.originalConfigurationData.write(
                to: update.configurationURL,
                options: [.atomic]
            )
        }
    }

    private func moveImageForRename(from sourceURL: URL, to targetURL: URL) throws {
        let fileManager = FileManager.default
        let isCaseOnlyRename = sourceURL.lastPathComponent.caseInsensitiveCompare(
            targetURL.lastPathComponent
        ) == .orderedSame

        guard isCaseOnlyRename else {
            try fileManager.moveItem(at: sourceURL, to: targetURL)
            return
        }

        let temporaryURL = sourceURL
            .deletingLastPathComponent()
            .appendingPathComponent(".esp-image-rename-\(UUID().uuidString).\(sourceURL.pathExtension)")
        guard !fileManager.fileExists(atPath: temporaryURL.path) else {
            throw CocoaError(.fileWriteFileExists)
        }

        try fileManager.moveItem(at: sourceURL, to: temporaryURL)
        do {
            try fileManager.moveItem(at: temporaryURL, to: targetURL)
        } catch {
            try? fileManager.moveItem(at: temporaryURL, to: sourceURL)
            throw error
        }
    }

    private func renameSelectedPDF(to proposedName: String) -> String? {
        let trimmedName = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedName.isEmpty else {
            return "Filename can't be blank."
        }

        guard let sourceURL = selectedPDFURL else {
            return "Select a pdf first."
        }

        let targetFileName = "\(trimmedName).pdf"
        let directoryURL = sourceURL.deletingLastPathComponent()

        if availablePDFURLs.contains(where: { $0.lastPathComponent.caseInsensitiveCompare(targetFileName) == .orderedSame }) {
            return "a file with that name already exists."
        }

        let targetURL = directoryURL.appendingPathComponent(targetFileName)

        do {
            try FileManager.default.moveItem(at: sourceURL, to: targetURL)
            refreshDocumentFiles()
            persistSelectedPDF(targetURL)
            return nil
        } catch {
            return "Couldn't rename the pdf."
        }
    }

    private func deleteImage(_ imageURL: URL) {
        let originalImageURLs = availableImageURLs
        let deletedImageIndex = originalImageURLs.firstIndex(where: { $0.path == imageURL.path })
        let predecessorURL: URL?
        if let deletedImageIndex, deletedImageIndex > 0 {
            predecessorURL = originalImageURLs[deletedImageIndex - 1]
        } else {
            predecessorURL = nil
        }
        let wasApplied = selectedImageURL?.path == imageURL.path
        let wasPreviewed = previewImageURL?.path == imageURL.path

        do {
            try FileManager.default.removeItem(at: imageURL)
        } catch {
            renameAlertMessage = "Couldn't delete the image."
            return
        }

        refreshDocumentFiles()
        let refreshedImageURLs = availableImageURLs
        let validatedPredecessorURL = predecessorURL.flatMap { predecessorURL in
            refreshedImageURLs.contains(where: { $0.path == predecessorURL.path }) ? predecessorURL : nil
        }

        if wasApplied {
            persistSelectedImage(validatedPredecessorURL)
            if let validatedPredecessorURL {
                previewImageURL = validatedPredecessorURL
            } else {
                selectPreviewImage(nil)
            }
        } else if wasPreviewed {
            if let validatedPredecessorURL {
                previewImageURL = validatedPredecessorURL
            } else {
                selectPreviewImage(nil)
            }
        }
    }

    private func renameSelectedSound(to proposedName: String) -> String? {
        let trimmedName = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedName.isEmpty else {
            return "Filename can't be blank."
        }

        guard let sourceURL = selectedSoundURL else {
            return "Select a sound first."
        }

        let fileExtension = sourceURL.pathExtension
        let targetFileName = "\(trimmedName).\(fileExtension)"

        if targetFileName.caseInsensitiveCompare(sourceURL.lastPathComponent) == .orderedSame {
            return nil
        }

        let directoryURL = sourceURL.deletingLastPathComponent()

        if availableSoundURLs.contains(where: { $0.lastPathComponent.caseInsensitiveCompare(targetFileName) == .orderedSame }) {
            return "a file with that name already exists."
        }

        let targetURL = directoryURL.appendingPathComponent(targetFileName)

        do {
            try FileManager.default.moveItem(at: sourceURL, to: targetURL)
            refreshDocumentFiles()
            persistSelectedSound(targetURL)
            return nil
        } catch {
            return "Couldn't rename the sound."
        }
    }

    private func deleteSound(_ soundURL: URL) {
        let previousSelectedSoundURL = selectedSoundURL
        let isPreviewingDeletedSound = previousSelectedSoundURL?.path == soundURL.path

        do {
            try FileManager.default.removeItem(at: soundURL)
        } catch {
            renameAlertMessage = "Couldn't delete the sound."
            return
        }

        refreshDocumentFiles()
        if isPreviewingDeletedSound {
            stopSoundPreviewPlayback()
        }
        if let previousSelectedSoundURL,
           previousSelectedSoundURL.path == soundURL.path {
            persistSelectedSound(nil)
        }
    }

    private func deletePDF(_ pdfURL: URL) {
        let previousSelectedPDFURL = selectedPDFURL

        do {
            try FileManager.default.removeItem(at: pdfURL)
        } catch {
            renameAlertMessage = "Couldn't delete the pdf."
            return
        }

        refreshDocumentFiles()
        if let previousSelectedPDFURL,
           previousSelectedPDFURL.path == pdfURL.path {
            persistSelectedPDF(nil)
        }
    }

    private func deleteTextFile(_ textURL: URL) {
        do {
            try FileManager.default.removeItem(at: textURL)
        } catch {
            renameAlertMessage = "Couldn't delete the text file."
            return
        }

        markImportedContentChanged()

        if selectedTextSelectionPath == textURL.path {
            selectedTextSelectionPath = nil
        }

        if loadedDocumentName == textURL.lastPathComponent {
            loadSelectedDocumentText()
        }
    }

    private func deleteMarkdownFile(_ markdownURL: URL) {
        let wasLoaded = loadedDocumentURL?.standardizedFileURL == markdownURL.standardizedFileURL

        do {
            try FileManager.default.removeItem(at: markdownURL)
        } catch {
            renameAlertMessage = "Couldn't delete the Markdown file."
            return
        }

        markImportedContentChanged()

        if selectedMarkdownSelectionPath == markdownURL.path {
            selectedMarkdownSelectionPath = nil
        }

        if markdownScrollPositionIDStorage == markdownURL.path {
            markdownScrollPositionIDStorage = ""
        }

        guard wasLoaded else {
            return
        }

        if listMode == .markdown {
            loadSelectedDocumentText()
        } else {
            clearLoadedDocumentAfterConfirmedDeletion()
        }
    }

    private func deleteAllData() {
        guard let directoryURL = currentDocumentsDirectoryURL else {
            renameAlertMessage = "Couldn't find the Documents folder."
            db("DELETE_ALL_TRACE no_documents_directory")
            return
        }

        do {
            let allBeforeDeleteURLs = try FileManager.default.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: nil,
                options: []
            )

            for itemURL in allBeforeDeleteURLs {
                do {
                    try FileManager.default.removeItem(at: itemURL)
                } catch {
                    db("DELETE_ALL_TRACE remove_failed item=\(itemURL.lastPathComponent) path=\(itemURL.path) error=\(error)")
                    throw error
                }
            }

            resetSettingsStateAfterDeletingAllData()
            markDeletedAllDataChanged()
        } catch {
            db("DELETE_ALL_TRACE delete_all_failed error=\(error)")
            renameAlertMessage = "Couldn't delete all data: \(error.localizedDescription)"
        }
    }

    private func resetSettingsStateAfterDeletingAllData() {
        isLoadingDocumentText = true
        documentEditorText = ""
        savedDocumentEditorText = ""
        loadedDocumentName = ""
        loadedDocumentURL = nil
        blockedDocumentSaveResult = nil
        documentNameDraft = ""
        selectedTextSelectionPath = nil
        selectedMarkdownSelectionPath = nil
        markdownScrollPositionIDStorage = ""
        isLoadingDocumentText = false

        persistSelectedImage(nil)
        persistSelectedSound(nil)
        persistSelectedPDF(nil)
        cancelNameEditing()
    }

    private func deleteAllFile(_ fileURL: URL) {
        let fileExtension = fileURL.pathExtension.lowercased()

        if isScreenDocumentURL(fileURL) {
            deleteDocument(fileURL)
            return
        }

        if supportedImportedImageExtensions.contains(fileExtension) {
            deleteImage(fileURL)
            return
        }

        if supportedImportedSoundExtensions.contains(fileExtension) {
            deleteSound(fileURL)
            return
        }

        if supportedImportedPDFExtensions.contains(fileExtension) {
            deletePDF(fileURL)
            return
        }

        if fileExtension == legacyScreenDocumentFileExtension {
            deleteTextFile(fileURL)
            return
        }

        if fileExtension == "md" {
            deleteMarkdownFile(fileURL)
            return
        }

        do {
            try FileManager.default.removeItem(at: fileURL)
            markImportedContentChanged()
        } catch {
            renameAlertMessage = "Couldn't delete the file."
        }
    }

    private var plainTextImportType: UTType {
        UTType(filenameExtension: "txt") ?? .plainText
    }

    private var tsvImportType: UTType {
        UTType(filenameExtension: "tsv") ?? .plainText
    }

    private var screenDocumentImportType: UTType {
        UTType(filenameExtension: screenDocumentFileExtension) ?? .data
    }

    private var zipImportType: UTType {
        UTType(filenameExtension: "zip") ?? .data
    }

    private var screenConfigImportType: UTType {
        UTType(filenameExtension: "json") ?? .json
    }

    private var ordinaryFileImportContentTypes: [UTType] {
        let extensions = [
            legacyScreenDocumentFileExtension,
            "md",
            "png", "jpg", "jpeg", "heic", "heif", "gif", "bmp", "tiff", "webp",
            "mp3", "wav", "m4a", "aiff", "aac", "caf",
            "pdf"
        ]

        var contentTypes = [screenDocumentImportType]
        for fileExtension in extensions {
            guard let contentType = UTType(filenameExtension: fileExtension),
                  !contentTypes.contains(where: { $0.identifier == contentType.identifier }) else {
                continue
            }
            contentTypes.append(contentType)
        }

        return contentTypes
    }

    private var supportedImportedImageExtensions: Set<String> {
        ["png", "jpg", "jpeg", "heic", "heif", "gif", "bmp", "tiff", "webp"]
    }

    var supportedImportedSoundExtensions: Set<String> {
        ["mp3", "wav", "m4a", "aiff", "aac", "caf"]
    }

    private var supportedImportedPDFExtensions: Set<String> {
        ["pdf"]
    }

    private func handleImportedSelection(_ result: Result<[URL], Error>, importMode: SettingsImportMode?) {
        guard case let .success(urls) = result else {
            return
        }

        guard let importMode else {
            return
        }

        guard let directoryURL = currentDocumentsDirectoryURL else {
            db("IMPORT_TRACE rejected reason=missing_documents_directory")
            return
        }

        switch importMode {
        case .screen:
            guard !screenImportSelectionContainsFullBackup(urls) else {
                renameAlertMessage = settingsFullBackupImportRejectedMessage
                return
            }

            let session = makePendingImportSession(
                directoryURL: directoryURL,
                importMode: .screen,
                remainingURLs: urls,
                selectedConfigURLsByName: selectedScreenConfigURLsByName(from: urls)
            )
            processPendingImportSession(session)
        case .files:
            do {
                let preflight = try makeOrdinaryFileImportPreflight(from: urls, directoryURL: directoryURL)
                guard preflight.hasDestinationConflicts else {
                    processPendingImportSession(preflight.session)
                    return
                }

                pendingOrdinaryFileImportSession = preflight.session
            } catch {
                renameAlertMessage = error.localizedDescription
            }
        case .allFiles:
            guard let zipURL = urls.first, urls.count == 1, zipURL.pathExtension.lowercased() == "zip" else {
                db("IMPORT_TRACE all_files_archive_validation=invalid reason=expected_single_zip")
                renameAlertMessage = "Restore Full Backup expects one ZIP file."
                return
            }

            do {
                let preflight = try makeFullRestorePreflight(from: zipURL, directoryURL: directoryURL)
                guard !preflight.conflictFileNameKeys.isEmpty else {
                    processPendingImportSession(preflight.session)
                    return
                }

                pendingFullRestore = PendingFullRestore(
                    session: preflight.session,
                    skipFileNameKeys: preflight.skipFileNameKeys,
                    skipTemplatePairKeys: preflight.skipTemplatePairKeys
                )
            } catch {
                db("IMPORT_TRACE all_files_archive_validation=invalid error=\(error.localizedDescription)")
                renameAlertMessage = error is SettingsArchiveError
                    ? settingsUnsupportedFullBackupZIPMessage
                    : "Couldn't import full backup: \(error.localizedDescription)"
            }
        case .tsvNewScreen:
            return
        }
    }

    private func makeOrdinaryFileImportPreflight(
        from urls: [URL],
        directoryURL: URL
    ) throws -> (session: PendingImportSession, hasDestinationConflicts: Bool) {
        guard !urls.isEmpty else {
            throw OrdinaryFileImportValidationError.emptySelection
        }

        var selectedFileNameKeys = Set<String>()
        var hasDestinationConflicts = false
        let existingFileNameKeys = existingDocumentDirectoryFileNameKeys(in: directoryURL)

        for sourceURL in urls {
            let fileName = sourceURL.lastPathComponent
            guard sanitizedArchiveFileName(fileName) == fileName else {
                throw OrdinaryFileImportValidationError.invalidFileName(fileName)
            }

            guard ordinaryImportedContentKind(for: fileName) != nil else {
                throw OrdinaryFileImportValidationError.unsupportedFile(fileName)
            }

            do {
                try validateOrdinaryImportSource(sourceURL)
            } catch let error as OrdinaryFileImportValidationError {
                throw error
            } catch {
                throw OrdinaryFileImportValidationError.unreadableFile(fileName)
            }

            let fileNameKey = fileName.lowercased()
            guard selectedFileNameKeys.insert(fileNameKey).inserted else {
                throw OrdinaryFileImportValidationError.duplicateFileName(fileName)
            }

            if existingFileNameKeys.contains(fileNameKey) {
                hasDestinationConflicts = true
            }
        }

        let session = makePendingImportSession(
            directoryURL: directoryURL,
            importMode: .files,
            remainingURLs: urls,
            selectedConfigURLsByName: [:]
        )
        return (session, hasDestinationConflicts)
    }

    private func ordinaryImportedContentKind(for fileName: String) -> ImportedContentKind? {
        let pathExtension = URL(fileURLWithPath: fileName).pathExtension.lowercased()

        guard !isScreenConfigFileName(fileName),
              pathExtension != "zip" else {
            return nil
        }

        if isScreenDocumentFileExtension(pathExtension) {
            return .document
        }
        if pathExtension == legacyScreenDocumentFileExtension {
            return .text
        }
        if pathExtension == "md" {
            return .markdown
        }
        if supportedImportedImageExtensions.contains(pathExtension) {
            return .image
        }
        if supportedImportedSoundExtensions.contains(pathExtension) {
            return .sound
        }
        if supportedImportedPDFExtensions.contains(pathExtension) {
            return .pdf
        }

        return nil
    }

    private func validateOrdinaryImportSource(_ sourceURL: URL) throws {
        let didAccessSecurityScopedResource = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccessSecurityScopedResource {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let coordinator = NSFileCoordinator()
        var validationError: Error?
        var coordinatorError: NSError?

        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                let resourceValues = try coordinatedURL.resourceValues(forKeys: [.isRegularFileKey])
                guard resourceValues.isRegularFile == true else {
                    throw OrdinaryFileImportValidationError.nonRegularFile(sourceURL.lastPathComponent)
                }

                let fileHandle = try FileHandle(forReadingFrom: coordinatedURL)
                defer {
                    try? fileHandle.close()
                }
                _ = try fileHandle.read(upToCount: 1)
            } catch {
                validationError = error
            }
        }

        if let validationError {
            throw validationError
        }
        if let coordinatorError {
            throw coordinatorError
        }
    }

    private func continuePendingOrdinaryFileImport() {
        guard let session = pendingOrdinaryFileImportSession else {
            return
        }

        pendingOrdinaryFileImportSession = nil
        processPendingImportSession(session)
    }

    private func cancelPendingOrdinaryFileImport() {
        pendingOrdinaryFileImportSession = nil
    }

    private func makeFullRestorePreflight(from zipURL: URL, directoryURL: URL) throws -> FullRestorePreflight {
        let archiveImport = try extractFullArchiveImport(from: zipURL)
        let destinationFileNameKeys = archiveImport.fileURLs.map { $0.lastPathComponent.lowercased() }
        let existingFileNameKeys = existingDocumentDirectoryFileNameKeys(in: directoryURL)
        let conflictFileNameKeys = Set(destinationFileNameKeys.filter { existingFileNameKeys.contains($0) })
        let existingTemplateDestinationKeys = existingTemplateDestinationFileNameKeys(in: directoryURL)
        let conflictingTemplatePairs = archiveImport.templatePairs.filter {
            existingTemplateDestinationKeys.contains($0.templateKey) ||
                existingTemplateDestinationKeys.contains($0.configurationKey)
        }
        let templateConflictKeys = Set(conflictingTemplatePairs.map(\.templateKey))
        let screenConflictConfigKeys = Set(archiveImport.fileURLs.compactMap { fileURL -> String? in
            guard isScreenDocumentURL(fileURL),
                  conflictFileNameKeys.contains(fileURL.lastPathComponent.lowercased()) else {
                return nil
            }

            return configFileName(forDocumentName: fileURL.lastPathComponent).lowercased()
        })

        var session = makePendingImportSession(
            directoryURL: directoryURL,
            importMode: .allFiles,
            remainingURLs: archiveImport.fileURLs,
            selectedConfigURLsByName: archiveImport.configURLsByName
        )
        session.stagedCustomPalette = archiveImport.customPalette
        session.temporaryImportDirectoryURLs.append(archiveImport.temporaryDirectoryURL)
        session.templateRestorePairs = archiveImport.templatePairs

        return FullRestorePreflight(
            session: session,
            conflictFileNameKeys: conflictFileNameKeys.union(templateConflictKeys),
            skipFileNameKeys: conflictFileNameKeys.union(screenConflictConfigKeys),
            skipTemplatePairKeys: templateConflictKeys
        )
    }

    private func existingTemplateDestinationFileNameKeys(in directoryURL: URL) -> Set<String> {
        let fileURLs = (try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        return Set(fileURLs.compactMap { url in
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true || values?.isSymbolicLink == true else { return nil }
            return templateFileNameCollisionKey(url.lastPathComponent)
        })
    }

    private func existingDocumentDirectoryFileNameKeys(in directoryURL: URL) -> Set<String> {
        let fileURLs = (try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        return Set(fileURLs.compactMap { url in
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { return nil }
            return url.lastPathComponent.lowercased()
        })
    }

    private func resolvePendingFullRestore(_ resolution: RestoreConflictResolution) {
        guard var restore = pendingFullRestore else {
            return
        }

        pendingFullRestore = nil
        switch resolution {
        case .replaceAll:
            processPendingImportSession(restore.session)
        case .skipAll:
            restore.session.skipFileNameKeys = restore.skipFileNameKeys
            restore.session.skipTemplatePairKeys = restore.skipTemplatePairKeys
            processPendingImportSession(restore.session)
        }
    }

    private func cancelPendingFullRestore() {
        guard let restore = pendingFullRestore else {
            return
        }

        cleanupTemporaryImportDirectories(restore.session.temporaryImportDirectoryURLs)
        pendingFullRestore = nil
    }

    private func makePendingImportSession(
        directoryURL: URL,
        importMode: SettingsImportMode,
        remainingURLs: [URL],
        selectedConfigURLsByName: [String: URL]
    ) -> PendingImportSession {
        return PendingImportSession(
            directoryURL: directoryURL,
            importListMode: importMode == .screen ? .files : nil,
            importMode: importMode,
            remainingURLs: remainingURLs,
            selectedConfigURLsByName: selectedConfigURLsByName,
            existingFileNames: Set(availableDocumentURLs.map { $0.lastPathComponent.lowercased() }),
            existingTextNames: Set(availableTextURLs.map { $0.lastPathComponent.lowercased() }),
            existingMarkdownNames: Set(availableMarkdownURLs.map { $0.lastPathComponent.lowercased() }),
            existingConfigNames: existingConfigFileNames(),
            existingImageNames: Set(availableImageURLs.map { $0.lastPathComponent.lowercased() }),
            existingSoundNames: Set(availableSoundURLs.map { $0.lastPathComponent.lowercased() }),
            existingPDFNames: Set(availablePDFURLs.map { $0.lastPathComponent.lowercased() })
        )
    }

    private func processPendingImportSession(_ session: PendingImportSession) {
        var session = session
        processTemplateRestorePairs(session: &session)

        while !session.remainingURLs.isEmpty {
            let sourceURL = session.remainingURLs.removeFirst()
            session.processedItemCount += 1
            let pathExtension = sourceURL.pathExtension.lowercased()
            let targetFileName = sourceURL.lastPathComponent
            let targetFileNameKey = targetFileName.lowercased()
            let targetURL = session.directoryURL.appendingPathComponent(targetFileName)
            if session.importMode == .allFiles,
               session.skipFileNameKeys.contains(targetFileNameKey) {
                continue
            }

            if pathExtension == "zip" {
                guard session.importMode == .screen || session.importMode == .allFiles else {
                    continue
                }

                do {

                    if let archiveImport = try extractFullArchiveImportIfPresent(from: sourceURL) {
                        guard session.importMode != .screen else {
                            cleanupTemporaryImportDirectories(session.temporaryImportDirectoryURLs + [archiveImport.temporaryDirectoryURL])
                            renameAlertMessage = settingsFullBackupImportRejectedMessage
                            return
                        }

                        session.importMode = .allFiles
                        session.importListMode = nil
                        session.temporaryImportDirectoryURLs.append(archiveImport.temporaryDirectoryURL)
                        session.selectedConfigURLsByName.merge(archiveImport.configURLsByName) { _, newValue in newValue }
                        session.remainingURLs = archiveImport.fileURLs + session.remainingURLs
                    } else {
                        let package = try extractScreenPackageImport(from: sourceURL)
                        session.temporaryImportDirectoryURLs.append(package.temporaryDirectoryURL)
                        if let configURL = package.configURL {
                            session.selectedConfigURLsByName[configURL.lastPathComponent.lowercased()] = configURL
                        }
                        let packageFilePaths = Set([package.documentURL.path, package.configURL?.path].compactMap { $0 })
                        session.remainingURLs = [package.documentURL] + session.remainingURLs.filter { !packageFilePaths.contains($0.path) }
                    }
                } catch {
                    db("IMPORT_TRACE zip_classification=invalid_archive filename=\(targetFileName) error=\(error.localizedDescription)")
                    db("Failed to import screen package \(targetFileName): \(error.localizedDescription)")
                    if error is SettingsArchiveError {
                        renameAlertMessage = settingsUnsupportedScreenZIPMessage
                    }
                }
                continue
            }

            if isScreenConfigFileName(targetFileName) {
                guard session.importMode == .allFiles else {
                    continue
                }

                if session.existingConfigNames.contains(targetFileNameKey) ||
                    FileManager.default.fileExists(atPath: targetURL.path) {
                    if applyPendingImportConflictIfNeeded(
                        sourceURL: sourceURL,
                        targetURL: targetURL,
                        fileName: targetFileName,
                        contentKind: .config,
                        session: &session
                    ) {
                        return
                    }
                    continue
                }

                do {
                    try importValidScreenConfig(from: sourceURL, to: targetURL)
                    recordSuccessfulImport(
                        targetURL: targetURL,
                        fileNameKey: targetFileNameKey,
                        contentKind: .config,
                        session: &session
                    )
                } catch {
                    recordImportFailure(fileName: targetFileName, error: error, session: &session)
                    db("Failed to import screen config \(targetFileName): \(error.localizedDescription)")
                }
                continue
            }

            if isScreenDocumentFileExtension(pathExtension) {
                if session.existingFileNames.contains(targetFileNameKey) ||
                    FileManager.default.fileExists(atPath: targetURL.path) {
                    if applyPendingImportConflictIfNeeded(
                        sourceURL: sourceURL,
                        targetURL: targetURL,
                        fileName: targetFileName,
                        contentKind: .document,
                        session: &session
                    ) {
                        return
                    }
                    continue
                }

                do {
                    try importFileData(from: sourceURL, to: targetURL)
                    ensureImportedScreenConfig(for: targetURL, session: session, replacingDocument: false)
                    recordSuccessfulImport(
                        targetURL: targetURL,
                        fileNameKey: targetFileNameKey,
                        contentKind: .document,
                        session: &session
                    )
                } catch {
                    recordImportFailure(fileName: targetFileName, error: error, session: &session)
                    db("Failed to import text file \(targetFileName): \(error.localizedDescription)")
                }
                continue
            }

            if pathExtension == legacyScreenDocumentFileExtension {
                guard session.importMode == .allFiles || session.importMode == .files else {
                    continue
                }

                if session.existingTextNames.contains(targetFileNameKey) ||
                    FileManager.default.fileExists(atPath: targetURL.path) {
                    if applyPendingImportConflictIfNeeded(
                        sourceURL: sourceURL,
                        targetURL: targetURL,
                        fileName: targetFileName,
                        contentKind: .text,
                        session: &session
                    ) {
                        return
                    }
                    continue
                }

                do {
                    try importFileData(from: sourceURL, to: targetURL)
                    recordSuccessfulImport(
                        targetURL: targetURL,
                        fileNameKey: targetFileNameKey,
                        contentKind: .text,
                        session: &session
                    )
                } catch {
                    recordImportFailure(fileName: targetFileName, error: error, session: &session)
                    db("Failed to import text file \(targetFileName): \(error.localizedDescription)")
                }
                continue
            }

            if pathExtension == "md" {
                guard session.importMode == .allFiles || session.importMode == .files else {
                    continue
                }

                if session.existingMarkdownNames.contains(targetFileNameKey) ||
                    FileManager.default.fileExists(atPath: targetURL.path) {
                    if applyPendingImportConflictIfNeeded(
                        sourceURL: sourceURL,
                        targetURL: targetURL,
                        fileName: targetFileName,
                        contentKind: .markdown,
                        session: &session
                    ) {
                        return
                    }
                    continue
                }

                do {
                    try importFileData(from: sourceURL, to: targetURL)
                    recordSuccessfulImport(
                        targetURL: targetURL,
                        fileNameKey: targetFileNameKey,
                        contentKind: .markdown,
                        session: &session
                    )
                } catch {
                    recordImportFailure(fileName: targetFileName, error: error, session: &session)
                }
                continue
            }

            if supportedImportedImageExtensions.contains(pathExtension) {
                guard session.importMode == .allFiles || session.importMode == .files else {
                    continue
                }

                if session.existingImageNames.contains(targetFileNameKey) ||
                    FileManager.default.fileExists(atPath: targetURL.path) {
                    if applyPendingImportConflictIfNeeded(
                        sourceURL: sourceURL,
                        targetURL: targetURL,
                        fileName: targetFileName,
                        contentKind: .image,
                        session: &session
                    ) {
                        return
                    }
                    continue
                }

                do {
                    try importFileData(from: sourceURL, to: targetURL)
                    recordSuccessfulImport(
                        targetURL: targetURL,
                        fileNameKey: targetFileNameKey,
                        contentKind: .image,
                        session: &session
                    )
                } catch {
                    recordImportFailure(fileName: targetFileName, error: error, session: &session)
                    db("Failed to import image \(targetFileName): \(error.localizedDescription)")
                }
                continue
            }

            if supportedImportedSoundExtensions.contains(pathExtension) {
                guard session.importMode == .allFiles || session.importMode == .files else {
                    continue
                }

                if session.existingSoundNames.contains(targetFileNameKey) ||
                    FileManager.default.fileExists(atPath: targetURL.path) {
                    if applyPendingImportConflictIfNeeded(
                        sourceURL: sourceURL,
                        targetURL: targetURL,
                        fileName: targetFileName,
                        contentKind: .sound,
                        session: &session
                    ) {
                        return
                    }
                    continue
                }

                do {
                    try importFileData(from: sourceURL, to: targetURL)
                    recordSuccessfulImport(
                        targetURL: targetURL,
                        fileNameKey: targetFileNameKey,
                        contentKind: .sound,
                        session: &session
                    )
                } catch {
                    recordImportFailure(fileName: targetFileName, error: error, session: &session)
                    db("Failed to import sound \(targetFileName): \(error.localizedDescription)")
                }
                continue
            }

            if supportedImportedPDFExtensions.contains(pathExtension) {
                guard session.importMode == .allFiles || session.importMode == .files else {
                    continue
                }

                if session.existingPDFNames.contains(targetFileNameKey) ||
                    FileManager.default.fileExists(atPath: targetURL.path) {
                    if applyPendingImportConflictIfNeeded(
                        sourceURL: sourceURL,
                        targetURL: targetURL,
                        fileName: targetFileName,
                        contentKind: .pdf,
                        session: &session
                    ) {
                        return
                    }
                    continue
                }

                do {
                    try importFileData(from: sourceURL, to: targetURL)
                    recordSuccessfulImport(
                        targetURL: targetURL,
                        fileNameKey: targetFileNameKey,
                        contentKind: .pdf,
                        session: &session
                    )
                } catch {
                    recordImportFailure(fileName: targetFileName, error: error, session: &session)
                    db("Failed to import pdf \(targetFileName): \(error.localizedDescription)")
                }
                continue
            }

            db("IMPORT_TRACE file_rejected filename=\(targetFileName) reason=unsupported_extension extension=\(pathExtension) mode=\(session.importMode)")
        }

        finishPendingImportSession(session)
    }

    private func processTemplateRestorePairs(session: inout PendingImportSession) {
        guard session.importMode == .allFiles, !session.templateRestorePairs.isEmpty else {
            return
        }

        let templatePairs = session.templateRestorePairs
        session.templateRestorePairs = []
        session.templateRestoreAttempted = true

        for pair in templatePairs {
            guard !session.skipTemplatePairKeys.contains(pair.templateKey) else {
                continue
            }

            do {
                _ = try restoreTemplateDocumentPair(
                    templateFileName: pair.templateFileName,
                    templateData: pair.templateData,
                    configurationData: pair.configurationData,
                    to: session.directoryURL
                )
                session.importedAnything = true
                session.importedFileCount += 1
            } catch {
                session.failedFileCount += 1
                renameAlertMessage = "Couldn't restore template \(pair.templateFileName): \(error.localizedDescription)"
            }
        }
    }

    private func recordSuccessfulImport(
        targetURL: URL,
        fileNameKey: String,
        contentKind: ImportedContentKind,
        session: inout PendingImportSession
    ) {
        session.importedAnything = true
        session.importedFileCount += 1
        switch contentKind {
        case .document:
            session.existingFileNames.insert(fileNameKey)
            if session.firstImportedDocumentURL == nil {
                session.firstImportedDocumentURL = targetURL
            }
            reloadEditorAfterSuccessfulImportIfNeeded(at: targetURL)
        case .config:
            session.existingConfigNames.insert(fileNameKey)
        case .text:
            session.existingTextNames.insert(fileNameKey)
            if session.firstImportedTextURL == nil {
                session.firstImportedTextURL = targetURL
            }
        case .markdown:
            session.existingMarkdownNames.insert(fileNameKey)
            if listMode == .markdown,
               let loadedDocumentURL,
               let selectedMarkdownFileURL,
               loadedDocumentURL.standardizedFileURL == targetURL.standardizedFileURL,
               selectedMarkdownFileURL.standardizedFileURL == targetURL.standardizedFileURL {
                loadSelectedDocumentText()
            }
        case .image:
            session.existingImageNames.insert(fileNameKey)
            if session.firstImportedImageURL == nil {
                session.firstImportedImageURL = targetURL
            }
        case .sound:
            session.existingSoundNames.insert(fileNameKey)
            if session.firstImportedSoundURL == nil {
                session.firstImportedSoundURL = targetURL
            }
        case .pdf:
            session.existingPDFNames.insert(fileNameKey)
            if session.firstImportedPDFURL == nil {
                session.firstImportedPDFURL = targetURL
            }
        case .templateDocument, .templateConfiguration:
            break
        }
    }

    private func reloadEditorAfterSuccessfulImportIfNeeded(at targetURL: URL) {
        guard listMode == .files,
              let loadedDocumentURL,
              let selectedDocumentFileURL,
              loadedDocumentURL.standardizedFileURL == targetURL.standardizedFileURL,
              selectedDocumentFileURL.standardizedFileURL == targetURL.standardizedFileURL else {
            return
        }

        loadSelectedDocumentText()
    }

    private func recordImportFailure(fileName: String, error: Error, session: inout PendingImportSession) {
        session.failedFileCount += 1
        if session.importMode == .allFiles {
            db("IMPORT_FULL_COPY_FAILED filename=\(fileName) error=\(error.localizedDescription)")
        }
    }

    private func applyPendingImportConflictIfNeeded(
        sourceURL: URL,
        targetURL: URL,
        fileName: String,
        contentKind: ImportedContentKind,
        session: inout PendingImportSession
    ) -> Bool {
        if session.importMode == .allFiles || session.importMode == .files {
            importReplacingExistingFile(
                sourceURL: sourceURL,
                targetURL: targetURL,
                fileName: fileName,
                contentKind: contentKind,
                session: &session
            )
            return false
        }

        if let resolution = session.applyToAllResolution {
            switch resolution {
            case .replace:
                importReplacingExistingFile(
                    sourceURL: sourceURL,
                    targetURL: targetURL,
                    fileName: fileName,
                    contentKind: contentKind,
                    session: &session
                )
            case .keepBoth:
                importKeepingBothFiles(
                    sourceURL: sourceURL,
                    preferredTargetURL: targetURL,
                    contentKind: contentKind,
                    session: &session
                )
            }
            return false
        }

        pendingImportSession = session
        pendingImportConflict = PendingImportConflict(
            sourceURL: sourceURL,
            targetURL: targetURL,
            fileName: fileName,
            contentKind: contentKind
        )
        isImportConflictDialogPresented = true
        return true
    }

    private func resolvePendingImportConflictByReplacing() {
        guard var session = pendingImportSession,
              let conflict = pendingImportConflict else {
            db("IMPORT_CONFLICT filename=nil action=replace continuing=false reason=missing_pending_conflict")
            return
        }

        isImportConflictDialogPresented = false
        pendingImportConflict = nil
        pendingImportSession = nil

        if importConflictApplyToAll, session.importMode == .allFiles {
            session.applyToAllResolution = .replace
        }

        importReplacingExistingFile(
            sourceURL: conflict.sourceURL,
            targetURL: conflict.targetURL,
            fileName: conflict.fileName,
            contentKind: conflict.contentKind,
            session: &session
        )
        schedulePendingImportSessionContinuation(session)
    }

    private func resolvePendingImportConflictKeepingBoth() {
        guard var session = pendingImportSession,
              let conflict = pendingImportConflict else {
            db("IMPORT_CONFLICT filename=nil action=keepBoth continuing=false reason=missing_pending_conflict")
            return
        }

        isImportConflictDialogPresented = false
        pendingImportConflict = nil
        pendingImportSession = nil

        if importConflictApplyToAll, session.importMode == .allFiles {
            session.applyToAllResolution = .keepBoth
        }

        importKeepingBothFiles(
            sourceURL: conflict.sourceURL,
            preferredTargetURL: conflict.targetURL,
            contentKind: conflict.contentKind,
            session: &session
        )
        schedulePendingImportSessionContinuation(session)
    }

    private func resolvePendingImportConflictBySkipping() {
        guard var session = pendingImportSession else {
            isImportConflictDialogPresented = false
            pendingImportConflict = nil
            return
        }

        isImportConflictDialogPresented = false
        pendingImportConflict = nil
        pendingImportSession = nil
        session.skippedFileCount += 1
        schedulePendingImportSessionContinuation(session)
    }

    private func schedulePendingImportSessionContinuation(_ session: PendingImportSession) {
        Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }

            processPendingImportSession(session)
        }
    }

    private func importReplacingExistingFile(
        sourceURL: URL,
        targetURL: URL,
        fileName: String,
        contentKind: ImportedContentKind,
        session: inout PendingImportSession
    ) {
        do {
            let targetExists = FileManager.default.fileExists(atPath: targetURL.path)

            if targetExists {
                switch contentKind {
                case .config:
                    try safelyReplaceExistingScreenConfig(from: sourceURL, to: targetURL)
                default:
                    try safelyReplaceExistingImportedFile(from: sourceURL, to: targetURL)
                }

                if contentKind == .document {
                    ensureImportedScreenConfig(for: targetURL, session: session, replacingDocument: true)
                }

                session.replacedFileCount += 1
                recordSuccessfulImport(
                    targetURL: targetURL,
                    fileNameKey: targetURL.lastPathComponent.lowercased(),
                    contentKind: contentKind,
                    session: &session
                )
                return
            }

            try importResolvedFile(
                from: sourceURL,
                to: targetURL,
                contentKind: contentKind,
                session: &session,
                replacingDocument: true
            )

        } catch {
            recordImportFailure(fileName: fileName, error: error, session: &session)
            renameAlertMessage = "Couldn't import \(fileName): \(error.localizedDescription)"
        }
    }

    private func importKeepingBothFiles(
        sourceURL: URL,
        preferredTargetURL: URL,
        contentKind: ImportedContentKind,
        session: inout PendingImportSession
    ) {
        let targetURL = uniqueImportTargetURL(for: preferredTargetURL, session: session)

        do {
            try importResolvedFile(
                from: sourceURL,
                to: targetURL,
                contentKind: contentKind,
                session: &session,
                replacingDocument: false
            )
        } catch {
            recordImportFailure(fileName: preferredTargetURL.lastPathComponent, error: error, session: &session)
            renameAlertMessage = "Couldn't import \(preferredTargetURL.lastPathComponent): \(error.localizedDescription)"
        }
    }

    private func importResolvedFile(
        from sourceURL: URL,
        to targetURL: URL,
        contentKind: ImportedContentKind,
        session: inout PendingImportSession,
        replacingDocument: Bool
    ) throws {
        switch contentKind {
        case .config:
            try importValidScreenConfig(from: sourceURL, to: targetURL)
        default:
            try importFileData(from: sourceURL, to: targetURL)
        }

        if contentKind == .document {
            ensureImportedScreenConfig(for: targetURL, session: session, replacingDocument: replacingDocument)
        }

        recordSuccessfulImport(
            targetURL: targetURL,
            fileNameKey: targetURL.lastPathComponent.lowercased(),
            contentKind: contentKind,
            session: &session
        )
    }

    private func cancelPendingImportSession() {
        isImportConflictDialogPresented = false
        guard var session = pendingImportSession else {
            db("IMPORT_CONFLICT filename=\(pendingImportConflict?.fileName ?? "nil") action=stop continuing=false reason=missing_pending_session")
            pendingImportConflict = nil
            return
        }

        session.wasCancelled = true
        pendingImportConflict = nil
        pendingImportSession = nil
        finishPendingImportSession(session)
    }

    private func finishPendingImportSession(_ session: PendingImportSession) {
        isImportConflictDialogPresented = false
        pendingImportConflict = nil
        pendingImportSession = nil
        importConflictApplyToAll = false

        cleanupTemporaryImportDirectories(session.temporaryImportDirectoryURLs)

        if session.templateRestoreAttempted {
            refreshTemplateFiles()
        }

        if session.importMode == .allFiles,
           session.failedFileCount > 0,
           renameAlertMessage == nil {
            renameAlertMessage = "Some files couldn't be restored: \(session.failedFileCount) failed."
        }

        if session.importMode == .files,
           session.failedFileCount > 0,
           renameAlertMessage == nil {
            renameAlertMessage = "Some files couldn't be imported: \(session.failedFileCount) failed."
        }

        guard session.importedAnything else { return }

        let didCompleteFullRestoreSuccessfully = session.importMode == .allFiles &&
            session.failedFileCount == 0 &&
            session.skipFileNameKeys.isEmpty &&
            session.skipTemplatePairKeys.isEmpty &&
            !session.wasCancelled &&
            renameAlertMessage == nil

        if didCompleteFullRestoreSuccessfully,
           let stagedCustomPalette = session.stagedCustomPalette,
           ESPCustomPaletteStorage.writePalette(stagedCustomPalette) {
        }

        markImportedContentChanged()

        if session.importMode != .files,
           let firstImportedDocumentURL = session.firstImportedDocumentURL {
            loadFunctionKeys(firstImportedDocumentURL)
        }

        if let firstImportedImageURL = session.firstImportedImageURL,
           session.importListMode == .images || selectedImageURL == nil {
            persistSelectedImage(firstImportedImageURL)
        }

        if let firstImportedSoundURL = session.firstImportedSoundURL,
           session.importListMode == .sounds || selectedSoundURL == nil {
            persistSelectedSound(firstImportedSoundURL)
        }

        if let firstImportedPDFURL = session.firstImportedPDFURL,
           session.importListMode == .pdfs || selectedPDFURL == nil {
            persistSelectedPDF(firstImportedPDFURL)
        }

        if session.importMode == .allFiles,
           session.failedFileCount == 0,
           session.skipFileNameKeys.isEmpty,
           session.skipTemplatePairKeys.isEmpty,
           renameAlertMessage == nil {
            showSettingsFeedback("Import Complete")
        }

        if (session.importMode == .screen || session.importMode == .files),
           session.failedFileCount == 0,
           session.skippedFileCount == 0,
           !session.wasCancelled {
            showSettingsFeedback("Import Complete")
        }
    }

    private func cleanupTemporaryImportDirectories(_ directoryURLs: [URL]) {
        for directoryURL in directoryURLs {
            try? FileManager.default.removeItem(at: directoryURL)
        }
    }

    private func screenImportSelectionContainsFullBackup(_ urls: [URL]) -> Bool {
        for url in urls where url.pathExtension.lowercased() == "zip" {
            guard (try? isFullBackupArchive(url)) == true else {
                continue
            }

            return true
        }

        return false
    }

    private func isFullBackupArchive(_ zipURL: URL) throws -> Bool {
        let archiveData = try readImportedFileData(from: zipURL)
        let entries = try SettingsArchiveFileDocument.archiveEntries(from: archiveData)
        return fullArchiveStructure(in: entries).isFullArchive
    }

    private func selectedScreenConfigURLsByName(from urls: [URL]) -> [String: URL] {
        var configURLsByName: [String: URL] = [:]

        for url in urls {
            let fileName = url.lastPathComponent
            guard fileName.lowercased().hasSuffix(".config.json") else {
                continue
            }

            configURLsByName[fileName.lowercased()] = url
        }

        return configURLsByName
    }

    private func existingConfigFileNames() -> Set<String> {
        guard let directoryURL = currentDocumentsDirectoryURL else {
            return []
        }

        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        return Set(urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true,
                  isScreenConfigFileName(url.lastPathComponent) else {
                return nil
            }

            return url.lastPathComponent.lowercased()
        })
    }

    private func extractScreenPackageImport(from zipURL: URL) throws -> ScreenPackageImport {
        let archiveData = try readImportedFileData(from: zipURL)
        let entries = try SettingsArchiveFileDocument.archiveEntries(from: archiveData)
        guard let documentEntry = entries.first(where: { entry in
            guard let fileName = sanitizedArchiveFileName(entry.fileName) else {
                return false
            }

            return isScreenDocumentFileExtension(URL(fileURLWithPath: fileName).pathExtension)
        }),
              let documentFileName = sanitizedArchiveFileName(documentEntry.fileName) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let temporaryDirectoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)

        do {
            try FileManager.default.createDirectory(
                at: temporaryDirectoryURL,
                withIntermediateDirectories: true
            )

            let documentURL = temporaryDirectoryURL.appendingPathComponent(documentFileName)
            try documentEntry.data.write(to: documentURL, options: [.atomic])

            let matchingConfigFileName = configFileName(forDocumentName: documentFileName)
            let matchingConfigKey = matchingConfigFileName.lowercased()
            var configURL: URL?

            if let configEntry = entries.first(where: { entry in
                sanitizedArchiveFileName(entry.fileName)?.lowercased() == matchingConfigKey
            }) {
                let extractedConfigURL = temporaryDirectoryURL.appendingPathComponent(matchingConfigFileName)
                try configEntry.data.write(to: extractedConfigURL, options: [.atomic])
                configURL = extractedConfigURL
            }

            return ScreenPackageImport(
                documentURL: documentURL,
                configURL: configURL,
                temporaryDirectoryURL: temporaryDirectoryURL
            )
        } catch {
            db("IMPORT_TRACE screen_package_extraction_failed error=\(error.localizedDescription)")
            try? FileManager.default.removeItem(at: temporaryDirectoryURL)
            throw error
        }
    }

    private func extractFullArchiveImport(from zipURL: URL) throws -> FullArchiveImport {
        guard let archiveImport = try extractFullArchiveImportIfPresent(from: zipURL) else {
            db("IMPORT_TRACE zip_classification=invalid_archive reason=missing_full_archive_structure")
            throw CocoaError(.fileReadCorruptFile)
        }

        return archiveImport
    }

    private func extractFullArchiveImportIfPresent(from zipURL: URL) throws -> FullArchiveImport? {
        let archiveData = try readImportedFileData(from: zipURL)
        let entries = try SettingsArchiveFileDocument.archiveEntries(from: archiveData)
        let archiveStructure = fullArchiveStructure(in: entries)

        guard archiveStructure.isFullArchive else {
            return nil
        }

        let temporaryDirectoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)

        do {
            try FileManager.default.createDirectory(
                at: temporaryDirectoryURL,
                withIntermediateDirectories: true
            )

            let classification = try classifyFullArchiveEntries(entries, temporaryDirectoryURL: temporaryDirectoryURL)
            return FullArchiveImport(
                fileURLs: classification.fileURLs,
                configURLsByName: classification.configURLsByName,
                templatePairs: classification.templatePairs,
                customPalette: classification.customPalette,
                temporaryDirectoryURL: temporaryDirectoryURL
            )
        } catch {
            db("IMPORT_TRACE full_archive_extraction_failed error=\(error.localizedDescription)")
            try? FileManager.default.removeItem(at: temporaryDirectoryURL)
            throw error
        }
    }

    private func classifyFullArchiveEntries(
        _ entries: [SettingsArchiveFileDocument.ArchiveEntry],
        temporaryDirectoryURL: URL
    ) throws -> FullArchiveEntryClassification {
        var seenFileNameKeys: Set<String> = []
        var configURLsByName: [String: URL] = [:]
        var configURLs: [URL] = []
        var screenURLs: [URL] = []
        var textURLs: [URL] = []
        var markdownURLs: [URL] = []
        var imageURLs: [URL] = []
        var soundURLs: [URL] = []
        var pdfURLs: [URL] = []
        var templateDocumentsByKey: [String: (fileName: String, data: Data)] = [:]
        var templateConfigurationsByTemplateKey: [String: Data] = [:]
        let customPalette = customPaletteFromArchiveManifest(in: entries)

        for entry in entries {
            guard entry.fileName != "Archive.json" else {
                continue
            }

            let plan = try fullArchiveEntryPlan(for: entry)
            guard !seenFileNameKeys.contains(plan.fileNameKey) else {
                throw RestoreArchiveValidationError.duplicateDestinationFilename(plan.fileName)
            }
            seenFileNameKeys.insert(plan.fileNameKey)

            switch plan.contentKind {
            case .templateDocument:
                templateDocumentsByKey[templateFileNameCollisionKey(plan.fileName)] = (
                    fileName: plan.fileName,
                    data: plan.entry.data
                )
                continue
            case .templateConfiguration:
                let templateFileName = String(plan.fileName.dropLast(".config.json".count))
                templateConfigurationsByTemplateKey[templateFileNameCollisionKey(templateFileName)] = plan.entry.data
                continue
            default:
                break
            }

            let extractedURL = temporaryDirectoryURL.appendingPathComponent(plan.fileName)
            try plan.entry.data.write(to: extractedURL, options: [.atomic])

            switch plan.contentKind {
            case .config:
                configURLsByName[plan.fileNameKey] = extractedURL
                configURLs.append(extractedURL)
            case .document:
                screenURLs.append(extractedURL)
            case .text:
                textURLs.append(extractedURL)
            case .markdown:
                markdownURLs.append(extractedURL)
            case .image:
                imageURLs.append(extractedURL)
            case .sound:
                soundURLs.append(extractedURL)
            case .pdf:
                pdfURLs.append(extractedURL)
            case .templateDocument, .templateConfiguration:
                break
            }
        }

        if let orphanedConfigurationKey = templateConfigurationsByTemplateKey.keys.first(where: {
            templateDocumentsByKey[$0] == nil
        }) {
            let orphanedFileName = entries.first(where: { entry in
                guard entry.fileName.hasPrefix("templates/") else { return false }
                let fileName = String(entry.fileName.dropFirst("templates/".count))
                guard isTemplateConfigurationURL(URL(fileURLWithPath: fileName)) else { return false }
                let templateFileName = String(fileName.dropLast(".config.json".count))
                return templateFileNameCollisionKey(templateFileName) == orphanedConfigurationKey
            })?.fileName ?? orphanedConfigurationKey
            throw RestoreArchiveValidationError.orphanedTemplateConfiguration(orphanedFileName)
        }

        let templatePairs = templateDocumentsByKey
            .map { key, document in
                TemplateArchiveRestorePair(
                    templateFileName: document.fileName,
                    templateData: document.data,
                    configurationData: templateConfigurationsByTemplateKey[key]
                )
            }
            .sorted {
                $0.templateFileName.localizedCaseInsensitiveCompare($1.templateFileName) == .orderedAscending
            }

        return FullArchiveEntryClassification(
            fileURLs: configURLs + screenURLs + textURLs + markdownURLs + imageURLs + soundURLs + pdfURLs,
            configURLsByName: configURLsByName,
            templatePairs: templatePairs,
            customPalette: customPalette
        )
    }

    private func customPaletteFromArchiveManifest(
        in entries: [SettingsArchiveFileDocument.ArchiveEntry]
    ) -> [String]? {
        guard let manifestEntry = entries.first(where: { $0.fileName == "Archive.json" }),
              let manifestObject = try? JSONSerialization.jsonObject(with: manifestEntry.data) as? [String: Any],
              let storedPalette = manifestObject["customPalette"] as? [String] else {
            return nil
        }

        guard let paletteData = try? JSONEncoder().encode(storedPalette),
              let palette = ESPCustomPaletteStorage.validatedArchivePalette(from: paletteData) else {
            return nil
        }

        return palette
    }

    private func fullArchiveEntryPlan(for entry: SettingsArchiveFileDocument.ArchiveEntry) throws -> FullArchiveEntryPlan {
        let components = entry.fileName.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard components.count == 2 else {
            throw RestoreArchiveValidationError.invalidArchivePath(entry.fileName)
        }

        let folderName = components[0]
        guard let fileName = sanitizedArchiveFileName(components[1]) else {
            throw RestoreArchiveValidationError.invalidArchivePath(entry.fileName)
        }

        if folderName == "templates" {
            guard entry.fileName == "templates/\(fileName)",
                  !entry.fileName.contains("\\") else {
                throw RestoreArchiveValidationError.invalidArchivePath(entry.fileName)
            }
        }

        let pathExtension = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        let contentKind: ImportedContentKind

        switch folderName {
        case "Configs" where isScreenConfigFileName(fileName):
            do {
                _ = try JSONDecoder().decode(ScreenConfig.self, from: entry.data)
            } catch {
                throw RestoreArchiveValidationError.invalidScreenConfiguration(fileName)
            }
            contentKind = .config
        case "Screens" where isScreenDocumentFileExtension(pathExtension):
            contentKind = .document
        case "Text" where pathExtension == legacyScreenDocumentFileExtension:
            contentKind = .text
        case "MDs" where pathExtension == "md":
            contentKind = .markdown
        case "Images" where supportedImportedImageExtensions.contains(pathExtension):
            contentKind = .image
        case "Sounds" where supportedImportedSoundExtensions.contains(pathExtension):
            contentKind = .sound
        case "PDFs" where supportedImportedPDFExtensions.contains(pathExtension):
            contentKind = .pdf
        case "templates" where isValidTemplateArchiveDocumentFileName(fileName):
            contentKind = .templateDocument
        case "templates" where isValidTemplateArchiveConfigurationFileName(fileName):
            contentKind = .templateConfiguration
        default:
            throw RestoreArchiveValidationError.unsupportedArchiveEntry(entry.fileName)
        }

        let fileNameKey: String
        switch contentKind {
        case .templateDocument, .templateConfiguration:
            fileNameKey = templateFileNameCollisionKey(fileName)
        default:
            fileNameKey = fileName.lowercased()
        }

        return FullArchiveEntryPlan(
            entry: entry,
            folderName: folderName,
            fileName: fileName,
            contentKind: contentKind,
            fileNameKey: fileNameKey
        )
    }

    private func isValidTemplateArchiveDocumentFileName(_ fileName: String) -> Bool {
        guard isTemplateDocumentFileName(fileName),
              URL(fileURLWithPath: fileName).lastPathComponent == fileName else {
            return false
        }
        guard let normalizedFileName = try? normalizedTemplateDocumentFileName(from: fileName) else {
            return false
        }
        return templateFileNameCollisionKey(normalizedFileName) == templateFileNameCollisionKey(fileName)
    }

    private func isValidTemplateArchiveConfigurationFileName(_ fileName: String) -> Bool {
        guard isTemplateConfigurationURL(URL(fileURLWithPath: fileName)),
              fileName.lowercased().hasSuffix(".config.json") else {
            return false
        }
        let templateFileName = String(fileName.dropLast(".config.json".count))
        return isValidTemplateArchiveDocumentFileName(templateFileName) &&
            fileName == templateConfigFileName(forTemplateDocumentName: templateFileName)
    }

    private func fullArchiveStructure(
        in entries: [SettingsArchiveFileDocument.ArchiveEntry]
    ) -> (
        hasManifest: Bool,
        hasScreensFolder: Bool,
        hasConfigsFolder: Bool,
        hasTextFolder: Bool,
        hasMDsFolder: Bool,
        hasImagesFolder: Bool,
        hasSoundsFolder: Bool,
        hasPDFsFolder: Bool,
        hasTemplatesFolder: Bool,
        isFullArchive: Bool
    ) {
        let hasManifest = entries.contains { $0.fileName == "Archive.json" }
        let hasScreensFolder = entries.contains { $0.fileName.hasPrefix("Screens/") }
        let hasConfigsFolder = entries.contains { $0.fileName.hasPrefix("Configs/") }
        let hasTextFolder = entries.contains { $0.fileName.hasPrefix("Text/") }
        let hasMDsFolder = entries.contains { $0.fileName.hasPrefix("MDs/") }
        let hasImagesFolder = entries.contains { $0.fileName.hasPrefix("Images/") }
        let hasSoundsFolder = entries.contains { $0.fileName.hasPrefix("Sounds/") }
        let hasPDFsFolder = entries.contains { $0.fileName.hasPrefix("PDFs/") }
        let hasTemplatesFolder = entries.contains { $0.fileName.hasPrefix("templates/") }
        let hasArchiveContentFolder = hasScreensFolder ||
            hasConfigsFolder ||
            hasTextFolder ||
            hasMDsFolder ||
            hasImagesFolder ||
            hasSoundsFolder ||
            hasPDFsFolder ||
            hasTemplatesFolder

        return (
            hasManifest: hasManifest,
            hasScreensFolder: hasScreensFolder,
            hasConfigsFolder: hasConfigsFolder,
            hasTextFolder: hasTextFolder,
            hasMDsFolder: hasMDsFolder,
            hasImagesFolder: hasImagesFolder,
            hasSoundsFolder: hasSoundsFolder,
            hasPDFsFolder: hasPDFsFolder,
            hasTemplatesFolder: hasTemplatesFolder,
            isFullArchive: hasManifest && hasArchiveContentFolder
        )
    }

    private func sanitizedArchiveFileName(_ fileName: String) -> String? {
        let lastPathComponent = URL(fileURLWithPath: fileName).lastPathComponent
        guard !lastPathComponent.isEmpty,
              lastPathComponent != ".",
              lastPathComponent != ".." else {
            return nil
        }

        return lastPathComponent
    }

    private func ensureImportedScreenConfig(
        for documentURL: URL,
        session: PendingImportSession,
        replacingDocument: Bool
    ) {
        let fileManager = FileManager.default
        let targetConfigURL = configURL(forDocumentURL: documentURL)
        let targetConfigKey = targetConfigURL.lastPathComponent.lowercased()

        if session.importMode == .allFiles,
           session.skipFileNameKeys.contains(targetConfigKey) {
            return
        }

        if session.importMode == .allFiles,
           replacingDocument,
           fileManager.fileExists(atPath: targetConfigURL.path),
           loadScreenConfig(for: documentURL) != nil {
            return
        }

        let matchingConfigFileName = configFileName(forDocumentName: documentURL.lastPathComponent).lowercased()

        if session.importMode == .allFiles,
           let sourceConfigURL = session.selectedConfigURLsByName[matchingConfigFileName] {
            do {
                if fileManager.fileExists(atPath: targetConfigURL.path) {
                    try safelyReplaceExistingScreenConfig(from: sourceConfigURL, to: targetConfigURL)
                } else {
                    try importValidScreenConfig(from: sourceConfigURL, to: targetConfigURL)
                }

                if loadScreenConfig(for: documentURL) != nil {
                    return
                }
            } catch {
                db("Failed to import screen config \(sourceConfigURL.lastPathComponent): \(error.localizedDescription)")
                return
            }
        }

        if session.importMode == .allFiles {
            createDefaultScreenConfigIfNeeded(for: documentURL)
            return
        }

        if fileManager.fileExists(atPath: targetConfigURL.path) {
            if replacingDocument {
                try? fileManager.removeItem(at: targetConfigURL)
            } else {
                if loadScreenConfig(for: documentURL) != nil {
                    return
                }

                try? fileManager.removeItem(at: targetConfigURL)
            }
        }

        if let sourceConfigURL = session.selectedConfigURLsByName[matchingConfigFileName] {
            do {
                if fileManager.fileExists(atPath: targetConfigURL.path) {
                    try fileManager.removeItem(at: targetConfigURL)
                }

                try importFileData(from: sourceConfigURL, to: targetConfigURL)

                if loadScreenConfig(for: documentURL) != nil {
                    return
                }

                try? fileManager.removeItem(at: targetConfigURL)
            } catch {
                db("Failed to import screen config \(sourceConfigURL.lastPathComponent): \(error.localizedDescription)")
                try? fileManager.removeItem(at: targetConfigURL)
            }
        }

        createDefaultScreenConfigIfNeeded(for: documentURL)
    }

    private func createDefaultScreenConfigIfNeeded(for documentURL: URL) {
        guard loadScreenConfig(for: documentURL) == nil else {
            return
        }

        let requiredBoxCount = requiredBoxCountForImportedDocument(at: documentURL)
        _ = ensureScreenConfigFile(for: documentURL, requiredBoxCount: requiredBoxCount)
    }

    private func importValidScreenConfig(from sourceURL: URL, to targetURL: URL) throws {
        try importFileData(from: sourceURL, to: targetURL)
        let data = try Data(contentsOf: targetURL)

        do {
            _ = try JSONDecoder().decode(ScreenConfig.self, from: data)
        } catch {
            try? FileManager.default.removeItem(at: targetURL)
            throw error
        }
    }

    private func safelyReplaceExistingScreenConfig(from sourceURL: URL, to targetURL: URL) throws {
        let configData = try readImportedFileData(from: sourceURL)
        _ = try JSONDecoder().decode(ScreenConfig.self, from: configData)
        try safelyReplaceExistingImportedFile(from: sourceURL, to: targetURL)
    }

    private func isScreenConfigFileName(_ fileName: String) -> Bool {
        fileName.lowercased().hasSuffix(".config.json")
    }

    private func uniqueImportTargetURL(for preferredTargetURL: URL, session: PendingImportSession) -> URL {
        let directoryURL = preferredTargetURL.deletingLastPathComponent()
        let fileName = preferredTargetURL.lastPathComponent
        let baseName: String
        let suffix: String

        if isScreenConfigFileName(fileName) {
            baseName = String(fileName.dropLast(".config.json".count))
            suffix = ".config.json"
        } else {
            baseName = preferredTargetURL.deletingPathExtension().lastPathComponent
            suffix = ".\(preferredTargetURL.pathExtension)"
        }

        var index = 2
        while true {
            let candidateFileName = "\(baseName) \(index)\(suffix)"
            let candidateURL = directoryURL.appendingPathComponent(candidateFileName)
            let candidateKey = candidateFileName.lowercased()

            if !FileManager.default.fileExists(atPath: candidateURL.path),
               !session.existingFileNames.contains(candidateKey),
               !session.existingTextNames.contains(candidateKey),
               !session.existingMarkdownNames.contains(candidateKey),
               !session.existingConfigNames.contains(candidateKey),
               !session.existingImageNames.contains(candidateKey),
               !session.existingSoundNames.contains(candidateKey),
               !session.existingPDFNames.contains(candidateKey) {
                return candidateURL
            }

            index += 1
        }
    }

    private func requiredBoxCountForImportedDocument(at documentURL: URL) -> Int {
        guard let contents = try? String(contentsOf: documentURL, encoding: .utf8) else {
            return 1
        }

        return requiredBoxCountForDocumentText(contents)
    }

    private func requiredBoxCountForDocumentText(_ contents: String) -> Int {
        let slotLines = contents
            .components(separatedBy: CharacterSet.newlines.union(.init(charactersIn: "\t")))
            .filter { line in
                let normalizedLine = line.replacingOccurrences(of: "\r", with: "")
                let trimmedLine = normalizedLine.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmedLine.isEmpty && !trimmedLine.hasPrefix("//")
            }

        return min(max(slotLines.count, 1), maxFunctionKeyCount)
    }

    private func handleDocumentImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else {
            if case let .failure(error) = result {
                renameAlertMessage = error.localizedDescription
            }
            return
        }

        guard let directoryURL = currentDocumentsDirectoryURL else {
            renameAlertMessage = "Couldn't access the documents folder."
            return
        }

        var existingFileNames = Set(availableDocumentURLs.map { $0.lastPathComponent.lowercased() })
        var duplicateFileNames: [String] = []

        for sourceURL in urls {
            guard isScreenDocumentURL(sourceURL) else {
                renameAlertMessage = "Only screen document files can be imported."
                return
            }

            let targetFileName = sourceURL.lastPathComponent
            let targetURL = directoryURL.appendingPathComponent(targetFileName)

            if existingFileNames.contains(targetFileName.lowercased()) {
                duplicateFileNames.append(targetFileName)
                continue
            }

            do {
                try importFileData(from: sourceURL, to: targetURL)
                existingFileNames.insert(targetFileName.lowercased())
            } catch {
                renameAlertMessage = "Couldn't import the file: \(error.localizedDescription)"
                return
            }
        }

        markImportedContentChanged()

        if let firstImportedURL = urls.first(where: { !duplicateFileNames.contains($0.lastPathComponent) }) {
            loadFunctionKeys(directoryURL.appendingPathComponent(firstImportedURL.lastPathComponent))
        }

        if let duplicateFileName = duplicateFileNames.first {
            renameAlertMessage = duplicateFileNames.count == 1
                ? "a file with that name already exists."
                : "Some files were skipped because they already exist. First skipped: \(duplicateFileName)"
        }
    }

    private func handleImageImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else {
            if case let .failure(error) = result {
                renameAlertMessage = error.localizedDescription
            }
            return
        }

        guard let directoryURL = currentDocumentsDirectoryURL else {
            renameAlertMessage = "Couldn't access the documents folder."
            return
        }

        var existingImageNames = Set(availableImageURLs.map { $0.lastPathComponent.lowercased() })
        var duplicateImageNames: [String] = []

        for sourceURL in urls {
            guard supportedImportedImageExtensions.contains(sourceURL.pathExtension.lowercased()) else {
                renameAlertMessage = "Only supported image files can be imported."
                return
            }

            let targetFileName = sourceURL.lastPathComponent
            let targetURL = directoryURL.appendingPathComponent(targetFileName)

            if existingImageNames.contains(targetFileName.lowercased()) {
                duplicateImageNames.append(targetFileName)
                continue
            }

            do {
                if FileManager.default.fileExists(atPath: targetURL.path) {
                    duplicateImageNames.append(targetFileName)
                    continue
                }
                try importFileData(from: sourceURL, to: targetURL)
                existingImageNames.insert(targetFileName.lowercased())
            } catch {
                renameAlertMessage = "Couldn't import the image: \(error.localizedDescription)"
                return
            }
        }

        if !availableImageURLs.isEmpty {
            let previousImageURL = selectedImageURL
            markImportedContentChanged()
            if let previousImageURL,
               let refreshedImageIndex = availableImageURLs.firstIndex(where: { $0.lastPathComponent == previousImageURL.lastPathComponent }) {
                persistSelectedImage(availableImageURLs[refreshedImageIndex])
            }
        } else {
            markImportedContentChanged()
        }

        if let duplicateImageName = duplicateImageNames.first {
            renameAlertMessage = duplicateImageNames.count == 1
                ? "a file with that name already exists."
                : "Some images were skipped because they already exist. First skipped: \(duplicateImageName)"
        }
    }

    private func handleSoundImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else {
            if case let .failure(error) = result {
                renameAlertMessage = error.localizedDescription
            }
            return
        }

        guard let directoryURL = currentDocumentsDirectoryURL else {
            renameAlertMessage = "Couldn't access the documents folder."
            return
        }

        var existingSoundNames = Set(availableSoundURLs.map { $0.lastPathComponent.lowercased() })
        var duplicateSoundNames: [String] = []

        for sourceURL in urls {
            guard supportedImportedSoundExtensions.contains(sourceURL.pathExtension.lowercased()) else {
                renameAlertMessage = "Only supported sound files can be imported."
                return
            }

            let targetFileName = sourceURL.lastPathComponent
            let targetURL = directoryURL.appendingPathComponent(targetFileName)

            if existingSoundNames.contains(targetFileName.lowercased()) {
                duplicateSoundNames.append(targetFileName)
                continue
            }

            do {
                if FileManager.default.fileExists(atPath: targetURL.path) {
                    duplicateSoundNames.append(targetFileName)
                    continue
                }
                try importFileData(from: sourceURL, to: targetURL)
                existingSoundNames.insert(targetFileName.lowercased())
            } catch {
                renameAlertMessage = "Couldn't import the sound: \(error.localizedDescription)"
                return
            }
        }

        markImportedContentChanged()

        if let firstImportedURL = urls.first(where: { !duplicateSoundNames.contains($0.lastPathComponent) }) {
            persistSelectedSound(directoryURL.appendingPathComponent(firstImportedURL.lastPathComponent))
        }

        if let duplicateSoundName = duplicateSoundNames.first {
            renameAlertMessage = duplicateSoundNames.count == 1
                ? "a file with that name already exists."
                : "Some sounds were skipped because they already exist. First skipped: \(duplicateSoundName)"
        }
    }

    private func nextAvailableNewDocumentURL() -> URL? {
        guard let directoryURL = currentDocumentsDirectoryURL else {
            return nil
        }

        let fileExtension = screenDocumentFileExtension
        var candidateName = "new.\(fileExtension)"
        var suffix = 0

        while true {
            let candidateURL = directoryURL.appendingPathComponent(candidateName)
            if !FileManager.default.fileExists(atPath: candidateURL.path) {
                return candidateURL
            }

            suffix += 1
            candidateName = "new_\(suffix).\(fileExtension)"
        }
    }

    var currentDocumentsDirectoryURL: URL? {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    private func markImportedContentChanged() {
        refreshDocumentFiles()
        importRefreshID = UUID()
    }

    private func markDeletedAllDataChanged() {
        refreshDocumentFilesAfterDeletingAllData()
        importRefreshID = UUID()
    }

    private func readImportedFileData(from sourceURL: URL) throws -> Data {
        let didAccessSecurityScopedResource = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccessSecurityScopedResource {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let coordinator = NSFileCoordinator()
        var importedData: Data?
        var importError: Error?
        var coordinatorError: NSError?

        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                importedData = try Data(contentsOf: coordinatedURL)
            } catch {
                importError = error
            }
        }

        if let importError {
            throw importError
        }

        if let coordinatorError {
            throw coordinatorError
        }

        guard let importedData else {
            throw CocoaError(.fileReadUnknown)
        }

        return importedData
    }

    private func safelyReplaceExistingImportedFile(from sourceURL: URL, to targetURL: URL) throws {
        let fileManager = FileManager.default
        let replacementDirectoryURL = try fileManager.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: targetURL,
            create: true
        )
        defer {
            try? fileManager.removeItem(at: replacementDirectoryURL)
        }

        let stagedURL = replacementDirectoryURL
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(targetURL.pathExtension)

        let expectedFileSize = try stageImportedFileData(from: sourceURL, to: stagedURL)
        try verifyStagedReplacement(at: stagedURL, expectedFileSize: expectedFileSize)

        do {
            _ = try fileManager.replaceItemAt(
                targetURL,
                withItemAt: stagedURL,
                backupItemName: nil,
                options: [.usingNewMetadataOnly]
            )
        } catch {
            let nsError = error as NSError
            if let recoveryURL = nsError.userInfo["NSFileOriginalItemLocationKey"] as? URL {
                db("IMPORT_TRACE replacement_failed original_recovery_location=\(recoveryURL.path)")
            } else if let recoveryURL = nsError.userInfo["NSFileOriginalItemLocationKey"] as? NSURL {
                db("IMPORT_TRACE replacement_failed original_recovery_location=\(recoveryURL.path ?? "")")
            }

            let destinationStillExists = fileManager.fileExists(atPath: targetURL.path)
            db("IMPORT_TRACE replacement_failed destination_exists=\(destinationStillExists) destination=\(targetURL.path) error=\(error.localizedDescription)")
            throw error
        }
    }

    private func stageImportedFileData(from sourceURL: URL, to stagedURL: URL) throws -> Int? {
        let didAccessSecurityScopedResource = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccessSecurityScopedResource {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let coordinator = NSFileCoordinator()
        var importError: Error?
        var coordinatorError: NSError?
        var expectedFileSize: Int?

        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                expectedFileSize = try? coordinatedURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
                try FileManager.default.createDirectory(
                    at: stagedURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )

                do {
                    try FileManager.default.copyItem(at: coordinatedURL, to: stagedURL)
                } catch {
                    try? FileManager.default.removeItem(at: stagedURL)
                    let importedData = try Data(contentsOf: coordinatedURL)
                    try importedData.write(to: stagedURL, options: .atomic)
                }
            } catch {
                importError = error
            }
        }

        if let importError {
            throw importError
        }

        if let coordinatorError {
            throw coordinatorError
        }

        return expectedFileSize
    }

    private func verifyStagedReplacement(at stagedURL: URL, expectedFileSize: Int?) throws {
        let values = try stagedURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true,
              let stagedFileSize = values.fileSize else {
            throw CocoaError(.fileWriteUnknown)
        }

        if let expectedFileSize,
           stagedFileSize != expectedFileSize {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private func importFileData(from sourceURL: URL, to targetURL: URL) throws {
        let didAccessSecurityScopedResource = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccessSecurityScopedResource {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let coordinator = NSFileCoordinator()
        var importError: Error?
        var coordinatorError: NSError?

        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                try FileManager.default.createDirectory(
                    at: targetURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )

                let temporaryURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(targetURL.pathExtension)

                defer {
                    try? FileManager.default.removeItem(at: temporaryURL)
                }

                do {
                    try FileManager.default.copyItem(at: coordinatedURL, to: temporaryURL)
                } catch {
                    let importedData = try Data(contentsOf: coordinatedURL)
                    try importedData.write(to: temporaryURL, options: .atomic)
                }

                try FileManager.default.moveItem(at: temporaryURL, to: targetURL)
            } catch {
                db("IMPORT_TRACE copy_failure source=\(coordinatedURL.path) destination=\(targetURL.path) error=\(error.localizedDescription)")
                importError = error
            }
        }

        if let importError {
            db("IMPORT_TRACE copy_throwing source=\(sourceURL.path) destination=\(targetURL.path) error=\(importError.localizedDescription)")
            throw importError
        }

        if let coordinatorError {
            db("IMPORT_TRACE copy_coordinator_error source=\(sourceURL.path) destination=\(targetURL.path) error=\(coordinatorError.localizedDescription)")
            throw coordinatorError
        }
    }
	
    private var hasArchiveExportContent: Bool {
        !availableDocumentURLs.isEmpty ||
            !availableTextURLs.isEmpty ||
            !availableMarkdownURLs.isEmpty ||
            !availableImageURLs.isEmpty ||
            !availableSoundURLs.isEmpty ||
            !availablePDFURLs.isEmpty ||
            !availableTemplateURLsForArchiveExport.isEmpty
    }

    private var availableTemplateURLsForArchiveExport: [URL] {
        guard let documentsDirectoryURL = currentDocumentsDirectoryURL else {
            return []
        }

        return discoverTemplateDocumentURLs(in: documentsDirectoryURL)
    }

    private var archiveExportType: UTType {
        UTType(filenameExtension: "zip") ?? .data
    }

    private func archiveExportDefaultFilename() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyMMdd_HHmmss"
        return "ESP_\(formatter.string(from: Date())).zip"
    }

    private func makeFullArchiveData() throws -> Data {
        var entries: [SettingsArchiveFileDocument.ArchiveEntry] = [
            SettingsArchiveFileDocument.ArchiveEntry(
                fileName: "Archive.json",
                data: try archiveManifestData()
            )
        ]

        for screenURL in availableDocumentURLs {
            entries.append(
                SettingsArchiveFileDocument.ArchiveEntry(
                    fileName: "Screens/\(screenURL.lastPathComponent)",
                    data: try Data(contentsOf: screenURL)
                )
            )
            entries.append(
                SettingsArchiveFileDocument.ArchiveEntry(
                    fileName: "Configs/\(configFileName(forDocumentName: screenURL.lastPathComponent))",
                    data: try screenPackageConfigData(
                        for: screenURL,
                        documentFileName: screenURL.lastPathComponent
                    )
                )
            )
        }

        try appendArchiveEntries(
            from: availableTextURLs,
            folderName: "Text",
            to: &entries
        )
        try appendArchiveEntries(
            from: availableMarkdownURLs,
            folderName: "MDs",
            to: &entries
        )
        try appendArchiveEntries(
            from: availableImageURLs,
            folderName: "Images",
            to: &entries
        )
        try appendArchiveEntries(
            from: availableSoundURLs,
            folderName: "Sounds",
            to: &entries
        )
        try appendArchiveEntries(
            from: availablePDFURLs,
            folderName: "PDFs",
            to: &entries
        )
        try appendTemplateArchiveEntries(to: &entries)

        return try SettingsArchiveFileDocument.makeArchiveData(with: entries)
    }

    private func appendTemplateArchiveEntries(
        to entries: inout [SettingsArchiveFileDocument.ArchiveEntry]
    ) throws {
        for templateURL in availableTemplateURLsForArchiveExport {
            entries.append(
                SettingsArchiveFileDocument.ArchiveEntry(
                    fileName: "templates/\(templateURL.lastPathComponent)",
                    data: try Data(contentsOf: templateURL)
                )
            )

            let configurationURL = templateConfigURL(forTemplateDocumentURL: templateURL)
            guard FileManager.default.fileExists(atPath: configurationURL.path) else {
                continue
            }

            let resourceValues = try configurationURL.resourceValues(forKeys: [.isRegularFileKey])
            guard resourceValues.isRegularFile == true else {
                throw CocoaError(.fileReadUnknown)
            }

            entries.append(
                SettingsArchiveFileDocument.ArchiveEntry(
                    fileName: "templates/\(configurationURL.lastPathComponent)",
                    data: try Data(contentsOf: configurationURL)
                )
            )
        }
    }

    private func appendArchiveEntries(
        from fileURLs: [URL],
        folderName: String,
        to entries: inout [SettingsArchiveFileDocument.ArchiveEntry]
    ) throws {
        for fileURL in fileURLs {
            entries.append(
                SettingsArchiveFileDocument.ArchiveEntry(
                    fileName: "\(folderName)/\(fileURL.lastPathComponent)",
                    data: try Data(contentsOf: fileURL)
                )
            )
        }
    }

    private func archiveManifestData() throws -> Data {
        let customPalette = ESPCustomPaletteStorage.currentPalette()
        let manifest: [String: Any] = [
            "archiveFormatVersion": 1,
            "app": "ESP32BLE",
            "customPalette": customPalette
        ]
        return try JSONSerialization.data(
            withJSONObject: manifest,
            options: [.prettyPrinted, .sortedKeys]
        )
    }

    private func sendKeyboardTimingCommand() {
        ble.sendKeyboardTiming(onMs: Int(keyboardTimingOnMs), offMs: Int(keyboardTimingOffMs))
    }

    private var resolvedTextToSpeechVoiceIdentifier: String {
        resolvedSpeechVoiceIdentifier
    }

    private var selectedSpeechVoiceDisplayName: String {
        guard let selectedVoice = availableSpeechVoices.first(where: { $0.identifier == resolvedTextToSpeechVoiceIdentifier }) else {
            return "voice"
        }

        if isSavedSpeechVoiceUnavailable {
            return "Saved voice unavailable; using \(selectedVoice.name)"
        }

        return selectedVoice.name
    }

    private func loadSpeechVoicesIfNeeded(forceRefresh: Bool = false) {
        guard forceRefresh || availableSpeechVoices.isEmpty else {
            updateResolvedSpeechVoiceSelection()
            return
        }

        let loadedSystemVoices = AVSpeechSynthesisVoice.speechVoices()
        availableSystemSpeechVoices = loadedSystemVoices
        let loadedVoices = loadedSystemVoices
            .map { voice in
                let locale = Locale(identifier: voice.language)
                let localeName = Locale.current.localizedString(forIdentifier: voice.language) ?? voice.language
                let languageCode = locale.language.languageCode?.identifier.lowercased() ?? voice.language.lowercased()
                let regionCode = locale.region?.identifier.uppercased() ?? ""
                let baseLanguageDisplayName = Locale.current.localizedString(forLanguageCode: languageCode) ?? languageCode
                let regionDisplayName = regionCode.isEmpty
                    ? ""
                    : (Locale.current.localizedString(forRegionCode: regionCode) ?? regionCode)
                let languageAndRegion = regionDisplayName.isEmpty
                    ? baseLanguageDisplayName
                    : "\(baseLanguageDisplayName) (\(regionDisplayName))"
                return SpeechVoiceOption(
                    identifier: voice.identifier,
                    localeIdentifier: voice.language,
                    languageCode: languageCode,
                    regionCode: regionCode,
                    baseLanguageDisplayName: baseLanguageDisplayName,
                    regionDisplayName: regionDisplayName,
                    languageDisplayName: localeName,
                    name: voice.name,
                    menuTitle: "\(languageAndRegion) — \(voice.name)"
                )
            }

        availableSpeechVoices = orderedSpeechVoices(loadedVoices)
        updateResolvedSpeechVoiceSelection()
    }

    private func updateResolvedSpeechVoiceSelection() {
        guard !availableSystemSpeechVoices.isEmpty else {
            savedSpeechVoiceIdentifier = ""
            resolvedSpeechVoiceIdentifier = ""
            isSavedSpeechVoiceUnavailable = false
            return
        }

        let savedIdentifier: String
        if let documentURL = selectedDocumentFileURL {
            savedIdentifier = loadScreenConfig(for: documentURL)?.speechVoiceIdentifier ?? ""
        } else {
            savedIdentifier = ""
        }

        savedSpeechVoiceIdentifier = savedIdentifier
        isSavedSpeechVoiceUnavailable = !savedIdentifier.isEmpty &&
            !availableSystemSpeechVoices.contains(where: { $0.identifier == savedIdentifier })
        resolvedSpeechVoiceIdentifier = espResolvedSpeechVoice(
            savedIdentifier: savedIdentifier,
            availableVoices: availableSystemSpeechVoices
        )?.identifier ?? availableSpeechVoices.first?.identifier ?? ""
    }

    private func orderedSpeechVoices(_ voices: [SpeechVoiceOption]) -> [SpeechVoiceOption] {
        voices.sorted { leftVoice, rightVoice in
            let languageComparison = leftVoice.baseLanguageDisplayName.localizedCaseInsensitiveCompare(
                rightVoice.baseLanguageDisplayName
            )
            if languageComparison != .orderedSame {
                return languageComparison == .orderedAscending
            }

            let languageCodeComparison = leftVoice.languageCode.localizedCaseInsensitiveCompare(rightVoice.languageCode)
            if languageCodeComparison != .orderedSame {
                return languageCodeComparison == .orderedAscending
            }

            let regionComparison = leftVoice.regionDisplayName.localizedCaseInsensitiveCompare(rightVoice.regionDisplayName)
            if regionComparison != .orderedSame {
                return regionComparison == .orderedAscending
            }

            let regionCodeComparison = leftVoice.regionCode.localizedCaseInsensitiveCompare(rightVoice.regionCode)
            if regionCodeComparison != .orderedSame {
                return regionCodeComparison == .orderedAscending
            }

            let nameComparison = leftVoice.name.localizedCaseInsensitiveCompare(rightVoice.name)
            if nameComparison != .orderedSame {
                return nameComparison == .orderedAscending
            }

            let localeComparison = leftVoice.localeIdentifier.localizedCaseInsensitiveCompare(rightVoice.localeIdentifier)
            if localeComparison != .orderedSame {
                return localeComparison == .orderedAscending
            }

            return leftVoice.identifier.localizedCaseInsensitiveCompare(rightVoice.identifier) == .orderedAscending
        }
    }

    private func previewSpeechVoice(_ voice: SpeechVoiceOption) {
        speechSynthesizer.stopSpeaking(at: .immediate)

        let utterance = AVSpeechUtterance(string: "\(voice.name). \(voice.languageDisplayName)")
        utterance.voice = AVSpeechSynthesisVoice(identifier: voice.identifier)
        utterance.rate = Float(clampedTextToSpeechRate)
        speechSynthesizer.speak(utterance)
    }

    private func previewCurrentSpeechVoice() {
        guard let voice = availableSpeechVoices.first(where: { $0.identifier == resolvedTextToSpeechVoiceIdentifier }) else {
            return
        }

        previewSpeechVoice(voice)
    }

    private var clampedTextToSpeechRate: Double {
        min(max(textToSpeechRate, minimumTextToSpeechRate), maximumTextToSpeechRate)
    }

    private var textToSpeechRateLabel: String {
        String(format: "%.1f", clampedTextToSpeechPercentage / 100)
    }

    private var speechRatePercentageBinding: Binding<Double> {
        Binding(
            get: { clampedTextToSpeechPercentage },
            set: { newValue in
                let snappedPercentage = (newValue / textToSpeechPercentageStep).rounded() * textToSpeechPercentageStep
                textToSpeechRate = defaultTextToSpeechRate * min(max(snappedPercentage, minimumTextToSpeechPercentage), maximumTextToSpeechPercentage) / 100
            }
        )
    }

    private var clampedTextToSpeechPercentage: Double {
        let rawPercentage = (clampedTextToSpeechRate / defaultTextToSpeechRate) * 100
        let snappedPercentage = (rawPercentage / textToSpeechPercentageStep).rounded() * textToSpeechPercentageStep
        return min(max(snappedPercentage, minimumTextToSpeechPercentage), maximumTextToSpeechPercentage)
    }

    private var minimumTextToSpeechRate: Double {
        defaultTextToSpeechRate * minimumTextToSpeechPercentage / 100
    }

    private var maximumTextToSpeechRate: Double {
        defaultTextToSpeechRate * maximumTextToSpeechPercentage / 100
    }

}

private struct SpeechVoiceOption: Identifiable, Equatable {
    let identifier: String
    let localeIdentifier: String
    let languageCode: String
    let regionCode: String
    let baseLanguageDisplayName: String
    let regionDisplayName: String
    let languageDisplayName: String
    let name: String
    let menuTitle: String

    var id: String { identifier }
}

private let settingsFullBackupImportRejectedMessage = """
This ZIP contains a full backup, including screens, images, sounds, text files and PDFs.

Import Screen(s) only accepts individual .screen files or ZIP packages containing screens and their configurations.

To import this backup, select Restore Full Backup from the Import menu.
"""

private let settingsUnsupportedFullBackupZIPMessage = """
This ZIP archive uses a compression format or ZIP feature that ESP cannot read.

ESP currently supports ZIP archives created by its own Export Backup function.

To restore a full backup, please use a ZIP file previously exported by ESP.
"""

private let settingsUnsupportedScreenZIPMessage = """
This ZIP archive uses a compression format or ZIP feature that ESP cannot read.

ESP currently supports screen ZIP archives created by its own Export function.
"""

private struct SettingsRenameAlertModifier: ViewModifier {
    @Binding var message: String?
    let isPresented: Binding<Bool>

    private var alertTitle: String {
        if message == settingsFullBackupImportRejectedMessage {
            return "Full Backup Detected"
        }

        if message == settingsUnsupportedFullBackupZIPMessage ||
            message == settingsUnsupportedScreenZIPMessage {
            return "Unsupported ZIP Format"
        }

        return "Alert"
    }

    private var dismissButtonTitle: String {
        message == settingsFullBackupImportRejectedMessage ? "Dismiss" : "OK"
    }

    func body(content: Content) -> some View {
        content.alert(alertTitle, isPresented: isPresented) {
            Button(dismissButtonTitle, role: .cancel) {
                message = nil
            }
        } message: {
            Text(message ?? "")
        }
    }
}

private struct DeleteAllDataConfirmationModifier: ViewModifier {
    @Binding var isPresented: Bool
    let deleteAllData: () -> Void

    func body(content: Content) -> some View {
        content.alert("Delete All Data?", isPresented: $isPresented) {
            Button("Cancel", role: .cancel) { }
            Button("Delete All", role: .destructive) {
                deleteAllData()
            }
        } message: {
            Text("This will permanently delete all ESP32 screen files, configs, text files, images, sounds, and PDFs.\n\nTHIS CANNOT BE UNDONE.")
        }
    }
}

private struct RestoreAllFilesConfirmationModifier: ViewModifier {
    @Binding var isPresented: Bool
    let restoreAllFiles: () -> Void

    func body(content: Content) -> some View {
        content.alert("Restore All Files?", isPresented: $isPresented) {
            Button("Cancel", role: .cancel) { }
            Button("Restore") {
                restoreAllFiles()
            }
        } message: {
            Text("This will restore all files from the backup archive.\n\nExisting files with the same name will be replaced.")
        }
    }
}

private extension VerticalAlignment {
    private enum SliderTrackCenterAlignment: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions[VerticalAlignment.center]
        }
    }

    static let sliderTrackCenter = VerticalAlignment(SliderTrackCenterAlignment.self)
}

private struct ESPHelpView: View {
    let onClose: () -> Void
    let onRequestDedicatedManual: (() -> Void)?
    let initialRecommendedDestination: ESPHelpDestination?
    @State private var path: [ESPHelpDestination] = []
    @State private var recommendedDestination: ESPHelpDestination?
    @State private var recommendedUsingESPSection: ESPHelpUsingESPSection?
    @State private var preloadedFirstPage = ESPHelpHTMLView.PreloadedFirstPage()

    init(
        initialRecommendedDestination: ESPHelpDestination? = nil,
        onRequestDedicatedManual: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.onClose = onClose
        self.onRequestDedicatedManual = onRequestDedicatedManual
        self.initialRecommendedDestination = initialRecommendedDestination
        _recommendedDestination = State(initialValue: initialRecommendedDestination)
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()

            NavigationStack(path: $path) {
                ESPHelpContentsView(
                    recommendedDestination: recommendedDestination,
                    onClose: closeHelp,
                    onAppear: preloadedFirstPage.preloadIfNeeded,
                    onRequestDedicatedManual: onRequestDedicatedManual
                )
                    .navigationDestination(for: ESPHelpDestination.self) { destination in
                        switch destination {
                        case .topic(let topic):
                            ESPHelpTopicPager(
                                initialTopic: topic,
                                pages: topic.pages,
                                title: topic.title,
                                onHome: { returnToContents(recommending: .topic(topic)) },
                                onContentsSelection: clearRecommendation,
                                onClose: closeHelp,
                                preloadedFirstPage: preloadedFirstPage
                            )

                        case .usingESPMenu:
                            ESPHelpUsingESPMenuView(
                                recommendedSection: recommendedUsingESPSection,
                                onReturnToContents: { returnToContents(recommending: .topic(.usingESP)) },
                                onContentsSelection: clearRecommendation,
                                onClose: closeHelp
                            )

                        case .usingESPSection(let section):
                            ESPHelpTopicPager(
                                initialTopic: .usingESP,
                                pages: section.pages,
                                title: section.title,
                                onHome: { returnToUsingESPMenu(recommending: section) },
                                onContentsSelection: clearUsingESPSectionRecommendation,
                                onClose: closeHelp,
                                preloadedFirstPage: preloadedFirstPage
                            )

                        case .completeUserManual:
                            ESPHelpUserManualView(
                                onReturnToContents: returnToContents(recommending:),
                                onContentsSelection: clearRecommendation,
                                onClose: closeHelp
                            )
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar)
            }
            .onAppear {
                path = []
                recommendedDestination = initialRecommendedDestination
                recommendedUsingESPSection = nil
            }
        }
    }

    private func returnToContents(recommending destination: ESPHelpDestination?) {
        path = []
        recommendedDestination = destination
    }

    private func clearRecommendation() {
        recommendedDestination = nil
    }

    private func returnToUsingESPMenu(recommending section: ESPHelpUsingESPSection) {
        recommendedUsingESPSection = section
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    private func clearUsingESPSectionRecommendation() {
        recommendedUsingESPSection = nil
    }

    private func closeHelp() {
        path = []
        recommendedDestination = nil
        recommendedUsingESPSection = nil
        onClose()
    }
}

private enum ESPHelpDestination: Hashable {
    case topic(ESPHelpTopic)
    case usingESPMenu
    case usingESPSection(ESPHelpUsingESPSection)
    case completeUserManual
}

private enum ESPHelpUsingESPSection: CaseIterable, Hashable, Identifiable {
    case gettingStarted
    case creatingAndEditing
    case commandsAndControls
    case mediaAndAppearance
    case filesAndSettings

    var id: Self { self }

    var title: String {
        switch self {
        case .gettingStarted: "Getting Started"
        case .creatingAndEditing: "Creating and Editing"
        case .commandsAndControls: "Commands and Controls"
        case .mediaAndAppearance: "Media and Appearance"
        case .filesAndSettings: "Files and Settings"
        }
    }

    var symbolName: String {
        switch self {
        case .gettingStarted: "hand.tap"
        case .creatingAndEditing: "slider.horizontal.3"
        case .commandsAndControls: "command"
        case .mediaAndAppearance: "photo.on.rectangle"
        case .filesAndSettings: "folder"
        }
    }

    var iconColor: Color {
        switch self {
        case .gettingStarted: .purple
        case .creatingAndEditing: .orange
        case .commandsAndControls: .cyan
        case .mediaAndAppearance: .pink
        case .filesAndSettings: .green
        }
    }

    var pages: [ESPHelpPage] {
        let filenames: [String]
        switch self {
        case .gettingStarted:
            filenames = ["using-esp-01.html", "using-esp-02.html", "using-esp-03.html", "using-esp-04.html"]
        case .creatingAndEditing:
            filenames = ["using-esp-05.html", "using-esp-06.html", "using-esp-07.html", "using-esp-08.html"]
        case .commandsAndControls:
            filenames = ["using-esp-09.html", "using-esp-10.html", "using-esp-11.html", "using-esp-12.html", "using-esp-13.html"]
        case .mediaAndAppearance:
            filenames = ["using-esp-14.html", "using-esp-15.html", "using-esp-16.html"]
        case .filesAndSettings:
            filenames = ["using-esp-17.html", "using-esp-18.html", "using-esp-19.html", "using-esp-20.html"]
        }
        return filenames.map(ESPHelpPage.html)
    }
}

private enum ESPHelpTopic: CaseIterable, Hashable, Identifiable {
    case connectToMac
    case configureESP32BLE
    case connectToESP32BLE
    case usingESP
    case troubleshooting

    var id: Self { self }

    var title: String {
        switch self {
        case .connectToMac:
            "Connect to Mac"
        case .configureESP32BLE:
            "Configure ESP32BLE"
        case .connectToESP32BLE:
            "Connect to ESP32BLE"
        case .usingESP:
            "Using ESP"
        case .troubleshooting:
            "Troubleshooting"
        }
    }

    var contentsTitle: String {
        switch self {
        case .connectToESP32BLE:
            "Connect your iOS device to ESP32BLE"
        default:
            title
        }
    }

    var symbolName: String {
        switch self {
        case .connectToMac:
            "desktopcomputer"
        case .configureESP32BLE:
            "cpu"
        case .connectToESP32BLE:
            "antenna.radiowaves.left.and.right"
        case .usingESP:
            "hand.tap"
        case .troubleshooting:
            "wrench.and.screwdriver"
        }
    }

    var iconColor: Color {
        switch self {
        case .connectToMac:
            .green
        case .configureESP32BLE:
            .orange
        case .connectToESP32BLE:
            .cyan
        case .usingESP:
            .purple
        case .troubleshooting:
            .yellow
        }
    }

    var pages: [ESPHelpPage] {
        switch self {
        case .connectToMac:
            [
                .html("connect-mac-01.html"),
                .html("connect-mac-02.html"),
                .html("connect-mac-03.html"),
                .html("connect-mac-04.html"),
                .html("connect-mac-05.html")
            ]
        case .configureESP32BLE:
            [
                .html("configure-esp32ble-01.html"),
                .html("configure-esp32ble-02.html"),
                .html("configure-esp32ble-03.html"),
                .html("configure-esp32ble-04.html"),
                .html("configure-esp32ble-05.html")
            ]
        case .connectToESP32BLE:
            [
                .html("connect-esp32ble-01.html"),
                .html("connect-esp32ble-02.html"),
                .html("connect-esp32ble-03.html"),
                .html("connect-esp32ble-04.html"),
                .html("connect-esp32ble-05.html")
            ]
        case .usingESP:
            ESPHelpUsingESPSection.allCases.flatMap(\.pages)
        case .troubleshooting:
            [
                .html("troubleshooting-01.html"),
                .html("troubleshooting-02.html"),
                .html("troubleshooting-03.html"),
                .html("troubleshooting-04.html"),
                .html("troubleshooting-05.html")
            ]
        }
    }

}

private enum ESPHelpPage: Hashable {
    case html(String)
    case placeholder
}

private struct ESPHelpPageLocation: Hashable {
    let topic: ESPHelpTopic
    let pageIndex: Int
}

// MARK: - BM:🅱️
// ======================================
// ESP HELP — EXTERNAL LINKS
// EDIT THESE URLS HERE
// ======================================
//
// Online Full User Manual
// TODO: Insert published PDF URL.
//
// ESP home
// https://mindtn.com/esp/
//
// Company home
// https://mindtn.com/
//
// ======================================
// END ESP HELP — EXTERNAL LINKS
// ======================================
private enum ESPHelpExternalLinks {
    static let onlineFullUserManual: URL? = nil
    static let espHome = URL(string: "https://mindtn.com/esp/")
    static let companyHome = URL(string: "https://mindtn.com/")
}

private struct ESPHelpContentsView: View {
    let recommendedDestination: ESPHelpDestination?
    let onClose: () -> Void
    let onAppear: () -> Void
    let onRequestDedicatedManual: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("ESP Help")
                .font(isPad ? .title2.weight(.semibold) : .title3.weight(.semibold))

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(ESPHelpTopic.allCases) { topic in
                            let destination: ESPHelpDestination = topic == .usingESP
                                ? .usingESPMenu
                                : .topic(topic)

                            NavigationLink(value: destination) {
                                ESPHelpContentsRow(
                                    title: topic.contentsTitle,
                                    symbolName: topic.symbolName,
                                    iconColor: topic.iconColor,
                                    isRecommended: recommendedDestination == .topic(topic)
                                )
                            }
                            .id(destination)

                            if topic != ESPHelpTopic.allCases.last {
                                Divider()
                            }
                        }

                        Divider()

                        if let onRequestDedicatedManual {
                            Button(action: onRequestDedicatedManual) {
                                ESPHelpContentsRow(
                                    title: "ESP Help (flat)",
                                    symbolName: "book",
                                    iconColor: .primary,
                                    isRecommended: recommendedDestination == .completeUserManual
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("ESP Help (flat)")
                            .id(ESPHelpDestination.completeUserManual)
                        } else {
                            NavigationLink(value: ESPHelpDestination.completeUserManual) {
                                ESPHelpContentsRow(
                                    title: "ESP Help (flat)",
                                    symbolName: "book",
                                    iconColor: .primary,
                                    isRecommended: recommendedDestination == .completeUserManual
                                )
                            }
                            .id(ESPHelpDestination.completeUserManual)
                        }

                        Divider()

                        ESPHelpExternalLink(
                            title: "Online Full User Manual",
                            url: ESPHelpExternalLinks.onlineFullUserManual
                        )

                        Divider()

                        ESPHelpExternalLink(
                            title: "ESP home",
                            url: ESPHelpExternalLinks.espHome
                        )

                        Divider()

                        ESPHelpExternalLink(
                            title: "Company home",
                            url: ESPHelpExternalLinks.companyHome
                        )
                    }
                }
                .onAppear {
                    scrollToRecommendation(using: proxy)
                }
                .onChange(of: recommendedDestination) { _, _ in
                    scrollToRecommendation(using: proxy)
                }
            }

            ESPHelpNavigationBar(
                topicTitle: nil,
                showsHome: false,
                showsTopicNavigation: false,
                onPrevious: nil,
                onNext: nil,
                isPreviousEnabled: false,
                isNextEnabled: false,
                onHome: nil,
                onClose: onClose,
                isTopicTransitioning: false
            )
        }
        .padding()
        .onAppear(perform: onAppear)
    }

    private func scrollToRecommendation(using proxy: ScrollViewProxy) {
        guard let recommendedDestination else { return }
        proxy.scrollTo(recommendedDestination)
    }
}

private struct ESPHelpExternalLink: View {
    let title: String
    let url: URL?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            guard let url else { return }
            openURL(url)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.up.right")
                    .frame(width: 24)

                Text(title)
                    .underline()

                Spacer()
            }
            .foregroundStyle(.cyan)
            .font(isPad ? .body : .subheadline)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
        .accessibilityHint(
            url == nil
                ? "Unavailable until a URL is configured."
                : "Opens in your default web browser."
        )
    }
}

private struct ESPHelpContentsRow: View {
    let title: String
    let symbolName: String
    let iconColor: Color
    let isRecommended: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .frame(width: 24)
                .foregroundStyle(iconColor)

            Text(title)
                .foregroundStyle(.white)

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .font(isPad ? .body : .subheadline)
        .padding(.vertical, 14)
        .contentShape(.rect)
        .background {
            if isRecommended {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.cyan.opacity(0.16))
            }
        }
        .overlay {
            if isRecommended {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.cyan, lineWidth: 2)
            }
        }
    }
}

private struct ESPHelpUsingESPMenuView: View {
    let recommendedSection: ESPHelpUsingESPSection?
    let onReturnToContents: () -> Void
    let onContentsSelection: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Using ESP")
                .font(isPad ? .title2.weight(.semibold) : .title3.weight(.semibold))

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(ESPHelpUsingESPSection.allCases) { section in
                            NavigationLink(value: ESPHelpDestination.usingESPSection(section)) {
                                ESPHelpContentsRow(
                                    title: section.title,
                                    symbolName: section.symbolName,
                                    iconColor: section.iconColor,
                                    isRecommended: recommendedSection == section
                                )
                            }
                            .id(section)

                            if section != ESPHelpUsingESPSection.allCases.last {
                                Divider()
                            }
                        }
                    }
                }
                .onAppear { scrollToRecommendation(using: proxy) }
                .onChange(of: recommendedSection) { _, _ in
                    scrollToRecommendation(using: proxy)
                }
            }

            ESPHelpNavigationBar(
                topicTitle: "Using ESP",
                showsHome: true,
                showsTopicNavigation: false,
                onPrevious: nil,
                onNext: nil,
                isPreviousEnabled: false,
                isNextEnabled: false,
                onHome: onReturnToContents,
                onClose: onClose,
                isTopicTransitioning: false
            )
        }
        .padding()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: onContentsSelection)
    }

    private func scrollToRecommendation(using proxy: ScrollViewProxy) {
        guard let recommendedSection else { return }
        proxy.scrollTo(recommendedSection)
    }
}

private enum ESPHelpTopicNavigationDirection {
    case previous
    case next
}

private struct ESPHelpTopicPager: View {
    let topic: ESPHelpTopic
    let pages: [ESPHelpPage]
    let title: String
    let onHome: () -> Void
    let onContentsSelection: () -> Void
    let onClose: () -> Void
    let preloadedFirstPage: ESPHelpHTMLView.PreloadedFirstPage
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @State private var currentPageIndex: Int
    @State private var navigationDirection: ESPHelpTopicNavigationDirection = .next
    @State private var isTransitioning = false

    init(
        initialTopic: ESPHelpTopic,
        pages: [ESPHelpPage],
        title: String,
        onHome: @escaping () -> Void,
        onContentsSelection: @escaping () -> Void,
        onClose: @escaping () -> Void,
        preloadedFirstPage: ESPHelpHTMLView.PreloadedFirstPage
    ) {
        self.topic = initialTopic
        self.pages = pages
        self.title = title
        self.onHome = onHome
        self.onContentsSelection = onContentsSelection
        self.onClose = onClose
        self.preloadedFirstPage = preloadedFirstPage
        _currentPageIndex = State(initialValue: 0)
    }

    var body: some View {
        // MARK: - BM:🅱️ iPhone Help bottom spacing
        // Adjust this value to move the bottom navigation bar
        // vertically relative to the Help content's bottom edge.
        // 0 = no additional bottom padding.
        // The system safe area remains respected.
        let iPhoneHelpBottomPadding: CGFloat = 0

        VStack(alignment: .leading, spacing: isPad ? 20 : 8) {
            ZStack {
                ESPHelpTopicView(
                    topic: topic,
                    title: title,
                    page: currentPage,
                    preloadedFirstPage: preloadedFirstPage
                )
                    .id(ESPHelpPageLocation(topic: topic, pageIndex: currentPageIndex))
                    .transition(topicTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()

            ESPHelpNavigationBar(
                topicTitle: title,
                showsHome: true,
                showsTopicNavigation: true,
                onPrevious: navigatePrevious,
                onNext: navigateNext,
                isPreviousEnabled: previousPageLocation != nil,
                isNextEnabled: nextPageLocation != nil,
                onHome: onHome,
                onClose: onClose,
                isTopicTransitioning: isTransitioning
            )
        }
        .padding(.horizontal)
        .padding(.top)
        .padding(.bottom, isPad ? nil : iPhoneHelpBottomPadding)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: onContentsSelection)
    }

    private var topicTransition: AnyTransition {
        switch navigationDirection {
        case .previous:
            .asymmetric(
                insertion: .move(edge: .leading),
                removal: .move(edge: .trailing)
            )
        case .next:
            .asymmetric(
                insertion: .move(edge: .trailing),
                removal: .move(edge: .leading)
            )
        }
    }

    private var currentPage: ESPHelpPage {
        pages[currentPageIndex]
    }

    private var previousPageLocation: ESPHelpPageLocation? {
        guard currentPageIndex > 0 else { return nil }
        return ESPHelpPageLocation(topic: topic, pageIndex: currentPageIndex - 1)
    }

    private var nextPageLocation: ESPHelpPageLocation? {
        guard currentPageIndex < pages.count - 1 else { return nil }
        return ESPHelpPageLocation(topic: topic, pageIndex: currentPageIndex + 1)
    }

    private func navigatePrevious() {
        guard !isTransitioning else { return }

        guard let previousPageLocation else { return }

        changePage(to: previousPageLocation, direction: .previous)
    }

    private func navigateNext() {
        guard !isTransitioning else { return }

        guard let nextPageLocation else { return }

        changePage(to: nextPageLocation, direction: .next)
    }

    private func changePage(
        to location: ESPHelpPageLocation,
        direction: ESPHelpTopicNavigationDirection
    ) {
        guard !isTransitioning,
              pages.indices.contains(location.pageIndex),
              location.pageIndex != currentPageIndex else {
            return
        }

        navigationDirection = direction

        guard !accessibilityReduceMotion else {
            currentPageIndex = location.pageIndex
            return
        }

        isTransitioning = true
        withAnimation(
            .easeInOut(duration: 0.25),
            completionCriteria: .logicallyComplete
        ) {
            currentPageIndex = location.pageIndex
        } completion: {
            isTransitioning = false
        }
    }

}

private struct ESPHelpTopicView: View {
    let topic: ESPHelpTopic
    let title: String
    let page: ESPHelpPage
    let preloadedFirstPage: ESPHelpHTMLView.PreloadedFirstPage

    var body: some View {
        VStack(alignment: .leading, spacing: isPad ? 20 : 0) {
            if isPad {
                Text(title)
                    .font(.title2.weight(.semibold))
            }

            switch page {
            case .html(let filename):
                if topic == .connectToMac,
                   filename == "connect-mac-01.html",
                   let webView = preloadedFirstPage.webView {
                    ESPHelpHTMLView(
                        pageFilename: filename,
                        preloadedWebView: webView
                    )
                } else if ESPHelpHTMLView.isPageAvailable(named: filename) {
                    ESPHelpHTMLView(pageFilename: filename)
                } else {
                    Text("This Help topic is unavailable.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .placeholder:
                ScrollView {
                    Text("Help content will be added in Stage 2B.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - BM:🅱️ iPad Help form-sheet sizing experiment
private struct ESPHelpFormSheetPresentationModifier: ViewModifier {
    let isPad: Bool
    @Binding var isPresented: Bool
    let initialRecommendedDestination: ESPHelpDestination?
    let isDedicatedManualHandoffPending: Bool
    let onRequestDedicatedManual: () -> Void
    let onDismissed: () -> Void

    func body(content: Content) -> some View {
        content.background {
            if isPad {
                ESPHelpFormSheetPresenter(
                    isPresented: Binding(
                        get: { isPresented },
                        set: { isPresented in
                            if !isPresented {
                                self.isPresented = false
                            }
                        }
                    ),
                    initialRecommendedDestination: initialRecommendedDestination,
                    isDedicatedManualHandoffPending: isDedicatedManualHandoffPending,
                    onRequestDedicatedManual: onRequestDedicatedManual,
                    onDismissed: onDismissed
                )
            }
        }
    }
}

private struct ESPHelpFormSheetPresenter: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let initialRecommendedDestination: ESPHelpDestination?
    let isDedicatedManualHandoffPending: Bool
    let onRequestDedicatedManual: () -> Void
    let onDismissed: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> ESPHelpFormSheetAnchorController {
        let controller = ESPHelpFormSheetAnchorController()
        let coordinator = context.coordinator

        controller.onContainerLayout = { [weak coordinator] anchorController in
            coordinator?.updatePreferredContentSizeIfNeeded(from: anchorController)
        }

        return controller
    }

    func updateUIViewController(
        _ uiViewController: ESPHelpFormSheetAnchorController,
        context: Context
    ) {
        let isPresentedBinding = $isPresented
        context.coordinator.setPresentedState = { isPresented in
            guard isPresentedBinding.wrappedValue != isPresented else {
                return
            }

            isPresentedBinding.wrappedValue = isPresented
        }
        context.coordinator.initialRecommendedDestination = initialRecommendedDestination
        context.coordinator.isDedicatedManualHandoffPending = isDedicatedManualHandoffPending
        context.coordinator.onRequestDedicatedManual = onRequestDedicatedManual
        context.coordinator.onDismissed = onDismissed
        context.coordinator.synchronizePresentation(
            from: uiViewController,
            isPresented: isPresented
        )
    }

    final class Coordinator: NSObject, UIAdaptivePresentationControllerDelegate {
        private enum SizingPolicy {
            static let horizontalFraction: CGFloat = 0.60
            static let verticalFraction: CGFloat = 0.78
            static let minimumWidth: CGFloat = 650
            static let maximumWidth: CGFloat = 830
            static let minimumHeight: CGFloat = 660
            static let maximumHeight: CGFloat = 800
            static let minimumHorizontalMargin: CGFloat = 32
            static let minimumVerticalMargin: CGFloat = 32
        }

        weak var anchorController: ESPHelpFormSheetAnchorController?
        weak var presenter: UIViewController?
        weak var presentedHelpController: UIViewController?
        var setPresentedState: ((Bool) -> Void)?
        var initialRecommendedDestination: ESPHelpDestination?
        var isDedicatedManualHandoffPending = false
        var onRequestDedicatedManual: (() -> Void)?
        var onDismissed: (() -> Void)?

        private var shouldBePresented = false
        private var isPresentationInFlight = false
        private var isDismissalInFlight = false
        private var hasScheduledPresentationRetry = false
        private var lastAvailableSize: CGSize?

        func synchronizePresentation(
            from anchorController: ESPHelpFormSheetAnchorController,
            isPresented: Bool
        ) {
            self.anchorController = anchorController
            shouldBePresented = isPresented

            if isPresented {
                presentHelpIfNeeded(from: anchorController)
            } else {
                dismissHelpIfNeeded()
            }
        }

        func dismissHelpFromCloseButton() {
            shouldBePresented = false
            setPresentedState?(false)
            dismissHelpIfNeeded()
        }

        func updatePreferredContentSizeIfNeeded(from anchorController: ESPHelpFormSheetAnchorController) {
            guard let presentedHelpController,
                  let presenter,
                  presentedHelpController.presentingViewController === presenter,
                  let sizing = helpSheetSizing(for: presenter) else {
                return
            }

            if let lastAvailableSize,
               !sizeChangedMaterially(sizing.availableSize, from: lastAvailableSize) {
                return
            }

            lastAvailableSize = sizing.availableSize
            presentedHelpController.preferredContentSize = sizing.preferredSize
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            guard let presentedHelpController,
                  presentationController.presentedViewController === presentedHelpController else {
                return
            }

            shouldBePresented = false
            completeDismissal(of: presentedHelpController, synchronizeState: true)
        }

        private func presentHelpIfNeeded(from anchorController: ESPHelpFormSheetAnchorController) {
            guard presentedHelpController == nil else {
                updatePreferredContentSizeIfNeeded(from: anchorController)
                return
            }

            guard !isPresentationInFlight, !isDismissalInFlight else {
                return
            }

            guard let presenter = presentingController(from: anchorController),
                  presenter.viewIfLoaded?.window != nil,
                  !presenter.isBeingDismissed,
                  !presenter.isBeingPresented,
                  presenter.presentedViewController == nil else {
                return
            }

            guard presenter.transitionCoordinator == nil else {
                schedulePresentationRetry(from: anchorController)
                return
            }

            guard let sizing = helpSheetSizing(for: presenter) else {
                return
            }

            let coordinator = self
            let helpController = UIHostingController(
                rootView: ESPHelpView(
                    initialRecommendedDestination: initialRecommendedDestination,
                    onRequestDedicatedManual: { [weak coordinator] in
                        coordinator?.onRequestDedicatedManual?()
                    },
                    onClose: { [weak coordinator] in
                        coordinator?.dismissHelpFromCloseButton()
                    }
                )
            )
            helpController.modalPresentationStyle = .formSheet
            helpController.preferredContentSize = sizing.preferredSize
            helpController.presentationController?.delegate = self

            self.presenter = presenter
            presentedHelpController = helpController
            lastAvailableSize = sizing.availableSize
            isPresentationInFlight = true

            presenter.present(helpController, animated: true) { [weak self, weak helpController] in
                guard let self, let helpController else {
                    return
                }

                helpController.presentationController?.delegate = self
                self.isPresentationInFlight = false

                if !self.shouldBePresented {
                    self.dismissHelpIfNeeded()
                }
            }
        }

        private func dismissHelpIfNeeded() {
            guard let presentedHelpController else {
                return
            }

            guard !isPresentationInFlight, !isDismissalInFlight else {
                return
            }

            isDismissalInFlight = true
            presentedHelpController.dismiss(animated: true) { [weak self, weak presentedHelpController] in
                guard let self, let presentedHelpController else {
                    return
                }

                self.completeDismissal(of: presentedHelpController, synchronizeState: false)
            }
        }

        private func completeDismissal(
            of controller: UIViewController,
            synchronizeState: Bool
        ) {
            guard presentedHelpController === controller else {
                return
            }

            presentedHelpController = nil
            presenter = nil
            lastAvailableSize = nil
            isPresentationInFlight = false
            isDismissalInFlight = false
            onDismissed?()

            if synchronizeState || !shouldBePresented {
                setPresentedState?(false)
            } else if let anchorController {
                DispatchQueue.main.async { [weak self, weak anchorController] in
                    guard let self, let anchorController else {
                        return
                    }

                    self.presentHelpIfNeeded(from: anchorController)
                }
            }
        }

        private func presentingController(
            from anchorController: ESPHelpFormSheetAnchorController
        ) -> UIViewController? {
            var controller = anchorController.parent

            while let currentController = controller {
                if currentController.viewIfLoaded?.window != nil {
                    return currentController
                }

                controller = currentController.parent
            }

            return nil
        }

        private func helpSheetSizing(for presenter: UIViewController) -> (
            availableSize: CGSize,
            preferredSize: CGSize
        )? {
            guard let presenterView = presenter.viewIfLoaded else {
                return nil
            }

            let availableBounds = presenterView.bounds.inset(by: presenterView.safeAreaInsets)
            let availableSize = availableBounds.size

            guard availableSize.width > 0, availableSize.height > 0 else {
                return nil
            }

            let maximumSafeWidth = max(
                0,
                availableSize.width - (SizingPolicy.minimumHorizontalMargin * 2)
            )
            let maximumSafeHeight = max(
                0,
                availableSize.height - (SizingPolicy.minimumVerticalMargin * 2)
            )
            let requestedWidth = min(
                SizingPolicy.maximumWidth,
                max(SizingPolicy.minimumWidth, availableSize.width * SizingPolicy.horizontalFraction)
            )
            let requestedHeight = min(
                SizingPolicy.maximumHeight,
                max(SizingPolicy.minimumHeight, availableSize.height * SizingPolicy.verticalFraction)
            )

            return (
                availableSize,
                CGSize(
                    width: min(requestedWidth, maximumSafeWidth),
                    height: min(requestedHeight, maximumSafeHeight)
                )
            )
        }

        private func sizeChangedMaterially(_ newSize: CGSize, from oldSize: CGSize) -> Bool {
            abs(newSize.width - oldSize.width) >= 1
                || abs(newSize.height - oldSize.height) >= 1
        }

        private func schedulePresentationRetry(from anchorController: ESPHelpFormSheetAnchorController) {
            guard !hasScheduledPresentationRetry else {
                return
            }

            hasScheduledPresentationRetry = true

            DispatchQueue.main.async { [weak self, weak anchorController] in
                guard let self, let anchorController else {
                    return
                }

                self.hasScheduledPresentationRetry = false
                guard self.shouldBePresented else {
                    return
                }

                self.presentHelpIfNeeded(from: anchorController)
            }
        }

    }
}

private final class ESPHelpFormSheetAnchorController: UIViewController {
    var onContainerLayout: ((ESPHelpFormSheetAnchorController) -> Void)?

    override func loadView() {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        self.view = view
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        onContainerLayout?(self)
    }
}

// MARK: - BM:🅱️ HTML Help renderer
private struct ESPHelpHTMLView: UIViewRepresentable {
    let pageFilename: String
    let preloadedWebView: WKWebView?
    let manualScrollController: ESPHelpManualScrollController?

    init(
        pageFilename: String,
        preloadedWebView: WKWebView? = nil,
        manualScrollController: ESPHelpManualScrollController? = nil
    ) {
        self.pageFilename = pageFilename
        self.preloadedWebView = preloadedWebView
        self.manualScrollController = manualScrollController
    }

    static func isPageAvailable(named pageFilename: String) -> Bool {
        pageResources(named: pageFilename) != nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        if let preloadedWebView {
            manualScrollController?.attach(to: preloadedWebView)
            return preloadedWebView
        }

        let webView = Self.makeWebView(
            pageFilename: pageFilename,
            coordinator: context.coordinator
        )
        manualScrollController?.attach(to: webView)
        return webView
    }

    private static func makeWebView(
        pageFilename: String,
        coordinator: Coordinator
    ) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: deviceFamilyScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = false

        loadPage(
            named: pageFilename,
            in: webView,
            coordinator: coordinator
        )
        return webView
    }

    private static var deviceFamilyScript: String {
        let deviceFamilyClass: String

        switch UIDevice.current.userInterfaceIdiom {
        case .pad:
            deviceFamilyClass = "esp-ipad"
        case .phone:
            deviceFamilyClass = "esp-iphone"
        default:
            deviceFamilyClass = "esp-iphone"
        }

        return """
        (() => {
            const applyDeviceFamilyClass = () => {
                const root = document.documentElement;

                if (root) {
                    root.classList.add('\(deviceFamilyClass)');
                    return true;
                }

                return false;
            };

            if (!applyDeviceFamilyClass()) {
                const observer = new MutationObserver(() => {
                    if (applyDeviceFamilyClass()) {
                        observer.disconnect();
                    }
                });

                observer.observe(document, { childList: true });
            }
        })();
        """
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        manualScrollController?.attach(to: webView)

        guard preloadedWebView == nil else {
            return
        }

        Self.loadPage(
            named: pageFilename,
            in: webView,
            coordinator: context.coordinator
        )
    }

    private static func loadPage(
        named pageFilename: String,
        in webView: WKWebView,
        coordinator: Coordinator
    ) {
        guard let resources = pageResources(named: pageFilename),
              coordinator.lastLoadedURL != resources.pageURL else {
            return
        }

        coordinator.lastLoadedURL = resources.pageURL
        coordinator.allowedPageURL = resources.pageURL
        webView.loadFileURL(
            resources.pageURL,
            allowingReadAccessTo: resources.directoryURL
        )
    }

    // MARK: - BM:🅱️ Connect to Mac first-page preloading

    // Preload the first page so WebKit initialization does not occur during
    // the Contents-to-topic navigation transition.

    @MainActor
    final class PreloadedFirstPage {
        private var coordinator: Coordinator?
        private(set) var webView: WKWebView?

        func preloadIfNeeded() {
            guard webView == nil,
                  ESPHelpHTMLView.isPageAvailable(named: "connect-mac-01.html") else {
                return
            }

            let coordinator = Coordinator()
            let webView = ESPHelpHTMLView.makeWebView(
                pageFilename: "connect-mac-01.html",
                coordinator: coordinator
            )

            self.coordinator = coordinator
            self.webView = webView
        }
    }

    private static func pageResources(named pageFilename: String) -> (
        directoryURL: URL,
        pageURL: URL
    )? {
        guard let resourceURL = Bundle.main.resourceURL else {
            return nil
        }

        let directoryURL = resourceURL
            .appendingPathComponent("Help", isDirectory: true)
        let pageURL: URL
        if pageFilename == "complete-user-manual.html" {
            pageURL = directoryURL
                .appendingPathComponent(pageFilename, isDirectory: false)
        } else {
            pageURL = directoryURL
                .appendingPathComponent("html", isDirectory: true)
                .appendingPathComponent(pageFilename, isDirectory: false)
        }

        guard FileManager.default.fileExists(atPath: directoryURL.path),
              FileManager.default.fileExists(atPath: pageURL.path) else {
            return nil
        }

        return (directoryURL, pageURL)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var allowedPageURL: URL?
        var lastLoadedURL: URL?

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            var requestedComponents: URLComponents?
            guard navigationAction.targetFrame?.isMainFrame == true,
                  let requestedURL = navigationAction.request.url,
                  let allowedPageURL,
                  requestedURL.isFileURL else {
                decisionHandler(.cancel)
                return
            }

            requestedComponents = URLComponents(
                url: requestedURL,
                resolvingAgainstBaseURL: false
            )
            requestedComponents?.fragment = nil

            guard let requestedDocumentURL = requestedComponents?.url,
                  requestedDocumentURL.standardizedFileURL == allowedPageURL.standardizedFileURL else {
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }
    }
}

// MARK: - BM:🅱️ Complete User Manual navigation
@MainActor
private final class ESPHelpManualScrollController {
    private enum Layout {
        static let topTolerance: CGFloat = 12
    }

    private weak var webView: WKWebView?
    private var contentOffsetObservation: NSKeyValueObservation?
    private var draggingObservation: NSKeyValueObservation?
    private var isScrollToTopInProgress = false

    func attach(to webView: WKWebView) {
        guard self.webView !== webView else {
            return
        }

        contentOffsetObservation?.invalidate()
        draggingObservation?.invalidate()

        self.webView = webView
        let scrollView = webView.scrollView

        contentOffsetObservation = scrollView.observe(
            \.contentOffset,
            options: [.new]
        ) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.finishScrollToTopIfNeeded()
            }
        }
        draggingObservation = scrollView.observe(
            \.isDragging,
            options: [.new]
        ) { [weak self] scrollView, _ in
            if scrollView.isDragging {
                Task { @MainActor [weak self] in
                    self?.isScrollToTopInProgress = false
                }
            }
        }
    }

    /// Returns true when Home was consumed by a scroll-to-top operation.
    func scrollToTopIfNeeded() -> Bool {
        guard let webView else {
            return false
        }

        guard !isScrollToTopInProgress else {
            return true
        }

        guard !isAtTop(webView.scrollView) else {
            return false
        }

        isScrollToTopInProgress = true
        let scrollView = webView.scrollView
        let topOffset = -scrollView.adjustedContentInset.top
        scrollView.setContentOffset(
            CGPoint(x: scrollView.contentOffset.x, y: topOffset),
            animated: true
        )
        return true
    }

    private func finishScrollToTopIfNeeded() {
        guard let webView,
              isScrollToTopInProgress,
              isAtTop(webView.scrollView) else {
            return
        }

        isScrollToTopInProgress = false
    }

    private func isAtTop(_ scrollView: UIScrollView) -> Bool {
        scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top + Layout.topTolerance
    }
}

private struct ESPHelpUserManualView: View {
    let onReturnToContents: (ESPHelpDestination?) -> Void
    let onContentsSelection: () -> Void
    let onClose: () -> Void
    let homeScrollsToTop: Bool
    @State private var manualScrollController = ESPHelpManualScrollController()

    init(
        onReturnToContents: @escaping (ESPHelpDestination?) -> Void,
        onContentsSelection: @escaping () -> Void,
        onClose: @escaping () -> Void,
        homeScrollsToTop: Bool = true
    ) {
        self.onReturnToContents = onReturnToContents
        self.onContentsSelection = onContentsSelection
        self.onClose = onClose
        self.homeScrollsToTop = homeScrollsToTop
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isPad ? 20 : 8) {
            if ESPHelpHTMLView.isPageAvailable(named: "complete-user-manual.html") {
                ESPHelpHTMLView(
                    pageFilename: "complete-user-manual.html",
                    manualScrollController: manualScrollController
                )
            } else {
                Text("The Complete User Manual is unavailable.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            ESPHelpNavigationBar(
                topicTitle: "Complete User Manual",
                showsHome: true,
                showsTopicNavigation: false,
                onPrevious: nil,
                onNext: nil,
                isPreviousEnabled: false,
                isNextEnabled: false,
                onHome: {
                    guard !homeScrollsToTop || !manualScrollController.scrollToTopIfNeeded() else {
                        return
                    }

                    onReturnToContents(.completeUserManual)
                },
                onClose: onClose,
                isTopicTransitioning: false
            )
        }
        .padding(.horizontal)
        .padding(.top)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: onContentsSelection)
    }
}
// MARK: - BM:🅱️ iPhone Help navigation positioning
private enum ESPHelpIPhoneToolbarLayout {
    // Adjust titleSpacing to change the gap after Home.
    static let titleSpacing: CGFloat = 20
    // Adjust titleOffsetX to move the title horizontally.
    static let titleOffsetX: CGFloat = 0
    // Adjust arrowGroupOffsetX to move both arrows together.
    static let arrowGroupOffsetX: CGFloat = 0
    // Adjust arrowSpacing to change the gap between arrows.
    static let arrowSpacing: CGFloat = 12
    // Adjust tickToArrowSpacing to change the gap
    // between Tick and Previous.
    static let tickToArrowSpacing: CGFloat = 32
}

// MARK: - BM:😎 HELP Navigation bar
private struct ESPHelpNavigationBar: View {
    let topicTitle: String?
    let showsHome: Bool
    let showsTopicNavigation: Bool
    let onPrevious: (() -> Void)?
    let onNext: (() -> Void)?
    let isPreviousEnabled: Bool
    let isNextEnabled: Bool
    let onHome: (() -> Void)?
    let onClose: () -> Void
    let isTopicTransitioning: Bool

    var body: some View {
        if !isPad, let topicTitle, showsHome, let onHome {
            ESPHelpIPhoneTopicNavigationBar(
                topicTitle: topicTitle,
                showsTopicNavigation: showsTopicNavigation,
                onPrevious: onPrevious,
                onNext: onNext,
                isPreviousEnabled: isPreviousEnabled,
                isNextEnabled: isNextEnabled,
                onHome: onHome,
                onClose: onClose,
                isTopicTransitioning: isTopicTransitioning
            )
        } else {
            HStack(spacing: 12) {
                if showsHome, let onHome {
                    ESPHelpNavigationButton(
                        systemName: "house",
                        rotation: .zero,
                        accessibilityLabel: "Home",
                        isEnabled: !isTopicTransitioning,
                        action: onHome
                    )
                } else {
                    Color.clear
                        .frame(width: 1, height: 1)
                }

                if let topicTitle {
                    Text(topicTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)

                if showsTopicNavigation {
                    HStack(spacing: 12) {
                        ESPHelpNavigationButton(
                            systemName: "triangle.fill",
                            rotation: .degrees(-90),
                            accessibilityLabel: "Previous",
                            isEnabled: onPrevious != nil && isPreviousEnabled && !isTopicTransitioning,
                            action: onPrevious ?? {}
                        )

                        ESPHelpNavigationButton(
                            systemName: "triangle.fill",
                            rotation: .degrees(90),
                            accessibilityLabel: "Next",
                            isEnabled: onNext != nil && isNextEnabled && !isTopicTransitioning,
                            action: onNext ?? {}
                        )
                    }
                }

                Spacer(minLength: 0)

                ESPHelpNavigationButton(
                    systemName: "checkmark",
                    rotation: .zero,
                    accessibilityLabel: "Close",
                    isEnabled: true,
                    action: onClose
                )
            }
            .frame(minHeight: 44)
        }
    }
}

private struct ESPHelpIPhoneTopicNavigationBar: View {
    let topicTitle: String
    let showsTopicNavigation: Bool
    let onPrevious: (() -> Void)?
    let onNext: (() -> Void)?
    let isPreviousEnabled: Bool
    let isNextEnabled: Bool
    let onHome: () -> Void
    let onClose: () -> Void
    let isTopicTransitioning: Bool

    var body: some View {
        GeometryReader { geometry in
            let arrowGroupWidth = (ESPHelpNavigationButton.controlSize * 2)
                + ESPHelpIPhoneToolbarLayout.arrowSpacing
            let maximumTitleWidth = max(
                0,
                geometry.size.width
                    - ESPHelpNavigationButton.controlSize
                    - ESPHelpIPhoneToolbarLayout.titleSpacing
                    - ESPHelpNavigationButton.controlSize
                    - ESPHelpIPhoneToolbarLayout.tickToArrowSpacing
                    - arrowGroupWidth
            )

            HStack(spacing: 0) {
                HStack(spacing: ESPHelpIPhoneToolbarLayout.titleSpacing) {
                    ESPHelpNavigationButton(
                        systemName: "house",
                        rotation: .zero,
                        accessibilityLabel: "Home",
                        isEnabled: !isTopicTransitioning,
                        action: onHome
                    )

                    Text(topicTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: maximumTitleWidth, alignment: .leading)
                        .offset(x: ESPHelpIPhoneToolbarLayout.titleOffsetX)
                }

                Spacer(minLength: 0)

                HStack(spacing: ESPHelpIPhoneToolbarLayout.tickToArrowSpacing) {
                    ESPHelpNavigationButton(
                        systemName: "checkmark",
                        rotation: .zero,
                        accessibilityLabel: "Close",
                        isEnabled: true,
                        action: onClose
                    )

                    Group {
                        if showsTopicNavigation {
                            HStack(spacing: ESPHelpIPhoneToolbarLayout.arrowSpacing) {
                                ESPHelpNavigationButton(
                                    systemName: "triangle.fill",
                                    rotation: .degrees(-90),
                                    accessibilityLabel: "Previous",
                                    isEnabled: onPrevious != nil && isPreviousEnabled && !isTopicTransitioning,
                                    action: onPrevious ?? {}
                                )

                                ESPHelpNavigationButton(
                                    systemName: "triangle.fill",
                                    rotation: .degrees(90),
                                    accessibilityLabel: "Next",
                                    isEnabled: onNext != nil && isNextEnabled && !isTopicTransitioning,
                                    action: onNext ?? {}
                                )
                            }
                        } else {
                            Color.clear
                                .frame(width: arrowGroupWidth, height: ESPHelpNavigationButton.controlSize)
                        }
                    }
                    .offset(x: ESPHelpIPhoneToolbarLayout.arrowGroupOffsetX)
                }
            }
            .frame(maxWidth: .infinity, minHeight: ESPHelpNavigationButton.controlSize)
        }
        .frame(height: ESPHelpNavigationButton.controlSize)
    }
}

private struct ESPHelpNavigationButton: View {
    static let controlSize: CGFloat = 44

    let systemName: String
    let rotation: Angle
    let accessibilityLabel: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .rotationEffect(rotation)
                .frame(width: 44, height: 44)
                .foregroundStyle(.primary)
                .background {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(uiColor: .tertiarySystemFill))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                }
                .clipShape(.rect(cornerRadius: 6))
                .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .contentShape(.rect)
        .accessibilityLabel(accessibilityLabel)
        .disabled(!isEnabled)
    }
}
