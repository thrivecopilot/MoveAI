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
        case .home: return "flame.fill"
        case .history: return "play.square.stack.fill"
        case .trends: return "chart.xyaxis.line"
        case .profile: return "person.fill"
        }
    }

    var inactiveIconName: String {
        switch self {
        case .home: return "flame"
        case .history: return "play.square.stack"
        case .trends: return "chart.xyaxis.line"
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
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selectedTab: MainTab

    private var activeColor: Color {
        CoachTheme.Palette.accentForeground(for: colorScheme)
    }

    private var inactiveColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.45) : Color.secondary.opacity(0.75)
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(CoachTheme.Palette.stroke(for: colorScheme))
                .frame(height: 1)

            HStack(spacing: 0) {
                ForEach(MainTab.allCases, id: \.self) { tab in
                    let isSelected = selectedTab == tab
                    Button(action: {
                        guard selectedTab != tab else { return }
                        CoachHaptics.selection()
                        withAnimation(CoachTheme.Motion.quick) {
                            selectedTab = tab
                        }
                    }) {
                        VStack(spacing: 4) {
                            Capsule()
                                .fill(isSelected ? activeColor : Color.clear)
                                .frame(width: 22, height: 2.5)
                                .padding(.bottom, 2)
                                .accessibilityHidden(true)

                            Image(systemName: isSelected ? tab.iconName : tab.inactiveIconName)
                                .font(.system(size: 19, weight: isSelected ? .bold : .medium))
                                .foregroundColor(isSelected ? activeColor : inactiveColor)

                            Text(tab.title.uppercased())
                                .font(.system(size: 9.5, weight: isSelected ? .bold : .semibold))
                                .tracking(0.6)
                                .foregroundColor(isSelected ? activeColor : inactiveColor)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                        .padding(.bottom, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("\(AccessibilityID.MainTabBar.button).\(tab.rawValue)")
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 8)
            .background(CoachTheme.Palette.chromeBackground(for: colorScheme))
        }
        .background(
            CoachTheme.Palette.chromeBackground(for: colorScheme)
                .ignoresSafeArea(edges: .bottom)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.MainTabBar.root)
    }
}

#Preview {
    MainTabView()
        .preferredColorScheme(.dark)
}
