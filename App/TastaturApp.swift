import SwiftUI
import UIKit
import AVFoundation

extension Notification.Name {
    static let openPrivacy = Notification.Name("tastatur.openPrivacy")
}

@main
struct TastaturApp: App {
    @StateObject private var store = SharedStore.shared
    @StateObject private var login = ChatGPTLogin()
    @StateObject private var dictation = DictationService()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            NavigationStack { HomeView() }
                .environmentObject(store)
                .environmentObject(login)
                .environmentObject(dictation)
                .environmentObject(dictation.models)
                .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { event in
                    if dictation.endsAt != nil,
                       let raw = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                       AVAudioSession.InterruptionType(rawValue: raw) == .began {
                        dictation.end(message: "Das Mikrofon wurde von iOS unterbrochen.")
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)) { _ in
                    if dictation.endsAt != nil { dictation.end(message: "iOS hat den Audiobetrieb neu gestartet.") }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
                    if dictation.endsAt != nil { dictation.end() }
                }
                .onOpenURL { url in
                    // Aus der Tastatur: tastatur://chatgpt-login startet direkt die Anmeldung
                    if url.host == "chatgpt-login" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { login.start() }
                    }
                    // Termin aus der Tastatur speichern
                    if url.host == "event" { PersonalDataManager.shared.handleEventURL(url) }
                    if ["event", "privacy", "location", "contacts", "backup"].contains(url.host ?? "") {
                        NotificationCenter.default.post(name: .openPrivacy, object: nil)
                    }
                }
                .preferredColorScheme(.dark)
                .tint(Theme.tint(store.keyboardTint))
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.reload()
                        PersonalDataManager.shared.refreshIfEnabled()
                        BackupManager.autoBackupIfDue()
                    }
                }
        }
    }
}
