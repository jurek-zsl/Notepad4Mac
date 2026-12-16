import Testing
@testable import NotepadCore

@Suite struct SkinSeedingTests {
    private let bundled = ["Amber.npsz", "Blueprint.npsz", "Midnight.npsz", "Phosphor.npsz"]

    @Test func aFreshInstallGetsEverySkin() {
        let plan = SkinSeeding.plan(bundled: bundled, alreadySeeded: [], existing: [])
        #expect(plan.copy == bundled)
        #expect(plan.seeded == Set(bundled))
    }

    @Test func nothingIsCopiedTwice() {
        let plan = SkinSeeding.plan(bundled: bundled, alreadySeeded: Set(bundled), existing: bundled)
        #expect(plan.copy.isEmpty)
    }

    @Test func aSkinTheUserDeletedStaysDeleted() {
        let plan = SkinSeeding.plan(bundled: bundled, alreadySeeded: Set(bundled), existing: ["Amber.npsz"])
        #expect(plan.copy.isEmpty)
    }

    @Test func anUpgradeAddsOnlyTheNewSkins() {
        let before = SkinSeeding.originalNames
        let plan = SkinSeeding.plan(bundled: bundled, alreadySeeded: Set(before), existing: ["Amber.npsz", "Phosphor.npsz"])
        #expect(plan.copy == ["Midnight.npsz"])
        #expect(plan.seeded == Set(bundled))
    }

    @Test func aFileTheUserAlreadyHasIsNeverOverwrittenEvenInAnotherCase() {
        let plan = SkinSeeding.plan(bundled: bundled, alreadySeeded: [], existing: ["midnight.NPSZ"])
        #expect(!plan.copy.contains("Midnight.npsz"))
        #expect(plan.seeded.contains("Midnight.npsz"))   // and it is not offered again later
    }

    @Test func theOriginalThreeAreAmberBlueprintPhosphor() {
        #expect(SkinSeeding.originalNames == ["Amber.npsz", "Blueprint.npsz", "Phosphor.npsz"])
    }
}
