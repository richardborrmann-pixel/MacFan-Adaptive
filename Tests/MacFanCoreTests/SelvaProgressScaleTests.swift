import Testing
@testable import MacFanCore

@Suite("Selva learning presentation")
struct SelvaProgressScaleTests {
    @Test func milestonesMatchArtwork() {
        for index in 0..<5 {
            #expect(abs(SelvaProgressScale.position(for: index * 25) - SelvaProgressScale.markers[index]) < 0.000001)
        }
    }

    @Test func interpolationIsContinuousAndSupportsReversal() {
        for i in 0..<100 {
            #expect(SelvaProgressScale.position(for: i) < SelvaProgressScale.position(for: i + 1))
        }
        #expect(abs(SelvaProgressScale.position(for: 22) - 0.2784) < 0.000001)
        #expect(SelvaProgressScale.position(for: 22) < SelvaProgressScale.position(for: 75))
        #expect(abs(SelvaProgressScale.position(for: 50) - 0.484) < 0.000001)
    }

    @Test func clampsUnexpectedValues() {
        #expect(SelvaProgressScale.position(for: Int.min) == SelvaProgressScale.markers[0])
        #expect(abs(SelvaProgressScale.position(for: Int.max) - SelvaProgressScale.markers[4]) < 0.000001)
    }

    @Test func onlyReachedMilestonesAreIlluminated() {
        for percent in 0...99 {
            let stage = percent / 25
            let fade = SelvaProgressScale.shadeFade(for: percent)
            #expect(SelvaProgressScale.reachedStage(for: percent) == stage)
            #expect(fade.lowerBound > SelvaProgressScale.markers[stage])
            #expect(fade.upperBound < (SelvaProgressScale.markers[stage] + SelvaProgressScale.markers[stage + 1]) / 2)
        }
        #expect(SelvaProgressScale.shadeFade(for: 100) == (1.0...1.0))
    }

    @Test func shadowMovesAtMilestonesAndCanReverse() {
        let seed = SelvaProgressScale.shadeFade(for: 0)
        #expect(SelvaProgressScale.shadeFade(for: 22) == seed)
        #expect(SelvaProgressScale.shadeFade(for: 25).lowerBound > seed.upperBound)
        #expect(SelvaProgressScale.shadeFade(for: Int.max) == (1.0...1.0))
        #expect(SelvaProgressScale.shadeFade(for: Int.min) == seed)
    }

    @Test func shadingAdaptsToDifferentPanoramas() {
        let markers = [0.095, 0.27, 0.45, 0.65, 0.88]
        for stage in 0..<4 {
            let fade = SelvaProgressScale.shadeFade(for: stage * 25, markers: markers)
            #expect(fade.lowerBound > markers[stage])
            #expect(fade.upperBound < (markers[stage] + markers[stage + 1]) / 2)
        }
        #expect(SelvaProgressScale.shadeFade(for: 0, markers: []) == SelvaProgressScale.shadeFade(for: 0))
    }

    @Test func respectsMotionAndVisibility() {
        for enabled in [false, true] {
            for reduceMotion in [false, true] {
                for visible in [false, true] {
                    #expect(SelvaProgressScale.shouldAnimate(enabled: enabled, reduceMotion: reduceMotion, visible: visible) ==
                            (enabled && !reduceMotion && visible))
                }
            }
        }
    }
}
