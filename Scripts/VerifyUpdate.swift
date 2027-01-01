import CryptoKit
import Foundation

let args = CommandLine.arguments
guard args.count == 4, let signature = Data(base64Encoded: args[2]),
  let key = Data(base64Encoded: args[3]) else { exit(1) }
let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: key)
let image = try Data(contentsOf: URL(filePath: args[1]), options: .mappedIfSafe)
guard publicKey.isValidSignature(signature, for: image) else {
  print("Sparkle signature does not match the app's public key.")
  exit(1)
}
