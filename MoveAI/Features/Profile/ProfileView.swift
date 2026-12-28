//
//  ProfileView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/18/25.
//

import SwiftUI

struct ProfileView: View {
    @Environment(\.colorScheme) private var colorScheme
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
        if let name = appleAuthManager.currentUser?.displayName, !name.isEmpty, name != "User" {
            return name
        }
        return "Your Profile"
    }

    private var averageScoreText: String {
        let scores = sessionManager.sessions.compactMap(\.score)
        guard !scores.isEmpty else { return "--" }
        let avg = scores.reduce(0, +) / Double(scores.count)
        return "\(Int(avg.rounded()))"
    }

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: CoachTheme.Surfaces.sectionSpacing) {
                    athleteHeaderCard
                    biometricsCard
                    quickStatsCard
                    settingsCard
                    accountCard

                    Spacer(minLength: CoachTheme.Surfaces.sectionSpacing)
                }
                .padding(.horizontal, CoachTheme.Surfaces.screenHorizontalPadding)
                .padding(.vertical, CoachTheme.Surfaces.screenVerticalPadding)
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.large)
            .coachNavigationChrome()
            .coachScreenContainer()
            .accessibilityIdentifier(AccessibilityID.Profile.root)
            .sheet(isPresented: $showingEditProfile) {
                NavigationStack {
                    PersonalInfoStepView(onComplete: {
                        CoachHaptics.success()
                        showingEditProfile = false
                    })
                    .navigationTitle("Edit Profile")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cancel") {
                                showingEditProfile = false
                            }
                        }
                    }
                    .coachNavigationChrome()
                    .coachScreenContainer()
                }
            }
        }
    }

    private var athleteHeaderCard: some View {
        CoachCard(elevated: true) {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(CoachTheme.Palette.accent.opacity(0.16))
                        .frame(width: 64, height: 64)
                    Circle()
                        .stroke(CoachTheme.Palette.accent.opacity(0.45), lineWidth: 1.5)
                        .frame(width: 64, height: 64)
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                }

                VStack(alignment: .leading, spacing: 4) {
                    CoachEyebrow(text: "Athlete Profile", color: CoachTheme.Palette.accentForeground(for: colorScheme))

                    Text(displayName)
                        .font(CoachTheme.Typography.cardTitle)

                    Text("\(sessionManager.sessions.count) sessions · Avg score \(averageScoreText)")
                        .font(CoachTheme.Typography.meta)
                        .foregroundColor(.secondary)
                }

                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Profile.header)
    }

    private var biometricsCard: some View {
        CoachCard {
            VStack(alignment: .leading, spacing: CoachTheme.Surfaces.groupSpacing) {
                HStack {
                    CoachSectionHeader(icon: "heart.fill", title: "Biometrics", tint: CoachTheme.Palette.danger)
                    Button("Edit") {
                        CoachHaptics.selection()
                        showingEditProfile = true
                    }
                    .font(CoachTheme.Typography.meta.weight(.semibold))
                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                    .accessibilityIdentifier("Profile.EditBiometricsButton")
                }

                HStack(spacing: 10) {
                    BiometricTile(label: "HEIGHT", value: formatHeight(userHeight))
                    BiometricTile(label: "WEIGHT", value: formatWeight(userWeight))
                    BiometricTile(label: "AGE", value: userAge > 0 ? "\(userAge) yr" : "Not set")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Profile.healthCard)
    }

    private var quickStatsCard: some View {
        CoachCard {
            VStack(alignment: .leading, spacing: CoachTheme.Surfaces.groupSpacing) {
                CoachSectionHeader(icon: "chart.bar.fill", title: "Telemetry Summary", tint: CoachTheme.Palette.success)

                VStack(spacing: 10) {
                    ProfileInfoRow(
                        icon: "video.fill",
                        title: "Total Sessions",
                        value: "\(sessionManager.sessions.count)"
                    )

                    ProfileInfoRow(
                        icon: "flame.fill",
                        title: "This Week",
                        value: "\(sessionsThisWeek()) sessions"
                    )

                    ProfileInfoRow(
                        icon: "trophy.fill",
                        title: "Primary Movement",
                        value: mostFrequentMovement()
                    )
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Profile.quickStatsCard)
    }

    private var settingsCard: some View {
        CoachCard {
            VStack(alignment: .leading, spacing: CoachTheme.Surfaces.groupSpacing) {
                CoachSectionHeader(icon: "gearshape.fill", title: "Settings", tint: .secondary)

                VStack(spacing: 0) {
                    SettingsRow(
                        icon: "pencil",
                        title: "Edit Profile",
                        action: {
                            CoachHaptics.selection()
                            showingEditProfile = true
                        }
                    )
                    .accessibilityIdentifier("Profile.EditProfileRow")

                    Divider()
                        .overlay(CoachTheme.Palette.stroke(for: colorScheme))

                    Button(action: syncFromAppleHealth) {
                        HStack {
                            Image(systemName: "heart.text.square")
                                .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                                .frame(width: 22)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sync Apple Health")
                                    .font(CoachTheme.Typography.body)
                                    .foregroundColor(.primary)
                                if let healthSyncStatus {
                                    Text(healthSyncStatus)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }

                            Spacer()

                            if isSyncingHealth {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, CoachTheme.Surfaces.rowVerticalPadding)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSyncingHealth)

                    Divider()
                        .overlay(CoachTheme.Palette.stroke(for: colorScheme))

                    HStack {
                        Image(systemName: "info.circle")
                            .foregroundColor(.secondary)
                            .frame(width: 22)

                        Text("App Version")
                            .font(CoachTheme.Typography.body)
                            .foregroundColor(.primary)

                        Spacer()

                        Text(appVersionText)
                            .font(CoachTheme.Typography.meta)
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, CoachTheme.Surfaces.rowVerticalPadding)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Profile.settingsCard)
    }

    private var accountCard: some View {
        CoachCard {
            VStack(alignment: .leading, spacing: CoachTheme.Surfaces.groupSpacing) {
                CoachSectionHeader(icon: "person.crop.circle.badge.checkmark", title: "Account", tint: CoachTheme.Palette.accentForeground(for: colorScheme))

                VStack(spacing: 0) {
                    SettingsRow(
                        icon: "rectangle.portrait.and.arrow.right",
                        title: "Sign Out",
                        action: signOut
                    )
                    .accessibilityIdentifier(AccessibilityID.Profile.signOutButton)

                    Divider()
                        .overlay(CoachTheme.Palette.stroke(for: colorScheme))

                    Button(action: { showingDeleteConfirmation = true }) {
                        HStack {
                            Image(systemName: "trash")
                                .foregroundColor(CoachTheme.Palette.danger)
                                .frame(width: 22)

                            Text("Delete Account & Data")
                                .font(CoachTheme.Typography.body)
                                .foregroundColor(CoachTheme.Palette.danger)

                            Spacer()
                        }
                        .padding(.vertical, CoachTheme.Surfaces.rowVerticalPadding)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(AccessibilityID.Profile.deleteAccountButton)
                }
            }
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
                        healthSyncStatus = "No data found — check Health permissions"
                    }
                }
            } catch {
                await MainActor.run {
                    isSyncingHealth = false
                    healthSyncStatus = "Unavailable — check Health permissions"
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
        appleAuthManager.signOut()
        isSignedIn = false
    }

    private func formatHeight(_ heightInCm: Double) -> String {
        ProfileUnits.formatHeight(cm: heightInCm)
    }

    private func formatWeight(_ weightInKg: Double) -> String {
        ProfileUnits.formatWeight(kg: weightInKg)
    }

    private func sessionsThisWeek() -> Int {
        let calendar = Calendar.current
        let now = Date()
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now

        return sessionManager.sessions.filter { session in
            session.timestamp >= weekAgo
        }.count
    }

    private func mostFrequentMovement() -> String {
        let movements = sessionManager.sessions.map { $0.movementType }
        let counts = Dictionary(grouping: movements, by: { $0 }).mapValues { $0.count }

        if let mostFrequent = counts.max(by: { $0.value < $1.value }) {
            return mostFrequent.key.displayName
        }
        return "None yet"
    }
}

private struct BiometricTile: View {
    @Environment(\.colorScheme) private var colorScheme

    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoachEyebrow(text: label)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ProfileInfoRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let icon: String
    let title: String
    let value: String

    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                .frame(width: 22)

            Text(title)
                .font(CoachTheme.Typography.body)
                .foregroundColor(.secondary)

            Spacer()

            Text(value)
                .font(CoachTheme.Typography.subtitle)
                .monospacedDigit()
        }
    }
}

struct SettingsRow: View {
    @Environment(\.colorScheme) private var colorScheme

    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                    .frame(width: 22)

                Text(title)
                    .font(CoachTheme.Typography.body)
                    .foregroundColor(.primary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .padding(.vertical, CoachTheme.Surfaces.rowVerticalPadding)
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    ProfileView()
        .environmentObject(SessionManager())
        .environmentObject(AppleAuthManager())
        .preferredColorScheme(.dark)
}
