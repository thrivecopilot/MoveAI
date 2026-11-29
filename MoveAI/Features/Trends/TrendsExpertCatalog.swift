import Foundation

struct TrendsExpertResource: Identifiable, Hashable {
    let id: String
    let movement: MovementType
    let creator: String
    let title: String
    let issueAssociation: String
    let url: URL
    let thumbnailToken: String
    let priority: Int
    let issueKinds: Set<MovementIssueKind>
}

enum TrendsExpertCatalog {
    static let resources: [TrendsExpertResource] = {
        [
            // MARK: - Squat
            make(
                id: "squatu-dorsiflexion",
                movement: .squat,
                creator: "Squat University",
                title: "Fix Limited Ankle Dorsiflexion for Deeper Squats",
                issueAssociation: "Depth + Balance",
                url: "https://www.youtube.com/@SquatUniversity",
                thumbnailToken: "figure.strengthtraining.traditional",
                priority: 0,
                issueKinds: [.squatHeelsLift, .squatDepthTooShallow, .squatKneesStayedBack, .squatIncompleteROM]
            ),
            make(
                id: "conor-hip-shift",
                movement: .squat,
                creator: "Conor Harris",
                title: "Hip Shift and Asymmetry Corrective Strategy",
                issueAssociation: "Balance + Knee Tracking",
                url: "https://www.youtube.com/@ConorHarris",
                thumbnailToken: "figure.core.training",
                priority: 1,
                issueKinds: [.squatHipShift, .squatKneeValgus, .squatFootCollapse]
            ),
            make(
                id: "kot-ankle-foot",
                movement: .squat,
                creator: "Knees Over Toes",
                title: "Foot and Ankle Prep for Better Squat Mechanics",
                issueAssociation: "Foot Stability",
                url: "https://www.youtube.com/@TheKneesovertoesguy",
                thumbnailToken: "figure.run",
                priority: 1,
                issueKinds: [.squatFootCollapse, .squatHeelsLift, .squatKneeValgus]
            ),
            make(
                id: "torokhtiy-bracing",
                movement: .squat,
                creator: "Torokhtiy Weightlifting",
                title: "Bracing and Torso Control During Squats",
                issueAssociation: "Torso Control",
                url: "https://www.youtube.com/@Torokhtiy",
                thumbnailToken: "rectangle.compress.vertical",
                priority: 2,
                issueKinds: [.squatForwardLean, .squatBraceLeak, .squatButtWink]
            ),
            make(
                id: "e3-depth",
                movement: .squat,
                creator: "E3 Rehab",
                title: "Consistent Squat Depth: Mobility and Motor Control",
                issueAssociation: "Depth",
                url: "https://www.youtube.com/@E3Rehab",
                thumbnailToken: "figure.mixed.cardio",
                priority: 2,
                issueKinds: [.squatDepthTooShallow, .squatIncompleteROM, .squatDepthInconsistent]
            ),
            make(
                id: "juggernaut-squat-pillars",
                movement: .squat,
                creator: "Juggernaut Training Systems",
                title: "Squat Technique Pillars for Strength Athletes",
                issueAssociation: "Overall Technique",
                url: "https://www.youtube.com/@JuggernautTrainingSystems",
                thumbnailToken: "dumbbell.fill",
                priority: 3,
                issueKinds: [.squatKneeValgus, .squatHeelsLift, .squatForwardLean, .squatHipShift]
            ),

            // MARK: - Muay Thai
            make(
                id: "varga-jab-guard",
                movement: .muayThai,
                creator: "Gabriel Varga",
                title: "Crisp Jab Mechanics & Keeping Your Rear Guard Tight",
                issueAssociation: "Guard + Retraction",
                url: "https://www.youtube.com/@GabrielVargaOfficial",
                thumbnailToken: "figure.kickboxing",
                priority: 0,
                issueKinds: [.muayThaiJabRearHandDropping, .muayThaiJabPoorRetraction, .muayThaiPostureForwardOverBase]
            ),
            make(
                id: "liam-harrison-kick-power",
                movement: .muayThai,
                creator: "Liam Harrison",
                title: "Roundhouse Hip Turnover & Power Mechanics",
                issueAssociation: "Hip Turnover + Balance",
                url: "https://www.youtube.com/@LiamHarrisonTraining",
                thumbnailToken: "figure.martial.arts",
                priority: 1,
                issueKinds: [.muayThaiRoundhouseNoHipTurnover, .muayThaiRoundhouseNoArmCounterbalance, .muayThaiCrossNoHipRotation]
            ),
            make(
                id: "sylvie-muay-thai-balance",
                movement: .muayThai,
                creator: "Sylvie von Duuglas-Ittu",
                title: "Muay Thai Footwork, Stance Balance & Teep Mechanics",
                issueAssociation: "Stance + Footwork",
                url: "https://www.youtube.com/@8limbsUs",
                thumbnailToken: "figure.boxing",
                priority: 1,
                issueKinds: [.muayThaiMovementCrossingFeet, .muayThaiTeepNoKneeChamber, .muayThaiTeepFallingForward, .muayThaiStraightKneeNoHipThrust]
            ),

            // MARK: - Running
            make(
                id: "james-dunne-cadence",
                movement: .running,
                creator: "James Dunne",
                title: "Fix Overstriding & Improve Running Cadence",
                issueAssociation: "Cadence + Overstride",
                url: "https://www.youtube.com/@KineticRevolution",
                thumbnailToken: "figure.run",
                priority: 0,
                issueKinds: [.runningLowCadence, .runningOverstriding, .runningExcessiveVerticalOscillation]
            ),
            make(
                id: "run-experience-posture",
                movement: .running,
                creator: "The Run Experience",
                title: "Tall Running Posture & Efficient Stride Symmetry",
                issueAssociation: "Posture + Symmetry",
                url: "https://www.youtube.com/@TheRunExperience",
                thumbnailToken: "figure.run.circle",
                priority: 1,
                issueKinds: [.runningExcessiveForwardLean, .runningAsymmetricStride, .runningExcessiveVerticalOscillation]
            ),
        ]
        .compactMap { $0 }
    }()

    static func filtered(
        for issue: MovementIssueKind?,
        fallbackIssues: [MovementIssueKind] = [],
        movement: MovementType = .squat
    ) -> [TrendsExpertResource] {
        let movementResources = resources.filter { $0.movement == movement }
        let pool = movementResources.isEmpty ? resources : movementResources
        let issueSet = Set(([issue].compactMap { $0 }) + fallbackIssues)

        let filtered: [TrendsExpertResource]
        if issueSet.isEmpty {
            filtered = pool
        } else {
            filtered = pool.filter { !$0.issueKinds.isDisjoint(with: issueSet) }
        }

        let selected = filtered.isEmpty ? pool : filtered
        return selected.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            return lhs.title < rhs.title
        }
    }

    private static func make(
        id: String,
        movement: MovementType,
        creator: String,
        title: String,
        issueAssociation: String,
        url: String,
        thumbnailToken: String,
        priority: Int,
        issueKinds: Set<MovementIssueKind>
    ) -> TrendsExpertResource? {
        guard let parsedURL = URL(string: url) else { return nil }
        return TrendsExpertResource(
            id: id,
            movement: movement,
            creator: creator,
            title: title,
            issueAssociation: issueAssociation,
            url: parsedURL,
            thumbnailToken: thumbnailToken,
            priority: priority,
            issueKinds: issueKinds
        )
    }
}
