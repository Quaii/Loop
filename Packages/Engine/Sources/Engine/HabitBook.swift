import Foundation

/// The questions of the journal in plain English, for files that other apps read and for reading theirs.
public enum HabitBook {
    public static let questions: [(id: String, question: String)] = [
        ("alcohol", "Did you drink any alcohol?"), ("lateMeal", "Did you eat close to bedtime?"), ("lateCaffeine", "Did you have caffeine late in the day?"), ("energyDrink", "Did you have an energy drink?"),
        ("enoughWater", "Did you drink enough water?"), ("sugar", "Did you eat a lot of sugar?"), ("heavyMeal", "Did you have a heavy dinner?"), ("vegetables", "Did you eat fruit and vegetables?"),
        ("screen", "Did you view a screen in bed?"), ("reading", "Did you read before bed?"), ("warmBath", "Did you take a warm bath or shower before bed?"), ("workedLate", "Did you work late?"),
        ("brightEvening", "Did you have bright light in the evening?"), ("sleepSounds", "Did you fall asleep to sounds?"),
        ("ownBed", "Did you sleep in your own bed?"), ("sharedBed", "Did you share your bed?"), ("petInBed", "Did you have a pet in your bed?"), ("noisyNight", "Did you have a noisy night?"),
        ("warmRoom", "Did you have a warm bedroom?"), ("openWindow", "Did you sleep with an open window?"), ("earplugs", "Did you use earplugs?"), ("sleepMask", "Did you use a sleep mask?"),
        ("stretching", "Did you stretch?"), ("walkOutside", "Did you go for a walk?"), ("morningLight", "Did you get daylight in the morning?"), ("lateWorkout", "Did you work out late in the day?"),
        ("sitting", "Did you sit for most of the day?"), ("sauna", "Did you use a sauna?"), ("coldShower", "Did you take a cold shower?"), ("massage", "Did you get a massage?"),
        ("sore", "Did you have sore muscles?"), ("headache", "Did you have a headache?"), ("ill", "Did you feel sick or ill?"),
        ("stress", "Did you feel stressed?"), ("meditation", "Did you meditate?"), ("breathing", "Did you do a breathing exercise?"), ("friends", "Did you spend time with friends?"), ("nature", "Did you spend time in nature?"), ("worries", "Did you have worries on your mind?"),
        ("travel", "Did you travel?"), ("smoking", "Did you smoke or vape?"), ("magnesium", "Did you take magnesium?"), ("melatonin", "Did you take melatonin?"), ("medicine", "Did you take any medicine?"),
    ]
    /// With these a day without them is the good one.
    public static let betterWithout: Set<String> = ["alcohol", "lateMeal", "lateCaffeine", "energyDrink", "sugar", "heavyMeal", "screen", "workedLate", "brightEvening", "lateWorkout", "sitting", "smoking"]
    /// These happen to somebody, so they are no goal and nothing to try out.
    public static let happens: Set<String> = ["ill", "travel", "stress", "sharedBed", "petInBed", "noisyNight", "warmRoom", "sore", "headache", "worries", "melatonin", "medicine", "ownBed"]

    /// A person's own question stays in their words.
    public static func question(_ id: String) -> String { questions.first { $0.id == id }?.question ?? id }
    static func id(_ question: String) -> String? { let q = question.lowercased(); return questions.first { $0.question.lowercased() == q }?.id }
}
