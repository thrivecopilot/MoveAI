import Foundation

/// How a measurement reads on screen.
extension FeedbackMetric {
    /// The one measurement worth showing for a fault.
    static func mostUseful(in metrics: [FeedbackMetric]) -> FeedbackMetric? {
        let priority: [FeedbackMetricKind] = [
            .runningCadenceSpm,
            .runningTorsoLeanDegrees,
            .runningVerticalOscillationRatio,
            .runningStrideSymmetryRatio,
            .runningOverstrideRatio,
            .squatTorsoInstabilityDegrees,
            .squatTorsoBiasDegrees,
            .squatBalanceDriftShinLengths
        ]
        for kind in priority {
            if let metric = metrics.first(where: { $0.kind == kind }) {
                return metric
            }
        }
        return metrics.first
    }

    var displayTitle: String {
        let base: String
        switch kind {
        case .squatTorsoBiasDegrees:
            base = "Extra forward lean"
        case .squatTorsoInstabilityDegrees:
            base = "Chest movement"
        case .squatBalanceDriftShinLengths:
            base = "Balance drift"
        case .runningCadenceSpm:
            base = "Cadence"
        case .runningTorsoLeanDegrees:
            base = "Torso lean"
        case .runningVerticalOscillationRatio:
            base = "Bounce"
        case .runningStrideSymmetryRatio:
            base = "Stride symmetry"
        case .runningOverstrideRatio:
            base = "Overstride"
        case .muayThaiRearHandGuardDistanceRatio:
            base = "Rear-hand guard distance"
        case .muayThaiTorsoForwardLeanDegrees:
            base = "Torso forward lean"
        case .muayThaiShoulderGuardGapRatio:
            base = "Shoulder guard gap"
        case .muayThaiJabReturnPathDeviationRatio:
            base = "Jab return path deviation"
        case .muayThaiJabRetractionLagRatio:
            base = "Jab retraction lag"
        case .muayThaiHipRotationDegrees:
            base = "Hip rotation"
        case .muayThaiShoulderRotationDegrees:
            base = "Shoulder rotation"
        case .muayThaiOverreachRatio:
            base = "Overreach"
        case .muayThaiLeadArmArcRatio:
            base = "Lead arm arc"
        case .muayThaiBodyRotationDegrees:
            base = "Body rotation"
        case .muayThaiKneeChamberRatio:
            base = "Knee chamber"
        case .muayThaiKneeDriveForwardRatio:
            base = "Knee drive forward"
        case .muayThaiHipThrustRatio:
            base = "Hip thrust"
        case .muayThaiAnkleCrossRatio:
            base = "Ankle cross ratio"
        default:
            base = kind.rawValue
        }
        if let phase = phase {
            return "\(base) \(Self.label(for: phase))"
        }
        return base
    }

    var displayValue: String {
        switch unit {
        case .degrees:
            return String(format: "%.0f°", value)
        case .shinLengths:
            return String(format: "%.2f shin lengths", value)
        case .percent:
            return String(format: "%.0f%%", value)
        case .ratio:
            return String(format: "%.2f", value)
        case .count:
            return String(format: "%.0f", value)
        case .unknown:
            return String(format: "%.2f", value)
        }
    }

    private static func label(for phase: SquatPhaseType) -> String {
        switch phase {
        case .setup: return "at the start"
        case .descent: return "on the way down"
        case .bottom: return "at the bottom"
        case .ascent: return "on the way up"
        }
    }
}
