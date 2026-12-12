import Foundation

enum EnergyEquation: String, Codable, CaseIterable, Identifiable {
    case female, male

    var id: Self { self }
    var title: String { self == .female ? "女性公式" : "男性公式" }
    var offset: Double { self == .female ? -161 : 5 }
}

enum ActivityLevel: String, Codable, CaseIterable, Identifiable {
    case light, moderate, active

    var id: Self { self }
    var title: String {
        switch self {
        case .light: "以久坐为主"
        case .moderate: "经常走动或每周运动"
        case .active: "日常体力活动较多"
        }
    }
    var multiplier: Double {
        switch self {
        case .light: 1.4
        case .moderate: 1.6
        case .active: 1.8
        }
    }
}

enum NutritionGoal: String, Codable, CaseIterable, Identifiable {
    case lose, maintain, gain

    var id: Self { self }
    var title: String {
        switch self {
        case .lose: "减重"
        case .maintain: "维持"
        case .gain: "增重"
        }
    }
}

struct MealTargets: Equatable, Codable {
    static let caloriesRange = 1500...2800
    let calories: Int
    let proteinGrams: Int

    var summary: String { "每日约 \(calories) 大卡 · 蛋白质至少 \(proteinGrams) 克" }
}

struct NutritionProfile: Codable, Equatable {
    let age: Int
    let heightCM: Double
    let weightKG: Double
    let goalWeightKG: Double?
    let equation: EnergyEquation
    let activity: ActivityLevel
    let goal: NutritionGoal

    func targets() throws -> MealTargets {
        guard (20...78).contains(age), (130...220).contains(heightCM), (40...210).contains(weightKG) else {
            throw NutritionProfileError.measurements
        }

        let heightInMeters = heightCM / 100
        let minimumWeight = 18.5 * heightInMeters * heightInMeters
        guard weightKG >= minimumWeight else { throw NutritionProfileError.lowWeight }
        if goal != .maintain {
            guard let goalWeightKG, (40...210).contains(goalWeightKG), goalWeightKG >= minimumWeight else {
                throw NutritionProfileError.goalWeight
            }
            guard goal == .lose ? goalWeightKG < weightKG : goalWeightKG > weightKG else {
                throw NutritionProfileError.goalDirection
            }
        }

        // The Mifflin–St Jeor estimate uses current weight, height, and age.
        let restingEnergy = 10 * weightKG + 6.25 * heightCM - 5 * Double(age) + equation.offset
        let maintenance = restingEnergy * activity.multiplier
        let estimate: Double
        switch goal {
        case .lose:
            let deficit = min(400, maintenance * 0.15, maintenance - Double(MealTargets.caloriesRange.lowerBound))
            guard deficit >= 100 else { throw NutritionProfileError.energyRange }
            estimate = maintenance - deficit
        case .maintain:
            estimate = maintenance
        case .gain:
            estimate = maintenance + 300
        }

        let calories = Int((estimate / 25).rounded()) * 25
        guard MealTargets.caloriesRange.contains(calories) else { throw NutritionProfileError.energyRange }
        let proteinGrams = Int(ceil(max(0.8 * weightKG, Double(calories) * 0.16 / 4)))
        return MealTargets(calories: calories, proteinGrams: proteinGrams)
    }
}

enum NutritionProfileError: LocalizedError {
    case measurements, lowWeight, goalWeight, goalDirection, energyRange, menuUnavailable

    var errorDescription: String? {
        switch self {
        case .measurements:
            "请输入 20–78 岁、130–220 厘米和 40–210 公斤范围内的数值。"
        case .lowWeight:
            "当前体重低于本功能适用范围，建议先由专业人员评估饮食目标。"
        case .goalWeight:
            "请填写 40–210 公斤内、且对应 BMI 至少 18.5 的目标体重。"
        case .goalDirection:
            "请核对目标体重和目标方向。减重时目标应低于当前体重，增重时应高于当前体重。"
        case .energyRange:
            "这组资料的能量估算超出内建食谱可覆盖的范围，暂时无法生成个性化餐单。"
        case .menuUnavailable:
            "现有食谱暂时无法同时满足这组能量和蛋白质目标。"
        }
    }
}
