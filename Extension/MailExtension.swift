import Foundation
import MailKit

/// Entry point that Mail loads (named in Info.plist as NSExtensionPrincipalClass).
class MailExtension: NSObject, MEExtension {
    func handlerForMessageSecurity() -> MEMessageSecurityHandler {
        return SafeLinkHandler.shared
    }
}

/// Mail offers "message security" extensions the raw message before showing it,
/// and displays whatever they hand back. That hook is used here to swap Safe
/// Links for the original addresses. Nothing is signed, encrypted or sent anywhere.
class SafeLinkHandler: NSObject, MEMessageSecurityHandler {

    static let shared = SafeLinkHandler()

    // MARK: Incoming mail

    func decodedMessage(forMessageData data: Data) -> MEDecodedMessage? {
        guard let cleaned = SafeLinkRewriter.rewrite(message: data) else {
            return nil // no Safe Links: let Mail show the message untouched
        }
        let info = MEMessageSecurityInformation(signers: [], isEncrypted: false, signingError: nil, encryptionError: nil)
        return MEDecodedMessage(data: cleaned, securityInformation: info, context: nil)
    }

    // MARK: Outgoing mail (not used)

    func getEncodingStatus(for message: MEMessage,
                           composeContext: MEComposeContext,
                           completionHandler: @escaping (MEOutgoingMessageEncodingStatus) -> Void) {
        completionHandler(MEOutgoingMessageEncodingStatus(canSign: false,
                                                          canEncrypt: false,
                                                          securityError: nil,
                                                          addressesFailingEncryption: []))
    }

    func encode(_ message: MEMessage,
                composeContext: MEComposeContext,
                completionHandler: @escaping (MEMessageEncodingResult) -> Void) {
        completionHandler(MEMessageEncodingResult(encodedMessage: nil, signingError: nil, encryptionError: nil))
    }

    // MARK: UI hooks (not used)

    func extensionViewController(signers messageSigners: [MEMessageSigner]) -> MEExtensionViewController? {
        return nil
    }

    func extensionViewController(messageContext context: Data) -> MEExtensionViewController? {
        return nil
    }

    func primaryActionClicked(forMessageContext context: Data,
                              completionHandler: @escaping (MEExtensionViewController?) -> Void) {
        completionHandler(nil)
    }
}
