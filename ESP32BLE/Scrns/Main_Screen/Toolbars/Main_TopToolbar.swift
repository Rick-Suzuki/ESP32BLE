//
//-----------------------------------------------------------------------------------------------
//
import SwiftUI
//
//-----------------------------------------------------------------------------------------------
// MARK: - BM:🟧 MAIN: TOP TOOLBAR
//
struct MainScreenToolbarContent: View {
    @State private var isPracticeMenuPresented = false
    @State private var didRecognizeKBLongPress = false
    private let inactiveToolbarBackgroundColor = Color(red: 0.22, green: 0.22, blue: 0.24)
	private let normalToolbarBackgroundColor = Color(red: 0.32, green: 0.32, blue: 0.34).opacity(0.4)
    private let inactiveToolbarBorderColor = Color(red: 0.30, green: 0.30, blue: 0.32)
    private let normalToolbarBorderColor = Color(red: 0.46, green: 0.46, blue: 0.48)
    private let inactiveToolbarForegroundColor = Color(red: 0.55, green: 0.55, blue: 0.57)
   
	// Larger touch target for the opacity slider so drags reliably hit the control.
    private let opacitySliderHitHeight: CGFloat = 44
    // Extra horizontal touch area on each side of the opacity slider.
    private let opacitySliderHitHorizontalPadding: CGFloat = 60
    private var topToolbarGroupGap: CGFloat {
        isPad ? 0 : 4
    }

    private var topToolbarOpacityGroupGap: CGFloat {
        isPad ? 0 : 0
    }

    private var topToolbarOpacityHitHorizontalPadding: CGFloat {
        isPad ? opacitySliderHitHorizontalPadding : 0
    }

    private var topToolbarOpacityVisualWidth: CGFloat {
        isPad ? 30 : 84
    }

    private var topToolbarStatusMinimumGap: CGFloat {
        isPad ? 12 : 8
    }

    private var topToolbarEditMinWidth: CGFloat {
        isPad ? 84 : 56
    }

    private var practicePopoverMaximumHeight: CGFloat {
        min(UIScreen.main.bounds.height * 0.68, 560)
    }
    
	let isGridEditModeEnabled: Bool
    let editingSlotIndex: Int?
    let canPracticeShuffle: Bool
    let canPracticeLanguageScreen: Bool
    let canPracticeCardColour: Bool
    let canClearAllPracticeCardColours: Bool
    let canPracticeSpeechForm: Bool
    let canPracticeSpeakAll: Bool
    let practiceSpeechForm: PracticeSpeechForm?
    let isPracticeTapEnabled: Bool
    let currentFileNumber: Int
    let totalFileCount: Int
    let currentBackgroundImageNumber: Int
    let totalBackgroundImageCount: Int
    let outputMode: OutputMode
    let isBluetoothConnected: Bool
    let isMacConnected: Bool
    @Binding var backgroundImageOpacity: Double
    @Binding var gridBackgroundOpacity: Double
    @Binding var isEditingDocumentName: Bool
    @Binding var documentNameDraft: String
    let selectedDocumentName: String
    let selectedDocumentDisplayName: String
    let isHomeDocumentSelected: Bool
    let isDocumentNameFieldFocused: FocusState<Bool>.Binding
    let openKeyboardScreen: () -> Void
    let togglePracticeShuffle: () -> Void
    let togglePracticeTap: () -> Void
    let setPracticeSpeechForm: (PracticeSpeechForm) -> Void
    let setPracticeCardGreen: () -> Void
    let setPracticeCardYellow: () -> Void
    let setPracticeCardRed: () -> Void
    let clearPracticeCardColour: () -> Void
    let requestClearAllPracticeCardColours: () -> Void
    let openHomeDocument: () -> Void
    let canGoBackToPreviousDocument: Bool
    let goBackToPreviousDocument: () -> Void
    let selectPreviousDocument: () -> Void
    let selectNextDocument: () -> Void
    let selectPreviousBackgroundImage: () -> Void
    let selectRandomBackgroundImage: () -> Void
    let selectNextBackgroundImage: () -> Void
    let showCurrentFilename: () -> Void
    let toggleGridEditMode: () -> Void
    let commitDocumentRename: () -> Void
    let openSettings: AnyView
	//
	//-----------------------------------------------------------------------------------------------
	//
    var body: some View {
			//
			//----------------------------------------
			//
			HStack(spacing: isPad ? nil : 2) {
                HStack(spacing: isPad ? nil : 0) {
			//
			//----------------------------------------
			// home btn
			//
				Button {
					
					openHomeDocument()
				} label: {
					Image(systemName: "house")
						.font(.system(size: 22))
					.frame(width: 44, height: 44)
					.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.foregroundStyle(toolbarPrincipalForegroundColor)
			.disabled(isHomeDocumentSelected)
			//
			//----------------------------------------
			// go back btn
			//
				Button {
					
					goBackToPreviousDocument()
				} label: {
					Image(systemName: "arrow.uturn.backward.circle")
						.font(.system(size: 22))
					.frame(width: 44, height: 44)
					.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.foregroundStyle(toolbarPrincipalForegroundColor)
			.disabled(!canGoBackToPreviousDocument)
			//
			//----------------------------------------
			// previous btn
			//
				Button {
					
					selectPreviousDocument()
				} label: {
					Image(systemName: "triangle.fill")
						.font(.system(size: 20))
					.rotationEffect(.degrees(-90))
					.frame(width: 44, height: 44)
					.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.foregroundStyle(toolbarPrincipalForegroundColor)
			.disabled(currentFileNumber <= 1)
			//
			//----------------------------------------
			// document name
			//
            if isPad {
                Button {
                    
                    showCurrentFilename()
                } label: {
                    Text(selectedDocumentDisplayName)
                        .font(.headline)
                        .foregroundStyle(toolbarPrincipalForegroundColor)
                        .frame(maxWidth: 150)
                        .lineLimit(1) // <--- Restricts text to 1 line
                        .truncationMode(.tail) // Truncates with "..." if text exceeds width
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Current screen, \(selectedDocumentName)")
                .accessibilityHint("Shows the full filename.")
            } else {
                Button("file") {
                    
                    showCurrentFilename()
                }
                .buttonStyle(.plain)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(toolbarPrincipalForegroundColor)
                .frame(minWidth: 52, minHeight: 36)
                .background(toolbarButtonBackgroundColor(normalBackground: normalToolbarBackgroundColor))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(toolbarButtonBorderColor, lineWidth: 1.5)
                }
                .clipShape(.rect(cornerRadius: 10))
                .contentShape(.rect)
            }
			//
			//----------------------------------------
			// next doc btn
				Button {
					
					selectNextDocument()
				} label: {
					Image(systemName: "triangle.fill")
						.font(.system(size: 20))
					.rotationEffect(.degrees(90))
					.frame(width: 44, height: 44)
					.contentShape(.rect)
				}
				.buttonStyle(.plain)
				.foregroundStyle(toolbarPrincipalForegroundColor)
				.disabled(currentFileNumber >= totalFileCount)
                }
				//
				//----------------------------------------
				// prev image
			//
            if isPad {
                Spacer()
            } else {
                Spacer()
                    .frame(width: topToolbarOpacityGroupGap)
            }
			Button {
				
				selectPreviousBackgroundImage()
			} label: {
				Image(systemName: "triangle.fill")
					.font(.system(size: 20))
					.rotationEffect(.degrees(-90))
					.frame(width: 44, height: 44)
					.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.foregroundStyle(.cyan)
			.disabled(currentBackgroundImageNumber <= 0)
			//
			//----------------------------------------
			// rnd image
			//
			Button {
				
				selectRandomBackgroundImage()
			} label: {
				Image(systemName: "photo.fill")
					.font(.system(size: 18, weight: .semibold))
					.frame(width: 33, height: 44)
					.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.foregroundStyle(.cyan)
			.disabled(totalBackgroundImageCount == 0)
			//
			//----------------------------------------
			// next img
			//
			Button {
				
				selectNextBackgroundImage()
			} label: {
				Image(systemName: "triangle.fill")
					.font(.system(size: 20))
					.rotationEffect(.degrees(90))
					.frame(width: 44, height: 44)
					.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.foregroundStyle(.cyan)
			.disabled(currentBackgroundImageNumber >= totalBackgroundImageCount)
			//
			//----------------------------------------
			// background opacity +/- btns
			//
			minusPlusBtns(
				value: $backgroundImageOpacity,
				range: 0...1,
				visualWidth: topToolbarOpacityVisualWidth,
				hitHorizontalPadding: topToolbarOpacityHitHorizontalPadding,
				hitHeight: opacitySliderHitHeight,
				isDisabled: editingSlotIndex != nil,
				bc:.cyan
			)
			//
			//----------------------------------------
			//
            if isPad {
                Spacer()
            } else {
                Spacer()
                    .frame(width: topToolbarGroupGap)
            }
			//
			//----------------------------------------
			// grid opacity +/- btns
			//
			minusPlusBtns(
				value: $gridBackgroundOpacity,
				range: 0...1,
				visualWidth: topToolbarOpacityVisualWidth,
				hitHorizontalPadding: topToolbarOpacityHitHorizontalPadding,
				hitHeight: opacitySliderHitHeight,
				isDisabled: editingSlotIndex != nil,
				bc:.yellow
			)
			//
			//----------------------------------------
			//
            Spacer(minLength: topToolbarStatusMinimumGap)

            MainTransportStatusIndicator(
                outputMode: outputMode,
                isBluetoothConnected: isBluetoothConnected,
                isMacConnected: isMacConnected,
                isGridEditModeEnabled: isGridEditModeEnabled,
                size: isPad ? 24 : 18
            )

            Spacer(minLength: topToolbarStatusMinimumGap)
			//
			//----------------------------------------
			// to keyboard btn
			//
			Button {
						if didRecognizeKBLongPress {
							didRecognizeKBLongPress = false
							return
						}
									print("🐞 KB short tap action: requesting Practice menu")
										isPracticeMenuPresented = true
			} label: {
				Text("KB")
					//.font(.headline)
					.modifier(IPhoneTopToolbarTextFontModifier())
					.foregroundStyle(keyboardButtonForegroundColor)
					.padding(.horizontal, 5)
					.frame(minHeight: 36)
					.frame(width: 60)
					.background(toolbarButtonBackgroundColor(normalBackground: normalToolbarBackgroundColor))
					.overlay {
						RoundedRectangle(cornerRadius: 10)
							.stroke(toolbarButtonBorderColor, lineWidth: 1.5)
					}
					.clipShape(.rect(cornerRadius: 10))
					.contentShape(.rect)
				.onAppear {
					print("🐞 KB button appeared; isPad=\(isPad); disabled=\(isGridEditModeEnabled || editingSlotIndex != nil)")
				}
			}
			.accessibilityAction(named: "Open Keyboard") {
				isPracticeMenuPresented = false
				openKeyboardScreen()
			}
				.simultaneousGesture(
				LongPressGesture(minimumDuration: 0.5)
					.onEnded { _ in
							didRecognizeKBLongPress = true
							print("🐞 KB long press recognized")
						isPracticeMenuPresented = false
						openKeyboardScreen()
					}
			)
				.simultaneousGesture(
					TapGesture().onEnded {
						print("🐞 KB tap gesture observed")
					}
				)
			.popover(
				isPresented: $isPracticeMenuPresented,
				attachmentAnchor: .rect(.bounds),
				arrowEdge: .top
			) {
									ScrollView(.vertical) {
						VStack(alignment: .leading, spacing: 6) {
					Text("Practice")
						.font(.headline)
						.padding(.horizontal, 12)
						.padding(.top, 10)

					Divider()

					Button {
						isPracticeMenuPresented = false
						togglePracticeShuffle()
					} label: {
						practicePopoverRow(title: "Shuffle", showsCheckmark: false)
					}
					.disabled(!canPracticeShuffle)

					Button {
						isPracticeMenuPresented = false
						togglePracticeTap()
					} label: {
						practicePopoverRow(title: "Tap toggle", showsCheckmark: isPracticeTapEnabled)
					}
					.accessibilityLabel(isPracticeTapEnabled ? "Tap toggle, on" : "Tap toggle, off")
					.disabled(!canPracticeLanguageScreen)

					Divider()

					Text("Speak")
						.font(.subheadline.weight(.semibold))
						.foregroundStyle(.secondary)
						.padding(.horizontal, 12)

					ForEach(PracticeSpeechForm.allCases) { form in
						Button {
							isPracticeMenuPresented = false
							setPracticeSpeechForm(form)
						} label: {
							practicePopoverRow(
								title: form.title,
								showsCheckmark: practiceSpeechForm == form
							)
						}
                        .disabled(form == .speakAll ? !canPracticeSpeakAll : !canPracticeSpeechForm)
						.accessibilityLabel(form.title)
					}

					Divider()

					Button {
						isPracticeMenuPresented = false
						setPracticeCardGreen()
					} label: {
						practicePopoverRow(title: "Green", showsCheckmark: false)
					}
					.disabled(!canPracticeCardColour)

					Button {
						isPracticeMenuPresented = false
						setPracticeCardYellow()
					} label: {
						practicePopoverRow(title: "Yellow", showsCheckmark: false)
					}
					.disabled(!canPracticeCardColour)

					Button {
						isPracticeMenuPresented = false
						setPracticeCardRed()
					} label: {
						practicePopoverRow(title: "Red", showsCheckmark: false)
					}
					.disabled(!canPracticeCardColour)

					Button {
						isPracticeMenuPresented = false
						clearPracticeCardColour()
					} label: {
						practicePopoverRow(title: "Clear", showsCheckmark: false)
					}
					.disabled(!canPracticeCardColour)

					Button {
						isPracticeMenuPresented = false
						requestClearAllPracticeCardColours()
					} label: {
						practicePopoverRow(title: "Clear All", showsCheckmark: false)
					}
					.disabled(!canClearAllPracticeCardColours)

					Spacer(minLength: 4)
						}
						.frame(maxWidth: .infinity)
						.padding(.bottom, 6)
					}
						.frame(width: 220)
					.frame(maxHeight: practicePopoverMaximumHeight)
					.safeAreaPadding(.vertical, 8)
					.background(Color(.systemBackground))
					.presentationCompactAdaptation(.popover)
				.onAppear {
					print("🐞 KB Practice popover content appeared")
				}
				.onDisappear {
					print("🐞 KB Practice popover content disappeared")
				}
			}
			.onChange(of: isPracticeMenuPresented) { _, isPresented in
				print("🐞 KB Practice menu state: \(isPresented)")
			}
			.disabled(isGridEditModeEnabled || editingSlotIndex != nil)
			//
			//----------------------------------------
			// edit btn
			//
			Button {
				
				toggleGridEditMode()
			} label: {
					Text(isGridEditModeEnabled ? "done" : "edit")
						//.font(.headline)
						.modifier(IPhoneTopToolbarTextFontModifier())
						.foregroundStyle(toolbarActionForegroundColor)
					.frame(minWidth: topToolbarEditMinWidth, minHeight: 36)
					.background(toolbarButtonBackgroundColor(normalBackground: editModeButtonBackgroundColor))
					.overlay {
						RoundedRectangle(cornerRadius: 10)
							.stroke(toolbarButtonBorderColor, lineWidth: 1.5)
					}
					.clipShape(.rect(cornerRadius: 10))
					.contentShape(.rect)
			}
			.buttonStyle(.plain)
			.disabled(editingSlotIndex != nil)
			//
			//----------------------------------------
			// goto settings btn
			//
			openSettings
				.disabled(isGridEditModeEnabled)
			//
			//----------------------------------------
			//
		}   // END HS
		.frame(maxWidth: .infinity)

	}//
	//-----------------------------------------------------------------------------------------------
	//
    @ViewBuilder
    private func practicePopoverRow(title: String, showsCheckmark: Bool) -> some View {
        HStack(spacing: 10) {
            Text(title)
            Spacer(minLength: 16)
            if showsCheckmark {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.horizontal, 12)
    }

    private var editModeButtonBackgroundColor: Color {
        return isGridEditModeEnabled ? Color.blue : normalToolbarBackgroundColor
    }
	//
	//----------------------------------------
	//
    private var toolbarButtonBorderColor: Color {
        normalToolbarBorderColor
    }
	//
	//----------------------------------------
	//
    private func toolbarButtonBackgroundColor(normalBackground: Color) -> Color {
        normalBackground
    }
	//
	//----------------------------------------
	//
    private var toolbarActionForegroundColor: Color {
        editingSlotIndex != nil ? Color(white: 0.75) : .white
    }
	//
	//----------------------------------------
	//
    private var keyboardButtonForegroundColor: Color {
        (isGridEditModeEnabled || editingSlotIndex != nil) ? inactiveToolbarForegroundColor : .white
    }
	//
	//----------------------------------------
	//
    private var toolbarPrincipalForegroundColor: Color {
        isGridEditModeEnabled ? inactiveToolbarForegroundColor : .white
    }
}

private struct IPhoneTopToolbarTextFontModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if isPad {
            content
        } else {
            content.font(.system(size: 14, weight: .regular))
        }
    }
}
//
//----------------------------------------
//
private struct minusPlusBtns: View {
	@Binding var value: Double
	
	let range: ClosedRange<Double>
	let step: Double = 0.05 // Adjust step increment as needed
	let visualWidth: CGFloat
	let hitHorizontalPadding: CGFloat
	let hitHeight: CGFloat
	let isDisabled: Bool
	let bc:Color
	
	var body: some View {
		HStack(spacing: 16) {
			// Decrement Button
			Button(action: decrementValue) {
				Image(systemName: "minus.circle.fill")
					.resizable()
					.scaledToFit()
					.frame(width: 30, height: 30)
					.foregroundStyle(value > 0.1 ? bc : bc.opacity(0.5))
				}
			.disabled(isDisabled || value < 0.1 /*range.lowerBound*/)
			
			// Increment Button
			Button(action: incrementValue) {
				Image(systemName: "plus.circle.fill")
					.resizable()
					.scaledToFit()
					.frame(width: 30, height: 30)
					.foregroundStyle(value < 1 ? bc : bc.opacity(0.5))
			}
			.disabled(isDisabled || value >= range.upperBound)
		}
		.tint(.white)
		.frame(width: visualWidth)
		.frame(width: visualWidth + hitHorizontalPadding , height: hitHeight)
		.contentShape(.rect)
		.disabled(isDisabled)
	}
	
	private func decrementValue() {
		let newValue = value - step
		value = max(newValue, range.lowerBound)
	}
	
	private func incrementValue() {
		let newValue = value + step
		value = min(newValue, range.upperBound)
	}
}
//
//-----------------------------------------------------------------------------------------------
//
