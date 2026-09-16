//
//  VehicleData.swift
//  PlateTracker
//

import Foundation

struct VehicleData: Codable {
    let plate: String
    let country: String
    let make: String?
    let model: String?
    let version: String?
    let year: Int?
    let color: String?
    let engineSize: String?
    let fuelType: String?
    let doors: Int?
    let horsePower: Double?
    let versionOptions: [String]?
    let doorsOptions: [Int]?
    let co2Emissions: String?
    let fuelConsumptionCombined: String?
    let fuelConsumptionCity: String?
    let fuelConsumptionHighway: String?
    let noiseLevel: String?
    let emissionClass: String?
    let netMaximumPower: String?
    let taxStatus: String?
    let taxDueDate: String?
    let motStatus: String?
    let motExpiryDate: String?
    let firstRegistration: String?
    let powerKw: Double?
    let base7Code: String?
    let base7CodeOptions: [String]?
    let weight: Int?
    let vin: String?
    let engineCode: String?
    let source: String?
    let confidence: Double?
    let immoPin: String?
    let envLabelCode: String?
    let envLabelImageUrl: String?
    let brandLogoUrl: String?
    let bodyClass: String?
    let driveType: String?
    let transmission: String?
    let mileage: Int?
}

struct ApiResponse: Decodable {
    let success: Bool
    let data: VehicleData?
    let error: String?
}

struct RateLimitResponse: Decodable {
    let retryAfterSeconds: Int
}

struct SupportedCountry: Decodable {
    let code: String
    let label: String
    let businessOnly: Bool?
}

struct CountriesResponse: Decodable {
    let success: Bool
    let data: [SupportedCountry]?
}
