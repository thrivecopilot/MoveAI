//
//  HealthService.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation
import HealthKit

protocol HealthServiceProtocol {
    func fetchProfile() async throws -> HealthProfile
}

class HealthService: HealthServiceProtocol {
    private let healthStore = HKHealthStore()
    
    func fetchProfile() async throws -> HealthProfile {
        // Check if HealthKit is available
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthServiceError.notAvailable
        }
        
        // authorizationStatus(for:) only reports write access, and this app never
        // writes. HealthKit hides read denials, so ask (a no-op once answered) and
        // treat missing values as "not available" (0) below.
        let typesToRead: Set<HKObjectType> = [
            HKObjectType.quantityType(forIdentifier: .height)!,
            HKObjectType.quantityType(forIdentifier: .bodyMass)!,
            HKObjectType.characteristicType(forIdentifier: .dateOfBirth)!
        ]
        try await healthStore.requestAuthorization(toShare: [], read: typesToRead)
        
        // Fetch height
        let height = try await fetchHeight()
        
        // Fetch weight
        let weight = try await fetchWeight()
        
        // Fetch age
        let age = try await fetchAge()
        
        return HealthProfile(
            heightFeet: height.feet,
            heightInches: height.inches,
            weightLbs: weight,
            age: age
        )
    }
    
    private func fetchHeight() async throws -> (feet: Int, inches: Int) {
        let heightType = HKObjectType.quantityType(forIdentifier: .height)!
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: heightType,
                predicate: nil,
                limit: 1,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                guard let sample = samples?.first as? HKQuantitySample else {
                    // Not available: callers keep the stored value.
                    continuation.resume(returning: (feet: 0, inches: 0))
                    return
                }
                
                // Convert to inches
                let heightInInches = sample.quantity.doubleValue(for: HKUnit.inch())
                let feet = Int(heightInInches / 12)
                let inches = Int(heightInInches.truncatingRemainder(dividingBy: 12))
                
                continuation.resume(returning: (feet: feet, inches: inches))
            }
            
            healthStore.execute(query)
        }
    }
    
    private func fetchWeight() async throws -> Int {
        let weightType = HKObjectType.quantityType(forIdentifier: .bodyMass)!
        
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: weightType,
                predicate: nil,
                limit: 1,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                
                guard let sample = samples?.first as? HKQuantitySample else {
                    // Not available: callers keep the stored value.
                    continuation.resume(returning: 0)
                    return
                }
                
                // Convert to pounds
                let weightInPounds = sample.quantity.doubleValue(for: HKUnit.pound())
                
                continuation.resume(returning: Int(weightInPounds))
            }
            
            healthStore.execute(query)
        }
    }
    
    private func fetchAge() async throws -> Int {
        return try await withCheckedThrowingContinuation { continuation in
            do {
                let dateOfBirthComponents = try healthStore.dateOfBirthComponents()
                
                guard let birthYear = dateOfBirthComponents.year else {
                    // Not available: callers keep the stored value.
                    continuation.resume(returning: 0)
                    return
                }
                
                let currentYear = Calendar.current.component(.year, from: Date())
                let age = currentYear - birthYear
                
                continuation.resume(returning: age)
            } catch {
                // Not available: callers keep the stored value.
                continuation.resume(returning: 0)
            }
        }
    }
}

// MARK: - Demo Service for Simulator
class DemoHealthService: HealthServiceProtocol {
    func fetchProfile() async throws -> HealthProfile {
        // Simulate network delay
        try await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
        
        return HealthProfile.demo
    }
}

// MARK: - Error Types
enum HealthServiceError: LocalizedError {
    case notAvailable
    case permissionsNotGranted
    
    var errorDescription: String? {
        switch self {
        case .notAvailable:
            return "HealthKit is not available on this device"
        case .permissionsNotGranted:
            return "HealthKit permissions not granted"
        }
    }
}
