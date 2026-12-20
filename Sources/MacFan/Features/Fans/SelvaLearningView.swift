import AppKit
import MacFanCore
import SwiftUI

/// The original PrintControl artwork, linked only to the actual learning percentage.
/// No timer, polling, repeating animation or changes to the cooling algorithm.
struct SelvaLearningView: View {
    let progress: Int
    let animationsEnabled: Bool
    let language: AppLanguage
    var artwork: SelvaArtwork = .tree
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LegacyState private var windowVisible = false

    @LegacyState private var panorama: NSImage?
    @LegacyState private var loadedArtwork: SelvaArtwork?
    private var percent: Int { min(100, max(0, progress)) }
    private var reachedStage: Int { SelvaProgressScale.reachedStage(for: percent) }
    private var animate: Bool {
        SelvaProgressScale.shouldAnimate(enabled: animationsEnabled, reduceMotion: reduceMotion, visible: windowVisible)
    }

    var body: some View {
        VStack(spacing: 5) {
            if loadedArtwork == artwork, let panorama {
                Image(nsImage: panorama)
                    .resizable()
                    .aspectRatio(3, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay { stageCover }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                rail
                labels
            } else {
                // A missing resource must never prevent access to the actual learning data.
                ProgressView(value: Double(percent), total: 100).tint(.green)
            }
        }
        .task(id: artwork) {
            guard !Task.isCancelled else { return }
            panorama = artwork.resource.flatMap { Bundle.main.url(forResource: $0, withExtension: "png") }
                .flatMap { NSImage(contentsOf: $0) }
            loadedArtwork = artwork
        }
        .onDisappear {
            panorama = nil
            loadedArtwork = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(language.text("selva.progress")))
        .accessibilityValue(Text(language.percent(Double(percent) / 100)))
        .whileVisible {
            guard !Task.isCancelled else { return }
            windowVisible = true
            defer { windowVisible = false }
            // Suspended until cancellation; never requests new hardware data or animation frames.
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
        }
    }

    /// Opaque presentation cover: the unreached artwork and names are a surprise.
    /// No timer and no changes to learning data.
    private var stageCover: some View {
        GeometryReader { geo in
            let fade = SelvaProgressScale.shadeFade(for: percent, markers: artwork.markers)
            let width = geo.size.width
            let clearWidth = width * CGFloat(fade.lowerBound)
            let fadeWidth = width * CGFloat(fade.upperBound - fade.lowerBound)
            let shadowWidth = max(0, width - clearWidth - fadeWidth)
            let lockedColor = Color(red: 0.035, green: 0.065, blue: 0.045)
            HStack(spacing: 0) {
                Color.clear.frame(width: clearWidth)
                LinearGradient(colors: [.clear, lockedColor], startPoint: .leading, endPoint: .trailing)
                    .frame(width: fadeWidth)
                lockedColor
                    .frame(width: shadowWidth)
                    .overlay {
                        if shadowWidth >= 48 {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(Color.white.opacity(0.42))
                        }
                    }
                    .clipped()
            }
            .animation(animate ? .easeInOut(duration: 0.6) : nil, value: reachedStage)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var rail: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let centers = artwork.markers.map { CGFloat($0) }
            let start = width * centers[0]
            let span = width * (centers[4] - centers[0])
            let current = width * CGFloat(SelvaProgressScale.position(for: percent, markers: artwork.markers))
            let filled = max(0, current - start)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color.secondary.opacity(0.23))
                    .frame(width: span, height: 4).position(x: start + span / 2, y: 7)
                Capsule().fill(Color.green)
                    .frame(width: filled, height: 4).position(x: start + filled / 2, y: 7)
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(percent >= i * 25 ? Color.green : Color.secondary.opacity(0.6))
                        .frame(width: 7, height: 7)
                        .position(x: width * centers[i], y: 7)
                }
                Circle().fill(Color.green)
                    .overlay(Circle().strokeBorder(Color(nsColor: .controlBackgroundColor), lineWidth: 2))
                    .frame(width: 14, height: 14)
                    .position(x: current, y: 7)
            }
            .animation(animate ? .easeInOut(duration: 0.6) : nil, value: percent)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    private var labels: some View {
        GeometryReader { geo in
            ForEach(0..<5, id: \.self) { index in
                VStack(spacing: 3) {
                    Text(language.percent(Double(index) / 4))
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(percent >= index * 25 ? Color.green : Color.secondary)
                    if index <= reachedStage {
                        Text(language.text(artwork.stageKeys[index]))
                            .font(.caption2.weight(index == reachedStage ? .semibold : .regular))
                            .foregroundStyle(index == reachedStage ? Color.green : Color.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: geo.size.width * 0.18, height: 50, alignment: .top)
                .position(x: geo.size.width * CGFloat(artwork.markers[index]), y: 25)
            }
        }
        .frame(height: 50)
        .accessibilityHidden(true)
    }
}
