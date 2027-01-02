import Foundation
import AVFoundation
import Combine

@MainActor
final class KeypressSoundManager: NSObject, ObservableObject {
    static let shared = KeypressSoundManager()

    static let selectionKey = "buttonClickSoundFilename"

    @Published private(set) var availableFiles: [URL] = []
    @Published private(set) var selectedFilename: String

    private let audioWorker: KeypressAudioWorker
    private var selectionGeneration: UInt64 = 0

    private override init() {
        selectedFilename = UserDefaults.standard.string(forKey: Self.selectionKey) ?? ""
        audioWorker = KeypressAudioWorker { generation in
            Task { @MainActor in
                KeypressSoundManager.shared.clearSelectionIfCurrent(generation: generation)
            }
        }
        super.init()
        refresh()
    }

    var hasAvailableFiles: Bool {
        !availableFiles.isEmpty
    }

    var isSelectionOff: Bool {
        selectedFilename.isEmpty
    }

    var buttonLabel: String {
        guard !selectedFilename.isEmpty,
              let selectedIndex = availableFiles.firstIndex(where: {
                  $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
              }) else {
            return "btn off"
        }

        return "kp \(selectedIndex + 1)"
    }

    func refresh() {
        let refreshedFiles = Self.discoverFiles()
        availableFiles = refreshedFiles
        selectionGeneration &+= 1
        let generation = selectionGeneration

        guard !selectedFilename.isEmpty,
              let selectedFile = refreshedFiles.first(where: {
                  $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
              }) else {
            audioWorker.replaceSelection(
                with: nil,
                generation: generation,
                shouldPreview: false
            )
            return
        }

        selectedFilename = selectedFile.lastPathComponent
        audioWorker.replaceSelection(
            with: selectedFile,
            generation: generation,
            shouldPreview: false
        )
    }

    func cycleSelection() {
        guard !availableFiles.isEmpty else {
            if !selectedFilename.isEmpty {
                selectFilename("")
            }
            return
        }

        let nextFilename: String
        if selectedFilename.isEmpty {
            nextFilename = availableFiles[0].lastPathComponent
        } else if let selectedIndex = availableFiles.firstIndex(where: {
            $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
        }) {
            let nextIndex = selectedIndex + 1
            nextFilename = nextIndex < availableFiles.count
                ? availableFiles[nextIndex].lastPathComponent
                : ""
        } else {
            nextFilename = ""
        }
        selectFilename(nextFilename)
    }

    func playPreviewIfAllowed() {
        playSelectedSound()
    }

    func playSelectedSound() {
        guard !isSpeechRecognitionActive else {
            return
        }

        guard let selectedFile = availableFiles.first(where: {
            $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
        }) else {
            return
        }

        audioWorker.play(
            selectedFile,
            generation: selectionGeneration
        )
    }

    private func selectFilename(_ filename: String) {
        selectedFilename = filename
        UserDefaults.standard.set(filename, forKey: Self.selectionKey)
        selectionGeneration &+= 1
        let generation = selectionGeneration
        guard !filename.isEmpty,
              let selectedFile = availableFiles.first(where: {
                  $0.lastPathComponent.caseInsensitiveCompare(filename) == .orderedSame
              }) else {
            audioWorker.replaceSelection(
                with: nil,
                generation: generation,
                shouldPreview: false
            )
            return
        }

        audioWorker.replaceSelection(
            with: selectedFile,
            generation: generation,
            shouldPreview: true
        )
    }

    private func clearSelectionIfCurrent(generation: UInt64) {
        guard selectionGeneration == generation else {
            return
        }

        selectFilename("")
    }

    private var isSpeechRecognitionActive: Bool {
        AVAudioSession.sharedInstance().category == .record
    }

    private static func discoverFiles() -> [URL] {
        guard let documentsURL = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first else {
            return []
        }

        let urls = (try? FileManager.default.contentsOfDirectory(
            at: documentsURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        return urls
            .filter { url in
                guard let isRegularFile = try? url.resourceValues(
                    forKeys: [.isRegularFileKey]
                ).isRegularFile, isRegularFile else {
                    return false
                }

                let filename = url.lastPathComponent
                return filename.lowercased().hasPrefix("keypress_") &&
                    url.pathExtension.caseInsensitiveCompare("mp3") == .orderedSame
            }
            .sorted(by: naturalFileURLAscending)
    }
}

nonisolated private final class KeypressAudioWorker: @unchecked Sendable {
    private let commandContinuation: AsyncStream<@Sendable () async -> Void>.Continuation
    private let latestGenerationLock = NSLock()
    private var latestRequestedGeneration: UInt64 = 0
    private let onPlaybackFailure: @Sendable (UInt64) -> Void

    private var selectedURL: URL?
    private var selectedGeneration: UInt64 = 0
    private var players: [AVAudioPlayer] = []

    init(onPlaybackFailure: @escaping @Sendable (UInt64) -> Void) {
        var continuation: AsyncStream<@Sendable () async -> Void>.Continuation!
        let stream = AsyncStream<@Sendable () async -> Void> {
            continuation = $0
        }

        commandContinuation = continuation
        self.onPlaybackFailure = onPlaybackFailure

        Task.detached {
            for await command in stream {
                await command()
            }
        }
    }

    func replaceSelection(
        with url: URL?,
        generation: UInt64,
        shouldPreview: Bool
    ) {
        setLatestRequestedGeneration(generation)
        submit { [weak self, url, generation, shouldPreview] in
            guard let self else {
                return
            }

            do {
                try await AudioSessionOperationCoordinator.shared.performKeypressAudioOperation {
                    try self.replaceSelectionOnAudioQueue(
                        with: url,
                        generation: generation,
                        shouldPreview: shouldPreview
                    )
                }
            } catch {
                print("🐞 KP[prep] PREPARE failed")
                onPlaybackFailure(generation)
            }
        }
    }

    func play(
        _ url: URL,
        generation: UInt64
    ) {
        submit { [weak self, url, generation] in
            guard let self else {
                return
            }

            do {
                try await AudioSessionOperationCoordinator.shared.performKeypressAudioOperation {
                    self.playOnAudioQueue(
                        url: url,
                        generation: generation
                    )
                }
            } catch {
                print("🐞 KP PLAY operation failed")
            }
        }
    }

    nonisolated private func submit(_ command: @escaping @Sendable () async -> Void) {
        commandContinuation.yield(command)
    }

    private func setLatestRequestedGeneration(_ generation: UInt64) {
        latestGenerationLock.lock()
        latestRequestedGeneration = generation
        latestGenerationLock.unlock()
    }

    private func isLatestRequestedGeneration(_ generation: UInt64) -> Bool {
        latestGenerationLock.lock()
        defer { latestGenerationLock.unlock() }
        return latestRequestedGeneration == generation
    }

    nonisolated private func replaceSelectionOnAudioQueue(
        with url: URL?,
        generation: UInt64,
        shouldPreview: Bool
    ) throws {
        guard isLatestRequestedGeneration(generation) else {
            return
        }

        players.forEach { $0.stop() }
        players = []
        selectedURL = url
        selectedGeneration = generation

        guard let url else {
            return
        }

        var newPlayers: [AVAudioPlayer] = []
        for _ in 0..<3 {
            guard isLatestRequestedGeneration(generation) else {
                return
            }

            let player = try AVAudioPlayer(contentsOf: url)
            let didPrepare = player.prepareToPlay()

            guard didPrepare else {
                throw NSError(
                    domain: "ESP32BLE.KeypressAudio",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Keypress player preparation failed"]
                )
            }

            newPlayers.append(player)
        }

        guard isLatestRequestedGeneration(generation) else {
            return
        }

        players = newPlayers

        if shouldPreview {
            playOnAudioQueue(
                url: url,
                generation: generation
            )
        }
    }

    nonisolated private func playOnAudioQueue(
        url: URL,
        generation: UInt64
    ) {
        guard isLatestRequestedGeneration(generation),
              selectedGeneration == generation,
              selectedURL?.standardizedFileURL == url.standardizedFileURL else {
            return
        }

        guard AVAudioSession.sharedInstance().category != .record else {
            return
        }

        if let player = players.first(where: { !$0.isPlaying }) {
            player.currentTime = 0
            _ = player.play()
            return
        }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            let didPrepare = player.prepareToPlay()
            guard didPrepare else {
                return
            }

            players.append(player)
            _ = player.play()
        } catch {
            print("🐞 KP PLAY fallback failed")
            onPlaybackFailure(generation)
        }
    }
}

enum ButtonClickFeedback {
    static func playIfEnabled() {
        Task { @MainActor in
            KeypressSoundManager.shared.playSelectedSound()
        }
    }
}
