// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import SwiftUI

enum HUDSound: String, Codable, CaseIterable {
    case none, hero, glass, pop, funk, ping, purr, submarine, tink, custom

    var title: String {
        switch self {
        case .none: return "Tắt"
        case .custom: return "Âm thanh riêng"
        default: return systemName ?? rawValue
        }
    }

    /// A sound shipped with macOS in /System/Library/Sounds.
    var systemName: String? {
        switch self {
        case .none, .custom: return nil
        default: return rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }
}

/// The sound the language notification plays. Stored under the key earlier entrance effects used,
/// so their old settings load and only the sound carries over.
struct HUDEffect: Codable, Equatable {
    var sound: HUDSound = .none
    var volume = 0.6

    mutating func normalize() {
        volume = volume.isFinite ? min(max(volume, 0), 1) : 0.6
    }
}

extension HUDEffect {
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        let base = HUDEffect()
        sound = (try? saved.decodeIfPresent(HUDSound.self, forKey: .sound)) ?? base.sound
        volume = (try? saved.decodeIfPresent(Double.self, forKey: .volume)) ?? base.volume
        normalize()
    }
}

/// Files the user adds to the notification effect.
enum EffectAsset {
    case animation, sound

    var maxBytes: Int { self == .animation ? 3_000_000 : 1_500_000 }
}

final class EffectSoundPlayer {
    static let shared = EffectSoundPlayer()
    private var current: NSSound?

    func play(_ effect: HUDEffect, custom: Data?) {
        current?.stop()
        current = nil
        let sound: NSSound?
        switch effect.sound {
        case .none: sound = nil
        case .custom: sound = custom.flatMap(NSSound.init(data:))
        default: sound = effect.sound.systemName.flatMap { NSSound(named: NSSound.Name($0))?.copy() as? NSSound }
        }
        guard let sound else { return }
        sound.volume = Float(effect.volume)
        current = sound
        sound.play()
    }
}

/// The notification badge, with the user's GIF playing behind it when there is one.
struct HUDStage: View {
    /// Room around the badge for the GIF, before scaling.
    static let padding: CGFloat = 70

    let badge: HUDBadge
    let animation: Data?
    /// A new start plays the GIF from its first frame.
    let start: Date
    let scale: CGFloat
    let badgeSize: CGSize
    let shadow: Bool

    var size: CGSize {
        guard animation != nil else { return badgeSize }
        let pad = Self.padding * scale
        return CGSize(width: badgeSize.width + 2 * pad, height: badgeSize.height + 2 * pad)
    }

    var body: some View {
        if let animation {
            ZStack {
                AnimatedImage(data: animation)
                    .frame(width: size.width, height: size.height)
                    .id(start)
                badge.shadow(color: .black.opacity(shadow ? 0.3 : 0), radius: 8 * scale, x: 0, y: 3 * scale)
            }
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
        } else {
            badge
        }
    }

    /// The badge alone, so a hidden notification does not keep its GIF playing.
    func stopped() -> HUDStage {
        HUDStage(badge: badge, animation: nil, start: start, scale: scale, badgeSize: badgeSize, shadow: shadow)
    }
}

/// Plays a GIF the user picked behind the notification.
struct AnimatedImage: NSViewRepresentable {
    let data: Data

    final class Coordinator {
        var data: Data?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        for orientation in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            view.setContentHuggingPriority(.defaultLow, for: orientation)
            view.setContentCompressionResistancePriority(.defaultLow, for: orientation)
        }
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        // A different GIF replaces the one playing.
        guard context.coordinator.data != data else { return }
        context.coordinator.data = data
        view.image = NSImage(data: data)
    }
}
