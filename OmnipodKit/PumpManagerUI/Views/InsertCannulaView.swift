//
//  InsertCannulaView.swift
//  OmnipodKit
//
//  From OmniBLE/PumpManageUI/Views/InsertCannulaView.swift
//  Created by Pete Schwamb on 2/5/20.
//  Copyright © 2021 LoopKit Authors. All rights reserved.
//

import SwiftUI
import LoopKitUI
import SlideButton
import QuartzCore


struct InsertCannulaView: View {
    
    @ObservedObject var viewModel: InsertCannulaViewModel
    
    @Environment(\.verticalSizeClass) var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    @State private var cancelModalIsPresented: Bool = false
    @State private var phaseClock: PodInsertCannulaAnimationClock

    init(viewModel: InsertCannulaViewModel) {
        self.viewModel = viewModel
        _phaseClock = State(initialValue: PodInsertCannulaAnimationClock(phase: .init(viewModel.state), start: CACurrentMediaTime()))
    }
    
    var body: some View {
        GuidePage(content: {
            VStack {
                if verticalSizeClass == .compact {
                    LeadingImage("Pod")
                } else {
                    PodInsertCannulaAnimationView(clock: animationClock)
                }

                HStack {
                    if animationClock.synchronizesInstructions {
                        PodInsertCannulaInstructionList(instructions: instructions, clock: animationClock)
                    } else {
                        InstructionList(instructions: instructions)
                            .disabled(viewModel.state.instructionsDisabled)
                    }
                }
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
                                FrameworkLocalText("Inserted", comment: "Label text indicating insertion finished.")
                                    .bold()
                                    .padding(.top)
                            }
                        }
                        .padding(.bottom, 8)
                    }
                }
                if self.viewModel.error != nil {
                    Button(action: {
                        self.viewModel.didRequestDeactivation?()
                    }) {
                        Text(LocalizedString("Deactivate Pod", comment: "Button text for deactivate pod button"))
                            .accessibility(identifier: "button_deactivate_pod")
                            .actionButtonStyle(.secondary)
                    }
                    .disabled(self.viewModel.state.isProcessing)
                }
                
                if (self.viewModel.error == nil || self.viewModel.error?.recoverable == true) {
                    actionButton
                    .disabled(self.viewModel.state.isProcessing)
                    .zIndex(1)
                        
                }
            }
            .transition(AnyTransition.opacity.combined(with: .move(edge: .bottom)))
            .padding()
        }
        .alert(isPresented: $cancelModalIsPresented) { cancelPairingModal }
        .onChange(of: PodInsertCannulaAnimationFrame.Phase(viewModel.state)) { _, phase in
            phaseClock = PodInsertCannulaAnimationClock(phase: phase, start: CACurrentMediaTime())
        }
        .navigationTitle(LocalizedString("Insert Cannula", comment: "navigation bar title for insert cannula"))
        .navigationBarTitleDisplayMode(.automatic)
        .navigationBarBackButtonHidden(true)
        .navigationBarItems(trailing: cancelButton)
    }

    private var instructions: [String] {
        [
            LocalizedString("Slide the switch below to start cannula insertion.", comment: "Label text for step one of insert cannula instructions"),
            LocalizedString("Wait until insertion is completed.", comment: "Label text for step two of insert cannula instructions"),
        ]
    }

    private var animationClock: PodInsertCannulaAnimationClock {
        var clock = phaseClock
        clock.isAnimated = !reduceMotion && verticalSizeClass != .compact
        return clock
    }
    
    
    var actionText : some View {
        Text(self.viewModel.state.nextActionButtonDescription)
            .accessibility(identifier: "button_next_action")
            .accessibility(label: Text(self.viewModel.state.actionButtonAccessibilityLabel))
            .font(.headline)
            
    }
    
    
    @ViewBuilder
    var actionButton: some View {
        if self.viewModel.stateNeedsDeliberateUserAcceptance {
            SlideButton(action: {
                self.viewModel.continueButtonTapped()
            }) {
                actionText
            }
            .background(PodInsertCannulaActionPulse(clock: animationClock, isCapsule: true))
        } else {
            Button(action: {
                self.viewModel.continueButtonTapped()
            }) {
                actionText
                    .actionButtonStyle(.primary)
            }
            .background(PodInsertCannulaActionPulse(clock: animationClock, isCapsule: false))
            
        }
    }
    
    var cancelButton: some View {
        Button(LocalizedString("Cancel", comment: "Cancel button text in navigation bar on insert cannula screen")) {
            cancelModalIsPresented = true
        }
        .accessibility(identifier: "button_cancel")
    }
    
    var cancelPairingModal: Alert {
        return Alert(
            title: FrameworkLocalText("Are you sure you want to cancel Pod setup?", comment: "Alert title for cancel pairing modal"),
            message: FrameworkLocalText("If you cancel Pod setup, the current Pod will be deactivated and will be unusable.", comment: "Alert message body for confirm pod attachment"),
            primaryButton: .destructive(FrameworkLocalText("Yes, Deactivate Pod", comment: "Button title for confirm deactivation option"), action: { viewModel.didRequestDeactivation?() } ),
            secondaryButton: .default(FrameworkLocalText("No, Continue With Pod", comment: "Continue pairing button title of in pairing cancel modal"))
        )
    }

}

class MockCannulaInserter: CannulaInserter {
    let mockError: Bool = false

    func insertCannula(completion: @escaping (Result<TimeInterval,OmniPumpManagerError>) -> Void) {
        let result :Result<TimeInterval, OmniPumpManagerError>
        if mockError {
            // Display the error text and show Deactivate Pod & Retry options
            result = .failure(OmniPumpManagerError.noPodPaired)
        } else {
            let mockDelay = TimeInterval(seconds: 3)
            result = .success(mockDelay)
        }
        completion(result)
    }

    func checkCannulaInsertionFinished(completion: @escaping (OmniPumpManagerError?) -> Void) {
        completion(nil)
    }

    var cannulaInsertionSuccessfullyStarted: Bool = false
}

struct InsertCannulaView_Previews: PreviewProvider {
    static var mockInserter = MockCannulaInserter()
    static var model = InsertCannulaViewModel(cannulaInserter: mockInserter)
    static var previews: some View {
        InsertCannulaView(viewModel: model)
    }
}
