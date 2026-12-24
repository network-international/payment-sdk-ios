//
//  NITransactionAdapter.swift
//  NISdk
//
//  Created by Johnny Peter on 09/08/19.
//  Copyright © 2019 Network International. All rights reserved.
//

import Foundation
import os.log
import PassKit

@objc final class TransactionServiceAdapter: NSObject, TransactionService {

    // Sends the request, or completes with an error when the URL could not be built, so
    // every caller's completion runs exactly once.
    private func perform(_ client: HTTPClient?, on completion: @escaping HttpResponseCallback) {
        guard let client = client else {
            os_log("[NISdk] HTTP request not sent — invalid URL", log: NISdkLogger.network, type: .error)
            completion(nil, nil, HTTPClientErrors.missingUrl)
            return
        }
        client.makeRequest(with: completion)
    }

    // Use this to fetch token
    func authorizePayment(for authCode: String,
                                 using authorizationLink: String,
                                 on completion: @escaping ([String:String]) -> Void) {
        os_log("[NISdk] authorizePayment — link: %{public}@", log: NISdkLogger.auth, type: .debug, authorizationLink)
        let authorizationRequestHeaders = ["Accept": "application/vnd.ni-payment.v2+json",
                                           "Media-Type": "application/x-www-form-urlencoded",
                                           "Content-Type": "application/x-www-form-urlencoded"]
        guard let client = HTTPClient(url: authorizationLink) else {
            completion([:])
            return
        }
        client
            .withMethod(method: "POST")
            .withHeaders(headers: authorizationRequestHeaders)
            .withBodyData(data: "code=\(authCode)")
            .makeRequest(with: { (Data, URLResponse, Error) in
                if let headers = URLResponse?.getResponseHeaders() {
                    let paymentTokenHeader = headers.filter {
                        if let headerKey = $0.key as? String {
                            return headerKey.contains("Set-Cookie")
                        }
                        return false
                    }
                    if(paymentTokenHeader.count > 0) {
                        if let setCookieValue = paymentTokenHeader["Set-Cookie"] as? String,
                           let tokens = TokenUtils.extractTokens(headerValue: setCookieValue, tokenPatterns: ["payment-token", "access-token"]) {
                            os_log("[NISdk] authorizePayment — tokens received: payment-token=%{public}@, access-token=%{public}@",
                                   log: NISdkLogger.auth, type: .debug,
                                   tokens["payment-token"] != nil ? "present" : "missing",
                                   tokens["access-token"] != nil ? "present" : "missing")
                            completion(tokens)
                            return
                        }
                    }
                    os_log("[NISdk] authorizePayment — no payment token in response headers", log: NISdkLogger.auth, type: .error)
                    completion([:])
                } else {
                    os_log("[NISdk] authorizePayment — no response headers", log: NISdkLogger.auth, type: .error)
                    completion([:])
                }
            })
    }

    // Use this to fetch order details
    public func getOrder(for orderLink: String,
                         using accessToken: String,
                         with completion: @escaping (HttpResponseCallback)) {
        os_log("[NISdk] getOrder — link: %{public}@", log: NISdkLogger.payment, type: .debug, orderLink)
        let orderRequestHeaders = ["Authorization": "Bearer \(accessToken)", "Content-Type": "application/vnd.ni-payment.v2+json"]

        perform(HTTPClient(url: orderLink)?
            .withMethod(method: "GET")
            .withHeaders(headers: orderRequestHeaders),
            on: completion)
    }

    // Use this to make payment against an order
    public func makePayment(for order: OrderResponse,
                            with paymentInfo: PaymentRequest,
                            using paymentToken: String,
                            on completion: @escaping (HttpResponseCallback)) {
        os_log("[NISdk] makePayment — orderRef: %{public}@", log: NISdkLogger.payment, type: .debug, order.reference ?? "unknown")
        let paymentRequestHeaders = ["Authorization": "Bearer \(paymentToken)",
                                     "Content-Type": "application/vnd.ni-payment.v2+json"]

        let paymentData = try! JSONEncoder().encode(paymentInfo)
        guard let paymentLink = order.embeddedData?.payment?.first?.paymentLinks?.cardPaymentLink else {
            os_log("[NISdk] makePayment — no card payment link on order", log: NISdkLogger.payment, type: .error)
            completion(nil, nil, HTTPClientErrors.missingUrl)
            return
        }
        perform(HTTPClient(url: paymentLink)?
            .withMethod(method: "PUT")
            .withHeaders(headers: paymentRequestHeaders)
            .withBodyData(data: paymentData),
            on: completion)
    }

    // Use this to post apple pay response to transaction service
    public func postApplePayResponse(for order: OrderResponse,
                                     with applePayPaymentResponse: PKPayment,
                                     using accessToken: String,
                                     payerIp: String?,
                                     on completion: @escaping (HttpResponseCallback)) {
        os_log("[NISdk] postApplePayResponse — orderRef: %{public}@, payerIp: %{public}@",
               log: NISdkLogger.payment, type: .debug, order.reference ?? "unknown", payerIp ?? "nil")
        let paymentRequestHeaders = ["Authorization": "Bearer \(accessToken)",
            "Content-Type": "application/vnd.ni-payment.v2+json"]
        var queryParams: [String: String] = [:]
        if let payerIp = payerIp {
            queryParams = ["payer_ip": payerIp]
        }

        if let applePayLink = order.embeddedData?.payment?.first?.paymentLinks?.applePayLink {
            perform(HTTPClient(url: applePayLink)?
                .withMethod(method: "PUT")
                .withHeaders(headers: paymentRequestHeaders)
                .withQueryParams(queries: queryParams)
                .withBodyData(data: applePayPaymentResponse.token.paymentData),
                on: completion)
        } else {
            completion(nil, nil, nil)
        }
    }

    func postThreeDSAuthentications(for paymentResponse: PaymentResponse,
                                    with threeDSAuthenticationsRequest: ThreeDSAuthenticationsRequest,
                                    using paymentToken: String,
                                    on completion: @escaping (HttpResponseCallback)) {

        let authRequestHeaders = ["Authorization": "Bearer \(paymentToken)",
            "Content-Type": "application/vnd.ni-payment.v2+json"]

        let threeDSAuthData = try! JSONEncoder().encode(threeDSAuthenticationsRequest)

        if let authenticationsLink = paymentResponse.paymentLinks?.threeDSTwoAuthenticationURL {
            os_log("[NISdk] postThreeDSAuthentications — link: %{public}@", log: NISdkLogger.payment, type: .debug, authenticationsLink)
            perform(HTTPClient(url: authenticationsLink)?
                .withMethod(method: "POST")
                .withHeaders(headers: authRequestHeaders)
                .withBodyData(data: threeDSAuthData),
                on: completion)
        } else {
            os_log("[NISdk] postThreeDSAuthentications — no 3DS authentication link found", log: NISdkLogger.payment, type: .error)
            completion(nil, nil, nil)
        }
    }

    func postThreeDSTwoChallengeResponse(for paymentResponse: PaymentResponse,
                                         using paymentToken: String,
                                         on completion: @escaping (HttpResponseCallback)) {
        let authRequestHeaders = ["Authorization": "Bearer \(paymentToken)",
            "Content-Type": "application/vnd.ni-payment.v2+json"]

        if let authenticationsLink = paymentResponse.paymentLinks?.threeDSTwoChallengeResponseURL {
            os_log("[NISdk] postThreeDSTwoChallengeResponse — link: %{public}@", log: NISdkLogger.payment, type: .debug, authenticationsLink)
            perform(HTTPClient(url: authenticationsLink)?
                .withMethod(method: "POST")
                .withHeaders(headers: authRequestHeaders),
                on: completion)
        } else {
            os_log("[NISdk] postThreeDSTwoChallengeResponse — no 3DS challenge response link found", log: NISdkLogger.payment, type: .error)
            completion(nil, nil, nil)
        }
    }

    func getPayerIp(with url: String, using paymentToken: String, on completion: @escaping(HttpResponseCallback)) {
        let headers = ["Authorization": "Bearer \(paymentToken)",
            "Content-Type": "application/vnd.ni-payment.v2+json"]

        perform(HTTPClient(url: url)?
            .withMethod(method: "GET")
            .withHeaders(headers: headers),
            on: completion)
    }

    func getPayerIp(with url: String, on completion: @escaping (HttpResponseCallback)) {
        perform(HTTPClient(url: url)?
            .withMethod(method: "GET"),
            on: completion)
    }

    func doSavedCardPayment(for url: String, with savedCardInfo: SavedCardRequest, using accessToken:String, on completion: @escaping(HttpResponseCallback)) {
        os_log("[NISdk] doSavedCardPayment — url: %{public}@", log: NISdkLogger.payment, type: .debug, url)
        let authorizationRequestHeaders = ["Accept": "application/vnd.ni-payment.v2+json",
                                           "Media-Type": "application/x-www-form-urlencoded",
                                           "Content-Type": "application/vnd.ni-payment.v2+json",
                                           "Authorization": "payment \(accessToken)"]

        let data = try! JSONEncoder().encode(savedCardInfo)
        perform(HTTPClient(url: url)?
            .withMethod(method: "PUT")
            .withHeaders(headers: authorizationRequestHeaders)
            .withBodyData(data: data),
            on: completion)
    }

    func getVisaPlans(with url: String, using accessToken: String, cardToken: String?, cardNumber: String?, on completion: @escaping (HttpResponseCallback)) {
        let authorizationRequestHeaders = ["Accept": "application/vnd.ni-payment.v2+json",
                                           "Content-Type": "application/vnd.ni-payment.v2+json",
                                           "Authorization": "Bearer \(accessToken)"]
        let data = try! JSONEncoder().encode(VisaEligibilityRequets(cardToken: cardToken, pan: cardNumber))
        perform(HTTPClient(url: "\(url)/vis/eligibility-check")?
            .withMethod(method: "POST")
            .withHeaders(headers: authorizationRequestHeaders)
            .withBodyData(data: data),
            on: completion)
    }

    func partialAuth(with url: String,
                           using accessToken: String,
                           on completion: @escaping (HttpResponseCallback)) {
        let authorizationRequestHeaders = ["Accept": "application/vnd.ni-payment.v2+json",
                                           "Content-Type": "application/vnd.ni-payment.v2+json",
                                           "Authorization": "Bearer \(accessToken)"]
        perform(HTTPClient(url: url)?
            .withMethod(method: "PUT")
            .withHeaders(headers: authorizationRequestHeaders),
            on: completion)
    }

    func aaniPayment(for url: String, with aaniRequest: AaniPayRequest, using accessToken: String, on completion: @escaping (HttpResponseCallback)) {
        os_log("[NISdk] aaniPayment — url: %{public}@", log: NISdkLogger.aani, type: .debug, url)
        let authorizationRequestHeaders = ["Content-Type": "application/vnd.ni-payment.v2+json",
                                           "Authorization": "Bearer \(accessToken)"]
        let data = try! JSONEncoder().encode(aaniRequest)
        perform(HTTPClient(url: url)?
            .withMethod(method: "POST")
            .withBodyData(data: data)
            .withHeaders(headers: authorizationRequestHeaders),
            on: completion)
    }

    func aaniPaymentPooling(with url: String, using accessToken: String, on completion: @escaping (HttpResponseCallback)) {
        os_log("[NISdk] aaniPaymentPolling — url: %{public}@", log: NISdkLogger.aani, type: .debug, url)
        let authorizationRequestHeaders = ["Content-Type": "application/vnd.ni-payment.v2+json",
                                           "Authorization": "Bearer \(accessToken)"]
        perform(HTTPClient(url: url)?
            .withMethod(method: "GET")
            .withHeaders(headers: authorizationRequestHeaders),
            on: completion)
    }
}
