//
//  ProfileView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/18/25.
//

import SwiftUI

/// Your training so far, your measurements, and the account.
struct ProfileView: View {
    @EnvironmentObject var sessionManager: SessionManager
    @EnvironmentObject var appleAuthManager: AppleAuthManager
    @AppStorage("userHeight") private var userHeight: Double = 0
    @AppStorage("userWeight") private var userWeight: Double = 0
    @AppStorage("userAge") private var userAge: Int = 0
    @AppStorage("isSignedIn") private var isSignedIn = false
    @AppStorage("hasHealthPermissions") private var hasHealthPermissions = false

    @State private var showingEditProfile = false
    @State private var showingDeleteConfirmation = false
    @State private var isSyncingHealth = false
    @State private var healthSyncStatus: String?

    private var displayName: String {
        if let name = appleAuthManager.currentUser?.displayName, !name.isEmpty, name != "User",
           // Without a name, Apple only gives an email address.
           !name.contains("@") {
            return name
        }
        return "You"
    }

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    CoachHeadline(text: displayName, size: 48)
                        .accessibilityIdentifier(AccessibilityID.Profile.header)
                    training
                    measurements
                    settings
                    account
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .coachStatusBarCover()
            .toolbar(.hidden, for: .navigationBar)
            .coachScreenContainer()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AccessibilityID.Profile.root)
            .storageErrorNotice(sessionManager, isVisible: !showingEditProfile)
        }
        .sheet(isPresented: $showingEditProfile) {
            PersonalInfoStepView(
                buttonTitle: "Save",
                onCancel: { showingEditProfile = false },
                onComplete: {
                    CoachHaptics.success()
                    showingEditProfile = false
                }
            )
            .coachScreenContainer()
            .storageErrorNotice(sessionManager)
        }
    }

    // MARK: - Your training

    private var training: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                number(sessionManager.sessions.count, label: "clips filmed")
                number(sessionsThisWeek(), label: "in the last 7 days")
            }
            if let movement = mostFrequentMovement() {
                Text("Mostly \(movement.displayName)")
                    .font(.body)
                    .foregroundColor(CoachTheme.Palette.muted)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Profile.quickStatsCard)
    }

    private func number(_ value: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .coachDisplay(64)
                .monospacedDigit()
                .foregroundColor(CoachTheme.Palette.ink)
            Text(label)
                .font(.subheadline)
                .foregroundColor(CoachTheme.Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Measurements

    private var measurements: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("Your body")
                Spacer()
                Button("Edit") {
                    CoachHaptics.selection()
                    showingEditProfile = true
                }
                .font(.headline)
                .foregroundColor(CoachTheme.Palette.ink)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .accessibilityIdentifier("Profile.EditBiometricsButton")
            }
            VStack(spacing: 0) {
                CoachRow(title: "Height", value: ProfileUnits.formatHeight(cm: userHeight))
                CoachRow(title: "Weight", value: ProfileUnits.formatWeight(kg: userWeight))
                CoachRow(title: "Age", value: userAge > 0 ? "\(userAge)" : "Not set")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Profile.healthCard)
    }

    // MARK: - Settings

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Settings")
            VStack(spacing: 0) {
                Button(action: syncFromAppleHealth) {
                    CoachRow(title: "Sync Apple Health", detail: healthSyncStatus) {
                        if isSyncingHealth { ProgressView() }
                    }
                }
                .buttonStyle(.plain)
                .disabled(isSyncingHealth)
                CoachRow(title: "App version", value: appVersionText)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Profile.settingsCard)
    }

    private var account: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Account")
            VStack(spacing: 0) {
                Button(action: signOut) { CoachRow(title: "Sign out") }
                    .accessibilityIdentifier(AccessibilityID.Profile.signOutButton)
                Button { showingDeleteConfirmation = true } label: {
                    CoachRow(title: "Delete account and data", color: CoachTheme.Palette.danger)
                }
                .accessibilityIdentifier(AccessibilityID.Profile.deleteAccountButton)
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Profile.accountCard)
        .confirmationDialog(
            "Delete account and all data?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Everything", role: .destructive, action: deleteAccount)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes your sign-in, profile, and every recorded session and video from this device. This cannot be undone.")
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .coachDisplay(26, relativeTo: .title)
            .foregroundColor(CoachTheme.Palette.ink)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Actions

    private func syncFromAppleHealth() {
        isSyncingHealth = true
        healthSyncStatus = nil
        Task {
            let service = HealthService()
            do {
                let profile = try await service.fetchProfile()
                await MainActor.run {
                    if profile.heightFeet > 0 { userHeight = profile.heightInCm }
                    if profile.weightLbs > 0 { userWeight = profile.weightInKg }
                    if profile.age > 0 { userAge = profile.age }
                    isSyncingHealth = false
                    let foundData = profile.heightFeet > 0 || profile.weightLbs > 0 || profile.age > 0
                    if foundData {
                        healthSyncStatus = "Synced just now"
                        CoachHaptics.success()
                    } else {
                        healthSyncStatus = "Nothing found. Check access in the Health app."
                    }
                }
            } catch {
                await MainActor.run {
                    isSyncingHealth = false
                    healthSyncStatus = "Not available. Check access in the Health app."
                }
            }
        }
    }

    private func signOut() {
        appleAuthManager.signOut()
        isSignedIn = false
    }

    private func deleteAccount() {
        sessionManager.deleteAllData()
        userHeight = 0
        userWeight = 0
        userAge = 0
        hasHealthPermissions = false
        appleAuthManager.deleteAccountData()
        isSignedIn = false
    }

    private func sessionsThisWeek() -> Int {
        let calendar = Calendar.current
        let now = Date()
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now

        return sessionManager.sessions.filter { session in
            session.timestamp >= weekAgo
        }.count
    }

    private func mostFrequentMovement() -> MovementType? {
        Dictionary(grouping: sessionManager.sessions, by: \.movementType)
            .max { $0.value.count < $1.value.count }?
            .key
    }
}

#Preview {
    ProfileView()
        .environmentObject(SessionManager())
        .environmentObject(AppleAuthManager())
}
