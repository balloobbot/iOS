import AVFoundation
import HAKit
import SFSafeSymbols
import Shared
import SwiftUI

/// The debug entry of a live call. It lists the live conversation entities of each server, and starts
/// an incoming call for the one the user picks.
struct LiveCallEntityPickerView: View {
    private enum ServerEntities {
        case loading
        case failed
        case loaded([HAEntity])
    }

    private enum Constants {
        static let domain = "conversation"
        /// `ConversationEntityFeature.LIVE`
        static let liveFeature = 8
    }

    @State private var entities: [String: ServerEntities] = [:]
    @State private var usesSystemCallUI = LiveCallManager.isSystemCallUIAvailable

    var body: some View {
        List {
            ForEach(Current.servers.all, id: \.identifier.rawValue) { server in
                Section(server.info.name) {
                    switch entities[server.identifier.rawValue] ?? .loading {
                    case .loading:
                        HAProgressView()
                            .frame(maxWidth: .infinity)
                    case .failed:
                        Text(L10n.Settings.Developer.LiveCall.failed)
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                    case let .loaded(liveEntities):
                        if liveEntities.isEmpty {
                            Text(L10n.Settings.Developer.LiveCall.noEntities)
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                        }
                        ForEach(liveEntities, id: \.entityId) { entity in
                            Button {
                                startCall(server: server, entityId: entity.entityId)
                            } label: {
                                VStack(alignment: .leading, spacing: DesignSystem.Spaces.half) {
                                    Text(entity.attributes.friendlyName ?? entity.entityId)
                                        .foregroundStyle(Color(uiColor: .label))
                                    Text(entity.entityId)
                                        .font(.footnote)
                                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                                }
                            }
                            .accessibilityIdentifier(
                                "\(AccessibilityIdentifier.liveCallEntityRow.rawValue).\(entity.entityId)"
                            )
                        }
                    }
                }
            }

            Section {
                Toggle(L10n.Settings.Developer.LiveCall.useSystemCallUi, isOn: $usesSystemCallUI)
            }
        }
        .navigationTitle(L10n.Settings.Developer.LiveCall.Picker.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            fetchEntities()
        }
    }

    private func fetchEntities() {
        for server in Current.servers.all {
            let serverId = server.identifier.rawValue
            guard let connection = Current.api(for: server)?.connection else {
                entities[serverId] = .failed
                continue
            }
            connection.send(HATypedRequest<[HAEntity]>.fetchStates()) { result in
                switch result {
                case let .success(states):
                    entities[serverId] = .loaded(
                        states.filter(Self.isLive).sorted { $0.entityId < $1.entityId }
                    )
                case let .failure(error):
                    Current.Log.error("Failed to fetch the states for the live conversation entities: \(error)")
                    entities[serverId] = .failed
                }
            }
        }
    }

    private static func isLive(_ entity: HAEntity) -> Bool {
        guard entity.domain == Constants.domain,
              let features = (entity.attributes["supported_features"] as? NSNumber)?.intValue else {
            return false
        }
        return features & Constants.liveFeature != 0
    }

    private func startCall(server: Server, entityId: String) {
        let usesSystemCallUI = usesSystemCallUI
        Task { @MainActor in
            // The system call UI cannot ask for the microphone, so ask before the call rings.
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            LiveCallManager.shared.reportIncomingCall(
                LiveCallRequest(
                    server: server,
                    entityId: entityId,
                    startMessage: L10n.Settings.Developer.LiveCall.startMessage
                ),
                usesSystemCallUI: usesSystemCallUI
            )
        }
    }
}

#Preview {
    NavigationView {
        LiveCallEntityPickerView()
    }
}
