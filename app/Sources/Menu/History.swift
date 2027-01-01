struct Reading: Identifiable {
    var id = 0
    let rate, slowest, shaders, system, graphics, core, compiler: Double

    var rest: Double { max(system - graphics - core - compiler, 0) }
}

final class History {
    static let length = 120

    private(set) var readings: [Reading] = []
    private var count = 0

    func add(_ reading: Reading) {
        guard reading.rate > 0 || !readings.isEmpty else { return }
        var reading = reading
        reading.id = count
        count += 1
        readings.append(reading)
        readings.removeFirst(max(0, readings.count - Self.length))
    }

    var span: ClosedRange<Int> {
        let last = readings.last?.id ?? 0
        return last - max(readings.count, 30) + 1...last
    }

    func reading(at second: Int?) -> Reading? {
        readings.first { $0.id == second }
    }

    func lowest(of value: KeyPath<Reading, Double>) -> Double {
        readings.map { $0[keyPath: value] }.min() ?? 0
    }

    func highest(of value: KeyPath<Reading, Double>) -> Double {
        readings.map { $0[keyPath: value] }.max() ?? 0
    }

    func sum(of value: KeyPath<Reading, Double>) -> Double {
        readings.reduce(0) { $0 + $1[keyPath: value] }
    }

    func average(of value: KeyPath<Reading, Double>) -> Double {
        sum(of: value) / Double(max(readings.count, 1))
    }

    func median(of value: KeyPath<Reading, Double>, last seconds: Int) -> Double {
        let recent = readings.suffix(seconds).map { $0[keyPath: value] }.sorted()
        return recent.isEmpty ? 0 : recent[recent.count / 2]
    }
}
