import AVFoundation
import Combine
import MediaPlayer
import UIKit

@MainActor
final class TestAudio: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum Track: String {
        case first = "Tone1"
        case second = "Tone2"

        var next: Track { self == .first ? .second : .first }
    }

    @Published private(set) var track = Track.first
    @Published private(set) var publishedTitle: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var status = "Готово к запуску"
    @Published var hapticsEnabled = false

    var hasTrack: Bool { publishedTitle != nil }

    private var player: AVAudioPlayer?
    private var interruptionObserver: AnyCancellable?
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private let session: AVAudioSession
    private let nowPlaying = MPNowPlayingInfoCenter.default()

    init(session: AVAudioSession) {
        self.session = session
        super.init()
        interruptionObserver = NotificationCenter.default.publisher(
            for: AVAudioSession.interruptionNotification, object: session
        ).sink { [weak self] notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor [weak self] in
                guard let self, self.hasTrack else { return }
                self.stop(message: "Аудио прервано. Запустите тест заново.")
            }
        }
    }

    func start() {
        begin(.first, title: "HUD BASE 00", message: "Старт · базовый трек")
    }

    func updateTitle(_ title: String) {
        guard isPlaying, let player, var info = nowPlaying.nowPlayingInfo else { return }
        // Preserve the media identity and anchor the clock at the current position.
        info[MPMediaItemPropertyTitle] = title
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player.currentTime
        nowPlaying.nowPlayingInfo = info
        publishedTitle = title
        status = "A · Название обновлено"
        vibrateIfEnabled()
    }

    func changeTrack(title: String) {
        guard isPlaying else { return }
        begin(track.next, title: title, message: "B · Новый аудиофайл с начала")
        if isPlaying { vibrateIfEnabled() }
    }

    func stop(message: String = "Аудио остановлено") {
        guard player != nil else { return }
        player?.stop()
        player = nil
        isPlaying = false
        publishedTitle = nil
        nowPlaying.nowPlayingInfo = nil
        for (command, target) in commandTargets {
            command.removeTarget(target)
        }
        commandTargets.removeAll()
        status = message
        do {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            status = "\(message) · Ошибка деактивации аудио: \(error.localizedDescription)"
        }
    }

    private func begin(_ newTrack: Track, title: String, message: String) {
        do {
            guard let url = Bundle.main.url(forResource: newTrack.rawValue, withExtension: "wav") else {
                throw PlaybackError.missingAudio
            }
            let newPlayer = try AVAudioPlayer(contentsOf: url)
            newPlayer.delegate = self
            newPlayer.prepareToPlay()

            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)

            player?.stop()
            player = newPlayer
            installRemoteCommands()
            guard newPlayer.play() else { throw PlaybackError.cannotPlay }
            track = newTrack
            publishedTitle = title
            isPlaying = true
            status = message
            publishPlaybackInfo()
        } catch {
            let failure = "Ошибка: \(error.localizedDescription)"
            if player != nil {
                stop(message: failure)
            } else {
                status = failure
            }
        }
    }

    private func publishPlaybackInfo() {
        guard let player, let publishedTitle else { return }
        nowPlaying.nowPlayingInfo = [
            MPMediaItemPropertyTitle: publishedTitle,
            MPMediaItemPropertyArtist: "HUD Test",
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyExternalContentIdentifier: "hud-test:\(track.rawValue)"
        ]
    }

    private func installRemoteCommands() {
        guard commandTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        let playTarget = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.setPlaying(true) }
            return .success
        }
        let pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.setPlaying(false) }
            return .success
        }
        let toggleTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.setPlaying(!self.isPlaying)
            }
            return .success
        }
        commandTargets = [
            (center.playCommand, playTarget),
            (center.pauseCommand, pauseTarget),
            (center.togglePlayPauseCommand, toggleTarget)
        ]
    }

    private func setPlaying(_ shouldPlay: Bool) {
        guard let player, shouldPlay != isPlaying else { return }
        if shouldPlay {
            guard player.play() else {
                stop(message: "Ошибка возобновления аудио")
                return
            }
        } else {
            player.pause()
        }
        isPlaying = shouldPlay
        status = shouldPlay ? "Воспроизведение возобновлено" : "Пауза"
        publishPlaybackInfo()
    }

    private func vibrateIfEnabled() {
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == finished else { return }
            self.stop(message: flag ? "Трек завершился" : "Ошибка воспроизведения")
        }
    }

    private enum PlaybackError: LocalizedError {
        case missingAudio
        case cannotPlay

        var errorDescription: String? {
            switch self {
            case .missingAudio: return "Тестовый аудиофайл отсутствует."
            case .cannotPlay: return "Не удалось запустить тестовый аудиофайл."
            }
        }
    }
}
