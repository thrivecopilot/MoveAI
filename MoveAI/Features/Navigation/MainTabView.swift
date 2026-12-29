//
//  MainTabView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/18/25.
//

import SwiftUI

enum MainTab: String, CaseIterable {
    case home
    case history
    case trends
    case profile

    var title: String {
        switch self {
        case .home: return "Train"
        case .history: return "Sessions"
        case .trends: return "Trends"
        case .profile: return "Profile"
        }
    }

    var iconName: String {
        switch self {
        case .home: return "figure.strengthtraining.traditional"
        case .history: return "square.stack"
        case .trends: return "chart.line.uptrend.xyaxis"
        case .profile: return "person"
        }
    }
}

struct MainTabView: View {

    @StateObject private var sessionManager = SessionManager()
    @StateObject private var cameraService = CameraService()
    @State private var selectedTab: MainTab = .home
    @StateObject private var tabBarVisibility = TabBarVisibility()

    var body: some View {
        TabView(selection: $selectedTab) {
            MovementMasteryHomeView(sessionManager: sessionManager, cameraService: cameraService)
                .environmentObject(sessionManager)
                .environmentObject(cameraService)
                .environmentObject(tabBarVisibility)
                .tag(MainTab.home)

            SessionHistoryView(sessionManager: sessionManager, wrapsInNavigationStack: true)
                .environmentObject(sessionManager)
                .environmentObject(tabBarVisibility)
                .tag(MainTab.history)

            TrendsView()
                .environmentObject(sessionManager)
                .environmentObject(tabBarVisibility)
                .tag(MainTab.trends)

            ProfileView()
                .environmentObject(sessionManager)
                .environmentObject(tabBarVisibility)
                .tag(MainTab.profile)
        }
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !tabBarVisibility.isHidden {
                AthleticTabBar(selectedTab: $selectedTab)
            }
        }
    }
}

final class TabBarVisibility: ObservableObject {
    @Published var isHidden: Bool = false
}

private struct AthleticTabBar: View {
    @Binding var selectedTab: MainTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                let isSelected = selectedTab == tab
                Button {
                    guard !isSelected else { return }
                    CoachHaptics.selection()
                    selectedTab = tab
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.iconName)
                            .symbolVariant(isSelected ? .fill : .none)
                            .font(.system(size: 21, weight: isSelected ? .semibold : .regular))
                            .frame(height: 26)
                        Text(tab.title)
                            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                    }
                    .foregroundColor(isSelected ? CoachTheme.Palette.ink : CoachTheme.Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("\(AccessibilityID.MainTabBar.button).\(tab.rawValue)")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.top, 6)
        .padding(.horizontal, 8)
        .background(CoachTheme.Palette.background.ignoresSafeArea(edges: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.MainTabBar.root)
    }
}

#Preview {
    MainTabView()
}
