//
//  HealthPermissionStepView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import SwiftUI
import HealthKit

struct HealthPermissionStepView: View {
    @ObservedObject var healthManager: HealthManager
    let onPermissionGranted: () -> Void

    @AppStorage("userHeight") private var userHeight: Double = 0
    @AppStorage("userWeight") private var userWeight: Double = 0
    @AppStorage("userAge") private var userAge: Int = 0

    @State private var isRequesting = false
    @State private var errorMessage: String?
    @State private var showPermissionDenied = false
    @State private var hasSyncedData = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 20)

            CoachCard(elevated: true) {
                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(CoachTheme.Palette.line)
                            .frame(width: 72, height: 72)
                        Image(systemName: "heart.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundColor(CoachTheme.Palette.ink)
                    }

                    VStack(spacing: 8) {
                        CoachEyebrow(text: "Apple Health")

                        Text("Connect Apple Health")
                            .font(CoachTheme.Typography.cardTitle)

                        Text("Sync height, weight, and age automatically to fit the analysis to your body.")
                            .font(CoachTheme.Typography.body)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            CoachCard {
                VStack(spacing: 12) {
                    Button(action: {
                        if hasSyncedData {
                            onPermissionGranted()
                        } else {
                            requestHealthPermissions()
                        }
                    }) {
                        Label(hasSyncedData ? "Continue" : "Connect Apple Health", systemImage: "heart.fill")
                    }
                    .buttonStyle(CoachPrimaryButtonStyle())
                    .disabled(isRequesting)

                    if isRequesting {
                        HStack {
                            ProgressView()
                                .scaleEffect(0.8)
                            Text("Waiting for your response...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    if hasSyncedData {
                        VStack(spacing: 8) {
                            Text("✓ Data synced successfully!")
                                .font(.caption)
                                .foregroundColor(CoachTheme.Palette.ink)

                            if userHeight > 0 || userWeight > 0 || userAge > 0 {
                                VStack(spacing: 4) {
                                    if userHeight > 0 {
                                        Text("Height: \(formatHeight(userHeight))")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    if userWeight > 0 {
                                        Text("Weight: \(formatWeight(userWeight))")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    if userAge > 0 {
                                        Text("Age: \(userAge) years")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                        .padding()
                        .background(CoachTheme.Palette.line)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    if showPermissionDenied {
                        VStack(spacing: 10) {
                            Text("Health permissions were not granted")
                                .font(.caption)
                                .foregroundColor(CoachTheme.Palette.ink)

                            Text("You can enable them later in Settings > Privacy & Security > Health, or try again now.")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)

                            Button("Try Again") {
                                showPermissionDenied = false
                                requestHealthPermissions()
                            }
                            .buttonStyle(CoachSecondaryButtonStyle())
                        }
                        .padding()
                        .background(CoachTheme.Palette.line)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    Button("Skip for now") {
                        onPermissionGranted()
                    }
                    .buttonStyle(CoachSecondaryButtonStyle())
                    .disabled(isRequesting)

                    if let errorMessage = errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(CoachTheme.Palette.ink)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                }
            }

            Spacer(minLength: 20)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onAppear {
            if healthManager.hasPermissions {
                onPermissionGranted()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Onboarding.health)
    }

    private func requestHealthPermissions() {
        isRequesting = true
        errorMessage = nil
        showPermissionDenied = false

        Task {
            do {
                let granted = try await healthManager.requestPermissions()

                await MainActor.run {
                    isRequesting = false

                    if granted {
                        syncHealthData()
                    } else {
                        showPermissionDenied = true
                    }
                }
            } catch {
                await MainActor.run {
                    isRequesting = false
                    errorMessage = "Failed to request Health permissions: \(error.localizedDescription)"
                }
            }
        }
    }

    private func syncHealthData() {
        Task {
            let healthService = HealthService()
            do {
                let profile = try await healthService.fetchProfile()
                await MainActor.run {
                    // Stored profile units are metric (see ProfileUnits).
                    if profile.heightFeet > 0 {
                        userHeight = profile.heightInCm
                    }
                    if profile.weightLbs > 0 {
                        userWeight = profile.weightInKg
                    }
                    if profile.age > 0 {
                        userAge = profile.age
                    }

                    hasSyncedData = true
                }
            } catch {
                await MainActor.run {
                    hasSyncedData = true
                }
            }
        }
    }

    private func formatHeight(_ heightInCm: Double) -> String {
        ProfileUnits.formatHeight(cm: heightInCm)
    }

    private func formatWeight(_ weightInKg: Double) -> String {
        ProfileUnits.formatWeight(kg: weightInKg)
    }
}

#Preview {
    HealthPermissionStepView(
        healthManager: HealthManager(),
        onPermissionGranted: {}
    )
}
