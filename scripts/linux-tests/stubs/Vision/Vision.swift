@_exported import CoreGraphics

public class VNHumanBodyPoseObservation {
    public enum JointName: Hashable, Sendable {
        case nose, leftEye, rightEye, leftEar, rightEar, neck
        case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
        case leftHip, rightHip, root, leftKnee, rightKnee, leftAnkle, rightAnkle
    }
}
