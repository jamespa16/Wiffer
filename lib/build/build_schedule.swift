// Which job may start next: a pure state machine. Jobs start in order as soon
// as what they need is done, while there is a free slot and enough memory.
// One that doesn't fit is passed over for later ones that do (the list is
// finite, so it still gets its turn), and one bigger than the whole limit runs
// alone. After a failure nothing new starts; running jobs finish.

struct BuildScheduler {
    private enum State { case waiting, running, done }

    private let needs: [[Int]]
    private let memory: [Int]
    private var state: [State]
    let maxJobs: Int
    let memoryLimit: Int
    private(set) var running = 0
    private(set) var memoryInUse = 0
    /// The most jobs that ever ran at once.
    private(set) var peak = 0
    private(set) var failed: [Int] = []

    /// `needs` may only name earlier jobs; a job that breaks this never runs.
    init(needs: [[Int]], memory: [Int], maxJobs: Int, memoryLimit: Int) {
        self.needs = needs
        self.memory = memory
        self.maxJobs = max(1, maxJobs)
        self.memoryLimit = max(1, memoryLimit)
        state = [State](repeating: .waiting, count: needs.count)
    }

    func isDone(_ i: Int) -> Bool { state[i] == .done }

    /// Every job has run, successfully or not.
    var finished: Bool { state.allSatisfy { $0 == .done } }

    mutating func next() -> Int? {
        guard failed.isEmpty, running < maxJobs else { return nil }
        for i in state.indices where state[i] == .waiting {
            var ready = true
            for n in needs[i] where n < 0 || n >= i || state[n] != .done { ready = false }
            guard ready, running == 0 || memory[i] <= memoryLimit - memoryInUse else { continue }
            state[i] = .running
            running += 1
            memoryInUse += memory[i]
            peak = max(peak, running)
            return i
        }
        return nil
    }

    mutating func finish(_ i: Int, ok: Bool) {
        guard i >= 0, i < state.count, state[i] == .running else { return }
        state[i] = .done
        running -= 1
        memoryInUse -= memory[i]
        if !ok { failed.append(i) }
    }
}
