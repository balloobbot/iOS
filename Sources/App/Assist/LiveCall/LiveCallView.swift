import SFSafeSymbols
import Shared
import SwiftUI

/// The screen of a live call: who calls, the state of the call, what was said, and the buttons to
/// answer and to hang up. The answer button is only shown when the system call UI does not ring.
struct LiveCallView: View {
    @ObservedObject var manager: LiveCallManager

    var body: some View {
        VStack(spacing: DesignSystem.Spaces.three) {
            VStack(spacing: DesignSystem.Spaces.one) {
                Image(uiImage: Asset.casita.image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text(L10n.LiveCall.callerName)
                    .font(.largeTitle.bold())
                Text(stateText)
                    .font(.title3)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier(AccessibilityIdentifier.liveCallState.rawValue)
            }
            .padding(.top, DesignSystem.Spaces.four)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: DesignSystem.Spaces.one) {
                        ForEach(manager.transcript.messages.filter { !$0.text.isEmpty }) { message in
                            Text(message.text)
                                .padding(DesignSystem.Spaces.oneAndHalf)
                                .foregroundStyle(message.speaker == .user ? Color.white : Color(uiColor: .label))
                                .background(
                                    message.speaker == .user ? Color
                                        .haPrimary : Color(uiColor: .secondarySystemBackground)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.CornerRadius.oneAndHalf))
                                .frame(maxWidth: .infinity, alignment: message.speaker == .user ? .trailing : .leading)
                                .id(message.id)
                        }
                    }
                    .padding(.horizontal, DesignSystem.Spaces.two)
                }
                .onChange(of: manager.transcript) { transcript in
                    if let last = transcript.messages.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            HStack(spacing: DesignSystem.Spaces.six) {
                if manager.state == .ringing {
                    Button {
                        manager.hangUp()
                    } label: {
                        Image(systemSymbol: .phoneDownFill)
                            .font(.title)
                            .foregroundStyle(.white)
                            .frame(width: 72, height: 72)
                            .background(Color.red)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel(L10n.LiveCall.decline)
                    .accessibilityIdentifier(AccessibilityIdentifier.liveCallDecline.rawValue)

                    Button {
                        manager.answer()
                    } label: {
                        Image(systemSymbol: .phoneFill)
                            .font(.title)
                            .foregroundStyle(.white)
                            .frame(width: 72, height: 72)
                            .background(Color.green)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel(L10n.LiveCall.answer)
                    .accessibilityIdentifier(AccessibilityIdentifier.liveCallAnswer.rawValue)
                } else {
                    Button {
                        manager.hangUp()
                    } label: {
                        Image(systemSymbol: .phoneDownFill)
                            .font(.title)
                            .foregroundStyle(.white)
                            .frame(width: 72, height: 72)
                            .background(Color.red)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel(L10n.LiveCall.hangUp)
                    .accessibilityIdentifier(AccessibilityIdentifier.liveCallHangUp.rawValue)
                    .disabled(!manager.state.isActive)
                    .opacity(manager.state.isActive ? 1 : 0.4)
                }
            }
            .padding(.bottom, DesignSystem.Spaces.four)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    private var stateText: String {
        switch manager.state {
        case .idle, .ringing:
            return L10n.LiveCall.State.incoming
        case .connecting:
            return L10n.LiveCall.State.connecting
        case .inCall:
            return L10n.LiveCall.State.inCall
        case let .ended(reason):
            switch reason {
            case .localHangUp, .remoteHangUp:
                return L10n.LiveCall.State.ended
            case .declined:
                return L10n.LiveCall.State.declined
            case .connectionLost:
                return L10n.LiveCall.State.connectionLost
            case let .failed(message):
                return message
            }
        }
    }
}

#Preview("Incoming") {
    LiveCallView(manager: LiveCallManager(state: .ringing))
}

#Preview("In call") {
    LiveCallView(manager: LiveCallManager(state: .inCall))
}
