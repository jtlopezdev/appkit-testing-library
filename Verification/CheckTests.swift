import Foundation

@main
enum CheckTests {
    static func main() {
        do {
            let args = CommandLine.arguments
            guard args.count == 5 else {
                FileHandle.standardError.write(Data("Use Verification/test.sh to run checked tests.\n".utf8))
                exit(2)
            }
            let count = try RunCompletion.verify(
                discovery: String(contentsOfFile: args[1], encoding: .utf8),
                events: String(contentsOfFile: args[2], encoding: .utf8),
                console: String(contentsOfFile: args[3], encoding: .utf8),
                filter: args[4])
            print("VERIFIED  Completed \(count) of \(count) selected tests.")
        } catch {
            FileHandle.standardError.write(Data("Could not verify test completion. \(error)\n".utf8))
            exit(1)
        }
    }
}
