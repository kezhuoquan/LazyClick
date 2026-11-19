public struct PointerSample: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct PointerDelta: Equatable, Sendable {
    public var dx: Double
    public var dy: Double

    public init(dx: Double, dy: Double) {
        self.dx = dx
        self.dy = dy
    }

    public static let zero = PointerDelta(dx: 0, dy: 0)
}

public struct PointerTuning: Equatable, Sendable {
    public var speed: Double
    public var deadzone: Double
    public var scale: Double
    public var accelMin: Double
    public var accelMax: Double
    public var accelLow: Double
    public var accelHigh: Double
    public var liftThreshold: Double

    public init(
        speed: Double,
        deadzone: Double,
        scale: Double,
        accelMin: Double,
        accelMax: Double,
        accelLow: Double,
        accelHigh: Double,
        liftThreshold: Double
    ) {
        self.speed = speed
        self.deadzone = deadzone
        self.scale = scale
        self.accelMin = accelMin
        self.accelMax = accelMax
        self.accelLow = accelLow
        self.accelHigh = accelHigh
        self.liftThreshold = liftThreshold
    }

    public static let standard = PointerTuning(
        speed: 1.2,
        deadzone: 0.004,
        scale: 540,
        accelMin: 0.45,
        accelMax: 2.4,
        accelLow: 0.008,
        accelHigh: 0.055,
        liftThreshold: 0.35
    )

    public func withSpeed(_ speed: Double) -> PointerTuning {
        var copy = self
        copy.speed = speed
        return copy
    }
}

public enum PointerStep: Equatable, Sendable {
    /// Movement is below the dead zone. Keep the previous origin so slow motion can accumulate.
    case ignore
    /// A new contact. Adopt the sample as the origin and do not move the pointer.
    case reset
    case move(PointerDelta)
}

public struct PointerMath: Sendable {
    public var tuning: PointerTuning

    public init(tuning: PointerTuning = .standard) {
        self.tuning = tuning
    }

    public func step(from previous: PointerSample, to current: PointerSample) -> PointerStep {
        let dx = current.x - previous.x
        let dy = current.y - previous.y
        let magnitude = (dx * dx + dy * dy).squareRoot()
        if magnitude >= tuning.liftThreshold { return .reset }
        if magnitude < tuning.deadzone { return .ignore }
        let span = max(tuning.accelHigh - tuning.accelLow, 0.0001)
        let t = smoothstep((magnitude - tuning.accelLow) / span)
        let gain = tuning.accelMin + (tuning.accelMax - tuning.accelMin) * t
        let factor = tuning.scale * tuning.speed * gain
        return .move(PointerDelta(dx: dx * factor, dy: -dy * factor))
    }

    private func smoothstep(_ value: Double) -> Double {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }
}
