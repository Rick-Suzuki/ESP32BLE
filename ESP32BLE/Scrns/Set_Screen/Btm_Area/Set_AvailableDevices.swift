import SwiftUI

// MARK: - BM:🅱️
private struct MacHelperSelectionControls: View {
    @ObservedObject var macConnection: MacConnectionManager
    @State private var isExpanded = false

    var body: some View {
        Group {
            if isCollapsed, let selectedHelper = macConnection.selectedHelper {
                MacHelperCollapsedSelectionRow(helper: selectedHelper) {
                    isExpanded = true
                }
            } else {
                MacHelperExpandedSelectionList(
                    helpers: macConnection.discoveredHelpers,
                    selectedHelperID: macConnection.selectedHelperID,
                    duplicateDisplayNames: duplicateDisplayNames,
                    select: select
                )

                if macConnection.selectedHelperID != nil, macConnection.selectedHelper == nil {
                    Text("Selected Mac unavailable. Select another available Mac.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: macConnection.isAuthenticated) {
            if macConnection.isAuthenticated {
                isExpanded = false
            }
        }
    }

    private var isCollapsed: Bool {
        macConnection.isAuthenticated &&
            !isExpanded &&
            macConnection.selectedHelper != nil
    }

    private var duplicateDisplayNames: Set<String> {
        Dictionary(grouping: macConnection.discoveredHelpers, by: \.displayName)
            .compactMap { $0.value.count > 1 ? $0.key : nil }
            .reduce(into: Set<String>()) { $0.insert($1) }
    }

    private func select(_ helper: DiscoveredMacHelper) {
        if macConnection.isAuthenticated, macConnection.selectedHelperID == helper.id {
            isExpanded = false
            return
        }

        
        macConnection.selectHelper(id: helper.id)
    }
}

private struct MacHelperCollapsedSelectionRow: View {
    let helper: DiscoveredMacHelper
    let expand: () -> Void

    var body: some View {
        Button(action: expand) {
            HStack(spacing: 8) {
                Text(helper.displayName)
                    .font(.caption.weight(.semibold))

                Spacer(minLength: 0)

                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(minHeight: 30, alignment: .leading)
            .background(Color.gray.opacity(0.45))
            .clipShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Connected Mac, \(helper.displayName)")
        .accessibilityValue("Collapsed")
        .accessibilityHint("Double tap to show available Macs")
    }
}

private struct MacHelperExpandedSelectionList: View {
    let helpers: [DiscoveredMacHelper]
    let selectedHelperID: String?
    let duplicateDisplayNames: Set<String>
    let select: (DiscoveredMacHelper) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: isPad ? 6 : 0) {
            if isPad {
                Text("Select a Mac")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
            }

            if helpers.isEmpty {
                Text("Searching for Mac helpers...")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(helpers) { helper in
                            MacHelperSelectionRow(
                                helper: helper,
                                isSelected: selectedHelperID == helper.id,
                                showsDetail: duplicateDisplayNames.contains(helper.displayName)
                            ) {
                                select(helper)
                            }
                        }
                    }
                }
                .frame(maxHeight: isPad ? 144 : 164)
                .accessibilityValue("Expanded")
            }
        }
    }
}

private struct MacHelperSelectionRow: View {
    let helper: DiscoveredMacHelper
    let isSelected: Bool
    let showsDetail: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(helper.displayName)
                        .font(.caption.weight(.semibold))

                    if showsDetail {
                        Text(helper.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(minHeight: 30, alignment: .leading)
            .background(Color.gray.opacity(0.45))
            .clipShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

private struct SettingsKeypressSoundToggleButton: View {
    @ObservedObject var keypressSounds: KeypressSoundManager
    let font: Font
    let horizontalPadding: CGFloat
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Button(keypressSounds.buttonLabel) {
            keypressSounds.cycleSelection()
        }
        .buttonStyle(.plain)
        .font(font)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, horizontalPadding)
        .frame(width: width, height: height)
        .background(keypressSounds.isSelectionOff ? Color.gray.opacity(0.5) : Color.blue.opacity(0.5))
        .clipShape(.rect(cornerRadius: cornerRadius))
        .disabled(!keypressSounds.hasAvailableFiles)
    }
}

struct SettingsAvailableDevicesPanel: View {
    @ObservedObject var ble: BLEKeyboardManager
    @ObservedObject var macConnection: MacConnectionManager
    @Binding var outputModeRawValue: String
    @Binding var keepScreenAwake: Bool
    let keypressSounds: KeypressSoundManager
    @Binding var isBluetoothMonitorMode: Bool
    @Binding var isStatusBarVisible: Bool
    @Binding var opacitySliderValue: Double
    @Binding var documentEditorFontSize: CGFloat
    @Binding var templateViewerFontSize: CGFloat
    let imageControlButtons: AnyView
    let isImageControlsActive: Bool
    let isDocumentEditorControlsActive: Bool
    let isTemplateViewerControlsActive: Bool
    let onImageOpacityEditingChanged: (Bool) -> Void
    let isIPhoneImageEditorPresented: Bool
    let iPhoneEditorLeadingInset: CGFloat
    let iPhoneImageEditor: AnyView
    let isIPhoneSoundPlayerPresented: Bool
    let iPhoneSoundPlayer: AnyView
    let onHideIPhonePreview: () -> Void
    let presentDeleteAllDataConfirmation: () -> Void
    let presentHelp: () -> Void
    @State private var macPairingButtonWidth: CGFloat = 132
    @State private var iPhoneBottomControlsContentWidth: CGFloat = 0
    @AppStorage(MIDIChannelSettings.storageKey) private var midiDefaultChannel = MIDIChannelSettings.defaultChannel

    private var bodyButtonCornerRadius: CGFloat {
        isPad ? 18 : 10
    }

    private var auxiliaryButtonCornerRadius: CGFloat {
        isPad ? 14 : 10
    }

    var body: some View {
        Group {
            if isPad {
                iPadBody
            } else {
                iPhoneBody
            }
        }
    }

    private var iPadBody: some View {
        HStack(alignment: .top, spacing: 32) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Connection")
                    .font(.headline)

                connectionContent
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 12) {
                imageControlButtons
                navigationSlider
				
					HStack(spacing: 18) {
							VStack(spacing:10) {
								sleepWakeButton
								editorOrDeleteButton
						}
						VStack(spacing:10) {
							buttonClickToggleButton
							spareButtonPlaceholder
						}
						.frame(maxWidth: .infinity, alignment: .leading)
					}
                .frame(maxWidth: .infinity, alignment: .leading)
				

            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var iPhoneBody: some View {
        Group {
            if isIPhoneImageEditorPresented {
                iPhoneImageEditorBody
            } else if isIPhoneSoundPlayerPresented {
                iPhoneSoundPlayerBody
            } else {
                iPhoneStandardBody
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private var iPhoneStandardBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            connectionContent
                .frame(maxWidth: .infinity, alignment: .topLeading)

            Spacer(minLength: 0)

            Text(verbatim: debugVersion.value)
                .foregroundStyle(.white)
                .lineLimit(1)
				.minimumScaleFactor(0.5)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            iPhoneBottomControls
        }
    }

    private var iPhoneImageEditorBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                HStack(spacing: 8) {
                    outputModeButton(.esp32)
                    outputModeButton(.mac)
                }

                Spacer(minLength: 0)
            }

            if iPhoneBottomControlsContentWidth > 0 {
                iPhoneImageEditor
                    .frame(width: iPhoneBottomControlsContentWidth, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .leading)
            } else {
                Color.clear
                    .frame(maxHeight: .infinity)
            }

            iPhoneBottomControls
        }
    }

    private var iPhoneSoundPlayerBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                outputModeButton(.esp32)
                outputModeButton(.mac)
            }

            if iPhoneBottomControlsContentWidth > 0 {
                iPhoneSoundPlayer
                    .frame(width: iPhoneBottomControlsContentWidth, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .leading)
            } else {
                Color.black
                    .frame(maxHeight: .infinity)
            }

            iPhoneBottomControls
        }
    }

    private var iPhoneBottomControls: some View {
        HStack(spacing: 8) {
            helpButton
            buttonClickToggleButton
            sleepWakeButton
            compactDeleteAllDataButton
        }
        .background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: IPhoneBottomControlsContentWidthPreferenceKey.self,
                    value: geometry.size.width
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onPreferenceChange(IPhoneBottomControlsContentWidthPreferenceKey.self) { width in
            guard width > 0,
                  abs(width - iPhoneBottomControlsContentWidth) > 0.5 else {
                return
            }
            iPhoneBottomControlsContentWidth = width
        }
    }

    private var connectionContent: some View {
        VStack(alignment: .leading, spacing: isPad ? 12 : 8) {
            outputModeControls

            if outputMode == .esp32 {
                if ble.discoveredDevices.isEmpty {
                    Text("No ESP32 devices found yet")
                        .foregroundStyle(.secondary)
                }

                ForEach(ble.discoveredDevices) { device in
                    Button {
                        
                        ble.selectedPeripheralID = device.id
                        if !ble.isConnected {
                            ble.connectToSelectedDevice()
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                VStack {
                                    Text(settingsDeviceName(for: device))
                                        .font(settingsDeviceFont)
                                        .foregroundStyle(settingsDeviceNameColor(for: device))
                                }
                            }
                            Spacer()

                            if showsDeviceCheckmark(for: device) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                        .padding(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(settingsDeviceBackgroundColor(for: device))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(ble.isConnected && ble.selectedPeripheralID != device.id)
                    .opacity(ble.isConnected && ble.selectedPeripheralID != device.id ? 0.45 : 1)
                }
            }
        }
    }

    private var outputModeControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                outputModeButton(.esp32)
                outputModeButton(.mac)
            }

            Text(connectionStatusText)
                .font(.caption)
                .foregroundStyle(outputMode == .none ? Color.secondary : Color.white)

            if outputMode == .mac {
                MacHelperSelectionControls(macConnection: macConnection)
                macPairingControls
                midiDefaultChannelControl
            }
        }
    }

    private var midiDefaultChannelControl: some View {
        Picker("MIDI Default Channel", selection: $midiDefaultChannel) {
            ForEach(MIDIChannelSettings.validRange, id: \.self) { channel in
                Text("midi ch \(channel)")
                    .tag(channel)
            }
        }
        .pickerStyle(.menu)
        .font(.caption.weight(.semibold))
        .tint(.white)
    }

    private var macPairingControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            if macConnection.selectedHelper != nil, macConnection.requiresPairingForSelectedHelper {
                Text("Pairing Required")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)

                if !macConnection.isPairingInProgress {
                    Button("Pair with Selected Mac") {
                        
                        macConnection.requestPairing()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 10)
                    .frame(height: settingsActionButtonHeight - 14)
                    .background(Color.cyan.opacity(0.55))
                    .clipShape(.rect(cornerRadius: auxiliaryButtonCornerRadius))
                }
            }

            if macConnection.isPairingInProgress {
                Text("Pairing...")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            if macConnection.pairingStatusText == "Pairing Rejected" {
                Text("Pairing rejected. Allow Pairing in the selected Mac's ESPMacHelper menu.")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }

            if macConnection.isPaired, macConnection.selectedHelperID != nil {
                Button("Forget Mac Helper") {
                    
                    macConnection.forgetPairedMacHelper()
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .frame(height: settingsActionButtonHeight - 14)
                .background(Color.red.opacity(0.55))
                .clipShape(.rect(cornerRadius: auxiliaryButtonCornerRadius))
            }
        }
    }

    private func outputModeButton(_ mode: OutputMode) -> some View {
        Button(mode.title) {
            
            if !isPad {
                onHideIPhonePreview()
            }
            selectOutputMode(mode)
        }
        .buttonStyle(.plain)
        .font(.headline)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 12)
        .frame(width: 78, height: settingsActionButtonHeight-10)
        .background(outputModeButtonBackground(for: mode))
        .clipShape(.rect(cornerRadius: bodyButtonCornerRadius))
    }

    private func selectOutputMode(_ mode: OutputMode) {
        if outputMode == mode {
            outputModeRawValue = OutputMode.none.rawValue
            return
        }

        outputModeRawValue = mode.rawValue
    }

    private func outputModeButtonBackground(for mode: OutputMode) -> Color {
        guard outputMode == mode else {
            return Color.gray.opacity(0.45)
        }

        if mode == .esp32 {
            return .blue
        }

        return Color.green.opacity(0.6)
    }

    private var outputMode: OutputMode {
        OutputMode(persistedValue: outputModeRawValue)
    }

    private var connectionStatusText: String {
        switch outputMode {
        case .none:
            return "Not connected"
        case .esp32:
            return ble.isConnected ? "ESP32: Connected" : "ESP32: Searching..."
        case .mac:
            return macConnection.connectionStatusText
        }
    }

    private var sleepWakeButton: some View {
        Button(canControlSleepWake && keepScreenAwake ? "wake" : "sleep") {
            guard canControlSleepWake else { return }
            
            keepScreenAwake.toggle()
        }
        .buttonStyle(.plain)
        .font(settingsBodyButtonFont)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, settingsBodyButtonHorizontalPadding)
        .frame(width: settingsActionButtonWidth, height: settingsBodyButtonHeight)
        .background(sleepWakeButtonBackgroundColor)
        .clipShape(.rect(cornerRadius: bodyButtonCornerRadius))
        .disabled(!canControlSleepWake)
    }
	//
	//----------------------------------------
	// monitor/editor btn
	//
    @ViewBuilder
    private var editorOrDeleteButton: some View {
        if isPad {
            bluetoothMonitorToggleButton
        } else {
            compactDeleteAllDataButton
        }
    }

    private var bluetoothMonitorToggleButton: some View {
		Button(isBluetoothMonitorMode ? "mon" : "edit") {
            
            isBluetoothMonitorMode.toggle()
        }
        .buttonStyle(.plain)
        .font(settingsBodyButtonFont)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, settingsBodyButtonHorizontalPadding)
        .frame(width: settingsActionButtonWidth, height: settingsBodyButtonHeight)
        .background(isBluetoothMonitorMode ? Color.green.opacity(0.5) : Color.blue.opacity(0.5))
        .clipShape(.rect(cornerRadius: bodyButtonCornerRadius))
        .accessibilityLabel(isBluetoothMonitorMode ? "Show settings editor" : "Show Bluetooth monitor")
    }

    private var compactDeleteAllDataButton: some View {
        Button("delete") {
            
            presentDeleteAllDataConfirmation()
        }
        .buttonStyle(.plain)
        .font(settingsBodyButtonFont)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, settingsBodyButtonHorizontalPadding)
        .frame(width: settingsActionButtonWidth, height: settingsBodyButtonHeight)
        .background(Color.red.opacity(0.5))
        .clipShape(.rect(cornerRadius: bodyButtonCornerRadius))
        .accessibilityLabel("Delete all data")
    }

    private var spareButtonPlaceholder: some View {
        Button("stat") {
            
            isStatusBarVisible.toggle()
        }
        .buttonStyle(.plain)
        .font(settingsBodyButtonFont)
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, settingsBodyButtonHorizontalPadding)
        .frame(width: settingsActionButtonWidth, height: settingsBodyButtonHeight)
        .background(isStatusBarVisible ? Color.green.opacity(0.5) : Color.gray.opacity(0.5))
        .clipShape(.rect(cornerRadius: bodyButtonCornerRadius))
        .accessibilityLabel(isStatusBarVisible ? "Hide status bar" : "Show status bar")
    }

// MARK: - BM:🅱️ ADD COMMENTS HERE
// The green checkmark indicates the selected device on iPad (selection state only). Diagnostic log when selection changes occurs elsewhere.
    private func showsDeviceCheckmark(for device: BLEDiscoveredDevice) -> Bool {
        isPad && ble.selectedPeripheralID == device.id
    }

    private func settingsDeviceName(for device: BLEDiscoveredDevice) -> String {
        if isPad {
            return device.displayName
        }

        return device.compactDisplayName
    }

    private func settingsDeviceNameColor(for device: BLEDiscoveredDevice) -> Color {
        if !isPad && ble.isConnected && ble.selectedPeripheralID == device.id {
            return .green
        }

        return .white
    }

    private var settingsDeviceFont: Font {
        isPad ? .body : .system(size: settingsDeviceFontSize)
    }

    private var settingsDeviceFontSize: CGFloat {
        13
    }

    private func settingsDeviceBackgroundColor(for device: BLEDiscoveredDevice) -> Color {
        if isPad && ble.selectedPeripheralID == device.id {
            return .blue.opacity(0.15)
        }

        return .clear
    }

    private var sleepWakeButtonBackgroundColor: Color {
        guard canControlSleepWake else {
            return Color.gray.opacity(0.5)
        }

        if keepScreenAwake {
            return Color(red: 0.45, green: 0.0, blue: 0.0)
        }

        return Color(red: 0.0, green: 0.25, blue: 0.55)
    }

    private var canControlSleepWake: Bool {
        switch outputMode {
        case .none:
            return false
        case .esp32:
            return ble.isConnected
        case .mac:
            return macConnection.canSend
        }
    }

    private var buttonClickToggleButton: some View {
        SettingsKeypressSoundToggleButton(
            keypressSounds: keypressSounds,
            font: settingsBodyButtonFont,
            horizontalPadding: settingsBodyButtonHorizontalPadding,
            width: settingsActionButtonWidth,
            height: settingsBodyButtonHeight,
            cornerRadius: bodyButtonCornerRadius
        )
    }

    private var helpButton: some View {
        SettingsHelpButton(action: presentHelp)
    }

    private var settingsBodyButtonFont: Font {
        isPad ? .headline : .system(size: 15, weight: .semibold)
    }

    private var settingsBodyButtonHorizontalPadding: CGFloat {
        isPad ? 16 : 10
    }

    private var settingsActionButtonWidth: CGFloat {
        isPad ? 92 : 72
    }

    private var settingsBodyButtonHeight: CGFloat {
        isPad ? settingsActionButtonHeight - 10 : (settingsActionButtonHeight - 10) * 1.5
    }

    private var settingsActionButtonHeight: CGFloat {
        isPad ? 48 : 36
    }

    @ViewBuilder
    private var navigationSlider: some View {
        VStack(spacing: 8) {
            if isDocumentEditorControlsActive {
                Slider(value: $documentEditorFontSize, in: 10...72, step: 1)
                    .tint(.cyan)
            } else if isTemplateViewerControlsActive {
                Slider(value: $templateViewerFontSize, in: 10...72, step: 1)
                    .tint(.cyan)
            } else {
                Slider(
                    value: $opacitySliderValue,
                    in: 0...1,
                    onEditingChanged: onImageOpacityEditingChanged
                )
                    .tint(
                        isImageControlsActive ? .cyan : SettingsImageControlAppearance.disabledColor
                    )
                    .disabled(!isImageControlsActive)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsHelpButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            
            action()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.title)
                .foregroundStyle(.green)
        }
        .buttonStyle(.plain)
        .contentShape(.rect)
        .accessibilityLabel("Help")
    }
}

private struct MacPairingButtonWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 132

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct IPhoneBottomControlsContentWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
