import Foundation
import AVFoundation
import Combine

@MainActor
final class KeypressSoundManager: NSObject, ObservableObject {
    static let shared = KeypressSoundManager()

    static let selectionKey = "buttonClickSoundFilename"

    @Published private(set) var availableFiles: [URL] = []
    @Published private(set) var selectedFilename: String

    private var preparedFilename: String?
    private var preparedPlayers: [AVAudioPlayer] = []
    private var preparationTask: Task<Void, Never>?
    private var clickRequestSequence: UInt64 = 0

    private override init() {
        selectedFilename = UserDefaults.standard.string(forKey: Self.selectionKey) ?? ""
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

        guard !selectedFilename.isEmpty else {
            stopPreparedPlayback()
            return
        }

        guard let selectedFile = refreshedFiles.first(where: {
            $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
        }) else {
            selectFilename("")
            return
        }

        selectedFilename = selectedFile.lastPathComponent
        prepareSelectedSound(from: selectedFile, shouldPreview: false)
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
        clickRequestSequence &+= 1
        let requestSequence = clickRequestSequence

        guard !isSpeechRecognitionActive else {
            print("🐞 KP[\(requestSequence)] CLICK blocked=speech-recognition")
            return
        }

        guard let selectedFile = availableFiles.first(where: {
            $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
        }) else {
            print("🐞 KP[\(requestSequence)] CLICK blocked=no-selected-sound")
            return
        }

        let isPrepared = preparedFilename == selectedFile.lastPathComponent && !preparedPlayers.isEmpty
        print("🐞 KP[\(requestSequence)] CLICK file=\(selectedFile.lastPathComponent) prepared=\(isPrepared) players=\(preparedPlayers.count)")

        if !isPrepared {
            print("🐞 KP[\(requestSequence)] PREPARE required")
            prepareSelectedSound(
                from: selectedFile,
                shouldPreview: true,
                clickSequence: requestSequence
            )
            return
        }

        playFromPreparedPool(clickSequence: requestSequence)
    }

    private func selectFilename(_ filename: String) {
        preparationTask?.cancel()
        preparationTask = nil
        stopPreparedPlayback()
        selectedFilename = filename
        UserDefaults.standard.set(filename, forKey: Self.selectionKey)

        guard !filename.isEmpty,
              let selectedFile = availableFiles.first(where: {
                  $0.lastPathComponent.caseInsensitiveCompare(filename) == .orderedSame
              }) else {
            return
        }

        prepareSelectedSound(from: selectedFile, shouldPreview: true)
    }

    private func prepareSelectedSound(
        from url: URL,
        shouldPreview: Bool,
        clickSequence: UInt64? = nil
    ) {
        preparationTask?.cancel()
        let requestedFilename = url.lastPathComponent
        let diagnosticContext = clickSequence.map { "KP[\($0)]" } ?? "KP[prep]"
        print("🐞 \(diagnosticContext) PREPARE start file=\(requestedFilename) preview=\(shouldPreview)")
        preparationTask = Task { @MainActor [weak self, url, requestedFilename, shouldPreview, clickSequence, diagnosticContext] in
            do {
                var players: [AVAudioPlayer] = []
                for _ in 0..<3 {
                    let player = try await AudioSessionOperationCoordinator.shared.prepareSettingsSoundPlayer(
                        at: url,
                        diagnosticContext: diagnosticContext
                    )
                    player.delegate = self
                    players.append(player)
                }

                guard let self,
                      !Task.isCancelled,
                      self.selectedFilename.caseInsensitiveCompare(requestedFilename) == .orderedSame,
                      !self.isSpeechRecognitionActive else {
                    return
                }

                self.preparedFilename = requestedFilename
                self.preparedPlayers = players
                self.preparationTask = nil
                print("🐞 \(diagnosticContext) PREPARE complete players=\(players.count)")

                if shouldPreview {
                    self.playFromPreparedPool(clickSequence: clickSequence)
                }
            } catch {
                guard let self,
                      self.selectedFilename.caseInsensitiveCompare(requestedFilename) == .orderedSame else {
                    return
                }

                self.preparedFilename = nil
                self.preparedPlayers = []
                self.preparationTask = nil
                print("🐞 \(diagnosticContext) PREPARE failed")
                self.selectFilename("")
            }
        }
    }

    private func playFromPreparedPool(clickSequence: UInt64? = nil) {
        let diagnosticContext = clickSequence.map { "KP[\($0)]" } ?? "KP[prep]"

        guard !isSpeechRecognitionActive,
              let selectedFile = availableFiles.first(where: {
                  $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
              }) else {
            print("🐞 \(diagnosticContext) PLAY skipped")
            return
        }

        if let playerIndex = preparedPlayers.firstIndex(where: { !$0.isPlaying }) {
            let player = preparedPlayers[playerIndex]
            player.currentTime = 0
            print("🐞 \(diagnosticContext) PLAY reuse player=\(playerIndex) players=\(preparedPlayers.count) main=\(Thread.isMainThread) begin")
            let didPlay = player.play()
            print("🐞 \(diagnosticContext) PLAY reuse player=\(playerIndex) result=\(didPlay) end")
            return
        }

        print("🐞 \(diagnosticContext) PLAY fallback players=\(preparedPlayers.count) main=\(Thread.isMainThread) create-begin")
        do {
            let player = try AVAudioPlayer(contentsOf: selectedFile)
            print("🐞 \(diagnosticContext) PLAY fallback create-end")
            print("🐞 \(diagnosticContext) PREPARE fallback main=\(Thread.isMainThread) begin")
            let didPrepare = player.prepareToPlay()
            print("🐞 \(diagnosticContext) PREPARE fallback result=\(didPrepare) end")
            guard didPrepare else { return }
            player.delegate = self
            preparedPlayers.append(player)
            print("🐞 \(diagnosticContext) PLAY fallback main=\(Thread.isMainThread) begin")
            let didPlay = player.play()
            print("🐞 \(diagnosticContext) PLAY fallback result=\(didPlay) end")
        } catch {
            print("🐞 \(diagnosticContext) PLAY fallback failed")
            selectFilename("")
        }
    }

    private func stopPreparedPlayback() {
        preparedPlayers.forEach { $0.stop() }
        preparedPlayers = []
        preparedFilename = nil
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

extension KeypressSoundManager: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let playerID = ObjectIdentifier(player)
        let completionTime = ISO8601DateFormatter().string(from: Date())
        let currentTime = player.currentTime
        let duration = player.duration
        let isPlaying = player.isPlaying
        let audioCategory = AVAudioSession.sharedInstance().category.rawValue

        Task { @MainActor [weak self] in
            let poolIndex = self?.preparedPlayers.firstIndex { ObjectIdentifier($0) == playerID }
            let poolLabel = poolIndex.map(String.init) ?? "untracked"
            print("🐞 KP COMPLETE player=\(poolLabel) id=\(playerID) success=\(flag) time=\(completionTime) current=\(currentTime) duration=\(duration) playing=\(isPlaying) category=\(audioCategory)")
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
