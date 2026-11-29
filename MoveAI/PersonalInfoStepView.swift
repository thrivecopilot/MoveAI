//
//  PersonalInfoStepView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import SwiftUI

struct PersonalInfoStepView: View {
    let onComplete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("userHeight") private var userHeight: Double = 0
    @AppStorage("userWeight") private var userWeight: Double = 0
    @AppStorage("userAge") private var userAge: Int = 0

    @State private var heightFeet: Int = 5
    @State private var heightInches: Int = 8
    @State private var weightPounds: Double = 150
    @State private var age: Int = 25

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                CoachCard(elevated: true) {
                    VStack(alignment: .leading, spacing: 8) {
                        CoachEyebrow(text: "Athlete Biometrics", color: CoachTheme.Palette.accentForeground(for: colorScheme))
                            .accessibilityIdentifier("DataInput.Icon")

                        Text("Review Your Information")
                            .font(CoachTheme.Typography.cardTitle)
                            .accessibilityIdentifier("DataInput.Title")

                        Text(hasExistingData
                             ? "Synced from Apple Health. Fine-tune your measurements below so pose calibration stays accurate."
                             : "Used to personalize segment lengths and biomechanical thresholds.")
                            .font(CoachTheme.Typography.body)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("DataInput.Subtitle")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                CoachCard {
                    VStack(spacing: 20) {
                        // Height
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Height")
                                    .font(CoachTheme.Typography.subtitle)
                                    .accessibilityIdentifier("DataInput.HeightTitle")
                                Spacer()
                                Text("\(heightFeet)'\(heightInches)\" · \(String(format: "%.0f", Double(heightFeet * 12 + heightInches) * 2.54)) cm")
                                    .font(CoachTheme.Typography.meta.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                                    .accessibilityIdentifier("DataInput.HeightValue")
                            }

                            HStack(spacing: 12) {
                                Picker("Feet", selection: $heightFeet) {
                                    ForEach(3..<8) { feet in
                                        Text("\(feet) ft").tag(feet)
                                    }
                                }
                                .pickerStyle(.wheel)
                                .frame(maxWidth: .infinity)
                                .frame(height: 108)
                                .clipped()
                                .accessibilityIdentifier("DataInput.HeightFeetPicker")

                                Picker("Inches", selection: $heightInches) {
                                    ForEach(0..<12) { inches in
                                        Text("\(inches) in").tag(inches)
                                    }
                                }
                                .pickerStyle(.wheel)
                                .frame(maxWidth: .infinity)
                                .frame(height: 108)
                                .clipped()
                                .accessibilityIdentifier("DataInput.HeightInchesPicker")
                            }
                            .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onChange(of: heightFeet) { _, _ in updateProfile() }
                            .onChange(of: heightInches) { _, _ in updateProfile() }
                        }

                        Divider()
                            .overlay(CoachTheme.Palette.stroke(for: colorScheme))

                        // Weight
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Weight")
                                    .font(CoachTheme.Typography.subtitle)
                                    .accessibilityIdentifier("DataInput.WeightTitle")
                                Spacer()
                                Text("\(Int(weightPounds)) lbs · \(String(format: "%.0f", weightPounds * 0.453592)) kg")
                                    .font(CoachTheme.Typography.meta.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                                    .accessibilityIdentifier("DataInput.WeightValue")
                            }

                            Slider(
                                value: $weightPounds,
                                in: 50...500,
                                step: 1
                            )
                            .tint(CoachTheme.Palette.accent)
                            .accessibilityIdentifier("DataInput.WeightSlider")
                            .onChange(of: weightPounds) { _, _ in updateProfile() }
                        }

                        Divider()
                            .overlay(CoachTheme.Palette.stroke(for: colorScheme))

                        // Age
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Age")
                                    .font(CoachTheme.Typography.subtitle)
                                    .accessibilityIdentifier("DataInput.AgeTitle")
                                Spacer()
                                Text("\(age) years")
                                    .font(CoachTheme.Typography.meta.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                                    .accessibilityIdentifier("DataInput.AgeValue")
                            }

                            Slider(
                                value: Binding(get: { Double(age) }, set: { age = Int($0) }),
                                in: 10...100,
                                step: 1
                            )
                            .tint(CoachTheme.Palette.accent)
                            .accessibilityIdentifier("DataInput.AgeSlider")
                            .onChange(of: age) { _, _ in updateProfile() }
                        }
                    }
                }

                Button(action: onComplete) {
                    Text("Continue")
                }
                .buttonStyle(CoachPrimaryButtonStyle())
                .disabled(!canContinue)
                .opacity(canContinue ? 1 : 0.6)
                .accessibilityIdentifier("DataInput.ContinueButton")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("DataInputScreen")
        .onAppear {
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

            updateProfile()
        }
    }

    private var canContinue: Bool {
        heightFeet > 0 && heightInches >= 0 && heightInches < 12 &&
        weightPounds >= 50 && weightPounds <= 500 && age >= 10 && age <= 100
    }

    private var hasExistingData: Bool {
        userHeight > 0 || userWeight > 0 || userAge > 0
    }

    private func updateProfile() {
        let totalInches = Double(heightFeet * 12 + heightInches)
        // Inverse of the onAppear conversions so values round-trip exactly.
        userHeight = totalInches * ProfileUnits.centimetersPerInch
        userWeight = weightPounds / ProfileUnits.poundsPerKilogram
        userAge = age
    }
}

#Preview {
    PersonalInfoStepView(onComplete: {})
        .preferredColorScheme(.dark)
}
