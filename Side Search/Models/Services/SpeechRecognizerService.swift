//
//  SpeechRecognizerService.swift
//  Side Search
//
//  Created by Cizzuk on 2026/01/25.
//

import AVFoundation
import Combine
import Speech
import UIKit

class SpeechRecognizerService: ObservableObject {
    private let userSettings = UserSettings.shared

    @Published var isRecording = false
    @Published var isRecognizing = false

    @Published var recognizedText = ""
    @Published var micLevel: Float = 0.0  // For UI animation

    // Callbacks
    var onSilenceTimeout: (() -> Void)?
    var onError: ((LocalizedStringResource) -> Void)?

    // MARK: - Private Properties

    private var isInBackground = false
    private var isAudioSessionActive = false
    private var isInputTapInstalled = false

    lazy private var audioSession = AVAudioSession.sharedInstance()
    lazy private var audioEngine = AVAudioEngine()

    private var speechRecognizer: SFSpeechRecognizer? {
        // Get a Locale Setting
        if let speechLocale = userSettings.speechLocale {
            return SFSpeechRecognizer(locale: speechLocale)
        }

        // Fallback if no locale is set
        return SFSpeechRecognizer()
    }

    nonisolated(unsafe) private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private let recognitionRequestLock = NSLock()
    private var recognitionTask: SFSpeechRecognitionTask?
    nonisolated(unsafe) private var lastMicLevelUpdate: CFTimeInterval = 0

    // Silence Detection Settings
    private var silenceTimer: Timer?

    private enum RecognizerError: LocalizedError {
        case microphoneUnavailable

        var errorDescription: String? {
            switch self {
            case .microphoneUnavailable:
                return "No microphone input available."
            }
        }
    }

    // MARK: - Initialization

    init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeInactiveNotification(_:)),
            name: AVAudioSession.didBecomeInactiveNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(validateMicState(_:)),
            name: AVAudioSession.availableInputsChangeNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(validateMicState(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMediaServicesReset),
            name: AVAudioSession.mediaServicesWereResetNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppStateChange),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppStateChange),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
    }

    deinit {
        stopSilenceTimer()
        removeInputTap()
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        audioEngine.stop()
        audioEngine.reset()
        if isAudioSessionActive {
            try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
        }
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Recording Controls

    func startRecording() {
        Task { [weak self] in
            guard let self = self else { return }

            guard await checkMicrophoneAuthorization() else { return }
            guard !isRecording else { return }

            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else { return }

                do {
                    await stopRecognize()
                    try await configureAudioSession()
                    try await configureAudioEngine()
                    try await audioEngine.start()

                    await MainActor.run {
                        self.isRecording = true
                        self.startRecognize()
                    }
                } catch {
                    await stopRecording()
                    await onError?("Failed to start recording: \(error.localizedDescription)")
                }
            }
        }
    }

    func stopRecording() {
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }

            await stopAudioEngine()
            await deactivateAudioSession()

            await MainActor.run {
                self.stopRecognize()
                self.isRecording = false
                self.micLevel = 0.0
            }
        }
    }

    // MARK: - Speech Recognition Controls

    func stopRecognize() {
        pauseRecognize()
        removeInputTap()
    }

    func pauseRecognize() {
        stopSilenceTimer()

        recognitionRequestLock.lock()
        let request = recognitionRequest
        recognitionRequest = nil
        recognitionRequestLock.unlock()
        request?.endAudio()

        if let task = recognitionTask {
            task.cancel()
            recognitionTask = nil
        }

        if isRecognizing {
            DispatchQueue.main.async {
                self.isRecognizing = false
            }
        }
    }

    func startRecognize() {
        guard isRecording, !isRecognizing else { return }

        guard let recognizer = speechRecognizer else {
            onError?("Failed to prepare speech recognition.")
            stopRecording()
            return
        }

        guard recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            onError?("Speech recognition is not available in the selected language or on this device.")
            stopRecording()
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation

        recognitionRequestLock.lock()
        recognitionRequest = request
        recognitionRequestLock.unlock()

        do {
            try installInputTap()
        } catch {
            recognitionRequestLock.lock()
            recognitionRequest = nil
            recognitionRequestLock.unlock()
            request.endAudio()
            onError?("Failed to prepare speech recognition.")
            stopRecording()
            return
        }

        DispatchQueue.main.async {
            self.isRecognizing = true
        }

        startRecognitionTask(request: request, recognizer: recognizer)
        setFirstSilenceTimer()
    }

    private func startRecognitionTask(
        request recognitionRequest: SFSpeechAudioBufferRecognitionRequest,
        recognizer: SFSpeechRecognizer
    ) {
        // Erase previous text
        DispatchQueue.main.async {
            self.recognizedText = ""
        }

        recognitionTask = recognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            guard let self = self else { return }

            // Handle speech result
            if let result = result {
                let newText = result.bestTranscription.formattedString
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    if isRecording && isRecognizing && !newText.isEmpty {
                        recognizedText = newText
                        // Wait after speech
                        startSilenceTimer(timeout: 1.0)
                    }
                }
            }

            if let error = error {
                guard isRecognizing else { return }

                // Ignore "No speech detected" error
                if (error as NSError).code == 1110 { return }

                onError?("Speech recognition stopped: \(error.localizedDescription)")
                stopRecording()
            }
        }
    }

    // MARK: - Availability Checks

    @MainActor
    private func checkMicrophoneAuthorization() async -> Bool {
        // Check Microphone Authorization
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            break
        case .denied:
            onError?("Microphone access denied. Please enable it in Settings.")
            return false
        case .undetermined:
            // Wait for user authorization
            let granted = await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    if !granted {
                        DispatchQueue.main.async {
                            UserSettings.shared.startWithMicMuted = true
                        }
                    }
                    continuation.resume(returning: granted)
                }
            }
            if !granted {
                onError?("Microphone access denied. Please enable it in Settings.")
                return false
            }
        default:
            onError?("Unknown microphone authorization status.")
            return false
        }

        return true
    }

    private func isMicrophoneAvailable() -> Bool {
        audioSession.isInputAvailable
            && audioEngine.inputNode.numberOfInputs > 0
            && audioEngine.inputNode.inputFormat(forBus: 0).channelCount > 0
    }

    // MARK: - Silence Detection Timer

    private func startSilenceTimer(timeout: Double) {
        stopSilenceTimer()

        silenceTimer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { _ in
            self.silenceTimerFired()
        }
    }

    private func stopSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = nil
    }

    private func silenceTimerFired() {
        guard isRecording else { return }
        onSilenceTimeout?()
    }

    func setFirstSilenceTimer() {
        guard isRecording else { return }
        startSilenceTimer(timeout: 10.0)
    }

    // MARK: - Handlers

    @objc private func handleDidBecomeInactiveNotification(_ notification: Notification? = nil) {
        guard isRecording else { return }
        stopRecording()
    }

    @objc private func handleMediaServicesReset() {
        guard isRecording else { return }
        stopRecording()
    }

    @objc private func handleAppStateChange() {
        isInBackground = UIApplication.shared.applicationState == .background
        validateMicState()
    }

    // MARK: - Helpers

    @objc private func validateMicState(_ notification: Notification? = nil) {
        guard isRecording else { return }

        if !isMicrophoneAvailable() || !audioEngine.isRunning {
            stopRecording()
        }
    }

    nonisolated private func handleAudioTap(_ buffer: AVReadOnlyAudioPCMBuffer) {
        recognitionRequestLock.lock()
        let request = recognitionRequest
        recognitionRequestLock.unlock()
        guard let request else { return }

        let pcmBuffer = AVAudioPCMBuffer(copying: buffer)

        recognitionRequestLock.lock()
        let stillCurrent = recognitionRequest === request
        if stillCurrent {
            request.append(pcmBuffer)
        }
        recognitionRequestLock.unlock()
        guard stillCurrent else { return }

        updateMicLevelIfNeeded(from: pcmBuffer)
    }

    nonisolated private func updateMicLevelIfNeeded(from buffer: AVAudioPCMBuffer) {
        let now = CACurrentMediaTime()
        guard now - lastMicLevelUpdate >= 0.1 else { return }
        lastMicLevelUpdate = now

        guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical: return
        default: break
        }

        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }

        var sum: Float = 0
        var count = 0
        var index = 0
        let step = max(buffer.stride, 1)
        while index < frameCount {
            let sample = channelData[index]
            sum += sample * sample
            count += 1
            index += step
        }
        guard count > 0 else { return }

        let rms = sqrt(sum / Float(count))
        let avgPower = 20 * log10(max(rms, 1e-8))
        let minDb: Float = -80.0
        let normalizedPower = max(0.0, (avgPower - minDb) / -minDb)

        Task { @MainActor [weak self] in
            guard let self, !self.isInBackground, self.isRecognizing else { return }
            self.micLevel = normalizedPower
        }
    }

    private func configureAudioSession() async throws {
        var options: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetoothA2DP]

        if userSettings.allowBluetoothMic {
            options.insert([.allowBluetoothHFP, .bluetoothHighQualityRecording])
        }

        if userSettings.continueInBackground && userSettings.standbyInBackground {
            options.insert(.mixWithOthers)
        } else {
            options.insert(.duckOthers)
        }

        try audioSession.setCategory(.playAndRecord, options: options)
        try audioSession.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try await audioSession.activate()
        isAudioSessionActive = true
    }

    private func configureAudioEngine() async throws {
        guard isMicrophoneAvailable() else {
            throw RecognizerError.microphoneUnavailable
        }

        audioEngine.stop()
        audioEngine.reset()
        removeInputTap()

        guard audioEngine.inputNode.inputFormat(forBus: 0).channelCount > 0 else {
            throw RecognizerError.microphoneUnavailable
        }

        audioEngine.prepare()
    }

    private func installInputTap() throws {
        guard !isInputTapInstalled else { return }

        let inputNode = audioEngine.inputNode
        let format = inputNode.inputFormat(forBus: 0)
        guard format.channelCount > 0 else {
            throw RecognizerError.microphoneUnavailable
        }

        try inputNode.installAudioTap(
            onBus: 0,
            bufferSize: 1024,
            format: format
        ) { [weak self] buffer, _ in
            self?.handleAudioTap(buffer)
        }

        isInputTapInstalled = true
    }

    private func removeInputTap() {
        guard isInputTapInstalled else { return }
        audioEngine.inputNode.removeTap(onBus: 0)
        isInputTapInstalled = false
    }

    private func stopAudioEngine() async {
        removeInputTap()
        audioEngine.stop()
        audioEngine.reset()
    }

    private func deactivateAudioSession() async {
        guard isAudioSessionActive else { return }

        do {
            try await audioSession.deactivate(options: .notifyOthersOnDeactivation)
            await MainActor.run {
                self.isAudioSessionActive = false
            }
        } catch {
            print("Failed to deactivate audio session: \(error)")
        }
    }
}
