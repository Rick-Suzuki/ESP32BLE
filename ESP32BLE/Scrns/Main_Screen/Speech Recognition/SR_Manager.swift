import AVFAudio
import Combine
import Dispatch
import Speech
import SwiftUI

private let spokenSmallNumberTokenMap: [String: Int] = [
    "zero": 0,
    "one": 1,
    "two": 2,
    "three": 3,
    "four": 4,
    "five": 5,
    "six": 6,
    "seven": 7,
    "eight": 8,
    "nine": 9,
    "ten": 10,
    "eleven": 11,
    "twelve": 12,
    "thirteen": 13,
    "fourteen": 14,
    "fifteen": 15,
    "sixteen": 16,
    "seventeen": 17,
    "eighteen": 18,
    "nineteen": 19
]

private let spokenTensNumberTokenMap: [String: Int] = [
    "twenty": 20,
    "thirty": 30,
    "forty": 40,
    "fifty": 50,
    "sixty": 60,
    "seventy": 70,
    "eighty": 80,
    "ninety": 90
]

private let spokenSignTokenMap: [String: String] = [
    "plus": "+",
    "positive": "+",
    "minus": "-",
    "negative": "-"
]

func normalizedSpeechRecognitionText(_ text: String) -> String {
    let rawTokens = speechRecognitionTokens(from: text.lowercased())
    var normalizedTokens: [String] = []
    var index = 0

    while index < rawTokens.count {
        let token = rawTokens[index]

        if let sign = spokenSignTokenMap[token] ?? recognizedSignSymbol(from: token) {
            if let (number, consumedCount) = parseSpokenNumber(from: rawTokens, startingAt: index + 1) {
                normalizedTokens.append("\(sign)\(number)")
                index += consumedCount + 1
                continue
            }

            normalizedTokens.append(sign)
            index += 1
            continue
        }

        if let (number, consumedCount) = parseSpokenNumber(from: rawTokens, startingAt: index) {
            normalizedTokens.append(number)
            index += consumedCount
            continue
        }

        normalizedTokens.append(token)
        index += 1
    }

    return normalizedTokens.joined(separator: " ")
}

private func speechRecognitionTokens(from text: String) -> [String] {
    var tokens: [String] = []
    var currentToken = ""

    for character in text {
        if character.isLetter || character.isNumber {
            currentToken.append(character)
            continue
        }

        if !currentToken.isEmpty {
            tokens.append(currentToken)
            currentToken = ""
        }

        if character == "+" || character == "-" {
            tokens.append(String(character))
        }
    }

    if !currentToken.isEmpty {
        tokens.append(currentToken)
    }

    return tokens
}

private func recognizedSignSymbol(from token: String) -> String? {
    switch token {
    case "+":
        return "+"
    case "-":
        return "-"
    default:
        return nil
    }
}

private func parseSpokenNumber(from tokens: [String], startingAt startIndex: Int) -> (String, Int)? {
    guard startIndex < tokens.count else {
        return nil
    }

    let firstToken = tokens[startIndex]
    if firstToken.allSatisfy(\.isNumber) {
        return (firstToken, 1)
    }

    var currentValue = 0
    var totalValue = 0
    var consumedCount = 0
    var recognizedAnyNumberToken = false
    var index = startIndex

    while index < tokens.count {
        let token = tokens[index]

        if let value = spokenSmallNumberTokenMap[token] {
            currentValue += value
            recognizedAnyNumberToken = true
            consumedCount += 1
            index += 1
            continue
        }

        if let value = spokenTensNumberTokenMap[token] {
            currentValue += value
            recognizedAnyNumberToken = true
            consumedCount += 1
            index += 1
            continue
        }

        if token == "hundred", currentValue > 0 {
            currentValue *= 100
            recognizedAnyNumberToken = true
            consumedCount += 1
            index += 1
            continue
        }

        if token == "thousand", currentValue > 0 {
            totalValue += currentValue * 1000
            currentValue = 0
            recognizedAnyNumberToken = true
            consumedCount += 1
            index += 1
            continue
        }

        if token == "and", recognizedAnyNumberToken {
            consumedCount += 1
            index += 1
            continue
        }

        break
    }

    guard recognizedAnyNumberToken else {
        return nil
    }

    return (String(totalValue + currentValue), consumedCount)
}

struct SpeechRecognitionEvent: Equatable {
    let id = UUID()
    let text: String
}

enum SpeechRecognitionDisplayState: Equatable {
    case disabled
    case recognizing
    case recognized(String)
}

actor AudioSessionOperationCoordinator {
    static let shared = AudioSessionOperationCoordinator()
    private static let blockingQueue = DispatchQueue(label: "ESP32BLE.AudioSessionOperations")

    private var isOperationInProgress = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []
    private var sessionGeneration: UInt64 = 0

    func configurePlaybackSession() async throws {
        await acquireOperation()
        defer { releaseOperation() }

        let audioSession = AVAudioSession.sharedInstance()
        try await performBlocking {
            if audioSession.category != .playback ||
                audioSession.mode != .spokenAudio ||
                audioSession.categoryOptions != [.duckOthers] {
                try audioSession.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            }
        }

        if #available(iOS 27.0, *) {
            _ = try await audioSession.activate()
        } else {
            try await performBlocking {
                try audioSession.setActive(true)
            }
        }

        sessionGeneration &+= 1
    }

    func prepareSettingsSoundPlayer(
        at soundURL: URL,
        diagnosticContext: String = "SETTINGS"
    ) async throws -> AVAudioPlayer {
        await acquireOperation()
        defer { releaseOperation() }

        return try await withCheckedThrowingContinuation { continuation in
            Self.blockingQueue.async {
                do {
                    print("🐞 \(diagnosticContext) PREPARE player file=\(soundURL.lastPathComponent) main=\(Thread.isMainThread) begin")
                    let player = try AVAudioPlayer(contentsOf: soundURL)
                    let didPrepare = player.prepareToPlay()
                    print("🐞 \(diagnosticContext) PREPARE player result=\(didPrepare) end")
                    guard didPrepare else {
                        throw AudioSessionOperationError.soundPlayerPreparationFailed
                    }
                    continuation.resume(returning: player)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func performKeypressAudioOperation<T: Sendable>(
        _ operation: @escaping @Sendable () throws -> T
    ) async throws -> T {
        await acquireOperation()
        defer { releaseOperation() }
        return try await performBlocking(operation)
    }

    func configureRecordingSession() async throws -> UInt64 {
        await acquireOperation()
        defer { releaseOperation() }

        let audioSession = AVAudioSession.sharedInstance()
        try await performBlocking {
            if audioSession.category != .record ||
                audioSession.mode != .measurement ||
                audioSession.categoryOptions != [.duckOthers] {
                try audioSession.setCategory(.record, mode: .measurement, options: [.duckOthers])
            }
        }

        if #available(iOS 27.0, *) {
            _ = try await audioSession.activate()
        } else {
            try await performBlocking {
                try audioSession.setActive(true)
            }
        }

        sessionGeneration &+= 1
        return sessionGeneration
    }

    func deactivateRecordingSession(ifCurrent generation: UInt64) async throws {
        await acquireOperation()
        defer { releaseOperation() }

        guard generation == sessionGeneration else {
            return
        }

        let audioSession = AVAudioSession.sharedInstance()
        if #available(iOS 27.0, *) {
            _ = try await audioSession.deactivate(options: [.notifyOthersOnDeactivation])
        } else {
            try await performBlocking {
                try audioSession.setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func acquireOperation() async {
        if !isOperationInProgress {
            isOperationInProgress = true
            return
        }

        await withCheckedContinuation { continuation in
            operationWaiters.append(continuation)
        }
    }

    private func releaseOperation() {
        guard !operationWaiters.isEmpty else {
            isOperationInProgress = false
            return
        }

        operationWaiters.removeFirst().resume()
    }

    private func performBlocking<T: Sendable>(
        _ operation: @escaping @Sendable () throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            Self.blockingQueue.async {
                continuation.resume(with: Result(catching: operation))
            }
        }
    }
}

private enum AudioSessionOperationError: Error {
    case soundPlayerPreparationFailed
}

@MainActor
final class SpeechRecognitionManager: NSObject, ObservableObject {
    @Published private(set) var latestRecognition: SpeechRecognitionEvent?
    @Published private(set) var displayState: SpeechRecognitionDisplayState = .disabled

    private let audioEngine = AVAudioEngine()
    private let silenceDuration: Duration = .milliseconds(700)
    private let restartDelay: Duration = .milliseconds(150)

    private var speechRecognizer = SFSpeechRecognizer(locale: .current)
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var silenceTask: Task<Void, Never>?
    private var restartTask: Task<Void, Never>?
    private var wantsListening = false
    private var latestTranscript = ""
    private var activeSessionID: UUID?
    private var isInputTapInstalled = false
    private var audioSessionGeneration: UInt64?

    var recognitionLocale: Locale {
        speechRecognizer?.locale ?? .current
    }

    override init() {
        super.init()
        speechRecognizer?.delegate = self
    }

    func setListeningEnabled(_ isEnabled: Bool) {
        wantsListening = isEnabled

        if isEnabled {
            restartTask?.cancel()
            Task {
                await startListeningIfNeeded()
            }
        } else {
            stopListening()
        }
    }

    private func startListeningIfNeeded() async {
        guard wantsListening, activeSessionID == nil else {
            return
        }

        guard await hasRequiredPermissions() else {
            wantsListening = false
            return
        }

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            displayState = .recognizing
            return
        }

        do {
            await finishRecognitionSession(shouldRestart: false)
            try await configureAudioSession()
            try startRecognitionSession(using: speechRecognizer)
        } catch {
            await finishRecognitionSession(shouldRestart: wantsListening)
        }
    }

    private func stopListening() {
        restartTask?.cancel()
        Task {
            await finishRecognitionSession(shouldRestart: false)
        }
    }

    private func hasRequiredPermissions() async -> Bool {
        let speechAuthorized = await requestSpeechAuthorizationIfNeeded()
        guard speechAuthorized else {
            return false
        }

        return await requestMicrophonePermissionIfNeeded()
    }

    private func requestSpeechAuthorizationIfNeeded() async -> Bool {
        let currentStatus = SFSpeechRecognizer.authorizationStatus()

        switch currentStatus {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            let status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { authorizationStatus in
                    continuation.resume(returning: authorizationStatus)
                }
            }

            return status == .authorized
        @unknown default:
            return false
        }
    }

    private func requestMicrophonePermissionIfNeeded() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { isGranted in
                    continuation.resume(returning: isGranted)
                }
            }
        @unknown default:
            return false
        }
    }

    private func configureAudioSession() async throws {
        audioSessionGeneration = try await AudioSessionOperationCoordinator.shared.configureRecordingSession()
    }

    private func startRecognitionSession(using speechRecognizer: SFSpeechRecognizer) throws {
        let sessionID = UUID()
        activeSessionID = sessionID
        latestTranscript = ""
        displayState = .recognizing

        let recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest.shouldReportPartialResults = true

        if speechRecognizer.supportsOnDeviceRecognition {
            recognitionRequest.requiresOnDeviceRecognition = true
        }

        self.recognitionRequest = recognitionRequest

        let inputNode = audioEngine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        if isInputTapInstalled {
            inputNode.removeTap(onBus: 0)
            isInputTapInstalled = false
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { buffer, _ in
            recognitionRequest.append(buffer)
        }
        isInputTapInstalled = true

        audioEngine.prepare()
        try audioEngine.start()

        recognitionTask = speechRecognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            Task { @MainActor [weak self] in
                self?.handleRecognitionCallback(result: result, error: error, sessionID: sessionID)
            }
        }
    }

    private func handleRecognitionCallback(
        result: SFSpeechRecognitionResult?,
        error: Error?,
        sessionID: UUID
    ) {
        guard activeSessionID == sessionID else {
            return
        }

        if let result {
            latestTranscript = normalizedTranscript(from: result.bestTranscription.formattedString)
            scheduleSilenceCommit(for: sessionID)

            if result.isFinal {
                commitTranscriptIfNeeded()
                Task {
                    await finishRecognitionSession(shouldRestart: wantsListening)
                }
            }

            return
        }

        if error != nil {
            Task {
                await finishRecognitionSession(shouldRestart: wantsListening)
            }
        }
    }

    private func scheduleSilenceCommit(for sessionID: UUID) {
        let silenceDuration = self.silenceDuration

        silenceTask?.cancel()
        silenceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: silenceDuration)
            } catch {
                return
            }

            await MainActor.run {
                self?.handleSilenceTimeout(for: sessionID)
            }
        }
    }

    private func handleSilenceTimeout(for sessionID: UUID) {
        guard activeSessionID == sessionID else {
            return
        }

        commitTranscriptIfNeeded()
        Task {
            await finishRecognitionSession(shouldRestart: wantsListening)
        }
    }

    private func commitTranscriptIfNeeded() {
        guard !latestTranscript.isEmpty else {
            return
        }

        latestRecognition = SpeechRecognitionEvent(text: latestTranscript)
        displayState = .recognized(latestTranscript)
    }

    private func finishRecognitionSession(shouldRestart: Bool) async {
        silenceTask?.cancel()
        silenceTask = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        if audioEngine.isRunning {
            audioEngine.stop()
        }

        if isInputTapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            isInputTapInstalled = false
        }

        latestTranscript = ""
        activeSessionID = nil

        var didDeactivateRecordingSession = false
        if let audioSessionGeneration {
            self.audioSessionGeneration = nil
            do {
                try await AudioSessionOperationCoordinator.shared.deactivateRecordingSession(
                    ifCurrent: audioSessionGeneration
                )
                didDeactivateRecordingSession = true
            } catch {
            }
        }

        if !wantsListening {
            if didDeactivateRecordingSession,
               audioSessionGeneration == nil,
               activeSessionID == nil {
                try? await AudioSessionOperationCoordinator.shared.configurePlaybackSession()
            }

            displayState = .disabled
        }

        guard shouldRestart, wantsListening else {
            return
        }

        let restartDelay = self.restartDelay
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            do {
                try await Task.sleep(for: restartDelay)
            } catch {
                return
            }

            await self?.startListeningIfNeeded()
        }
    }

    private func normalizedTranscript(from text: String) -> String {
        normalizedSpeechRecognitionText(text)
    }
}

extension SpeechRecognitionManager: SFSpeechRecognizerDelegate {
    func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        guard !available else {
            if wantsListening {
                restartTask?.cancel()
                restartTask = Task { [weak self] in
                    await self?.startListeningIfNeeded()
                }
            }

            return
        }

        Task {
            await finishRecognitionSession(shouldRestart: false)
        }
    }
}
