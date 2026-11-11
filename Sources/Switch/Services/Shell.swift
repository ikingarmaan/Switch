import Foundation

public enum Shell {
    @discardableResult
    public static func run(_ command: String, timeout: TimeInterval = 4.0) -> String {
        let task = Process()
        let pipe = Pipe()
        
        task.standardOutput = pipe
        task.standardError = pipe
        task.arguments = ["-c", command]
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        
        do {
            try task.run()
            
            // Collect output asynchronously to prevent deadlocks and enforce timeout
            var outputData = Data()
            let group = DispatchGroup()
            group.enter()
            
            DispatchQueue.global(qos: .utility).async {
                outputData = pipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            
            let waitResult = group.wait(timeout: .now() + timeout)
            if waitResult == .timedOut {
                if task.isRunning {
                    task.terminate()
                }
                return ""
            }
            
            task.waitUntilExit()
            return String(data: outputData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        } catch {
            return ""
        }
    }
    
    @discardableResult
    public static func runAppleScript(_ script: String, timeout: TimeInterval = 4.0) -> (output: String, success: Bool) {
        var result: (output: String, success: Bool) = ("Timeout", false)
        let group = DispatchGroup()
        group.enter()
        
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            if let appleScript = NSAppleScript(source: script) {
                let output = appleScript.executeAndReturnError(&error)
                if let error = error {
                    let errorMsg = error[NSAppleScript.errorMessage] as? String ?? "Unknown error"
                    result = (errorMsg, false)
                } else {
                    result = (output.stringValue ?? "", true)
                }
            } else {
                result = ("Failed to initialize AppleScript", false)
            }
            group.leave()
        }
        
        let waitResult = group.wait(timeout: .now() + timeout)
        if waitResult == .timedOut {
            return ("AppleScript execution timed out", false)
        }
        return result
    }
}
