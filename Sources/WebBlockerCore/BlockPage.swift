import Foundation

/// HTML page served for blocked sites over plain HTTP.
public enum BlockPage {
    public static func html(host: String?, matchedDomain: String?) -> String {
        let site = escape(matchedDomain ?? host ?? "This site")
        let requested = host.map(escape)
        let detail: String
        if let requested, requested != site {
            detail = "<p class=\"host\">\(requested)</p>"
        } else {
            detail = ""
        }
        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="robots" content="noindex">
        <title>Blocked — WebBlocker</title>
        <style>
          :root { color-scheme: light dark; --bg: #f4f5fb; --card: #ffffff; --text: #1d1d2b; --muted: #6b6f85; --accent: #5b5bd6; }
          @media (prefers-color-scheme: dark) { :root { --bg: #14151c; --card: #1e2029; --text: #f1f2f8; --muted: #a0a4ba; --accent: #8f8ff0; } }
          * { box-sizing: border-box; }
          body { margin: 0; min-height: 100vh; display: grid; place-items: center; background: var(--bg); color: var(--text);
                 font: 16px/1.5 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; padding: 24px; }
          main { max-width: 460px; width: 100%; background: var(--card); border-radius: 20px; padding: 40px 32px; text-align: center;
                 box-shadow: 0 10px 40px rgba(0, 0, 0, .12); }
          .icon { width: 72px; height: 72px; margin: 0 auto 20px; }
          h1 { font-size: 24px; margin: 0 0 8px; letter-spacing: -.01em; }
          .site { color: var(--accent); font-weight: 600; word-break: break-all; }
          .host { margin: 4px 0 0; font-size: 13px; color: var(--muted); word-break: break-all; }
          p { margin: 12px 0 0; color: var(--muted); }
          .footer { margin-top: 28px; font-size: 12px; color: var(--muted); }
        </style>
        </head>
        <body>
        <main>
          <svg class="icon" viewBox="0 0 64 64" aria-hidden="true">
            <path d="M32 4 8 13v17c0 15 10 26 24 30 14-4 24-15 24-30V13L32 4z" fill="#5b5bd6"/>
            <circle cx="32" cy="31" r="11" fill="none" stroke="#fff" stroke-width="4"/>
            <circle cx="32" cy="31" r="3.5" fill="#fff"/>
          </svg>
          <h1>This site is blocked</h1>
          <div class="site">\(site)</div>
          \(detail)
          <p>It is on your WebBlocker block list. Close this tab and get back to what matters.</p>
          <div class="footer">Blocked by WebBlocker</div>
        </main>
        </body>
        </html>
        """
    }

    /// Complete HTTP/1.1 response for a blocked request.
    public static func httpResponse(for request: HTTPRequestHead?, matchedDomain: String?) -> Data {
        let isFavicon = request?.target.hasPrefix("/favicon") == true
        let status = isFavicon ? "404 Not Found" : "403 Forbidden"
        let body = isFavicon ? Data() : Data(html(host: request?.host, matchedDomain: matchedDomain).utf8)
        let includeBody = request?.method.uppercased() != "HEAD"
        let head = [
            "HTTP/1.1 \(status)",
            "Content-Type: text/html; charset=utf-8",
            "Content-Length: \(body.count)",
            "Cache-Control: no-store, no-cache, must-revalidate, max-age=0",
            "Pragma: no-cache",
            "Connection: close",
            "X-Blocked-By: WebBlocker",
            "",
            "",
        ].joined(separator: "\r\n")
        var response = Data(head.utf8)
        if includeBody {
            response.append(body)
        }
        return response
    }

    static func escape(_ text: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": escaped += "&amp;"
            case "<": escaped += "&lt;"
            case ">": escaped += "&gt;"
            case "\"": escaped += "&quot;"
            case "'": escaped += "&#39;"
            default: escaped.append(character)
            }
        }
        return escaped
    }
}
