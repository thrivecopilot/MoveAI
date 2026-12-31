//
//  ProfileUnitsTests.swift
//  MoveAITests
//
//  Stored profile units are metric (cm/kg); display is imperial. These guard
//  the conversions that previously diverged per-view (the "14'9\"" bug).
//

import XCTest
@testable import MoveAI

final class ProfileUnitsTests: XCTestCase {

    // MARK: - Height

    func testHeightFormatsMetricStorageAsImperial() {
        // 177.8 cm is exactly 70 inches — the value UI tests seed.
        XCTAssertEqual(ProfileUnits.formatHeight(cm: 177.8), "5'10\"")
    }

    func testHeightRoundsInsteadOfTruncating() {
        // 69.99" must not truncate down to 5'9".
        XCTAssertEqual(ProfileUnits.formatHeight(cm: 177.79), "5'10\"")
    }

    func testHeightInchRolloverProducesWholeFeet() {
        // 182.6 cm ≈ 71.9" → must round to 6'0", never "5'12\"".
        XCTAssertEqual(ProfileUnits.formatHeight(cm: 182.6), "6'0\"")
    }

    func testHeightZeroIsNotSet() {
        XCTAssertEqual(ProfileUnits.formatHeight(cm: 0), "Not set")
    }

    func testHeightMetricSuffix() {
        XCTAssertEqual(ProfileUnits.formatHeight(cm: 177.8, includeMetric: true), "5'10\" (178 cm)")
    }

    // MARK: - Weight

    func testWeightFormatsMetricStorageAsImperial() {
        // 81.64656 kg is exactly 180 lbs — the value UI tests seed.
        XCTAssertEqual(ProfileUnits.formatWeight(kg: 81.64656), "180 lbs")
    }

    func testWeightZeroIsNotSet() {
        XCTAssertEqual(ProfileUnits.formatWeight(kg: 0), "Not set")
    }

    func testWeightMetricSuffix() {
        XCTAssertEqual(ProfileUnits.formatWeight(kg: 81.64656, includeMetric: true), "180 lbs (82 kg)")
    }

    // MARK: - Round-trip stability (PersonalInfoStepView edit cycle)

    func testHeightSurvivesRepeatedEditCycles() {
        // Simulate open-editor → save repeatedly; height must not drift.
        var storedCm = 177.8
        for _ in 0..<10 {
            let totalInches = Int((storedCm / ProfileUnits.centimetersPerInch).rounded())
            storedCm = Double(totalInches) * ProfileUnits.centimetersPerInch
        }
        XCTAssertEqual(ProfileUnits.formatHeight(cm: storedCm), "5'10\"")
    }

    func testWeightSurvivesRepeatedEditCycles() {
        var storedKg = 81.64656
        for _ in 0..<10 {
            let pounds = (storedKg * ProfileUnits.poundsPerKilogram).rounded()
            storedKg = pounds / ProfileUnits.poundsPerKilogram
        }
        XCTAssertEqual(ProfileUnits.formatWeight(kg: storedKg), "180 lbs")
    }

    // MARK: - Editing a saved profile (PersonalInfoStepView)

    func testFeetPickerIncludesASavedHeightOutsideTheUsualRange() {
        XCTAssertEqual(ProfileUnits.feetChoices(savedCm: 0), [3, 4, 5, 6, 7])
        XCTAssertEqual(ProfileUnits.feetChoices(savedCm: 177.8), [3, 4, 5, 6, 7])
        XCTAssertEqual(ProfileUnits.feetChoices(savedCm: 88.9), [2, 3, 4, 5, 6, 7], "2'11\"")
        XCTAssertEqual(ProfileUnits.feetChoices(savedCm: 243.84), [3, 4, 5, 6, 7, 8], "8'0\"")
    }

    func testSavingWithoutAChangeKeepsTheExactMeasurement() {
        for cm in [88.9, 243.84, 177.8, 178.3] {
            XCTAssertEqual(ProfileUnits.editedHeight(inches: ProfileUnits.inches(cm: cm), savedCm: cm), cm)
        }
        for kg in [81.64656, 70.2, 15] {
            XCTAssertEqual(ProfileUnits.editedWeight(pounds: ProfileUnits.pounds(kg: kg), savedKg: kg), kg)
        }
    }

    func testAnIntendedChangeIsSaved() {
        XCTAssertEqual(ProfileUnits.editedHeight(inches: 36, savedCm: 88.9), 91.44, accuracy: 1e-9)
        XCTAssertEqual(ProfileUnits.editedHeight(inches: 68, savedCm: 0), 172.72, accuracy: 1e-9)
        XCTAssertEqual(ProfileUnits.pounds(kg: ProfileUnits.editedWeight(pounds: 181, savedKg: 81.64656)), 181)
        XCTAssertEqual(ProfileUnits.pounds(kg: ProfileUnits.editedWeight(pounds: 150, savedKg: 0)), 150)
    }

    func testWholeUnitSliderDragsAndAccessibleAdjustments() {
        for range in [ProfileUnits.weightRange, ProfileUnits.ageRange] {
            for value in Int(range.lowerBound)...Int(range.upperBound) {
                let n = Double(value)
                XCTAssertEqual(ProfileUnits.sliderValue(n + 0.49, in: range), n)
                XCTAssertEqual(ProfileUnits.sliderValue(n + 0.5, in: range), min(n + 1, range.upperBound))
                XCTAssertEqual(ProfileUnits.adjustedSliderValue(n, increasing: true, in: range), min(n + 1, range.upperBound))
                XCTAssertEqual(ProfileUnits.adjustedSliderValue(n, increasing: false, in: range), max(n - 1, range.lowerBound))
            }
            XCTAssertEqual(ProfileUnits.sliderValue(range.lowerBound - 10, in: range), range.lowerBound)
            XCTAssertEqual(ProfileUnits.sliderValue(range.upperBound + 10, in: range), range.upperBound)
            XCTAssertEqual(ProfileUnits.adjustedSliderValue(range.lowerBound - 5, increasing: false, in: range), range.lowerBound - 5)
            XCTAssertEqual(ProfileUnits.adjustedSliderValue(range.lowerBound - 5, increasing: true, in: range), range.lowerBound)
            XCTAssertEqual(ProfileUnits.adjustedSliderValue(range.upperBound + 5, increasing: true, in: range), range.upperBound + 5)
            XCTAssertEqual(ProfileUnits.adjustedSliderValue(range.upperBound + 5, increasing: false, in: range), range.upperBound)
        }
    }

    func testASavedValueOutsideTheSliderDoesNotBlockSaving() {
        XCTAssertTrue(ProfileUnits.canSave(pounds: 33, savedKg: 15))
        XCTAssertFalse(ProfileUnits.canSave(pounds: 34, savedKg: 15), "Changed, and still outside")
        XCTAssertTrue(ProfileUnits.canSave(pounds: 50, savedKg: 15))
        XCTAssertFalse(ProfileUnits.canSave(pounds: 501, savedKg: 0))
        XCTAssertTrue(ProfileUnits.canSave(age: 8, savedAge: 8))
        XCTAssertFalse(ProfileUnits.canSave(age: 9, savedAge: 8))
        XCTAssertTrue(ProfileUnits.canSave(age: 100, savedAge: 101))
        XCTAssertFalse(ProfileUnits.canSave(age: 0, savedAge: 0))
    }

    // MARK: - HealthKit import path (HealthProfile → stored metric)

    func testHealthProfileImportStoresMetric() {
        let profile = HealthProfile(heightFeet: 5, heightInches: 10, weightLbs: 180, age: 31)
        XCTAssertEqual(ProfileUnits.formatHeight(cm: profile.heightInCm), "5'10\"")
        XCTAssertEqual(ProfileUnits.formatWeight(kg: profile.weightInKg), "180 lbs")
    }
}
