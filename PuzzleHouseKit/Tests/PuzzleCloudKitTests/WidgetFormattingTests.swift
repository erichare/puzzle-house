import Testing
@testable import PuzzleCloudKit

@Suite struct WidgetFormattingTests {

    @Test func twoWordNameReturnsFirstAndLastInitials() {
        #expect(WidgetFormatting.initials(for: "Eric Hare") == "EH")
    }

    @Test func singleWordNameReturnsSingleInitial() {
        #expect(WidgetFormatting.initials(for: "Mom") == "M")
    }

    @Test func multiWordNameWithExtraWhitespaceReturnsFirstAndLastInitials() {
        #expect(WidgetFormatting.initials(for: "  Alice  B.  Smith ") == "AS")
    }

    @Test func emptyAndWhitespaceNamesReturnFallback() {
        #expect(WidgetFormatting.initials(for: "") == "?")
        #expect(WidgetFormatting.initials(for: "   ") == "?")
    }

    @Test func nonAlphanumericNameReturnsFallback() {
        #expect(WidgetFormatting.initials(for: "🔥") == "?")
    }
}
