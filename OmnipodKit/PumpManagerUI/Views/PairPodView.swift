//
//  PairPodView.swift
//  OmnipodKit
//
//  From OmniBLE/PumpManageUI/Views/PairPodView.swift
//  Created by Pete Schwamb on 2/5/20.
//  Copyright © 2021 LoopKit Authors. All rights reserved.
//

import SwiftUI
import LoopKitUI


struct PairPodView: View {

    @ObservedObject var viewModel: PairPodViewModel

    @State private var cancelModalIsPresented: Bool = false
    @State private var fillAnimationStart = Date()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        GuidePage(content: {
            VStack {
                if verticalSizeClass == .compact {
                    LeadingImage(self.viewModel.podType.podBottomTabImage)
                } else {
                    PodFillAnimationView(podImageName: self.viewModel.podType.podBottomTabImage, clock: fillAnimationClock)
                }

                let podTypeDescription = self.viewModel.podType.description
                Text(podTypeDescription)
                    .font(.title)
                Spacer()
                Spacer()
                HStack {
                    if instructionsFollowAnimation {
                        PodFillInstructionList(instructions: pairingInstructions, clock: fillAnimationClock)
                    } else {
                        InstructionList(instructions: pairingInstructions)
                    }
                }
                .disabled(viewModel.state.instructionsDisabled)
                .padding(.bottom, 8)
            }
            .accessibility(sortPriority: 1)
        }) {
            VStack {
                if self.viewModel.state.showProgressDetail {
                    self.viewModel.error.map {
                        ErrorView($0, errorClass: $0.recoverable ? .normal : .critical)
                            .accessibility(sortPriority: 0)
                    }

                    if self.viewModel.error == nil {
                        VStack {
                            ProgressIndicatorView(state: self.viewModel.state.progressState)
                            if self.viewModel.state.isFinished {
                                FrameworkLocalText("Paired", comment: "Label text indicating pairing finished.")
                                    .bold()
                                    .padding(.top)
                            }
                        }
                        .padding(.bottom, 8)
                    }
                }

                if self.viewModel.error?.recoverable == true && self.viewModel.podIsActivated {
                    // A recoverable error with an active pod state, offer deactivate option
                    Button(action: {
                        self.viewModel.didRequestDeactivation?()
                    }) {
                        Text(LocalizedString("Deactivate Pod", comment: "Button text for deactivate pod button"))
                            .accessibility(identifier: "button_deactivate_pod")
                            .actionButtonStyle(.destructive)
                    }
                    .disabled(self.viewModel.state.isProcessing)
                }

                if (self.viewModel.error?.recoverable != false) {
                    // No errors or a recoverable error
                    Button(action: {
                        self.viewModel.continueButtonTapped()
                    }) {
                        Text(self.viewModel.state.nextActionButtonDescription)
                            .accessibility(identifier: "button_next_action")
                            .accessibility(label: Text(self.viewModel.state.actionButtonAccessibilityLabel))
                            .actionButtonStyle(.primary)
                    }
                    .background(PodFillButtonPulse(clock: instructionsFollowAnimation ? fillAnimationClock : .paused(at: 0)))
                    .disabled(self.viewModel.state.isProcessing)
                    .zIndex(1)
                }

                if (self.viewModel.error?.recoverable == false) {
                    Button(action: {
                        self.viewModel.continueButtonTapped()
                    }) {
                        Text("Abort")
                            .actionButtonStyle(self.viewModel.podIsActivated ?
                                .destructive : .primary)
                    }
                    .disabled(false)
                    .zIndex(1)
                }
            }
            .transition(AnyTransition.opacity.combined(with: .move(edge: .bottom)))
            .padding()
        }
        .alert(isPresented: $cancelModalIsPresented) { cancelPairingModal }

        .navigationBarTitleDisplayMode(.automatic)
        .navigationBarBackButtonHidden(self.viewModel.backButtonHidden)
        .navigationBarItems(trailing: self.viewModel.state.navBarVisible ? cancelButton : nil)

    }

    private var pairingInstructions: [String] {
        let podTypeDescription = viewModel.podType.description
        if viewModel.podType.isEros {
            return [
                String(format: LocalizedString("Fill a new %1$@ pod with U-100 Insulin (leave %2$@ needle cap on). Listen for 2 beeps.",
                    comment: "Label text for step 1 of Eros pair pod instructions (1: pod type name) (2: pod tab color"),
                       podTypeDescription, viewModel.podType.tabColor),
                LocalizedString("Keep the RileyLink about 6 inches from the pod during pairing.",
                    comment: "Label text for step 2 of Eros pair pod instructions")
            ]
        }
        return [
            String(format: LocalizedString("Fill a new %1$@ pod with U-100 Insulin (leave %2$@ needle cap on).",
                comment: "Label text for step 1 of non-Eros pair pod instructions (1: pod type name) (2: pod tab color"),
                   podTypeDescription, viewModel.podType.tabColor),
            LocalizedString("Listen for 2 beeps.",
                comment: "Label text for step 2 of non-Eros pair pod instructions")
        ]
    }

    private var fillAnimationClock: PodFillAnimationClock {
        guard case .ready = viewModel.state, verticalSizeClass != .compact else {
            return .paused(at: 0)
        }
        return reduceMotion ? .paused(at: PodFillAnimationFrame.reducedMotionTime) : .running(since: fillAnimationStart)
    }

    // Eros instructions don't map onto the fill/beep steps of the animation.
    private var instructionsFollowAnimation: Bool {
        !viewModel.podType.isEros && fillAnimationClock.isRunning
    }
        
    var cancelButton: some View {
        Button(LocalizedString("Cancel", comment: "Cancel button text in navigation bar on pair pod UI")) {
            if viewModel.podIsActivated {
                cancelModalIsPresented = true
            } else {
                viewModel.didCancelSetup?()
            }
        }
        .accessibility(identifier: "button_cancel")
        .disabled(self.viewModel.state.isProcessing)
    }
    
    var cancelPairingModal: Alert {
        return Alert(
            title: FrameworkLocalText("Are you sure you want to cancel Pod setup?", comment: "Alert title for cancel pairing modal"),
            message: FrameworkLocalText("If you cancel Pod setup, the current Pod will be deactivated and will be unusable.", comment: "Alert message body for confirm pod attachment"),
            primaryButton: .destructive(FrameworkLocalText("Yes, Deactivate Pod", comment: "Button title for confirm deactivation option"), action: { viewModel.didRequestDeactivation?() }),
            secondaryButton: .default(FrameworkLocalText("No, Continue With Pod", comment: "Continue pairing button title of in pairing cancel modal"))
        )
    }

}
