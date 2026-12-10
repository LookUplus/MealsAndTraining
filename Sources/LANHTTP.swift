import Foundation

enum LANHTTP {
    static let maximumHeaderSize = 8192
    static let endOfHeader = Data([13, 10, 13, 10])

    struct Response {
        let status: String
        let body: String
        var isHTML = false
        var headersOnly = false

        var data: Data {
            var headers = [
                "HTTP/1.1 \(status)",
                "Content-Type: \(isHTML ? "text/html" : "text/plain"); charset=utf-8",
                "Connection: close",
                "Cache-Control: no-store",
                "Referrer-Policy: no-referrer",
                "X-Content-Type-Options: nosniff",
                "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'"
            ]
            // A dynamic HEAD response can omit the length without building the day's menu.
            if !headersOnly || !isHTML { headers.append("Content-Length: \(body.utf8.count)") }
            if status == "405 Method Not Allowed" { headers.append("Allow: GET, HEAD") }
            let head = headers.joined(separator: "\r\n") + "\r\n\r\n"
            return Data((head + (headersOnly ? "" : body)).utf8)
        }
    }

    static let tooLarge = Response(status: "431 Request Header Fields Too Large", body: "请求头过长。")

    static func response(to header: Data, path: String, host: String, page: (PlanDay?) -> String) -> Response {
        let badRequest = Response(status: "400 Bad Request", body: "请求格式有误。")
        guard let text = String(data: header, encoding: .utf8) else { return badRequest }
        let lines = text.components(separatedBy: "\r\n")
        let fields = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard fields.count == 3, fields[2] == "HTTP/1.1" || fields[2] == "HTTP/1.0" else { return badRequest }

        let isHead = fields[0] == "HEAD"
        let target = fields[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let hostHeaders = lines.dropFirst().filter { $0.lowercased().hasPrefix("host:") }
        guard hostHeaders.count == 1,
              hostHeaders[0].dropFirst(5).trimmingCharacters(in: .whitespaces) == host,
              let requestPath = target.first, requestPath == path else {
            return Response(status: "404 Not Found", body: "请从 Mac App 打开当前的局域网链接。", headersOnly: isHead)
        }
        guard fields[0] == "GET" || isHead else {
            return Response(status: "405 Method Not Allowed", body: "此页面仅供查看。")
        }

        var day: PlanDay?
        if target.count == 2 {
            let query = target[1]
            let key = String(query.dropFirst(5))
            guard query.hasPrefix("date="), key.utf8.count == 10,
                  let parsed = PlanDay(key: key), parsed.key == key else {
                return Response(status: "400 Bad Request", body: "请选择有效日期。", headersOnly: isHead)
            }
            day = parsed
        }
        return Response(status: "200 OK", body: isHead ? "" : page(day), isHTML: true, headersOnly: isHead)
    }
}
