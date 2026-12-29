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
        OnboardingPage {
            CoachHeadline(text: headline, detail: detail, size: 64)
            if hasSyncedData {
                VStack(spacing: 0) {
                    if userHeight > 0 { CoachRow(title: "Height", value: ProfileUnits.formatHeight(cm: userHeight)) }
                    if userWeight > 0 { CoachRow(title: "Weight", value: ProfileUnits.formatWeight(kg: userWeight)) }
                    if userAge > 0 { CoachRow(title: "Age", value: "\(userAge)") }
                }
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.body)
                    .foregroundColor(CoachTheme.Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } actions: {
            if hasSyncedData {
                Button("Continue", action: onPermissionGranted)
                    .buttonStyle(CoachPrimaryButtonStyle())
            } else {
                if isRequesting {
                    ProgressView()
                }
                Button(showPermissionDenied ? "Try again" : "Connect Apple Health", action: requestHealthPermissions)
                    .buttonStyle(CoachPrimaryButtonStyle())
                    .disabled(isRequesting)
                Button("Skip for now", action: onPermissionGranted)
                    .buttonStyle(CoachSecondaryButtonStyle())
                    .disabled(isRequesting)
            }
        }
        .onAppear {
            if healthManager.hasPermissions {
                onPermissionGranted()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Onboarding.health)
    }

    private var headline: String {
        if hasSyncedData { return "Got it" }
        return showPermissionDenied ? "No access yet" : "Skip the typing"
    }

    private var detail: String {
        if hasSyncedData {
            return userHeight > 0 || userWeight > 0 || userAge > 0
                ? "You can change these on the next screen."
                : "Apple Health had nothing to share. You can fill it in on the next screen."
        }
        return showPermissionDenied
            ? "You can turn it on later in Settings, under Privacy & Security, then Health."
            : "Apple Health can fill in your height, weight and age."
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
}

#Preview {
    HealthPermissionStepView(
        healthManager: HealthManager(),
        onPermissionGranted: {}
    )
}
