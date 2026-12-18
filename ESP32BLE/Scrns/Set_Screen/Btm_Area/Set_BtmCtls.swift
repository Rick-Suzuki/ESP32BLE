import SwiftUI

struct SettingsBottomControlsSection: View {
    @ObservedObject var ble: BLEKeyboardManager
    @ObservedObject var macConnection: MacConnectionManager
    @Binding var outputModeRawValue: String
    @Binding var keepScreenAwake: Bool
    @ObservedObject var keypressSounds: KeypressSoundManager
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

    var body: some View {
        SettingsAvailableDevicesPanel(
            ble: ble,
            macConnection: macConnection,
            outputModeRawValue: $outputModeRawValue,
            keepScreenAwake: $keepScreenAwake,
            keypressSounds: keypressSounds,
            isBluetoothMonitorMode: $isBluetoothMonitorMode,
            isStatusBarVisible: $isStatusBarVisible,
            opacitySliderValue: $opacitySliderValue,
            documentEditorFontSize: $documentEditorFontSize,
            templateViewerFontSize: $templateViewerFontSize,
            imageControlButtons: imageControlButtons,
            isImageControlsActive: isImageControlsActive,
            isDocumentEditorControlsActive: isDocumentEditorControlsActive,
            isTemplateViewerControlsActive: isTemplateViewerControlsActive,
            onImageOpacityEditingChanged: onImageOpacityEditingChanged,
            isIPhoneImageEditorPresented: isIPhoneImageEditorPresented,
            iPhoneEditorLeadingInset: iPhoneEditorLeadingInset,
            iPhoneImageEditor: iPhoneImageEditor,
            isIPhoneSoundPlayerPresented: isIPhoneSoundPlayerPresented,
            iPhoneSoundPlayer: iPhoneSoundPlayer,
            onHideIPhonePreview: onHideIPhonePreview,
            presentDeleteAllDataConfirmation: presentDeleteAllDataConfirmation,
            presentHelp: presentHelp
        )
    }
}
