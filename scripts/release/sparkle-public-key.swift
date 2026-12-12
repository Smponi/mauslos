// Prints the Sparkle EdDSA public key (base64) that belongs to a private key file exported by `generate_keys -x`.
// The release compares it with the app's SUPublicEDKey: a mismatch would publish an update no installed copy accepts.
// Usage: swift scripts/release/sparkle-public-key.swift <private-key-file>
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 2,
      let text = try? String(contentsOfFile: arguments[1], encoding: .utf8),
      let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      data.count >= 32
else {
    FileHandle.standardError.write(Data("usage: sparkle-public-key.swift <private-key-file>\n".utf8))
    exit(64)
}

// Sparkle stores the 32-byte seed (current format) or seed + public key (legacy 64-byte format); the seed comes first.
do {
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: data.prefix(32))
    print(key.publicKey.rawRepresentation.base64EncodedString())
} catch {
    FileHandle.standardError.write(Data("not an Ed25519 key\n".utf8))
    exit(65)
}
