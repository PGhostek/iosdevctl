import XCTest

/// Black-box tests of `device record start` / `stop` against a fake `xcrun` on PATH,
/// so no simulator is needed. Uses the real /tmp bookkeeping files the CLI reads and
/// restores whatever was there.
final class RecordStartStopCLITests: XCTestCase {

    private let stateFiles = ["/tmp/iosdevctl-recording.pid", "/tmp/iosdevctl-recording-path.txt"]
    private var saved: [String: Data] = [:]
    private var tempDir: URL!
    private var video: String { tempDir.appendingPathComponent("demo.mp4").path }

    override func setUpWithError() throws {
        for f in stateFiles { saved[f] = FileManager.default.contents(atPath: f) }
        stateFiles.forEach { try? FileManager.default.removeItem(atPath: $0) }
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("record-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        // Lists one booted device; `recordVideo` needs 2 s after SIGINT to finish the file.
        let fake = tempDir.appendingPathComponent("xcrun")
        try """
        #!/usr/bin/perl
        if ("@ARGV" =~ /list devices/) {
            print '{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-27-0":[{"udid":"FAKE-UDID","name":"Fake","state":"Booted","isAvailable":true}]}}';
            exit 0;
        }
        my $out = $ARGV[-1];
        open(my $f, '>', $out) or do { print STDERR "Cannot write to $out"; exit 1 };
        $SIG{INT} = sub { sleep 2; print $f 'complete video'; close $f; exit 0 };
        alarm 60;
        sleep 1 while 1;
        """.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    }

    override func tearDown() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        p.arguments = ["-9", "-f", tempDir.path]
        try? p.run()
        p.waitUntilExit()
        for f in stateFiles {
            try? FileManager.default.removeItem(atPath: f)
            if let data = saved[f] { FileManager.default.createFile(atPath: f, contents: data) }
        }
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func launch(_ args: [String]) throws -> (Process, Pipe) {
        let p = Process()
        let out = Pipe()
        p.executableURL = URL(fileURLWithPath: iosdevctlBinaryPath)
        p.arguments = args
        p.environment = ProcessInfo.processInfo.environment
            .merging(["PATH": tempDir.path + ":/usr/bin:/bin"]) { $1 }
        p.standardOutput = out
        try p.run()
        return (p, out)
    }

    private func run(_ args: [String]) throws -> [String: Any] {
        let (p, out) = try launch(args)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func test_stop_returnsOnlyWhenTheVideoIsComplete() throws {
        XCTAssertEqual(try run(["device", "record", "start", "--output", video])["status"] as? String, "ok")

        let stopped = try run(["device", "record", "stop"])

        XCTAssertEqual(stopped["status"] as? String, "ok")
        XCTAssertEqual(try String(contentsOfFile: video, encoding: .utf8), "complete video")
        XCTAssertEqual(stopped["size_bytes"] as? Int, "complete video".utf8.count)
    }

    func test_start_reportsFailureWhenRecordingNeverStarted() throws {
        let result = try run(["device", "record", "start", "--output", tempDir.path + "/missing-dir/demo.mp4"])

        XCTAssertEqual(result["code"] as? String, "RECORD_FAILED", "got \(result)")
        XCTAssertTrue((result["message"] as? String ?? "").contains("Cannot write to"))
        for f in stateFiles {
            XCTAssertFalse(FileManager.default.fileExists(atPath: f), "a failed start must leave no \(f) behind")
        }
    }

    func test_secondStart_whileTheFirstIsStillStarting_isRefused() throws {
        let (first, _) = try launch(["device", "record", "start", "--output", video])
        Thread.sleep(forTimeInterval: 0.6)

        let second = try run(["device", "record", "start", "--output", tempDir.path + "/second.mp4"])

        XCTAssertEqual(second["code"] as? String, "RECORDING_ALREADY_IN_PROGRESS", "got \(second)")
        first.waitUntilExit()
        XCTAssertEqual(try run(["device", "record", "stop"])["path"] as? String, video)
    }

    func test_recordingOfAnInterruptedStart_canStillBeStopped() throws {
        let (start, _) = try launch(["device", "record", "start", "--output", video])
        Thread.sleep(forTimeInterval: 0.6)
        kill(start.processIdentifier, SIGKILL)
        start.waitUntilExit()

        XCTAssertEqual(try run(["device", "record", "stop"])["path"] as? String, video)
        XCTAssertEqual(try String(contentsOfFile: video, encoding: .utf8), "complete video")
    }
}
