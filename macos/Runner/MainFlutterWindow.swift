import Cocoa
import CloudKit
import CryptoKit
import FlutterMacOS
import Security

class MainFlutterWindow: NSWindow {
  private let chatGPTOAuth = ChatGPTOAuthMac()

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let chatGPTOAuthChannel = FlutterMethodChannel(
      name: "chatgpt_oauth",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    chatGPTOAuthChannel.setMethodCallHandler { [chatGPTOAuth] call, result in
      chatGPTOAuth.handle(call, result: result)
    }

    let channel = FlutterMethodChannel(name: "cloud_sync", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any],
            let containerId = args["containerId"] as? String else {
        result(FlutterError(code: "bad_args", message: "Missing containerId", details: nil))
        return
      }

      let handler = CloudSyncHandler(containerId: containerId)

      switch call.method {
      case "pushChanges":
        let records = args["records"] as? [[String: Any]] ?? []
        handler.pushChanges(records: records) { outcome in
          DispatchQueue.main.async {
            switch outcome {
            case .success:
              result(true)
            case .failure(let error):
              result(Self.cloudFlutterError(error, fallbackCode: "push_failed"))
            }
          }
        }
      case "fetchChanges":
        let sinceMillis = args["since"] as? Int ?? 0
        let sinceDate = Date(timeIntervalSince1970: Double(sinceMillis) / 1000.0)
        handler.fetchChanges(since: sinceDate) { outcome in
          DispatchQueue.main.async {
            switch outcome {
            case .success(let records):
              result(records)
            case .failure(let error):
              result(Self.cloudFlutterError(error, fallbackCode: "fetch_failed"))
              }
            }
          }
      case "pushSettings":
        let settings = args["settings"] as? [String: Any] ?? [:]
        handler.pushSettings(settings: settings) { outcome in
          DispatchQueue.main.async {
            switch outcome {
            case .success:
              result(true)
            case .failure(let error):
              result(Self.cloudFlutterError(error, fallbackCode: "push_settings_failed"))
            }
          }
        }
      case "fetchSettings":
        handler.fetchSettings { outcome in
          DispatchQueue.main.async {
            switch outcome {
            case .success(let settings):
              result(settings)
            case .failure(let error):
              result(Self.cloudFlutterError(error, fallbackCode: "fetch_settings_failed"))
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }

  private static func cloudFlutterError(_ error: Error, fallbackCode: String) -> FlutterError {
    if let ckError = error as? CKError {
      let mappedCode: String
      switch ckError.code {
      case .notAuthenticated:
        mappedCode = "icloud_not_signed_in"
      case .permissionFailure, .missingEntitlement:
        mappedCode = "icloud_permission_denied"
      case .quotaExceeded:
        mappedCode = "quota_exceeded"
      case .networkUnavailable, .networkFailure:
        mappedCode = "network_unavailable"
      case .serviceUnavailable, .requestRateLimited, .zoneBusy:
        mappedCode = "server_error"
      default:
        mappedCode = "sync_failed"
      }
      return FlutterError(
        code: mappedCode,
        message: error.localizedDescription,
        details: ["fallbackCode": fallbackCode, "ckErrorCode": ckError.code.rawValue]
      )
    }

    return FlutterError(
      code: "sync_failed",
      message: error.localizedDescription,
      details: ["fallbackCode": fallbackCode]
    )
  }
}

private final class ChatGPTOAuthMac {
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(true)
    case "openAuthorize":
      openAuthorize(call.arguments as? [String: String], result: result)
    case "closeAuthorize":
      NSApp.activate(ignoringOtherApps: true)
      result(nil)
    case "createProofKey":
      createProofKey(result)
    case "verifyIdTokenSignature":
      result(Self.verifySignature(call.arguments as? [String: FlutterStandardTypedData]))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func openAuthorize(_ arguments: [String: String]?, result: @escaping FlutterResult) {
    guard let urlString = arguments?["url"], let url = URL(string: urlString),
          url.scheme == "https", url.host == "auth.openai.com",
          url.path == "/api/accounts/authorize", url.port == nil,
          url.user == nil, url.password == nil, url.fragment == nil else {
      result(FlutterError(code: "invalid_configuration", message: nil, details: nil))
      return
    }
    if NSWorkspace.shared.open(url) {
      result("opened")
    } else {
      result(FlutterError(code: "presentation_unavailable", message: nil, details: nil))
    }
  }

  private func createProofKey(_ result: FlutterResult) {
    var bytes = Data(count: 32)
    let status = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
      guard let address = buffer.baseAddress else { return errSecParam }
      return SecRandomCopyBytes(kSecRandomDefault, buffer.count, address)
    }
    guard status == errSecSuccess else {
      result(FlutterError(code: "random_failed", message: nil, details: nil))
      return
    }
    let verifier = Self.base64URL(bytes)
    let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    result(["verifier": verifier, "challenge": challenge])
  }

  private static func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  private static func verifySignature(_ arguments: [String: FlutterStandardTypedData]?) -> Bool {
    guard let modulus = arguments?["modulus"]?.data, (256...1024).contains(modulus.count),
          let exponent = arguments?["exponent"]?.data, (1...8).contains(exponent.count),
          let message = arguments?["message"]?.data, !message.isEmpty,
          let signature = arguments?["signature"]?.data, signature.count == modulus.count
    else { return false }

    let publicKey = derValue(0x30, derInteger(modulus) + derInteger(exponent))
    let attributes = [
      kSecAttrKeyType: kSecAttrKeyTypeRSA,
      kSecAttrKeyClass: kSecAttrKeyClassPublic,
    ] as CFDictionary
    guard let key = SecKeyCreateWithData(publicKey as CFData, attributes, nil) else {
      return false
    }
    return SecKeyVerifySignature(
      key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, nil
    )
  }

  private static func derInteger(_ integer: Data) -> Data {
    let magnitude = Data(integer.drop(while: { $0 == 0 }))
    if let first = magnitude.first, first < 0x80 {
      return derValue(0x02, magnitude)
    }
    return derValue(0x02, Data([0]) + magnitude)
  }

  private static func derValue(_ tag: UInt8, _ value: Data) -> Data {
    var encoded = Data([tag])
    if value.count < 0x80 {
      encoded.append(UInt8(value.count))
    } else {
      var size = value.count
      var length = [UInt8]()
      while size > 0 {
        length.append(UInt8(truncatingIfNeeded: size))
        size >>= 8
      }
      encoded.append(0x80 | UInt8(length.count))
      encoded.append(contentsOf: length.reversed())
    }
    encoded.append(value)
    return encoded
  }
}
