import Foundation
import AVFoundation
import Speech

// 原生语音输入：网页发送键左侧的语音键按住说话，松开结束，
// 识别文字经 JS 回调填入网页输入框（不自动发送，主人确认后再发）。
// v4 修复「录音启动失败」：改用 .playAndRecord + .default（.record+.measurement
// 在通话占用音频会话时易被拒），错误信息带具体原因方便定位。
final class VoiceInputManager {
    static let shared = VoiceInputManager()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var didActivateSession = false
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
        stopRecordingOnly()
        guard let recognizer, recognizer.isAvailable else {
            onError?("语音识别暂时不可用"); return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .mixWithOthers])
            do {
                try session.setActive(true, options: .notifyOthersOnDeactivation)
            } catch {
                // 降级：不带 options 再试一次（通话占用时 notifyOthers 易被拒）
                try session.setActive(true)
            }
            didActivateSession = true
        } catch {
            onError?("录音启动失败（音频会话）：\(error.localizedDescription)")
            return
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        request = req
        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            onError?("录音启动失败（输入格式异常 sampleRate=\(format.sampleRate) channels=\(format.channelCount)，可能麦克风被通话占用）")
            request = nil
            return
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            onError?("录音启动失败（引擎）：\(error.localizedDescription)")
            return
        }

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                if let result {
                    self?.onResult?(result.bestTranscription.formattedString,
                                     result.isFinal)
                }
                if let error {
                    // 识别任务出错时报出原因（取消类错误不打扰）
                    let ns = error as NSError
                    if ns.code != 216 && ns.code != 301 { // kAFAssistantErrorDomain 取消/无语音
                        self?.onError?("语音识别出错：\(error.localizedDescription)")
                    }
                    self?.stopRecordingOnly()
                }
            }
        }
    }

    private func stopRecordingOnly() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil; task = nil
    }

    func stop() {
        stopRecordingOnly()
        // 不主动 deactivate：避免打断正在进行的通话/其他音频；
        // 会话留给系统在 App 退后台时回收。仅当自己激活过才尝试释放，
        // 且失败静默（通话中 setActive(false) 本就会被拒）。
        if didActivateSession {
            didActivateSession = false
            // 有意不调用 setActive(false)，见上。
        }
    }
}
