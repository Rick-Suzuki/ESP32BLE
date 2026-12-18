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
        guard !isSpeechRecognitionActive,
              let selectedFile = availableFiles.first(where: {
                  $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
              }) else {
            return
        }

        if preparedFilename != selectedFile.lastPathComponent || preparedPlayers.isEmpty {
            prepareSelectedSound(from: selectedFile, shouldPreview: true)
            return
        }

        playFromPreparedPool()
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

    private func prepareSelectedSound(from url: URL, shouldPreview: Bool) {
        preparationTask?.cancel()
        let requestedFilename = url.lastPathComponent
        preparationTask = Task { @MainActor [weak self, url, requestedFilename, shouldPreview] in
            do {
                var players: [AVAudioPlayer] = []
                for _ in 0..<3 {
                    let player = try await AudioSessionOperationCoordinator.shared.prepareSettingsSoundPlayer(at: url)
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

                if shouldPreview {
                    self.playFromPreparedPool()
                }
            } catch {
                guard let self,
                      self.selectedFilename.caseInsensitiveCompare(requestedFilename) == .orderedSame else {
                    return
                }

                self.preparedFilename = nil
                self.preparedPlayers = []
                self.preparationTask = nil
                self.selectFilename("")
            }
        }
    }

    private func playFromPreparedPool() {
        guard !isSpeechRecognitionActive,
              let selectedFile = availableFiles.first(where: {
                  $0.lastPathComponent.caseInsensitiveCompare(selectedFilename) == .orderedSame
              }) else {
            return
        }

        if let player = preparedPlayers.first(where: { !$0.isPlaying }) {
            player.currentTime = 0
            _ = player.play()
            return
        }

        do {
            let player = try AVAudioPlayer(contentsOf: selectedFile)
            guard player.prepareToPlay() else { return }
            player.delegate = self
            preparedPlayers.append(player)
            _ = player.play()
        } catch {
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
    }
}

enum ButtonClickFeedback {
    static func playIfEnabled() {
        Task { @MainActor in
            KeypressSoundManager.shared.playSelectedSound()
        }
    }
}
