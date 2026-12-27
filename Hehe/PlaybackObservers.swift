import AVFoundation
import Foundation

/// Each token stays paired with the exact player that created it. The
/// callback checks the item again after hopping to the main actor.
final class PlaybackTimeObserver {
    private let owner: AVPlayer
    private let token: Any

    @MainActor
    init(player: AVPlayer, item: AVPlayerItem,
         sample: @escaping @MainActor (AVPlayer, AVPlayerItem) -> Void) {
        owner = player
        token = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 5, preferredTimescale: 1), queue: .main
        ) { [weak player, weak item] _ in
            Task { @MainActor in
                guard let player, let item, player.currentItem === item else { return }
                sample(player, item)
            }
        }
    }

    deinit { owner.removeTimeObserver(token) }
}
