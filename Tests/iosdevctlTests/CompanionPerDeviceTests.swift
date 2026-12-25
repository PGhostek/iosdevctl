import XCTest
@testable import iosdevctl

/// Two simulators driven at once must each reach their own `idb_companion`.
/// Uses a fake companion that answers every connection with the UDID it serves,
/// so no simulator is needed.
final class CompanionPerDeviceTests: XCTestCase {

    private let deviceA = "AAAAAAAA-0000-4000-8000-\(UUID().uuidString.suffix(12))"
    private let deviceB = "BBBBBBBB-0000-4000-8000-\(UUID().uuidString.suffix(12))"
    private var tempDir: URL!
    private var savedPath = ""

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("companion-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let fake = tempDir.appendingPathComponent("idb_companion")
        try """
        #!/usr/bin/perl
        use IO::Socket::INET;
        my %o = @ARGV;
        my $s = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => $o{'--grpc-port'}, Listen => 5, ReuseAddr => 1) or exit 1;
        alarm 60;
        $SIG{PIPE} = 'IGNORE';
        while (my $c = $s->accept) { print $c $o{'--udid'}; close $c }
        """.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        savedPath = IDBClient.companionPath
        IDBClient.companionPath = fake.path
    }

    override func tearDown() {
        _ = runCommand(["pkill", "-f", tempDir.path])
        IDBClient.companionPath = savedPath
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func udidServed(on port: Int) -> String {
        runCommand(["nc", "-w", "2", "127.0.0.1", "\(port)"]).stdout
    }

    private func startFake(udid: String, port: Int) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: IDBClient.companionPath)
        p.arguments = ["--udid", udid, "--grpc-port", "\(port)"]
        try p.run()
        Thread.sleep(forTimeInterval: 0.7)
    }

    func test_secondSimulator_doesNotTakeOverTheFirstOnesCompanion() throws {
        let portA = try IDBClient.ensureCompanion(udid: deviceA)
        let portB = try IDBClient.ensureCompanion(udid: deviceB)

        XCTAssertEqual(udidServed(on: portA), deviceA, "input meant for A would reach another simulator")
        XCTAssertEqual(udidServed(on: portB), deviceB)
    }

    func test_companionOfAnotherToolForTheSameSimulator_isLeftAlone() throws {
        // `idb` runs its own companion for A, while our port for A is not up yet.
        try startFake(udid: deviceA, port: 19_871)
        _ = try IDBClient.ensureCompanion(udid: deviceB)

        XCTAssertEqual(udidServed(on: try IDBClient.ensureCompanion(udid: deviceA)), deviceA)
        XCTAssertEqual(udidServed(on: 19_871), deviceA, "another tool's companion must survive")
    }

    func test_portClash_replacesOnlyThatCompanion() throws {
        try startFake(udid: deviceB, port: IDBClient.grpcPort(for: deviceA))
        XCTAssertEqual(udidServed(on: try IDBClient.ensureCompanion(udid: deviceA)), deviceA)
    }

    func test_runningCompanion_isReused() throws {
        let port = try IDBClient.ensureCompanion(udid: deviceA)
        let before = runCommand(["pgrep", "-f", tempDir.path]).stdout
        XCTAssertEqual(try IDBClient.ensureCompanion(udid: deviceA), port)
        XCTAssertEqual(runCommand(["pgrep", "-f", tempDir.path]).stdout, before)
    }
}
