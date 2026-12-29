//
//  VideoAnalysis.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation

enum CameraAngle: String, CaseIterable, Codable {
    case front = "Front"
    case side = "Side"
    case back = "Back"
    case diagonal = "Diagonal"
    
    var description: String {
        switch self {
        case .front: return "Camera positioned in front of the lifter"
        case .side: return "Camera positioned to the side of the lifter"
        case .back: return "Camera positioned behind the lifter"
        case .diagonal: return "Camera positioned at a diagonal angle"
        }
    }
    
    var icon: String {
        switch self {
        case .front: return "camera.fill"
        case .side: return "camera.rotate.fill"
        case .back: return "camera.viewfinder"
        case .diagonal: return "camera.metering.matrix"
        }
    }
}
