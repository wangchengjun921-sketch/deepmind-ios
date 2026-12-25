import Foundation
import AVFoundation
import Speech

// 原生语音输入：网页发送键左侧的语音键按住说话，松开结束，
// 识别文字经 JS 回调填入网页输入框（不自动发送，主人确认后再发）。
final class VoiceInputManager {
    static let shared = VoiceInputManager()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    var onResult: ((String, Bool) -> Void)?   // (文字, 是否最终)
    var onError: ((String) -> Void)?

    func start() {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard status == .authorized else {
                    self?.onError?("语音识别权限未开启，去设置里打开")
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        guard granted else {
                            self?.onError?("麦克风权限未开启，去设置里打开")
                            return
                        }
                        self?.beginRecording()
                    }
                }
            }
        }
    }

    private func beginRecording() {
        stop()
        guard let recognizer, recognizer.isAvailable else {
            onError?("语音识别暂时不可用"); return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { onError?("录音启动失败"); return }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        request = req
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
        audioEngine.prepare()
        do { try audioEngine.start() } catch { onError?("录音启动失败"); return }

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                if let result {
                    self?.onResult?(result.bestTranscription.formattedString,
                                     result.isFinal)
                }
                if error != nil { self?.stop() }
            }
        }
    }

    func stop() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil; task = nil
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }
}
