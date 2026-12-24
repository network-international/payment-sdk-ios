//
//  HttpClient.swift
//  NISdk
//
//  Created by Johnny Peter on 09/08/19.
//  Copyright © 2019 Network International. All rights reserved.
//

import Foundation
import os.log
import UIKit

public enum HTTPClientErrors: Error {
    case missingUrl
}

public typealias HttpResponseCallback = (Data?, URLResponse?, Error?) -> Void

public class HTTPClient {
    let session: URLSession
    let request: NSMutableURLRequest

    public init?(url: String) {
        if let url = URL(string: url) {
            self.session = URLSession(configuration: URLSessionConfiguration.default)
            self.request = NSMutableURLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 60.0)
            self.request.httpMethod = "GET" // default value
        } else {
            os_log("[NISdk] HTTPClient init failed — invalid URL: %{public}@", log: NISdkLogger.network, type: .error, url)
            return nil
        }
    }

    public func withMethod(method: String) -> HTTPClient {
        request.httpMethod = method
        return self
    }

    public func withHeaders(headers: [String: String]) -> HTTPClient {
        for(key, value) in headers {
            request.addValue(value, forHTTPHeaderField: key)
        }
        request.addValue("iOS pay page \(UIDevice().name) \(UIDevice().systemName)-\(UIDevice().systemVersion) - SDK -\(NISdk.sharedInstance.version)", forHTTPHeaderField: "User-Agent")
        request.addValue(NISdk.sharedInstance.platform.headerValue, forHTTPHeaderField: "X-NI-Platform")
        return self
    }

    public func withBodyData(data: Data) -> HTTPClient {
        request.httpBody = data
        return self
    }

    public func withBodyData(data: String) -> HTTPClient {
        request.httpBody = data.data(using: .utf8)
        return self
    }

    public func withQueryParams(queries: [String: String]) -> HTTPClient {
        if queries.isEmpty {
            return self
        }
        guard var components = URLComponents(url: request.url!, resolvingAgainstBaseURL: true) else {
            return self
        }
        let queryItems: [URLQueryItem] = queries.map { key, value in
            return URLQueryItem(name: key, value: value)
        }

        components.queryItems = (components.queryItems ?? []) + queryItems
        request.url = components.url
        return self
    }

    /// Log-safe form of a request URL: host plus a path whose ID-like segments are replaced.
    /// The query string (tokens, payer IP and similar parameters) is never included.
    static func logSafeTarget(_ url: URL?) -> String {
        guard let url = url, let host = url.host else { return "<unknown>" }
        let segments = url.path.split(separator: "/").map { segment -> String in
            let text = String(segment)
            let looksLikeId = text.count > 16 || text.contains(where: { $0.isNumber })
            return looksLikeId ? ":id" : text
        }
        return host + "/" + segments.joined(separator: "/")
    }

    public func makeRequest(with completionHandler: @escaping (HttpResponseCallback)) {
        let method = request.httpMethod ?? "GET"
        let target = HTTPClient.logSafeTarget(request.url)
        os_log("[NISdk] --> %{public}@ %{public}@", log: NISdkLogger.network, type: .debug, method, target)
        let task = session.dataTask(with: self.request as URLRequest) { data, response, error in
            if let error = error {
                os_log("[NISdk] <-- %{public}@ %{public}@ ERROR: %{public}@", log: NISdkLogger.network, type: .error, method, target, error.localizedDescription)
            } else if let http = response as? HTTPURLResponse {
                let corrId = http.allHeaderFields.first(where: { ($0.key as? String)?.lowercased() == "x-correlation-id" })?.value as? String ?? ""
                os_log("[NISdk] <-- %{public}@ %{public}@ %d X-Correlation-Id: %{public}@", log: NISdkLogger.network, type: .debug, method, target, http.statusCode, corrId)
            }
            completionHandler(data, response, error)
        }
        task.resume()
    }
}
