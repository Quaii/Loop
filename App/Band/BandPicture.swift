import SwiftUI
import WhoopProtocol

/// The band as it looks. WHOOP 5.0 and MG have the same shape and announce themselves the same way, so they share a picture.
struct BandPicture: View {
    static let families = [DeviceFamily.whoop4.rawValue, DeviceFamily.whoop5.rawValue]
    /// With the clasp open and the blue light on, as it has to be for connecting.
    var isPairing = false
    /// With the battery pack pushed over the sensor.
    var hasPack = false
    let family: String, height: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image("\(isPairing ? "Pairing" : "Band")\(family == DeviceFamily.whoop4.rawValue ? 4 : 5)").resizable().scaledToFit().frame(height: height)
            .overlay { if hasPack, !isPairing, family != DeviceFamily.whoop4.rawValue { Image("Pack5").resizable().scaledToFit().frame(width: height * 1.25, height: height * 1.25).transition(.offset(x: height * 0.16, y: -height * 0.12).combined(with: .opacity)) } }
            // The black band would get lost on a dark card.
            .brightness(scheme == .dark ? 0.1 : 0).accessibilityHidden(true).animation(.move, value: hasPack)
    }
}
