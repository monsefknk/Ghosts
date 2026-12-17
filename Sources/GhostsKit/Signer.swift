import Foundation
import Security

/// Who signed a program, read with the Security framework.
public enum Signature: Codable, Sendable, Equatable {
    case apple
    case developer(String)
    case adHoc
    case unsigned
    /// Signed, but the file no longer matches its signature.
    case broken(String)

    public var summary: String {
        switch self {
        case .apple: return "Apple"
        case .developer(let name): return name
        case .adHoc: return "ad-hoc signed"
        case .unsigned: return "unsigned"
        case .broken(let name): return name
        }
    }

    public static func of(_ path: String) -> Signature {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code else { return .unsigned }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dictionary = info as? [String: Any], dictionary[kSecCodeInfoIdentifier as String] != nil else { return .unsigned }
        let certificates = dictionary[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        guard let leaf = certificates.first else { return .adHoc }
        let subject = SecCertificateCopySubjectSummary(leaf) as String? ?? "unknown signer"
        let name = developer(from: subject)
        let valid = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), nil) == errSecSuccess
        if !valid { return .broken(name) }
        // Apple's own software satisfies the requirement "anchor apple"; App Store apps and developers don't.
        var requirement: SecRequirement?
        if SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement) == errSecSuccess, let requirement,
           SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess {
            return .apple
        }
        return .developer(name)
    }

    /// "Developer ID Application: Example Inc. (AB12CD34EF)" → "Example Inc."; Apple's own certificates → "Apple".
    static func developer(from subject: String) -> String {
        if subject.hasSuffix("Software Signing") { return "Apple" }
        if subject.hasPrefix("Apple Mac OS Application Signing") || subject.hasPrefix("Apple iPhone OS Application Signing") { return "App Store" }
        var name = subject
        if let colon = name.range(of: ": ") { name = String(name[colon.upperBound...]) }
        if name.hasSuffix(")"), let open = name.range(of: " (", options: .backwards) { name = String(name[..<open.lowerBound]) }
        return name
    }
}
