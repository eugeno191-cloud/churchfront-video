import SwiftUI
import CueATEM

/// The shot or preset whose tracking settings are open.
struct TrackingEdit: Identifiable {
    let id = UUID()
    let camera: PTZCamera
    let item: DeckItem
}

/// How the camera tracks from one shot or preset: whether it starts by itself on arrival, and
/// the framing, headroom and speed to use there. Settings left alone follow the shared ones.
struct ShotTrackingSheet: View {
    let edit: TrackingEdit
    @State private var t: ShotTracking
    @EnvironmentObject var store: ConfigStore
    @Environment(\.dismiss) private var dismiss

    init(edit: TrackingEdit) {
        self.edit = edit
        _t = State(initialValue: edit.item.tracking(edit.camera) ?? ShotTracking())
    }

    static let headroomSteps = -5...5

    var body: some View {
        let own = edit.camera.tracksItself
        VStack(alignment: .leading, spacing: T.s3) {
            Text("Tracking from \(edit.item.name)").font(.sans(15, .bold))
            Toggle("Start tracking when the camera gets there", isOn: $t.start)
            if own {
                note("\(edit.camera.name) uses its own tracking, so it frames people itself. The size comes from the zoom saved with the shot, if auto zoom is off on the camera. Framing, headroom and speed here only work with Cue Live's tracking.")
            } else {
                Divider()
                HStack {
                    Text("Framing").fixedSize()
                    Spacer()
                    Picker("Framing", selection: $t.size) {
                        Text("From the shot").tag(String?.none)
                        ForEach(ShotSize.allCases) { z in Text(z.short).tag(String?.some(z.rawValue)) }
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                }
                HStack {
                    Toggle("Its own headroom", isOn: Binding(get: { t.headroom != nil }, set: { t.headroom = $0 ? 0 : nil }))
                    Spacer()
                    if let h = t.headroom {
                        Stepper(HeadroomStepper.label(h), value: Binding(get: { h }, set: { t.headroom = $0 }), in: Self.headroomSteps).monospacedDigit()
                    }
                }
                HStack {
                    Toggle("Its own speed", isOn: Binding(get: { t.speed != nil }, set: { t.speed = $0 ? store.config.trackSpeed : nil }))
                    Spacer()
                    if let s = t.speed {
                        Stepper("\(s.formatted(.number.precision(.fractionLength(0...2))))×", value: Binding(get: { s }, set: { t.speed = $0 }), in: 0.5...4, step: 0.25).monospacedDigit()
                    }
                }
                note("These apply to \(edit.camera.name) while it's on this shot. Anything not set here uses the same settings as every other shot.")
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    Self.save(t, camera: edit.camera.id, edit.item.place)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .font(.sans(13))
        .padding(T.s4)
        .frame(width: 480)
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.sans(12)).foregroundStyle(T.inkMuted).fixedSize(horizontal: false, vertical: true)
    }

    /// Keeps the settings with the shot or preset, or removes them when nothing is set.
    static func save(_ t: ShotTracking, camera id: UUID, _ place: AutoTracker.Place) {
        let ptz = Booth.shared.ptz
        guard let i = ptz.cameras.firstIndex(where: { $0.id == id }) else { return }
        let new = t.isEmpty ? nil : t
        switch place {
        case .shot(let s):
            guard let j = ptz.cameras[i].shots.firstIndex(where: { $0.id == s }) else { return }
            ptz.cameras[i].shots[j].tracking = new
        case .preset(let n): ptz.cameras[i].presetTracking[n] = new
        }
        AutoTracker.shared.settingsChanged(id, place)
    }
}
