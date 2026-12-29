//
//  PersonalInfoStepView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import SwiftUI

struct PersonalInfoStepView: View {
    var buttonTitle = "Continue"
    /// Set when shown as a sheet, which then gets a close button.
    var onCancel: (() -> Void)?
    let onComplete: () -> Void

    @AppStorage("userHeight") private var userHeight: Double = 0
    @AppStorage("userWeight") private var userWeight: Double = 0
    @AppStorage("userAge") private var userAge: Int = 0

    @State private var heightFeet: Int = 5
    @State private var heightInches: Int = 8
    @State private var weightPounds: Double = 150
    @State private var age: Int = 25

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                CoachHeadline(
                    text: "Your body",
                    detail: hasExistingData
                        ? "Change anything that isn't right."
                        : "Used to fit the analysis to you.",
                    size: 48
                )
                .accessibilityIdentifier("DataInput.Title")

                VStack(alignment: .leading, spacing: 4) {
                    measurement("Height", value: heightText, identifier: "Height")
                    HStack(spacing: 0) {
                        Picker("Feet", selection: $heightFeet) {
                            ForEach(3..<8) { Text("\($0) ft").tag($0) }
                        }
                        .accessibilityIdentifier("DataInput.HeightFeetPicker")
                        Picker("Inches", selection: $heightInches) {
                            ForEach(0..<12) { Text("\($0) in").tag($0) }
                        }
                        .accessibilityIdentifier("DataInput.HeightInchesPicker")
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 112)
                    .clipped()
                }

                VStack(alignment: .leading, spacing: 4) {
                    measurement("Weight", value: weightText, identifier: "Weight")
                    Slider(value: $weightPounds, in: 50...500, step: 1) { Text("Weight") }
                        .tint(CoachTheme.Palette.ink)
                        .accessibilityValue(weightText)
                        .accessibilityIdentifier("DataInput.WeightSlider")
                }

                VStack(alignment: .leading, spacing: 4) {
                    measurement("Age", value: "\(age)", identifier: "Age")
                    Slider(
                        value: Binding(get: { Double(age) }, set: { age = Int($0) }),
                        in: 10...100,
                        step: 1
                    ) { Text("Age") }
                        .tint(CoachTheme.Palette.ink)
                        .accessibilityValue("\(age)")
                        .accessibilityIdentifier("DataInput.AgeSlider")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .safeAreaInset(edge: .bottom) {
            Button(buttonTitle) {
                // Save only on confirm, so closing the sheet discards changes.
                saveProfile()
                onComplete()
            }
            .buttonStyle(CoachPrimaryButtonStyle())
            .disabled(!canContinue)
            .opacity(canContinue ? 1 : 0.6)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(CoachTheme.Palette.background)
            .accessibilityIdentifier("DataInput.ContinueButton")
        }
        .overlay(alignment: .topTrailing) {
            if let onCancel {
                CoachCloseButton(action: onCancel)
                    .padding(.top, 20)
                    .padding(.trailing, 14)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("DataInputScreen")
        .onAppear(perform: loadProfile)
        // The pager can build this step before Apple Health finishes syncing.
        .onChange(of: [userHeight, userWeight, Double(userAge)]) { _, _ in loadProfile() }
    }

    private var heightText: String {
        "\(heightFeet)'\(heightInches)\""
    }

    private var weightText: String {
        "\(Int(weightPounds)) lbs"
    }

    private func measurement(_ title: String, value: String, identifier: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.headline)
                .foregroundColor(CoachTheme.Palette.muted)
                .accessibilityIdentifier("DataInput.\(identifier)Title")
            Spacer()
            Text(value)
                .coachDisplay(36)
                .monospacedDigit()
                .foregroundColor(CoachTheme.Palette.ink)
                .accessibilityIdentifier("DataInput.\(identifier)Value")
        }
    }

    private func loadProfile() {
        if userHeight > 0 {
            // Round before splitting: truncation turns 177.8cm (69.99")
            // into 5'9" and shrinks the stored height on every edit.
            let totalInches = Int((userHeight / ProfileUnits.centimetersPerInch).rounded())
            heightFeet = max(3, min(7, totalInches / 12))
            heightInches = totalInches % 12
        } else {
            heightFeet = 5
            heightInches = 8
        }

        if userWeight > 0 {
            weightPounds = (userWeight * ProfileUnits.poundsPerKilogram).rounded()
        } else {
            weightPounds = 150
        }

        if userAge > 0 {
            age = userAge
        } else {
            age = 25
        }
    }

    private var canContinue: Bool {
        heightFeet > 0 && heightInches >= 0 && heightInches < 12 &&
        weightPounds >= 50 && weightPounds <= 500 && age >= 10 && age <= 100
    }

    private var hasExistingData: Bool {
        userHeight > 0 || userWeight > 0 || userAge > 0
    }

    private func saveProfile() {
        let totalInches = Double(heightFeet * 12 + heightInches)
        // Inverse of the onAppear conversions so values round-trip exactly.
        userHeight = totalInches * ProfileUnits.centimetersPerInch
        userWeight = weightPounds / ProfileUnits.poundsPerKilogram
        userAge = age
    }
}

#Preview {
    PersonalInfoStepView(onComplete: {})
}
