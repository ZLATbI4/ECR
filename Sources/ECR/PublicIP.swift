import Foundation
import Network

struct PublicIP: Decodable {
  let ip: String
  let country: String?

  var flag: String? {
    guard let country, country.utf8.count == 2,
      country.utf8.allSatisfy({ (65...90).contains($0) }),
      Locale.Region.isoRegions.contains(Locale.Region(country))
    else { return nil }
    return String(String.UnicodeScalarView(country.unicodeScalars.map {
      UnicodeScalar(0x1F1E6 + ($0.value - 65))!
    }))
  }

  static func parse(_ data: Data) -> Self? {
    guard let result = try? JSONDecoder().decode(Self.self, from: data),
      !result.ip.contains("%"), !result.ip.contains("\0"),
      IPv4Address(result.ip) != nil || IPv6Address(result.ip) != nil
    else { return nil }
    return result
  }

  static func lookup() async -> Self? {
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    let request = URLRequest(url: URL(string: "https://api.country.is/")!,
      cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
    guard let (data, response) = try? await session.data(for: request),
      (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
    return parse(data)
  }
}
