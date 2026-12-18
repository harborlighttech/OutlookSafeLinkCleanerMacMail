import Foundation

// Self-test for the rewriting logic. build.sh runs it before building the app.

var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "ok    " : "FAIL  ") + name)
    if !ok { failures += 1 }
}
func text(_ d: Data?) -> String { d.flatMap { String(data: $0, encoding: .isoLatin1) } ?? "<nil>" }

let safe = "https://nam02.safelinks.protection.outlook.com/?url=https%3A%2F%2Fus-east-1.console.aws.amazon.com%2Fcloudwatch%2Fhome%3Fregion%3Dus-east-1%23dashboards%2Fdashboard%2Fdatadocs&data=05%7C02%7Cuser%40example.org%7C00000000000000000000000000000000%7C11111111111111111111111111111111%7C0%7C0%7C639331957139088427%7CUnknown%7CTWFpbGZsb3d8eyJFbXB0eU1hcGkiOnRydWUsIlYiOiIwLjAuMDAwMCIsIlAiOiJXaW4zMiIsIkFOIjoiTWFpbCIsIldUIjoyfQ%3D%3D%7C0%7C%7C%7C&sdata=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA%3D&reserved=0"
let original = "https://us-east-1.console.aws.amazon.com/cloudwatch/home?region=us-east-1#dashboards/dashboard/datadocs"

check("single link", SafeLinkRewriter.originalURL(fromSafeLink: safe) == original)
check("plain text", SafeLinkRewriter.clean("Dashboard<\(safe)> thanks", isHTML: false) == "Dashboard<\(original)> thanks")

let htmlSafe = safe.replacingOccurrences(of: "&", with: "&amp;")
check("html", SafeLinkRewriter.clean("<a href=\"\(htmlSafe)\">x</a>", isHTML: true) == "<a href=\"\(original)\">x</a>")

let amp = "https://eur01.safelinks.protection.outlook.com/?url=https%3A%2F%2Fexample.com%2Fa%3Fx%3D1%26y%3D2%2520z&amp;data=1&amp;reserved=0"
check("html keeps & escaped", SafeLinkRewriter.clean("<a href=\"\(amp)\">", isHTML: true) == "<a href=\"https://example.com/a?x=1&amp;y=2%20z\">")
check("untouched text", SafeLinkRewriter.clean("https://example.com/?url=x", isHTML: false) == nil)

// Quoted-printable round trip
let sample = Array("caf\u{E9} = tab\t\r\nline two with trailing space \r\n".unicodeScalars.map { UInt8($0.value) })
check("qp round trip", SafeLinkRewriter.qpDecode(SafeLinkRewriter.qpEncode(sample + [UInt8](repeating: 0x41, count: 200), crlf: true)) == sample + [UInt8](repeating: 0x41, count: 200))

// A multipart message: quoted-printable plain text, base64 HTML, and an attachment
func qp(_ s: String) -> String {
    String(bytes: SafeLinkRewriter.qpEncode(Array(s.utf8), crlf: true), encoding: .isoLatin1)!
}
let htmlBody = "<html><body><p>Hi \u{2014} <a href=\"\(htmlSafe)\">dashboard</a></p></body></html>\r\n"
let b64 = Data(htmlBody.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
let attachment = "keep this: \(safe)"
let message = [
    "From: a@example.org", "To: b@example.org", "Subject: test", "MIME-Version: 1.0",
    "Content-Type: multipart/mixed; boundary=\"outer\"", "",
    "--outer",
    "Content-Type: multipart/alternative;", "\tboundary=\"inner\"", "",
    "--inner",
    "Content-Type: text/plain; charset=\"utf-8\"", "Content-Transfer-Encoding: quoted-printable", "",
    qp("Hi \u{2014} dashboard<\(safe)>\r\nBye"),
    "--inner",
    "Content-Type: text/html; charset=\"utf-8\"", "Content-Transfer-Encoding: base64", "",
    b64,
    "--inner--", "",
    "--outer",
    "Content-Type: text/plain; name=\"note.txt\"", "Content-Disposition: attachment; filename=\"note.txt\"", "",
    attachment,
    "--outer--", "",
].joined(separator: "\r\n")

let rewritten = SafeLinkRewriter.rewrite(message: Data(message.utf8))
let out = text(rewritten)
check("message changed", rewritten != nil)
check("plain part cleaned", out.contains(qp("Hi \u{2014} dashboard<\(original)>\r\nBye")))
let expectedHTML = htmlBody.replacingOccurrences(of: htmlSafe, with: original)
check("html part cleaned", out.contains(Data(expectedHTML.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])))
check("attachment untouched", out.contains(attachment))
check("structure kept", out.contains("\r\n--inner--\r\n") && out.hasSuffix("--outer--\r\n") && out.hasPrefix("From: a@example.org\r\n"))
check("only attachment link left", out.components(separatedBy: "safelinks.protection").count == 2)
check("second pass is a no-op", rewritten.flatMap { SafeLinkRewriter.rewrite(message: $0) } == nil)

let signed = message.replacingOccurrences(of: "multipart/mixed", with: "multipart/signed")
check("signed mail left alone", SafeLinkRewriter.rewrite(message: Data(signed.utf8)) == nil)
check("plain message without links", SafeLinkRewriter.rewrite(message: Data("Subject: x\r\n\r\nhello\r\n".utf8)) == nil)

let simple = "Subject: x\nContent-Type: text/plain\n\nsee \(safe) now\n"
check("single-part, LF line ends", text(SafeLinkRewriter.rewrite(message: Data(simple.utf8))) == "Subject: x\nContent-Type: text/plain\n\nsee \(original) now\n")

print(failures == 0 ? "All tests passed." : "\(failures) test(s) failed.")
exit(failures == 0 ? 0 : 1)
