@testable import HomeAssistant
@testable import Shared
import Testing

struct LiveCallStateMachineTests {
    private func makeMachine(after events: LiveCallEvent...) -> LiveCallStateMachine {
        var machine = LiveCallStateMachine()
        for event in events {
            machine.handle(event)
        }
        return machine
    }

    @Test func anAnsweredCallGoesFromRingingToInCall() {
        var machine = LiveCallStateMachine()
        #expect(machine.state == .idle)

        var states: [LiveCallState] = []
        for event in [LiveCallEvent.incoming, .answered, .runStarted] {
            let changed = machine.handle(event)
            #expect(changed)
            states.append(machine.state)
        }

        #expect(states == [.ringing, .connecting, .inCall])
    }

    @Test func aHangUpBeforeTheAnswerDeclinesTheCall() {
        #expect(makeMachine(after: .incoming, .localHangUp).state == .ended(.declined))
    }

    @Test func theUserCanHangUpWhileConnectingAndInCall() {
        #expect(makeMachine(after: .incoming, .answered, .localHangUp).state == .ended(.localHangUp))
        #expect(makeMachine(after: .incoming, .answered, .runStarted, .localHangUp).state == .ended(.localHangUp))
    }

    @Test func theReasonOfRunEndSaysWhoEndedTheCall() {
        let inCall: [LiveCallEvent] = [.incoming, .answered, .runStarted]
        func state(after reason: AssistRunEndReason?) -> LiveCallState {
            var machine = LiveCallStateMachine()
            (inCall + [.runEnded(reason)]).forEach { machine.handle($0) }
            return machine.state
        }

        #expect(state(after: .hangUp) == .ended(.remoteHangUp))
        #expect(state(after: .silence) == .ended(.remoteHangUp))
        #expect(state(after: .closed) == .ended(.localHangUp))
        for reason in [AssistRunEndReason.error, .unknown, nil] {
            guard case .ended(.failed) = state(after: reason) else {
                Issue.record("A run that ended with \(String(describing: reason)) must fail the call")
                continue
            }
        }
    }

    @Test func aRunThatEndsBeforeItStartedEndsTheCall() {
        #expect(makeMachine(after: .incoming, .answered, .runEnded(.hangUp)).state == .ended(.remoteHangUp))
    }

    @Test func anAudioStreamThatEndsWithoutRunEndMeansTheConnectionIsLost() {
        #expect(
            makeMachine(after: .incoming, .answered, .runStarted, .audioStreamEnded)
                .state == .ended(.connectionLost)
        )
    }

    @Test func aFailureEndsTheCallWithItsMessage() {
        let failure = LiveCallEvent.failed(message: "No microphone")

        #expect(makeMachine(after: .incoming, failure).state == .ended(.failed(message: "No microphone")))
        #expect(makeMachine(after: .incoming, .answered, failure).state == .ended(.failed(message: "No microphone")))
        #expect(
            makeMachine(after: .incoming, .answered, .runStarted, failure)
                .state == .ended(.failed(message: "No microphone"))
        )
    }

    @Test func eventsAfterTheEndDoNotChangeWhyTheCallEnded() {
        var machine = makeMachine(after: .incoming, .answered, .runStarted, .localHangUp)

        // The server confirms the hang-up, and its audio stream ends.
        for event in [LiveCallEvent.runEnded(.closed), .audioStreamEnded, .failed(message: "late"), .answered] {
            let changed = machine.handle(event)
            #expect(!changed)
        }

        #expect(machine.state == .ended(.localHangUp))
    }

    @Test func eventsThatDoNotFitTheStateAreIgnored() {
        var machine = LiveCallStateMachine()

        for event in [LiveCallEvent.answered, .runStarted, .localHangUp, .runEnded(.hangUp), .audioStreamEnded] {
            let changed = machine.handle(event)
            #expect(!changed)
        }
        #expect(machine.state == .idle)

        machine.handle(.incoming)
        for event in [LiveCallEvent.runStarted, .incoming] {
            let changed = machine.handle(event)
            #expect(!changed)
        }
        #expect(machine.state == .ringing)
    }

    @Test func aNewCallCanRingAfterACallEnded() {
        var machine = makeMachine(after: .incoming, .answered, .runStarted, .runEnded(.hangUp))

        machine.handle(.incoming)

        #expect(machine.state == .ringing)
    }

    @Test func aCallIsActiveFromTheRingUntilTheEnd() {
        #expect(!LiveCallState.idle.isActive)
        #expect(LiveCallState.ringing.isActive)
        #expect(LiveCallState.connecting.isActive)
        #expect(LiveCallState.inCall.isActive)
        #expect(!LiveCallState.ended(.remoteHangUp).isActive)
    }
}
