// Signs releases, so installed copies only accept disk images made by the
// holder of the private key.
//
//   swift scripts/signing.swift keygen
//   swift scripts/signing.swift public
//   swift scripts/signing.swift sign <file>      (writes <file>.sig)
import CryptoKit
import Foundation

let keyFile = ProcessInfo.processInfo.environment["PU_SIGNING_KEY"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/package-updater/signing.key")

func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func loadKey() -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOf: keyFile, encoding: .utf8),
          let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else {
        stop("No signing key at \(keyFile.path). Restore it from your backup.")
    }
    return key
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "keygen":
    // Replacing the key would strand every installed copy
    guard !FileManager.default.fileExists(atPath: keyFile.path) else { stop("\(keyFile.path) already exists.") }
    let key = Curve25519.Signing.PrivateKey()
    do {
        try FileManager.default.createDirectory(at: keyFile.deletingLastPathComponent(),
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    } catch { stop(error.localizedDescription) }
    guard FileManager.default.createFile(atPath: keyFile.path,
                                         contents: Data((key.rawRepresentation.base64EncodedString() + "\n").utf8),
                                         attributes: [.posixPermissions: 0o600]) else {
        stop("Could not write \(keyFile.path)")
    }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "public":
    print(loadKey().publicKey.rawRepresentation.base64EncodedString())
case "sign" where arguments.count == 2:
    let file = URL(fileURLWithPath: arguments[1])
    do {
        let signature = try loadKey().signature(for: Data(contentsOf: file))
        try Data((signature.base64EncodedString() + "\n").utf8).write(to: file.appendingPathExtension("sig"))
    } catch { stop(error.localizedDescription) }
default:
    stop("Usage: signing.swift keygen | public | sign <file>")
}
