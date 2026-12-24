import SwiftUI

enum MainGridButtonMode {
    case active
    case disabled
    case speech
    case speechActive

    init?(persistedValue: String) {
        switch persistedValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "active", "btn active":
            self = .active
        case "disabled":
            self = .disabled
        case "speech":
            self = .speech
        case "spk/active", "spk active", "speech active":
            self = .speechActive
        default:
            return nil
        }
    }

    var title: String {
        switch self {
        case .active:
            return "btn active"
        case .disabled:
            return "disabled"
        case .speech:
            return "speech"
        case .speechActive:
            return "spk/active"
        }
    }

    var persistedValue: String {
        title
    }

    func next() -> MainGridButtonMode {
        switch self {
        case .active:
            return .speechActive
        case .speechActive:
            return .speech
        case .speech:
            return .disabled
        case .disabled:
            return .active
        }
    }

    var sendsBluetooth: Bool {
        switch self {
        case .active, .speechActive:
            return true
        case .disabled, .speech:
            return false
        }
    }

    var speaksText: Bool {
        switch self {
        case .speech, .speechActive:
            return true
        case .active, .disabled:
            return false
        }
    }
}

struct MainTransportStatusIndicator: View {
    let outputMode: OutputMode
    let isBluetoothConnected: Bool
    let isMacConnected: Bool
    let isGridEditModeEnabled: Bool
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.05)) { context in
            Circle()
                .fill(bluetoothIndicatorColor(at: context.date))
                .frame(width: size, height: size)
                .overlay {
                    Circle()
                        .stroke(Color.white, lineWidth: 1.5)
                }
        }
        .frame(width: size, height: size)
    }

    private func bluetoothIndicatorColor(at date: Date) -> Color {
        guard selectedTransportIsConnected else {
            return isIndicatorPulseVisible(at: date, activeFraction: 0.1) ? .red : .black
        }

        let connectedColor = selectedTransportConnectedColor
        guard isGridEditModeEnabled else {
            return connectedColor
        }

        return isIndicatorPulseVisible(at: date, activeFraction: 0.5) ? connectedColor : .black
    }

    private var selectedTransportIsConnected: Bool {
        switch outputMode {
        case .none:
            return false
        case .esp32:
            return isBluetoothConnected
        case .mac:
            return isMacConnected
        }
    }

    private var selectedTransportConnectedColor: Color {
        switch outputMode {
        case .none:
            return .red
        case .esp32:
            return .blue
        case .mac:
            return .green
        }
    }

    private func isIndicatorPulseVisible(at date: Date, activeFraction: Double) -> Bool {
        let normalizedFraction = min(max(activeFraction, 0), 1)
        let seconds = date.timeIntervalSinceReferenceDate
        let fractionalSecond = seconds - floor(seconds)
        return fractionalSecond < normalizedFraction
    }
}

private struct RepeatingToolbarButton<Label: View>: View {
    let isEnabled: Bool
    let actionVersion: Int
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var repeatTask: Task<Void, Never>?
    @State private var latestAction: (() -> Void)?

    var body: some View {
        Group {
            if #available(iOS 18.0, *) {
                repeatEnabledButton
            } else {
                tapOnlyButton
            }
        }
        .opacity(isEnabled ? 1 : 0.35)
        .contentShape(.rect)
        .onAppear {
            latestAction = action
        }
        .onChange(of: actionVersion) {
            latestAction = action
        }
        .onDisappear {
            stopRepeating()
        }
    }

    private var repeatEnabledButton: some View {
        Button {
            triggerCurrentAction()
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onLongPressGesture(minimumDuration: 1, maximumDistance: .infinity, pressing: { isPressing in
            guard isEnabled else {
                stopRepeating()
                return
            }

            if isPressing {
                startRepeating()
            } else {
                stopRepeating()
            }
        }, perform: {})
    }

    private var tapOnlyButton: some View {
        Button {
            triggerCurrentAction()
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    private func triggerCurrentAction() {
        guard isEnabled else { return }
        
        action()
    }

    private func startRepeating() {
        repeatTask?.cancel()
        repeatTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)

            while !Task.isCancelled {
                await MainActor.run {
                    
                    latestAction?()
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
    }
}

struct MainScreenBottomBarVisibleContentFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect?

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        guard let nextValue = nextValue() else {
            return
        }

        value = value.map { $0.union(nextValue) } ?? nextValue
    }
}

private struct MainModeButtonGeometry: Equatable {
    let frame: CGRect
    let title: String
    let isEnabled: Bool
}

private struct MainModeButtonGeometryPreferenceKey: PreferenceKey {
    static var defaultValue: MainModeButtonGeometry?

    static func reduce(value: inout MainModeButtonGeometry?, nextValue: () -> MainModeButtonGeometry?) {
        value = nextValue() ?? value
    }
}

//
//----------------------------------------
// MARK: - BM:🟩 MAIN: BTM TOOLBAR
//
struct MainScreenBottomBar: View {
	private let normalToolbarBg = Color(red: 0.32, green: 0.32, blue: 0.34).opacity(0.4)
	private let normalToolbarBc = Color(red: 0.46, green: 0.46, blue: 0.48)
	@Environment(\.scenePhase) private var modeButtonScenePhase

	
    private let inactiveButtonBackgroundColor = Color(red: 0.22, green: 0.22, blue: 0.24)
    private let inactiveButtonBorderColor = Color(red: 0.30, green: 0.30, blue: 0.32)
    private let speechActiveModeColor = Color(red: 0.48, green: 0.24, blue: 0.02)
    private let rowControlColor = Color.red
    private let columnControlColor = Color.green
    let availableWidth: CGFloat
    let visibleGridDimensions: GridDimensions
    let isGridEditModeEnabled: Bool
    let boxFontSize: Double
    let minimumBoxFontSize: Double
    let maximumBoxFontSize: Double
    let speechRecognitionDisplayText: String
    let speechRecognitionDisplayColor: Color
    let isSpeechRecognitionEnabled: Bool
	    let outputMode: OutputMode
    let isBluetoothConnected: Bool
    let isMacConnected: Bool
    let isMediaOrWaitActive: Bool
    let mainGridButtonMode: MainGridButtonMode
    let displayMode: FunctionKeyDisplayMode
    let displayModeButtonColor: Color
    let fontControlColor: Color
    let speechRecognitionActiveColor: Color
    let bleSendActiveColor: Color
    let popupCoordinateSpaceName: String
    let onDecreaseRows: () -> Void
    let onIncreaseRows: () -> Void
    let onDecreaseColumns: () -> Void
    let onIncreaseColumns: () -> Void
    let onDecreaseBoxFontSize: () -> Void
    let onIncreaseBoxFontSize: () -> Void
    let onResetBoxFontSize: () -> Void
    let onToggleSpeechRecognition: () -> Void
    let onCycleMainGridButtonMode: () -> Void
    let onLongPressMainGridButtonMode: () -> Void
    let onStopMedia: () -> Void
    let onAdvanceDisplayMode: () -> Void
	@GestureState private var modeButtonIsPressing = false
	@State private var modeButtonPressStartedAt: ContinuousClock.Instant?
	@State private var modeButtonPressIsValid = false
	@State private var modeButtonThresholdTask: Task<Void, Never>?
	@State private var modeButtonPressID = UUID()
	@State private var modeButtonLongActivated = false

    var body: some View {
        GeometryReader { _ in
            ViewThatFits(in: .horizontal) {
                bottomBarLayout(
                    isCompact: false,
                    speechBoxWidth: 270,
                    toggleWidth: 110,
                    displayModeWidth: 120
                )

                bottomBarLayout(
                    isCompact: true,
                    speechBoxWidth: isPad ? 180 : 220,
                    toggleWidth: isPad ? 92 : 104,
                    displayModeWidth: isPad ? 88 : 108
                )

                bottomBarLayout(
                    isCompact: true,
                    speechBoxWidth: 120,
                    toggleWidth: 76,
                    displayModeWidth: 72
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isPad ? .trailing : .bottomTrailing)
        }
        .frame(height: isPad ? 62 : 36)
        .padding(.horizontal, isPad ? 4 : 0)
        .padding(.vertical, isPad ? 6 : 0)
        .onPreferenceChange(MainModeButtonGeometryPreferenceKey.self) { geometry in
            guard let geometry else { return }
            let frame = geometry.frame
            print("🐞 MODE frame title=\(geometry.title) x=\(frame.minX) y=\(frame.minY) width=\(frame.width) height=\(frame.height) enabled=\(geometry.isEnabled)")
        }
        .onChange(of: modeButtonIsPressing) { _, isPressing in
            print("🐞 MODE pressing=\(isPressing) title=\(mainGridButtonMode.title)")
        }
        .onChange(of: modeButtonScenePhase) { _, scenePhase in
            guard scenePhase == .active else {
                resetModeButtonPress()
                return
            }
        }
    }

    private func bottomBarLayout(
        isCompact: Bool,
        speechBoxWidth: CGFloat,
        toggleWidth: CGFloat,
        displayModeWidth: CGFloat
    ) -> some View {
        let toolbarButtonHeight: CGFloat = isPad ? 40 : 36
        let bottomToolbarButtonFont: Font = isPad ? .body : .system(size: 14, weight: .regular)
        let speechRecognitionDisplayFont: Font = isPad ? (isCompact ? .caption : .body) : .system(size: isCompact ? 9 : 12.75)
        let bottomToolbarMinimumScaleFactor: CGFloat = isPad ? 0.7 : 1
        let bottomToolbarCornerRadius: CGFloat = isPad ? 12 : 10

        return HStack(spacing: 0) {
            columnControls(isCompact: isCompact)

            Spacer()

            rowControls(isCompact: isCompact)

            Spacer()

            fontSizeControls(isCompact: isCompact)

            Spacer()

            bottomToolbarSpeechControls(
                isCompact: isCompact,
                speechBoxWidth: speechBoxWidth,
                toggleWidth: toggleWidth,
                displayModeWidth: displayModeWidth,
                toolbarButtonHeight: toolbarButtonHeight,
                bottomToolbarButtonFont: bottomToolbarButtonFont,
                speechRecognitionDisplayFont: speechRecognitionDisplayFont,
                bottomToolbarMinimumScaleFactor: bottomToolbarMinimumScaleFactor,
                bottomToolbarCornerRadius: bottomToolbarCornerRadius
            )
        }
        .background {
            if isPad {
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: MainScreenBottomBarVisibleContentFramePreferenceKey.self,
                        value: geometry.frame(in: .named(popupCoordinateSpaceName))
                    )
                }
            }
        }
	}

    private func columnControls(isCompact: Bool) -> some View {
        HStack(spacing: isCompact ? 8 : 12) {
            singleStepTriangle(
                rotationDegrees: -90,
                foreground: columnControlColor,
                isEnabled: visibleGridDimensions.columns > 1,
                action: onDecreaseColumns
            )

            Text("\(visibleGridDimensions.columns)")
                .font(isPad ? .headline : .system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(minWidth: isCompact ? 28 : 32)

            singleStepTriangle(
                rotationDegrees: 90,
                foreground: columnControlColor,
                isEnabled: visibleGridDimensions.columns < maxGridDimension,
                action: onIncreaseColumns
            )
        }
    }

    private func rowControls(isCompact: Bool) -> some View {
        HStack(spacing: isCompact ? 8 : 12) {
            singleStepTriangle(
                rotationDegrees: 0,
                foreground: rowControlColor,
                isEnabled: visibleGridDimensions.rows > 1,
                action: onDecreaseRows
            )

            Text("\(visibleGridDimensions.rows)")
                .font(isPad ? .headline : .system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(minWidth: isCompact ? 28 : 32)

            singleStepTriangle(
                rotationDegrees: 180,
                foreground: rowControlColor,
                isEnabled: visibleGridDimensions.rows < maxGridDimension,
                action: onIncreaseRows
            )
        }
    }

    private func fontSizeControls(isCompact: Bool) -> some View {
        HStack(spacing: isCompact ? 8 : 12) {
            fontSizeButton(
                systemName: "minus.circle.fill",
                isEnabled: boxFontSize > minimumBoxFontSize,
                actionVersion: Int(boxFontSize)
            ) {
                onDecreaseBoxFontSize()
            }

            fontSizeValueLabel(isCompact: isCompact)

            fontSizeButton(
                systemName: "plus.circle.fill",
                isEnabled: boxFontSize < maximumBoxFontSize,
                actionVersion: Int(boxFontSize)
            ) {
                onIncreaseBoxFontSize()
            }
        }
    }

    private func bottomToolbarSpeechControls(
        isCompact: Bool,
        speechBoxWidth: CGFloat,
        toggleWidth: CGFloat,
        displayModeWidth: CGFloat,
        toolbarButtonHeight: CGFloat,
        bottomToolbarButtonFont: Font,
        speechRecognitionDisplayFont: Font,
        bottomToolbarMinimumScaleFactor: CGFloat,
        bottomToolbarCornerRadius: CGFloat
    ) -> some View {
        let speechRecognitionButtonTitle = isPad ? (isSpeechRecognitionEnabled ? "spk rec on" : "spk rec off") : "rec"
        let speechRecognitionButtonWidth: CGFloat? = isPad ? toggleWidth : nil
        let usesCompactSpeechRecognitionButton = !isPad
        let effectiveSpeechBoxWidth = isPad ? speechBoxWidth : (speechBoxWidth * 0.5)

        return HStack(spacing: isCompact ? 8 : 12) {
            toggleButton(
                title: speechRecognitionButtonTitle,
                background: isSpeechRecognitionEnabled ? speechRecognitionActiveColor : normalToolbarBg,
                border: isSpeechRecognitionEnabled ? speechRecognitionActiveColor : normalToolbarBc,
                isEnabled: !isGridEditModeEnabled,
                usesCompactWidth: usesCompactSpeechRecognitionButton,
                buttonHeight: toolbarButtonHeight,
                cornerRadius: bottomToolbarCornerRadius,
                font: bottomToolbarButtonFont,
                minimumScaleFactor: bottomToolbarMinimumScaleFactor,
                action: onToggleSpeechRecognition
            )
            .frame(width: speechRecognitionButtonWidth)

            Text(speechRecognitionDisplayText)
                .font(speechRecognitionDisplayFont)
                .foregroundStyle(speechRecognitionDisplayColor)
                .opacity(0.9)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: effectiveSpeechBoxWidth, alignment: .leading)
                .padding(.horizontal, isCompact ? 8 : 12)
                .frame(minHeight: isPad ? 40 : toolbarButtonHeight)
                .background(Color.black.opacity(0.3))
                .overlay {
                    RoundedRectangle(cornerRadius: bottomToolbarCornerRadius)
                        .stroke(Color.white.opacity(0.4), lineWidth: 1)
                }
                .clipShape(.rect(cornerRadius: bottomToolbarCornerRadius))

            HStack(spacing: 8) {
                stopMediaButton(buttonHeight: toolbarButtonHeight, cornerRadius: bottomToolbarCornerRadius)

                modeToggleButton(
                    title: mainGridButtonMode.title,
                    background: normalToolbarBg,
                    border: normalToolbarBc,
                    isEnabled: !isGridEditModeEnabled,
                    buttonHeight: toolbarButtonHeight,
                    cornerRadius: bottomToolbarCornerRadius,
                    font: bottomToolbarButtonFont,
                    minimumScaleFactor: bottomToolbarMinimumScaleFactor,
                    shortPressAction: onCycleMainGridButtonMode,
                    longPressAction: onLongPressMainGridButtonMode
                )
                .frame(width: toggleWidth)
            }

            Button {
                onAdvanceDisplayMode()
            } label: {
                Text(displayMode.title)
                    .font(bottomToolbarButtonFont)
                    .lineLimit(1)
                    .minimumScaleFactor(bottomToolbarMinimumScaleFactor)
                    .frame(maxWidth: .infinity, minHeight: toolbarButtonHeight)
                    .foregroundStyle(.white)
                    .background(
                        RoundedRectangle(cornerRadius: bottomToolbarCornerRadius)
                            .fill(normalToolbarBg)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: bottomToolbarCornerRadius)
                            .stroke(normalToolbarBc, lineWidth: 2)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: bottomToolbarCornerRadius))
            }
            .opacity(0.8)
            .buttonStyle(.plain)
            .frame(width: displayModeWidth)
        }
    }

	private func fontSizeButton(
		systemName: String,
		isEnabled: Bool,
		actionVersion: Int,
		action: @escaping () -> Void
	) -> some View {
		Group {
			if #available(iOS 18.0, *) {
				RepeatingToolbarButton(
					isEnabled: isEnabled,
					actionVersion: actionVersion,
					action: action
				) {
					fontSizeButtonLabel(systemName: systemName)
				}
			} else {
				Button {
					guard isEnabled else { return }
					
					action()
				} label: {
					fontSizeButtonLabel(systemName: systemName)
				}
				.buttonStyle(.plain)
				.disabled(!isEnabled)
				.opacity(isEnabled ? 1 : 0.35)
				.contentShape(.rect)
			}
		}
		.foregroundStyle(fontControlColor)
	}
	
	private func fontSizeButtonLabel(systemName: String) -> some View {
		Image(systemName: systemName)
			.font(.system(size: 30))
			.frame(width: 30, height: 30)
	}

    private func singleStepTriangle(
        rotationDegrees: Double,
        foreground: Color,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            guard isEnabled else { return }
            
            action()
        } label: {
            Image(systemName: "triangle.fill")
                .font(.system(size: 24))
                .rotationEffect(.degrees(rotationDegrees))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .foregroundStyle(foreground)
        .opacity(isEnabled ? 1 : 0.35)
    }

    private func modeToggleButton(
        title: String,
        background: Color,
        border: Color,
        isEnabled: Bool = true,
        buttonHeight: CGFloat = 50,
        cornerRadius: CGFloat = 12,
        font: Font = .body,
        minimumScaleFactor: CGFloat = 0.7,
        shortPressAction: @escaping () -> Void,
        longPressAction: @escaping () -> Void
    ) -> some View {
        let pressGesture = DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($modeButtonIsPressing) { _, gestureState, _ in
                gestureState = true
            }
            .onChanged { value in
                guard isEnabled else { return }

                if modeButtonPressStartedAt == nil {
                    let clock = ContinuousClock()
                    let pressStart = clock.now
                    let pressID = UUID()

                    modeButtonPressStartedAt = pressStart
                    modeButtonPressIsValid = true
                    modeButtonPressID = pressID
                    modeButtonLongActivated = false
                    modeButtonThresholdTask?.cancel()

                    let deadline = pressStart.advanced(by: .milliseconds(500))
                    modeButtonThresholdTask = Task { @MainActor in
                        do {
                            try await Task.sleep(until: deadline, clock: clock)
                        } catch {
                            return
                        }

                        guard !Task.isCancelled,
                              modeButtonPressID == pressID,
                              modeButtonIsPressing,
                              modeButtonPressIsValid,
                              isEnabled,
                              !modeButtonLongActivated else {
                            return
                        }

                        modeButtonLongActivated = true
                        modeButtonThresholdTask = nil
                        print("🐞 MODE gesture=long title=\(title) enabled=\(isEnabled)")
                        longPressAction()
                    }
                }

                guard modeButtonPressIsValid else { return }

                let movement = hypot(value.translation.width, value.translation.height)
                if movement > 10 {
                    modeButtonPressIsValid = false
                    modeButtonThresholdTask?.cancel()
                    modeButtonThresholdTask = nil
                    modeButtonPressID = UUID()
                }
            }
            .onEnded { _ in
                guard isEnabled,
                      let startedAt = modeButtonPressStartedAt else {
                    print("🐞 MODE gesture=cancelled title=\(title)")
                    resetModeButtonPress()
                    return
                }

                modeButtonThresholdTask?.cancel()
                modeButtonThresholdTask = nil

                guard modeButtonPressIsValid else {
                    print("🐞 MODE gesture=cancelled title=\(title)")
                    resetModeButtonPress()
                    return
                }

                if modeButtonLongActivated {
                    resetModeButtonPress()
                    return
                }

                let elapsed = startedAt.duration(to: ContinuousClock().now)

                if elapsed >= .milliseconds(500) {
                    modeButtonLongActivated = true
                    print("🐞 MODE gesture=long title=\(title) enabled=\(isEnabled)")
                    longPressAction()
                    resetModeButtonPress()
                } else {
                    print("🐞 MODE gesture=short title=\(title) enabled=\(isEnabled)")
                    resetModeButtonPress()
                    shortPressAction()
                }
            }

        return Text(title)
        .font(font)
        .lineLimit(1)
        .minimumScaleFactor(minimumScaleFactor)
        .frame(maxWidth: .infinity, minHeight: buttonHeight)
        .contentShape(.rect)
        .gesture(pressGesture, including: .all)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard isEnabled else { return }
            shortPressAction()
        }
        .disabled(!isEnabled)
        .foregroundStyle(.white)
        .background(title == "disabled" ? .red : background)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(border, lineWidth: 2)
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .opacity(isEnabled ? 0.7 : 0.35)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: MainModeButtonGeometryPreferenceKey.self,
                    value: MainModeButtonGeometry(
                        frame: geometry.frame(in: .global),
                        title: title,
                        isEnabled: isEnabled
                    )
                )
            }
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled {
                resetModeButtonPress()
            }
        }
        .onDisappear {
            resetModeButtonPress()
        }
    }

    private func resetModeButtonPress() {
        modeButtonThresholdTask?.cancel()
        modeButtonThresholdTask = nil
        modeButtonPressID = UUID()
        modeButtonPressStartedAt = nil
        modeButtonPressIsValid = false
        modeButtonLongActivated = false
    }

    private func toggleButton(
        title: String,
        background: Color,
        border: Color,
        isEnabled: Bool = true,
        usesCompactWidth: Bool = false,
        buttonHeight: CGFloat = 50,
        cornerRadius: CGFloat = 12,
        font: Font = .body,
        minimumScaleFactor: CGFloat = 0.7,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            Text(title)
                .font(font)
                .lineLimit(1)
                .minimumScaleFactor(minimumScaleFactor)
                .padding(.horizontal, usesCompactWidth ? 16 : 0)
                .frame(minWidth: usesCompactWidth ? 64 : nil, maxWidth: usesCompactWidth ? nil : .infinity, minHeight: buttonHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .foregroundStyle(.white)
        .background(title=="disabled" ? .red : background)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(border, lineWidth: 2)
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
			.opacity(isEnabled ? 0.7 : 0.35)
    }

    private func stopMediaButton(buttonHeight: CGFloat, cornerRadius: CGFloat) -> some View {
        Button {
            onStopMedia()
        } label: {
            Image(systemName: "stop.fill")
                .font(.headline)
                .frame(width: isPad ? 40 : 52, height: buttonHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(isMediaOrWaitActive ? stopMediaActiveBackgroundColor : inactiveButtonBackgroundColor)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color.clear, lineWidth: 2)
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
    }

    private var stopMediaActiveBackgroundColor: Color {
        Color(red: 0.16, green: 0.42, blue: 0.22)
    }

    private var isFontResetButtonEnabled: Bool {
        if #available(iOS 18.0, *) {
            return true
        }

        return false
    }

    private func fontSizeValueLabel(isCompact: Bool) -> some View {
        Text("\(Int(boxFontSize))")
            .font(isPad ? .headline : .system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(isPad ? 0.85 : 1)
            .frame(width: isCompact ? 40 : 48, alignment: .center)
            .contentShape(.rect)
    }

	    private var mainGridButtonModeBackgroundColor: Color {
        switch mainGridButtonMode {
        case .active:
            return bleSendActiveColor
        case .disabled:
            return inactiveButtonBackgroundColor
        case .speech:
            return speechRecognitionActiveColor
        case .speechActive:
            return speechActiveModeColor
        }
    }

    private var mainGridButtonModeBorderColor: Color {
        switch mainGridButtonMode {
        case .active:
            return bleSendActiveColor
        case .disabled:
            return inactiveButtonBorderColor
        case .speech:
            return speechRecognitionActiveColor
        case .speechActive:
            return speechActiveModeColor
        }
    }
}
