import AVFoundation
import SFSafeSymbols
import Shared
import SwiftUI

/// The debug entry of a live call. It lists the pipelines of each server that support a live run, and
/// starts an incoming call for the one the user picks.
struct LiveCallPipelinePickerView: View {
    private enum ServerPipelines {
        case loading
        case failed
        /// The server does not know live runs.
        case notSupported
        case loaded([Pipeline])
    }

    @State private var pipelines: [String: ServerPipelines] = [:]
    @State private var assistServices: [AssistService] = []
    @State private var usesSystemCallUI = LiveCallManager.isSystemCallUIAvailable

    var body: some View {
        List {
            ForEach(Current.servers.all, id: \.identifier.rawValue) { server in
                Section(server.info.name) {
                    switch pipelines[server.identifier.rawValue] ?? .loading {
                    case .loading:
                        HAProgressView()
                            .frame(maxWidth: .infinity)
                    case .failed:
                        Text(L10n.Settings.Developer.LiveCall.failed)
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                    case .notSupported:
                        Text(L10n.Settings.Developer.LiveCall.notSupported)
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                    case let .loaded(livePipelines):
                        if livePipelines.isEmpty {
                            Text(L10n.Settings.Developer.LiveCall.noPipelines)
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                        }
                        ForEach(livePipelines, id: \.id) { pipeline in
                            Button {
                                startCall(server: server, pipeline: pipeline)
                            } label: {
                                VStack(alignment: .leading, spacing: DesignSystem.Spaces.half) {
                                    Text(pipeline.name)
                                        .foregroundStyle(Color(uiColor: .label))
                                    Text(pipeline.id)
                                        .font(.footnote)
                                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                                }
                            }
                            .accessibilityIdentifier(
                                "\(AccessibilityIdentifier.liveCallPipelineRow.rawValue).\(pipeline.id)"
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
            fetchPipelines()
        }
    }

    private func fetchPipelines() {
        assistServices = Current.servers.all.map { server in
            let service = AssistService(server: server)
            service.fetchPipelines { response in
                pipelines[server.identifier.rawValue] = Self.serverPipelines(from: response)
            }
            return service
        }
    }

    private static func serverPipelines(from response: PipelineResponse?) -> ServerPipelines {
        guard let response else { return .failed }
        guard let livePipelines = response.livePipelines else { return .notSupported }
        return .loaded(response.pipelines.filter { livePipelines.contains($0.id) })
    }

    private func startCall(server: Server, pipeline: Pipeline) {
        let usesSystemCallUI = usesSystemCallUI
        Task { @MainActor in
            // The system call UI cannot ask for the microphone, so ask before the call rings.
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            LiveCallManager.shared.reportIncomingCall(
                LiveCallRequest(
                    server: server,
                    pipelineId: pipeline.id,
                    startMessage: L10n.Settings.Developer.LiveCall.startMessage
                ),
                usesSystemCallUI: usesSystemCallUI
            )
        }
    }
}

#Preview {
    NavigationView {
        LiveCallPipelinePickerView()
    }
}
