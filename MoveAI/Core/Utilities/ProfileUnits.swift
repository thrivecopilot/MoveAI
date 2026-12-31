//
//  ProfileUnits.swift
//  MoveAI
//
//  Canonical units for the stored user profile and the only place that
//  formats them for display.
//
//  Storage convention: @AppStorage("userHeight") is centimeters and
//  @AppStorage("userWeight") is kilograms — matching what
//  PersonalInfoStepView writes and what HealthKit imports provide.
//  Views must not do their own unit math; route everything through here.
//

import Foundation

enum ProfileUnits {

    static let centimetersPerInch = 2.54
    static let poundsPerKilogram = 2.20462

    /// Height rounded to whole inches. Truncation would turn 177.8 cm (69.99") into 5'9".
    static func inches(cm: Double) -> Int {
        Int((cm / centimetersPerInch).rounded())
    }

    /// Weight rounded to whole pounds.
    static func pounds(kg: Double) -> Double {
        (kg * poundsPerKilogram).rounded()
    }

    /// Feet offered in the height picker: 3 to 7, plus the saved height's feet when it is outside that.
    static func feetChoices(savedCm: Double) -> [Int] {
        let usual = Array(3...7)
        guard savedCm > 0 else { return usual }
        let saved = inches(cm: savedCm) / 12
        return usual.contains(saved) ? usual : (usual + [saved]).sorted()
    }

    /// What the sliders offer, in pounds and years.
    static let weightRange: ClosedRange<Double> = 50...500
    static let ageRange: ClosedRange<Double> = 10...100

    /// Snap a thumb or an explicit drag to an offered whole unit without changing stored imports on read.
    static func sliderValue(_ value: Double, in range: ClosedRange<Double>) -> Double {
        min(range.upperBound, max(range.lowerBound, value.rounded()))
    }

    static func adjustedSliderValue(_ value: Double, increasing: Bool, in range: ClosedRange<Double>) -> Double {
        // At or beyond an end, an outward swipe must not silently move the value the other way.
        guard increasing ? value < range.upperBound : value > range.lowerBound else { return value }
        return sliderValue(value + (increasing ? 1 : -1), in: range)
    }

    /// An imported value can be outside the slider. It must not block saving the other fields.
    static func canSave(pounds newPounds: Double, savedKg: Double) -> Bool {
        weightRange.contains(newPounds) || (savedKg > 0 && pounds(kg: savedKg) == newPounds)
    }

    static func canSave(age: Int, savedAge: Int) -> Bool {
        ageRange.contains(Double(age)) || (savedAge > 0 && savedAge == age)
    }

    /// Height to save after an edit. The saved value stays exactly as it was unless the inches changed.
    static func editedHeight(inches newInches: Int, savedCm: Double) -> Double {
        savedCm > 0 && inches(cm: savedCm) == newInches ? savedCm : Double(newInches) * centimetersPerInch
    }

    /// Weight to save after an edit. The saved value stays exactly as it was unless the pounds changed.
    static func editedWeight(pounds newPounds: Double, savedKg: Double) -> Double {
        savedKg > 0 && pounds(kg: savedKg) == newPounds ? savedKg : newPounds / poundsPerKilogram
    }

    /// "5'10\"" (optionally with a metric suffix); zero → "Not set".
    static func formatHeight(cm: Double, includeMetric: Bool = false) -> String {
        guard cm > 0 else { return "Not set" }
        let totalInches = Int((cm / centimetersPerInch).rounded())
        let feet = totalInches / 12
        let inches = totalInches % 12
        let imperial = "\(feet)'\(inches)\""
        return includeMetric ? "\(imperial) (\(Int(cm.rounded())) cm)" : imperial
    }

    /// "180 lbs" (optionally with a metric suffix); zero → "Not set".
    static func formatWeight(kg: Double, includeMetric: Bool = false) -> String {
        guard kg > 0 else { return "Not set" }
        let pounds = Int((kg * poundsPerKilogram).rounded())
        return includeMetric ? "\(pounds) lbs (\(Int(kg.rounded())) kg)" : "\(pounds) lbs"
    }
}
