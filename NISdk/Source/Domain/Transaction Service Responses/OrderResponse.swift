//
//  Order.swift
//  NISdk
//
//  Created by Johnny Peter on 08/08/19.
//  Copyright © 2019 Network International. All rights reserved.
//

import Foundation

@objc public class OrderResponse: NSObject, Codable {
    public var _id: String?
    public var type: String?
    public var action: String?
    public var amount: Amount?
    public var formattedAmount: String?
    public var language: String?
    public var merchantAttributes: [String:String]?
    public var emailAddress: String?
    public var reference: String?
    public var outletId: String?
    public var createDateTime: String?
    public var referrer: String?
    public var orderSummary: OrderSummary?
    public var formattedOrderSummary: FormattedOrderSummary?
    public var billingAddress: BillingAddress?
    public var paymentMethods: PaymentMethods?
    public var orderLinks: OrderLinks?
    public var embeddedData: EmbeddedData?
    public var savedCard: SavedCard?
    public var visSavedCardMatchedCandidates: VisSavedCardMatchedCandidates?
    public var isSaudiPaymentEnabled: Bool?
    
    public enum OrderCodingKeys: String, CodingKey {
        case _id
        case type
        case action
        case amount
        case formattedAmount
        case language
        case merchantAttributes
        case emailAddress
        case reference
        case savedCard
        case outletId
        case createDateTime
        case referrer
        case orderSummary
        case formattedOrderSummary
        case billingAddress
        case paymentMethods
        case orderLinks = "_links"
        case embeddedData = "_embedded"
        case visSavedCardMatchedCandidates = "visSavedCardMatchedCandidates"
        case isSaudiPaymentEnabled
    }
    
    public func getAuthCode() -> String? {
        if let payPageLink = orderLinks?.payPageLink,
            let url = URLComponents(string: payPageLink) {
            return url.queryItems?.first(where: { $0.name == "code" })?.value
        }
        return nil
    }
    
    @objc public static func decodeFrom(data: Data) throws -> OrderResponse {
        do {
            let orderResponse = try JSONDecoder().decode(OrderResponse.self, from: data)
            return orderResponse
        } catch let error {
            throw error
        }
    }
    
    override required init() {
        super.init()
    }
    
    public required init(from decoder: Decoder) throws {
        let OrderResponseContainer = try decoder.container(keyedBy: OrderCodingKeys.self)

        _id = try OrderResponseContainer.decodeIfPresent(String.self, forKey: ._id) ?? ""
        type = try OrderResponseContainer.decode(String.self, forKey: .type)
        action = try OrderResponseContainer.decode(String.self, forKey: .action)
        isSaudiPaymentEnabled = try OrderResponseContainer.decodeIfPresent(Bool.self, forKey: .isSaudiPaymentEnabled)
        amount = try OrderResponseContainer.decodeIfPresent(Amount.self, forKey: .amount)
        formattedAmount = try OrderResponseContainer.decodeIfPresent(String.self, forKey: .formattedAmount)
        language = try OrderResponseContainer.decodeIfPresent(String.self, forKey: .language)
        merchantAttributes = try OrderResponseContainer.decodeIfPresent([String:String].self, forKey: .merchantAttributes)
        emailAddress = try OrderResponseContainer.decodeIfPresent(String.self, forKey: .emailAddress)
        reference = try OrderResponseContainer.decodeIfPresent(String.self, forKey: .reference)
        outletId = try OrderResponseContainer.decodeIfPresent(String.self, forKey: .outletId)
        createDateTime = try OrderResponseContainer.decodeIfPresent(String.self, forKey: .createDateTime)
        referrer = try OrderResponseContainer.decodeIfPresent(String.self, forKey: .referrer)
        orderSummary = try OrderResponseContainer.decodeIfPresent(OrderSummary.self, forKey: .orderSummary)
        formattedOrderSummary = try OrderResponseContainer.decodeIfPresent(FormattedOrderSummary.self, forKey: .formattedOrderSummary)
        billingAddress = try OrderResponseContainer.decodeIfPresent(BillingAddress.self, forKey: .billingAddress)
        paymentMethods = try OrderResponseContainer.decodeIfPresent(PaymentMethods.self, forKey: .paymentMethods)
        orderLinks = try OrderResponseContainer.decodeIfPresent(OrderLinks.self, forKey:.orderLinks)
        embeddedData = try OrderResponseContainer.decodeIfPresent(EmbeddedData.self, forKey: .embeddedData)
        savedCard = try OrderResponseContainer.decodeIfPresent(SavedCard.self, forKey: .savedCard)
        visSavedCardMatchedCandidates = try OrderResponseContainer.decodeIfPresent(VisSavedCardMatchedCandidates.self, forKey: .visSavedCardMatchedCandidates)
    }
    
    class Builder {
        private var orderResponse = OrderResponse()
        
        func withId(_id: String) -> Builder {
            orderResponse._id = _id
            return self
        }
        
        func withAction(action: String) -> Builder {
            orderResponse.action = action
            return self
        }
        
        func build() -> OrderResponse {
            return orderResponse
        }
        
    }
}

extension OrderResponse {
    internal func toPartialAuthArgs(accessToken: String?, paymentReference: String? = nil) throws -> PartialAuthArgs {
        let payments = embeddedData?.payment
        let selected = paymentReference == nil ? payments?.first
            : payments?.first(where: { $0.reference == paymentReference })
        guard let payment = selected else {
            throw NSError(domain: "argument payments missing", code: 99)
        }
        guard let partialAmount = payment.authResponse?.partialAmount else {
            throw NSError(domain: "argument partialAmount missing", code: 99)
        }
        
        guard let amount = payment.authResponse?.amount else {
            throw NSError(domain: "argument amount missing", code: 99)
        }
        
        guard let currency = self.amount?.currencyCode else {
            throw NSError(domain: "argument currency missing", code: 99)
        }
        
        guard let acceptUrl = payment.paymentLinks?.partialAuthAccept else {
            throw NSError(domain: "argument partial Auth acceptUrl missing", code: 99)
        }
        
        guard let declineUrl = payment.paymentLinks?.partialAuthDecline else {
            throw NSError(domain: "argument partial Auth declineUrl missing", code: 99)
        }
        
        guard let token = accessToken else {
            throw NSError(domain: "payment token missing", code: 99)
        }
        
        return PartialAuthArgs(
            partialAmount: partialAmount,
            amount: amount,
            currency: currency,
            acceptUrl: acceptUrl,
            declineUrl: declineUrl,
            issuingOrg: payment.paymentMethod?.issuingOrg,
            accessToken: token
        )
    }
}

/// Reads the order until one specific payment reaches a settled state, for a limited time.
final class PaymentStateConfirmer {
    static let unknownStatusErrorCode = "PAYMENT_STATUS_UNKNOWN"
    private static let unsettledStates: Set<String> = ["PENDING", "AWAIT_3DS"]

    private let timeout: TimeInterval
    private let interval: TimeInterval
    private let fetch: (@escaping (OrderResponse?) -> Void) -> Void
    private var completion: ((OrderResponse?, PaymentResponse?) -> Void)?

    init(timeout: TimeInterval = 30, interval: TimeInterval = 3,
         fetch: @escaping (@escaping (OrderResponse?) -> Void) -> Void) {
        self.timeout = timeout
        self.interval = interval
        self.fetch = fetch
    }

    static func isSettled(_ state: String) -> Bool {
        return !unsettledStates.contains(state)
    }

    /// Calls `completion` once, on the main queue. The payment is nil when no settled state was
    /// seen within the time limit, which means the result is unknown.
    func confirm(paymentReference: String,
                 completion: @escaping (OrderResponse?, PaymentResponse?) -> Void) {
        DispatchQueue.main.async {
            self.completion = completion
            DispatchQueue.main.asyncAfter(deadline: .now() + self.timeout) {
                self.finish(nil, nil)
            }
            self.check(paymentReference)
        }
    }

    private func check(_ paymentReference: String) {
        guard completion != nil else { return }
        fetch { order in
            DispatchQueue.main.async {
                let payment = order?.embeddedData?.payment?.first { $0.reference == paymentReference }
                if !paymentReference.isEmpty, let payment = payment, Self.isSettled(payment.state) {
                    self.finish(order, payment)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + self.interval) {
                        self.check(paymentReference)
                    }
                }
            }
        }
    }

    private func finish(_ order: OrderResponse?, _ payment: PaymentResponse?) {
        let pending = completion
        completion = nil
        pending?(order, payment)
    }
}
