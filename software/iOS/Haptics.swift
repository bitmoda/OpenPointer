import UIKit

enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let readyGen = UIImpactFeedbackGenerator(style: .rigid)
    private static let select = UISelectionFeedbackGenerator()

    static func prepare() {
        soft.prepare()
        light.prepare()
        readyGen.prepare()
        select.prepare()
    }

    static func tick() {
        soft.impactOccurred(intensity: 0.38)
        soft.prepare()
    }

    static func ready() {
        readyGen.impactOccurred(intensity: 0.84)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            readyGen.impactOccurred(intensity: 0.58)
            readyGen.prepare()
        }
    }

    static func tap() {
        light.impactOccurred(intensity: 0.46)
        light.prepare()
    }

    static func change() {
        select.selectionChanged()
        select.prepare()
    }
}
