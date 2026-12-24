import AVFoundation
import Combine
import SwiftUI

/// Ajustes → Dictation: prenderlo, bajar el modelo, la tecla, las palabras y los permisos.
struct DictationSettings: View {
    @AppStorage(NotchSettings.dictationEnabledKey) private var enabled = NotchSettings.dictationDefault
    @AppStorage(NotchSettings.dictationHotKeyKey) private var key = DictationKey.rightCommand.rawValue
    @AppStorage(NotchSettings.dictationSoundKey) private var sound = NotchSettings.dictationSoundDefault
    @AppStorage(NotchSettings.dictationWordsKey) private var words = NotchSettings.dictationWordsDefault
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var hasAccessibility = AXIsProcessTrusted()
    private let service = DictationService.shared
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $enabled) {
                    Text("Dictation")
                    Text("Hold the key, talk, and let go. Notchly types what you said where your cursor is, in any app.")
                }
                .disabled(service.modelState != .ready)
                Picker(selection: $key) {
                    ForEach(DictationKey.allCases) { Text($0.name).tag($0.rawValue) }
                } label: {
                    Text("Hold to talk")
                    Text("The key still works in shortcuts: pressing another key while you hold it cancels the dictation.")
                }
                .disabled(!enabled)
                Toggle(isOn: $sound) {
                    Text("Sound")
                    Text("A short double tick when Notchly starts listening.")
                }
                .disabled(!enabled)
            }
            Section {
                LabeledContent {
                    modelControl
                } label: {
                    Text("Parakeet Ultra")
                    Text(modelDetail)
                }
            } header: {
                Text("Speech model")
            } footer: {
                Text("Runs on this Mac, in 25 European languages. Your voice stays in memory while you talk and is never saved or sent anywhere.")
            }
            Section {
                TextField("Words", text: $words, axis: .vertical)
                    .labelsHidden()
                    .lineLimit(2...5)
            } header: {
                Text("Words to get right")
            } footer: {
                Text("Names and technical terms you use often, separated by commas. Dictation leans toward them when it isn't sure.")
            }
            Section("Permissions") {
                LabeledContent {
                    if microphone == .authorized {
                        allowed
                    } else {
                        Button("Allow…") { requestMicrophone() }
                    }
                } label: {
                    Text("Microphone")
                    Text("Only on while you hold the key.")
                }
                LabeledContent {
                    if hasAccessibility {
                        allowed
                    } else {
                        Button("Allow…") {
                            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                        }
                    }
                } label: {
                    Text("Accessibility")
                    Text("So Notchly can notice the key and type the text in other apps.")
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: enabled) { _, isOn in
            if isOn, microphone == .notDetermined { requestMicrophone() }
        }
        .onReceive(recheck) { _ in
            microphone = AVCaptureDevice.authorizationStatus(for: .audio)
            hasAccessibility = AXIsProcessTrusted()
        }
    }

    private var allowed: some View {
        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
    }

    @ViewBuilder
    private var modelControl: some View {
        switch service.modelState {
        case .ready:
            Label("Downloaded", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .downloading(let fraction):
            HStack(spacing: 8) {
                ProgressView(value: fraction).frame(width: 110)
                Text("\(Int(fraction * 100))%").monospacedDigit().foregroundStyle(.secondary)
            }
        case .missing, .failed:
            Button("Download") { service.download() }
        }
    }

    private var modelDetail: String {
        if case .failed(let reason) = service.modelState { return "The download failed: \(reason)" }
        return "About 630 MB, downloaded once from Hugging Face."
    }

    /// macOS solo pregunta una vez; después hay que ir a Ajustes del Sistema.
    private func requestMicrophone() {
        if microphone == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }
}
