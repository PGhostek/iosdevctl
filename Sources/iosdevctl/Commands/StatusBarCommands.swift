import ArgumentParser
import Foundation

struct StatusBarCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "status-bar",
        abstract: "Override or clear the simulator status bar.",
        subcommands: [
            StatusBarOverride.self,
            StatusBarClear.self
        ]
    )
}

/// Values `simctl status_bar override` accepts. simctl matches them
/// case-sensitively and exits 117 on anything else, so we normalize here.
enum StatusBarValues {
    static let dataNetworks = ["hide", "wifi", "3g", "4g", "lte", "lte-a", "lte+", "5g", "5g+", "5g-uwb", "5g-uc"]
    static let batteryStates = ["charging", "charged", "discharging"]

    /// simctl's --dataNetwork value for user input, or nil if simctl would
    /// reject it. `none` is kept as an alias for simctl's `hide`.
    static func dataNetwork(_ input: String) -> String? {
        let v = input.lowercased()
        if v == "none" { return "hide" }
        return dataNetworks.contains(v) ? v : nil
    }

    static func batteryState(_ input: String) -> String? {
        let v = input.lowercased()
        return batteryStates.contains(v) ? v : nil
    }
}

struct StatusBarOverride: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "override",
        abstract: "Override status bar properties for clean screenshots."
    )

    @Option(name: .long, help: "Device UDID or name.")
    var device: String?

    @Option(name: .long, help: "Time to display (e.g. \"9:41\").")
    var time: String?

    @Option(name: .long, help: "Battery level (0-100).")
    var batteryLevel: Int?

    @Option(name: .long, help: "Battery state (charging, charged, discharging).")
    var batteryState: String?

    @Option(name: .long, help: "Network type (wifi, 3g, 4g, lte, lte-a, lte+, 5g, 5g+, 5g-uwb, 5g-uc, or none/hide).")
    var network: String?

    @Flag(name: .long, help: "Pretty-print JSON output.")
    var pretty: Bool = false

    func run() throws {
        let sim = DeviceResolver.resolve(identifier: device)

        if !sim.isBooted {
            Output.error(
                code: "DEVICE_NOT_BOOTED",
                message: "Device \"\(sim.name)\" (\(sim.udid)) is not booted.",
                suggestion: "Boot it first with: iosdevctl device boot --device \"\(sim.name)\"",
                exitCode: 4
            )
        }

        var args = ["status_bar", sim.udid, "override"]

        if let time = time {
            args += ["--time", time]
        }

        if let batteryLevel = batteryLevel {
            guard batteryLevel >= 0 && batteryLevel <= 100 else {
                Output.error(
                    code: "INVALID_ARGUMENT",
                    message: "Battery level must be between 0 and 100.",
                    suggestion: "Provide a value like --battery-level 85"
                )
            }
            args += ["--batteryLevel", "\(batteryLevel)"]
        }

        if let batteryState = batteryState {
            guard let state = StatusBarValues.batteryState(batteryState) else {
                Output.error(
                    code: "INVALID_ARGUMENT",
                    message: "Battery state must be one of: \(StatusBarValues.batteryStates.joined(separator: ", ")).",
                    suggestion: "Provide a value like --battery-state charging"
                )
            }
            args += ["--batteryState", state]
        }

        if let network = network {
            guard let dataNetwork = StatusBarValues.dataNetwork(network) else {
                Output.error(
                    code: "INVALID_ARGUMENT",
                    message: "Network must be one of: \((StatusBarValues.dataNetworks + ["none"]).joined(separator: ", ")).",
                    suggestion: "Provide a value like --network wifi"
                )
            }
            args += ["--dataNetwork", dataNetwork]
        }

        let result = xcrun(args)
        if !result.succeeded {
            Output.error(
                code: "STATUS_BAR_FAILED",
                message: result.stderr.isEmpty ? "Failed to override status bar." : result.stderr,
                suggestion: "Ensure the simulator is booted."
            )
        }

        var overrides: [String: Any] = [:]
        if let time = time { overrides["time"] = time }
        if let batteryLevel = batteryLevel { overrides["batteryLevel"] = batteryLevel }
        if let batteryState = batteryState { overrides["batteryState"] = batteryState }
        if let network = network { overrides["network"] = network }

        let payload: [String: Any] = [
            "status": "ok",
            "message": "Status bar overridden successfully.",
            "overrides": overrides,
            "device": sim.name,
            "udid": sim.udid
        ]
        Output.success(payload, pretty: pretty)
    }
}

struct StatusBarClear: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "clear",
        abstract: "Clear status bar overrides and restore defaults."
    )

    @Option(name: .long, help: "Device UDID or name.")
    var device: String?

    @Flag(name: .long, help: "Pretty-print JSON output.")
    var pretty: Bool = false

    func run() throws {
        let sim = DeviceResolver.resolve(identifier: device)

        if !sim.isBooted {
            Output.error(
                code: "DEVICE_NOT_BOOTED",
                message: "Device \"\(sim.name)\" (\(sim.udid)) is not booted.",
                suggestion: "Boot it first with: iosdevctl device boot --device \"\(sim.name)\"",
                exitCode: 4
            )
        }

        let result = xcrun(["status_bar", sim.udid, "clear"])
        if !result.succeeded {
            Output.error(
                code: "STATUS_BAR_CLEAR_FAILED",
                message: result.stderr.isEmpty ? "Failed to clear status bar overrides." : result.stderr,
                suggestion: "Ensure the simulator is booted."
            )
        }

        let payload: [String: Any] = [
            "status": "ok",
            "message": "Status bar overrides cleared.",
            "device": sim.name,
            "udid": sim.udid
        ]
        Output.success(payload, pretty: pretty)
    }
}
