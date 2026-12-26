import SwiftUI
import SwiftData
import DiagnosticsKit
import PitchKit

/// Unit tests run inside the app. Under them, launch an empty app instead, so the real
/// one never opens its store or starts iCloud sync.
@main
enum Launcher {
    private static let isRunningTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil

    @MainActor static func main() {
        if isRunningTests { TestHostApp.main() } else { GuitarApp.main() }
    }
}

private struct TestHostApp: App {
    var body: some Scene {
        WindowGroup { EmptyView() }
    }
}

struct GuitarApp: App {
    /// Composition root: the one place that knows both the shared services and the platform adapters.
    @State private var audio = AudioHub(
        session: PlatformAudioRecordingSession(),
        inputs: PlatformAudioInputs(),
        referenceA: UserDefaults.standard.object(forKey: SettingsKey.referenceA) as? Double ?? ReferencePitch.standard,
        inputProfile: InputProfile(rawValue: UserDefaults.standard.string(forKey: SettingsKey.inputProfile) ?? "") ?? .unpluggedElectric,
        monitorInput: UserDefaults.standard.bool(forKey: SettingsKey.inputMonitoring)
    )
    private let cloudSettings = CloudSettings()

    /// SwiftData + CloudKit. If the cloud store can't open (no iCloud account, container not provisioned)
    /// the same file is opened locally. Never wipes a store on failure: a crash is better than lost data.
    let container: ModelContainer = {
        let schema = Schema([SkillCard.self, PracticeSession.self, PracticeBlock.self, Song.self])
        if let cloud = try? ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)]) {
            return cloud
        }
        ErrorLog.shared.warning("Store", "CloudKit unavailable; using the local store")
        do {
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, cloudKitDatabase: .none)])
        } catch {
            fatalError("Could not open the store: \(error)")
        }
    }()

    init() {
        cloudSettings.start()
        CardStore(context: container.mainContext).dedupe()
    }

    var body: some Scene {
        WindowGroup {
            RootView().environment(audio)
        }
        .modelContainer(container)
        TunerScene(audio: audio)
    }
}
