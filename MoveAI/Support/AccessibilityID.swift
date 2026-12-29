//
//  AccessibilityID.swift
//  MoveAI
//
//  Centralized accessibility identifier constants.
//  Use these in views via .accessibilityIdentifier(AccessibilityID.Screen.element)
//  and in UI tests via the mirrored AID enum in MoveAIUITests/Helpers/AID.swift.
//
//  IMPORTANT: Keep this file in sync with AID.swift (test target mirror).
//  When adding a new identifier here, also add it to AID.swift.
//

import Foundation

enum AccessibilityID {
    // MARK: - Session History
    enum SessionHistory {
        static let root = "SessionHistoryView"
        static let emptyState = "SessionHistoryEmptyState"
        static let list = "SessionHistoryList"
        static let errorState = "SessionHistoryErrorState"
        static let filterButton = "SessionHistory.Filter"       // append ".\(title)"
        static let sessionCard = "SessionHistory.Card"           // append ".\(id)"
        static let tryAgainButton = "SessionHistory.TryAgain"
    }

    // MARK: - Video Review
    enum VideoReview {
        static let root = "VideoReviewLayoutView"
        static let topBar = "VideoReview.TopBar"
        static let closeButton = "VideoReview.Close"
        static let shareButton = "VideoReview.Share"
        static let sessionTitle = "VideoReview.Title"
        static let videoSurface = "VideoReview.VideoSurface"
        static let score = "VideoReview.Score"
        static let fault = "VideoReview.Fault"
        static let cue = "VideoReview.Cue"
        static let playPauseButton = "VideoReview.PlayPause"
        static let timeline = "VideoReview.Timeline"
        static let detailsButton = "VideoReview.Details"
        static let chooseTechnique = "VideoReview.ChooseTechniqueButton"
        static let tryAgain = "VideoReview.TryAgain"
    }

    // MARK: - Review Details
    enum ReviewDetails {
        static let root = "ReviewDetails"
        static let reps = "ReviewDetails.Reps"
        static let personalBest = "ReviewDetails.PersonalBest"
        static let fault = "ReviewDetails.Fault"                 // append ".\(fault id)"
        static let noFaults = "ReviewDetails.NoFaults"
        static let metric = "ReviewDetails.Metric"
        static let notes = "ReviewDetails.Notes"
        static let notesField = "ReviewDetails.Notes.Field"
        static let clip = "ReviewDetails.Clip"
    }

    // MARK: - Home
    enum Home {
        static let root = "HomeView"
        static let movementOption = "Home.Movement"              // append ".\(movement)"
        static let lastClip = "Home.LastClip"
        static let firstClip = "Home.FirstClip"
    }

    // MARK: - Profile
    enum Profile {
        static let root = "ProfileView"
        static let header = "Profile.Header"
        static let healthCard = "Profile.HealthCard"
        static let quickStatsCard = "Profile.QuickStatsCard"
        static let settingsCard = "Profile.SettingsCard"
        static let accountCard = "Profile.AccountCard"
        static let signOutButton = "Profile.SignOutButton"
        static let deleteAccountButton = "Profile.DeleteAccountButton"
    }

    // MARK: - Movement Selection
    enum MovementSelection {
        static let root = "MovementSelectionView"
        static let modePicker = "MovementSelection.ModePicker"
        static let grid = "MovementSelection.Grid"
        static let card = "MovementSelection.Card"               // append ".\(movement)"
    }

    // MARK: - Muay Thai Technique Selection
    enum MuayThai {
        static let root = "MuayThai.TechniqueSelection"
        static let modePicker = "MuayThai.ModePicker"
        static let stancePicker = "MuayThai.StancePicker"
        static let continueButton = "MuayThai.ContinueButton"
        static let techniqueRow = "MuayThai.TechniqueRow"        // append ".\(technique.rawValue)"
    }

    // MARK: - Onboarding
    enum Onboarding {
        static let root = "OnboardingFlow"
        static let progress = "Onboarding.Progress"
        static let welcome = "Onboarding.Welcome"
        static let signIn = "Onboarding.SignIn"
        static let health = "Onboarding.Health"
        static let personalInfo = "Onboarding.PersonalInfo"
    }

    // MARK: - Trends
    enum Trends {
        static let root = "TrendsView"
        static let filterMovement = "Trends.Filter.Movement"     // append ".\(movement)"
        static let headline = "Trends.Headline"
        static let scoreLine = "Trends.ScoreLine"
        static let troubleAreaList = "Trends.TroubleAreaList"
        static let fixCard = "Trends.FixCard"                    // append ".\(issueKind)"
        static let faultDetail = "Trends.FaultDetail"
        static let faultDrills = "Trends.FaultDetail.Drills"
        static let expertCard = "Trends.ExpertCard"              // append ".\(index)"
    }

    // MARK: - Main Tab Bar
    enum MainTabBar {
        static let root = "MainTabBar"
        static let button = "MainTabBar.Button"              // append ".\(tab)"
    }
}
