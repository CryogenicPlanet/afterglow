import Testing
@testable import AfterglowCore

private func art(_ blocks: [(count: Int, rgb: (UInt8, UInt8, UInt8))]) -> [UInt8] {
    blocks.flatMap { block in (0..<block.count).flatMap { _ in [block.rgb.0, block.rgb.1, block.rgb.2, 255] } }
}

@Test func greyArtHasNoColor() {
    #expect(albumColors(rgba: art([(500, (20, 20, 20)), (500, (200, 198, 201))])) == nil)
    #expect(albumColors(rgba: []) == nil)
}

@Test func findsTheTwoColorsOnTheCover() throws {
    // Mostly white, with a blue block and a smaller orange one.
    let colors = try #require(albumColors(rgba: art([(700, (250, 250, 250)), (200, (20, 60, 200)), (100, (220, 120, 20))])))
    #expect(colors.count == 4)
    #expect(colors[0].z == 1 && colors[0].x < 0.3)
    #expect(colors[1].x == 1 && colors[1].z < 0.3)
    #expect(colors[2].min() > 0.7)
}

@Test func dullColorsBecomeVividLight() throws {
    let colors = try #require(albumColors(rgba: art([(100, (120, 80, 80))])))
    #expect(colors[0].x == 1 && colors[0].y < 0.3)
}
