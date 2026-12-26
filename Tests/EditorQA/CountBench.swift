import AppKit
import Darwin

@main enum CountBench {
    @MainActor static func main() async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let controller = MainViewController()
        let store = controller.textView.textStorage!
        store.setAttributedString(
            NSAttributedString(
                string: String(repeating: "Field notes متن synthetic words here.\n", count: 6_000)))
        let clock = ProcessInfo.processInfo
        var bursts: [Double] = []
        func cpuAndPeak() -> (Double, Int) {
            var u = rusage()
            getrusage(RUSAGE_SELF, &u)
            return (
                Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec)
                    + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6, u.ru_maxrss
            )
        }
        let start = cpuAndPeak().0
        for _ in 0..<4 {
            let time = clock.systemUptime
            for _ in 0..<24 { controller.wordCountBenchRequest() }
            bursts.append(clock.systemUptime - time)
            try? await Task.sleep(nanoseconds: 600_000_000)
            precondition(controller.wordCountBenchResult == "36000 words")
        }
        let final = cpuAndPeak()
        print(
            "UTF16 \(store.length), four 24-request bursts, calling-thread seconds \(bursts), process CPU seconds \(final.0-start), whole-probe peak RSS bytes \(final.1)"
        )
    }
}
