import SwiftUI
import Foundation
import UIKit

@MainActor
final class MainModeButtonTimingContext {
    var pressStartedAt: ContinuousClock.Instant?
    var pressID: UUID?
    var longPressID: UUID?

    func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: ContinuousClock().now)
        return Double(duration.components.seconds) * 1_000
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000
    }

    func formattedMilliseconds(_ milliseconds: Double) -> String {
        String(format: "%.1f", milliseconds)
    }

    func durationMilliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000
    }
}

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
            return .active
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

// MARK: - BM:🅱️ Long-press threshold: adjust this value
// to change how quickly Disabled toggles.
private let mainModeButtonLongPressThreshold: Duration = .milliseconds(200)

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
    let modeButtonTimingContext: MainModeButtonTimingContext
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

@MainActor
private final class MainModeButtonUIKitControl: UIControl {
    private var pressStartedAt: ContinuousClock.Instant?
    private var pressIsActive = false
    private var pressIsValid = false
    private var initialTouchLocation = CGPoint.zero
    private var thresholdTask: Task<Void, Never>?
    private var pressID = UUID()
    private var longActivated = false
    private var currentTitle = ""
    private var shortPressAction: () -> Void = {}
    private var longPressAction: () -> Void = {}
    private let timingContext: MainModeButtonTimingContext

    init(timingContext: MainModeButtonTimingContext) {
        self.timingContext = timingContext
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func update(
        title: String,
        isEnabled: Bool,
        scenePhase: ScenePhase,
        shortPressAction: @escaping () -> Void,
        longPressAction: @escaping () -> Void
    ) {
        currentTitle = title
        self.shortPressAction = shortPressAction
        self.longPressAction = longPressAction
        accessibilityLabel = title
        accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]

        if !isEnabled {
            cancelPress(reason: "disabled")
        } else if scenePhase != .active {
            cancelPress(reason: "scene-inactive")
        }

        if self.isEnabled != isEnabled {
            self.isEnabled = isEnabled
        }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled else {
            return false
        }

        thresholdTask?.cancel()

        let clock = ContinuousClock()
        let pressStart = clock.now
        let newPressID = UUID()

        pressStartedAt = pressStart
        pressIsActive = true
        pressIsValid = true
        initialTouchLocation = touch.location(in: self)
        pressID = newPressID
        longActivated = false

        timingContext.pressStartedAt = pressStart
        timingContext.pressID = newPressID
        timingContext.longPressID = nil

        let thresholdMilliseconds = timingContext.durationMilliseconds(mainModeButtonLongPressThreshold)
        print("🐞 MODE UIKIT touch-down press=\(newPressID.uuidString.prefix(8)) threshold=\(timingContext.formattedMilliseconds(thresholdMilliseconds))ms")

        let deadline = pressStart.advanced(by: mainModeButtonLongPressThreshold)
        thresholdTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(until: deadline, clock: clock)
            } catch {
                return
            }

            guard let self else { return }
            guard !Task.isCancelled,
                  self.pressIsActive,
                  self.pressIsValid,
                  self.pressID == newPressID,
                  self.isEnabled,
                  !self.longActivated else {
                return
            }

            self.longActivated = true
            self.timingContext.longPressID = newPressID

            let elapsed = self.elapsedMilliseconds(from: pressStart, to: ContinuousClock().now)
            let threshold = self.timingContext.durationMilliseconds(mainModeButtonLongPressThreshold)
            print("🐞 MODE UIKIT long-trigger press=\(newPressID.uuidString.prefix(8)) elapsed=\(self.timingContext.formattedMilliseconds(elapsed))ms lateness=\(self.timingContext.formattedMilliseconds(elapsed - threshold))ms")
            print("🐞 MODE gesture=long title=\(self.currentTitle) enabled=\(self.isEnabled)")
            self.longPressAction()
        }

        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard pressIsActive, pressIsValid else {
            return true
        }

        let location = touch.location(in: self)
        let movement = hypot(
            location.x - initialTouchLocation.x,
            location.y - initialTouchLocation.y
        )

        if movement > 10 {
            cancelPress(reason: "movement")
        }

        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        defer {
            super.endTracking(touch, with: event)
        }

        guard let startedAt = pressStartedAt, pressIsActive else {
            return
        }

        let releaseTime = ContinuousClock().now
        let releaseID = pressID
        let elapsed = elapsedMilliseconds(from: startedAt, to: releaseTime)
        let threshold = timingContext.durationMilliseconds(mainModeButtonLongPressThreshold)
        let elapsedText = timingContext.formattedMilliseconds(elapsed)
        let thresholdText = timingContext.formattedMilliseconds(threshold)

        guard let touch else {
            cancelPress(reason: "missing-touch")
            return
        }

        guard bounds.contains(touch.location(in: self)) else {
            cancelPress(reason: "touch-up-outside")
            return
        }

        guard pressIsValid else {
            cancelPress(reason: "invalid")
            return
        }

        if longActivated {
            print("🐞 MODE UIKIT touch-up press=\(releaseID.uuidString.prefix(8)) elapsed=\(elapsedText)ms threshold=\(thresholdText)ms classification=long-already-activated")
            finishPress(keepTimingContext: true)
            return
        }

        if elapsed >= threshold {
            longActivated = true
            timingContext.longPressID = releaseID
            print("🐞 MODE UIKIT touch-up press=\(releaseID.uuidString.prefix(8)) elapsed=\(elapsedText)ms threshold=\(thresholdText)ms classification=long-release-fallback")
            print("🐞 MODE UIKIT long-trigger press=\(releaseID.uuidString.prefix(8)) elapsed=\(elapsedText)ms lateness=\(timingContext.formattedMilliseconds(elapsed - threshold))ms")
            print("🐞 MODE gesture=long title=\(currentTitle) enabled=\(isEnabled)")
            finishPress(keepTimingContext: true)
            longPressAction()
        } else {
            print("🐞 MODE UIKIT touch-up press=\(releaseID.uuidString.prefix(8)) elapsed=\(elapsedText)ms threshold=\(thresholdText)ms classification=short")
            print("🐞 MODE gesture=short title=\(currentTitle) enabled=\(isEnabled)")
            finishPress(keepTimingContext: false)
            shortPressAction()
        }
    }

    override func cancelTracking(with event: UIEvent?) {
        cancelPress(reason: "cancelTracking")
        super.cancelTracking(with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelPress(reason: "touchesCancelled")
        super.touchesCancelled(touches, with: event)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            cancelPress(reason: "view-dismantled")
        }
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else {
            return false
        }

        shortPressAction()
        return true
    }

    func cancelPressForDismantling() {
        cancelPress(reason: "view-dismantled")
    }

    private func cancelPress(reason: String) {
        guard pressIsActive || pressStartedAt != nil else {
            return
        }

        print("🐞 MODE UIKIT touch-cancel press=\(pressID.uuidString.prefix(8)) reason=\(reason)")
        print("🐞 MODE gesture=cancelled title=\(currentTitle)")
        thresholdTask?.cancel()
        thresholdTask = nil
        pressIsActive = false
        pressIsValid = false
        pressStartedAt = nil
        longActivated = false
        pressID = UUID()
        timingContext.pressStartedAt = nil
        timingContext.pressID = nil
        timingContext.longPressID = nil
    }

    private func finishPress(keepTimingContext: Bool) {
        thresholdTask?.cancel()
        thresholdTask = nil
        pressIsActive = false
        pressIsValid = false
        pressStartedAt = nil
        pressID = UUID()

        if !keepTimingContext {
            timingContext.pressStartedAt = nil
            timingContext.pressID = nil
            timingContext.longPressID = nil
        }
    }

    private func elapsedMilliseconds(
        from start: ContinuousClock.Instant,
        to end: ContinuousClock.Instant
    ) -> Double {
        let duration = start.duration(to: end)
        return Double(duration.components.seconds) * 1_000
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000
    }
}

private struct MainModeButtonUIKitRepresentable: UIViewRepresentable {
    let title: String
    let isEnabled: Bool
    let scenePhase: ScenePhase
    let timingContext: MainModeButtonTimingContext
    let shortPressAction: () -> Void
    let longPressAction: () -> Void

    func makeUIView(context: Context) -> MainModeButtonUIKitControl {
        let control = MainModeButtonUIKitControl(timingContext: timingContext)
        control.update(
            title: title,
            isEnabled: isEnabled,
            scenePhase: scenePhase,
            shortPressAction: shortPressAction,
            longPressAction: longPressAction
        )
        return control
    }

    func updateUIView(_ uiView: MainModeButtonUIKitControl, context: Context) {
        uiView.update(
            title: title,
            isEnabled: isEnabled,
            scenePhase: scenePhase,
            shortPressAction: shortPressAction,
            longPressAction: longPressAction
        )
    }

    static func dismantleUIView(_ uiView: MainModeButtonUIKitControl, coordinator: ()) {
        uiView.cancelPressForDismantling()
    }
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
        ZStack {
            Text(title)
                .font(font)
                .lineLimit(1)
                .minimumScaleFactor(minimumScaleFactor)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            MainModeButtonUIKitRepresentable(
                title: title,
                isEnabled: isEnabled,
                scenePhase: modeButtonScenePhase,
                timingContext: modeButtonTimingContext,
                shortPressAction: shortPressAction,
                longPressAction: longPressAction
            )
            .frame(maxWidth: .infinity, minHeight: buttonHeight, maxHeight: buttonHeight)
        }
        .frame(maxWidth: .infinity, minHeight: buttonHeight, maxHeight: buttonHeight)
        .contentShape(.rect)
        .accessibilityElement(children: .contain)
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
    }

    // MARK: - BM:🅱️ Temporary legacy DragGesture implementation.
    // Retained for rollback during UIKit prototype testing.
    private func legacyModeToggleButton(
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
        // MARK: - BM:XXX Long-press threshold: adjust this value to change how quickly Disabled toggles.
        let modeButtonLongPressThreshold: Duration = .milliseconds(250)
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
                    modeButtonTimingContext.pressStartedAt = pressStart
                    modeButtonTimingContext.pressID = pressID
                    modeButtonTimingContext.longPressID = nil
                    print("🐞 MODE TIMING T0 press-start press=\(pressID.uuidString.prefix(8)) elapsed=0.0ms threshold=\(modeButtonTimingContext.formattedMilliseconds(modeButtonTimingContext.durationMilliseconds(modeButtonLongPressThreshold)))ms")
                    modeButtonThresholdTask?.cancel()

                    let deadline = pressStart.advanced(by: modeButtonLongPressThreshold)
                    modeButtonThresholdTask = Task { @MainActor in
                        print("🐞 MODE TIMING T2 task-sleep press=\(pressID.uuidString.prefix(8)) elapsed=\(modeButtonTimingContext.formattedMilliseconds(modeButtonTimingContext.elapsedMilliseconds(since: pressStart)))ms")
                        do {
                            try await Task.sleep(until: deadline, clock: clock)
                        } catch {
                            return
                        }

                        print("🐞 MODE TIMING T3 task-resumed press=\(pressID.uuidString.prefix(8)) elapsed=\(modeButtonTimingContext.formattedMilliseconds(modeButtonTimingContext.elapsedMilliseconds(since: pressStart)))ms")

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
                        modeButtonTimingContext.longPressID = pressID
                        let elapsedMilliseconds = modeButtonTimingContext.elapsedMilliseconds(since: pressStart)
                        let thresholdMilliseconds = modeButtonTimingContext.durationMilliseconds(modeButtonLongPressThreshold)
                        print("🐞 MODE TIMING T4 long-callback press=\(pressID.uuidString.prefix(8)) elapsed=\(modeButtonTimingContext.formattedMilliseconds(elapsedMilliseconds))ms lateness=\(modeButtonTimingContext.formattedMilliseconds(elapsedMilliseconds - thresholdMilliseconds))ms")
                        print("🐞 MODE gesture=long title=\(title) enabled=\(isEnabled)")
                        longPressAction()
                    }
                    print("🐞 MODE TIMING T1 task-created press=\(pressID.uuidString.prefix(8)) elapsed=\(modeButtonTimingContext.formattedMilliseconds(modeButtonTimingContext.elapsedMilliseconds(since: pressStart)))ms")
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
                let releaseTime = ContinuousClock().now
                let releasePressID = modeButtonPressID.uuidString.prefix(8)
                let releaseElapsedMilliseconds = modeButtonPressStartedAt.map {
                    let duration = $0.duration(to: releaseTime)
                    return Double(duration.components.seconds) * 1_000
                        + Double(duration.components.attoseconds) / 1_000_000_000_000_000
                }
                let releaseElapsedText = releaseElapsedMilliseconds.map {
                    modeButtonTimingContext.formattedMilliseconds($0)
                } ?? "unknown"
                let releaseThresholdText = modeButtonTimingContext.formattedMilliseconds(
                    modeButtonTimingContext.durationMilliseconds(modeButtonLongPressThreshold)
                )

                guard isEnabled,
                      let startedAt = modeButtonPressStartedAt else {
                    print("🐞 MODE TIMING T7 gesture-ended press=\(releasePressID) elapsed=\(releaseElapsedText)ms threshold=\(releaseThresholdText)ms classification=unknown")
                    print("🐞 MODE gesture=cancelled title=\(title)")
                    resetModeButtonPress()
                    return
                }

                modeButtonThresholdTask?.cancel()
                modeButtonThresholdTask = nil

                guard modeButtonPressIsValid else {
                    print("🐞 MODE TIMING T7 gesture-ended press=\(releasePressID) elapsed=\(releaseElapsedText)ms threshold=\(releaseThresholdText)ms classification=invalid")
                    print("🐞 MODE gesture=cancelled title=\(title)")
                    resetModeButtonPress()
                    return
                }

                if modeButtonLongActivated {
                    print("🐞 MODE TIMING T7 gesture-ended press=\(releasePressID) elapsed=\(releaseElapsedText)ms threshold=\(releaseThresholdText)ms classification=long-already-activated")
                    resetModeButtonPress()
                    return
                }

                let elapsed = startedAt.duration(to: ContinuousClock().now)

                if elapsed >= modeButtonLongPressThreshold {
                    print("🐞 MODE TIMING T7 gesture-ended press=\(releasePressID) elapsed=\(releaseElapsedText)ms threshold=\(releaseThresholdText)ms classification=long-release-fallback")
                    modeButtonLongActivated = true
                    modeButtonTimingContext.longPressID = modeButtonPressID
                    let elapsedMilliseconds = modeButtonTimingContext.elapsedMilliseconds(since: startedAt)
                    let thresholdMilliseconds = modeButtonTimingContext.durationMilliseconds(modeButtonLongPressThreshold)
                    print("🐞 MODE TIMING T4 long-callback press=\(modeButtonPressID.uuidString.prefix(8)) elapsed=\(modeButtonTimingContext.formattedMilliseconds(elapsedMilliseconds))ms lateness=\(modeButtonTimingContext.formattedMilliseconds(elapsedMilliseconds - thresholdMilliseconds))ms")
                    print("🐞 MODE gesture=long title=\(title) enabled=\(isEnabled)")
                    longPressAction()
                    resetModeButtonPress()
                } else {
                    print("🐞 MODE TIMING T7 gesture-ended press=\(releasePressID) elapsed=\(releaseElapsedText)ms threshold=\(releaseThresholdText)ms classification=short")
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
