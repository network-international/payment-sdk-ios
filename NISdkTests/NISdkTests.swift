//
//  NISdkTests.swift
//  NISdkTests
//
//  Created by Johnny Peter on 08/08/19.
//  Copyright © 2019 Network International. All rights reserved.
//
//  Unit tests for the security fixes on the master branch (DC-3973 to DC-3988 and related).
//  Written in XCTest so the target builds without Quick or Nimble.

import XCTest
@testable import NISdk

final class SecurityFixTests: XCTestCase {

    // MARK: - DC-3975: unknown 3DS status must not become success

    func testThreeDSStatusKnownValuesMap() {
        XCTAssertEqual(ThreeDSStatus(rawVal: "ThreeDSSuccess"), .ThreeDSSuccess)
        XCTAssertEqual(ThreeDSStatus(rawVal: "ThreeDSFailed"), .ThreeDSFailed)
    }

    func testThreeDSStatusUnknownValuesReturnNil() {
        XCTAssertNil(ThreeDSStatus(rawVal: ""))
        XCTAssertNil(ThreeDSStatus(rawVal: "threedssuccess"))
        XCTAssertNil(ThreeDSStatus(rawVal: "Y"))
        XCTAssertNil(ThreeDSStatus(rawVal: "garbage"))
    }

    // MARK: - DC-3976: isSuccess is true only for 2xx

    func testIsSuccessTrueOnlyFor2xx() {
        XCTAssertTrue(response(status: 200).isSuccess())
        XCTAssertTrue(response(status: 201).isSuccess())
        XCTAssertTrue(response(status: 299).isSuccess())
    }

    func testIsSuccessFalseOutside2xx() {
        XCTAssertFalse(response(status: 199).isSuccess())
        XCTAssertFalse(response(status: 300).isSuccess())
        XCTAssertFalse(response(status: 404).isSuccess())
        XCTAssertFalse(response(status: 500).isSuccess())
    }

    func testIsSuccessFalseForNonHTTPResponse() {
        let plain = URLResponse(url: URL(string: "https://example.test")!,
                                mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
        XCTAssertFalse(plain.isSuccess())
    }

    // MARK: - DC-3988: token extraction fails explicitly on missing or empty tokens

    func testTokenExtractionReturnsRequiredTokens() {
        let header = "alpha=one,beta=two"
        let tokens = TokenUtils.extractTokens(headerValue: header, tokenPatterns: ["alpha", "beta"])
        XCTAssertEqual(tokens?["alpha"], "one")
        XCTAssertEqual(tokens?["beta"], "two")
    }

    func testTokenExtractionReturnsNilWhenTokenMissing() {
        XCTAssertNil(TokenUtils.extractTokens(headerValue: "alpha=one", tokenPatterns: ["gamma"]))
    }

    func testTokenExtractionReturnsNilWhenValueEmptyOrMalformed() {
        XCTAssertNil(TokenUtils.extractTokens(headerValue: "alpha=", tokenPatterns: ["alpha"]))
        XCTAssertNil(TokenUtils.extractTokens(headerValue: "alpha", tokenPatterns: ["alpha"]))
        XCTAssertNil(TokenUtils.extractTokens(headerValue: "", tokenPatterns: ["alpha"]))
    }

    // MARK: - DC-3974, DC-3986: log targets never include query strings or raw IDs

    func testLogSafeTargetDropsQueryString() {
        let url = URL(string: "https://api.example.test/ngenius/orders/abc?token=secret&payerIp=10.0.0.1")
        let target = HTTPClient.logSafeTarget(url)
        XCTAssertEqual(target, "api.example.test/ngenius/orders/abc")
        XCTAssertFalse(target.contains("secret"))
        XCTAssertFalse(target.contains("payerIp"))
    }

    func testLogSafeTargetReplacesNumericSegments() {
        let url = URL(string: "https://api.example.test/orders/1234567890/pay")
        XCTAssertEqual(HTTPClient.logSafeTarget(url), "api.example.test/orders/:id/pay")
    }

    func testLogSafeTargetHandlesMissingURL() {
        XCTAssertEqual(HTTPClient.logSafeTarget(nil), "<unknown>")
    }

    // MARK: - DC-3982, DC-3987: displayed card number shows at most first 6 and last 4

    func testMaskedDisplayShowsAtMostSixLeadingAndFourTrailing() {
        XCTAssertEqual(Pan.maskedForDisplay("4111111111111111"), "411111******1111")
    }

    func testMaskedDisplayHidesDigitsOfLongerNumbers() {
        // 20 digits: only the first 6 and the last 4 may be visible.
        let masked = Pan.maskedForDisplay("41111111111111111234")
        XCTAssertEqual(masked, "411111**********1234")
        XCTAssertEqual(masked.count, 20)
    }

    func testMaskedDisplayShowsOnlyLastFourForShortNumbers() {
        XCTAssertEqual(Pan.maskedForDisplay("1234567890"), "******7890")
        XCTAssertEqual(Pan.maskedForDisplay("12"), "12")
        XCTAssertEqual(Pan.maskedForDisplay(""), "")
    }

    // MARK: - Helpers

    private func response(status: Int) -> URLResponse {
        HTTPURLResponse(url: URL(string: "https://example.test")!,
                        statusCode: status, httpVersion: nil, headerFields: nil)!
    }
}

// MARK: - DC-3983: 3DS2 method notification is matched by scheme, host and path

final class ThreeDSNotificationMatchTests: XCTestCase {

    private let path = "/api/outlets/o1/orders/r1/payments/p1/3ds2/method/notification"

    func testMatchesOnlyTheNotificationEndpointWhenMethodUrlPresent() throws {
        try assertMatching(methodURL: "https://acs.example.test/method")
    }

    func testMatchesTheConstructedEndpointWhenMethodUrlAbsent() throws {
        try assertMatching(methodURL: nil)
    }

    private func assertMatching(methodURL: String?, file: StaticString = #filePath, line: UInt = #line) throws {
        var json: [String: Any] = [
            "state": "AWAIT_3DS", "reference": "p1", "outletId": "o1", "orderReference": "r1",
            "_links": [
                "self": ["href": "https://pay.example.test/api/outlets/o1/orders/r1/payments/p1"],
                "cnp:3ds2-authentication": ["href": "https://api.example.test/3ds2/authentications"]
            ]
        ]
        if let methodURL = methodURL {
            json["3ds2"] = ["threeDSMethodURL": methodURL]
        }
        let response = try JSONDecoder().decode(PaymentResponse.self,
                                                from: JSONSerialization.data(withJSONObject: json))
        let sut = ThreeDSTwoViewController(with: response, accessToken: "t",
                                           transactionService: TransactionServiceAdapter(),
                                           completion: { _ in })

        XCTAssertTrue(sut.isMethodNotificationUrl(URL(string: "https://pay.example.test\(path)")), file: file, line: line)
        XCTAssertTrue(sut.isMethodNotificationUrl(URL(string: "https://pay.example.test\(path)?x=1")), file: file, line: line)
        XCTAssertFalse(sut.isMethodNotificationUrl(URL(string: "https://evil.example.test\(path)")), file: file, line: line)
        XCTAssertFalse(sut.isMethodNotificationUrl(URL(string: "http://pay.example.test\(path)")), file: file, line: line)
        XCTAssertFalse(sut.isMethodNotificationUrl(URL(string: "https://pay.example.test/x\(path)")), file: file, line: line)
        XCTAssertFalse(sut.isMethodNotificationUrl(URL(string: "https://pay.example.test/?u=\(path)")), file: file, line: line)
        XCTAssertFalse(sut.isMethodNotificationUrl(nil), file: file, line: line)
    }
}

// MARK: - DC-3979: only the challenged payment decides the result

final class PaymentStateConfirmerTests: XCTestCase {

    private func order(_ payments: [(String, String)]) throws -> OrderResponse {
        let json: [String: Any] = ["type": "SINGLE", "action": "SALE",
                                   "_embedded": ["payment": payments.map { ["reference": $0.0, "state": $0.1] }]]
        return try JSONDecoder().decode(OrderResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func confirm(_ response: OrderResponse?, reference: String) -> PaymentResponse? {
        let done = expectation(description: "confirmed")
        var result: PaymentResponse?
        PaymentStateConfirmer(timeout: 0.3, interval: 0.05) { $0(response) }
            .confirm(paymentReference: reference) { _, payment in
                result = payment
                done.fulfill()
            }
        wait(for: [done], timeout: 3)
        return result
    }

    func testAnotherAttemptsSuccessIsNotReported() throws {
        let response = try order([("earlier", "CAPTURED"), ("current", "FAILED")])
        XCTAssertEqual(confirm(response, reference: "current")?.state, "FAILED")
    }

    func testPendingPaymentIsUnknownAfterTheTimeLimit() throws {
        XCTAssertNil(confirm(try order([("current", "PENDING")]), reference: "current"))
    }

    func testMissingOrderOrPaymentIsUnknown() throws {
        XCTAssertNil(confirm(nil, reference: "current"))
        XCTAssertNil(confirm(try order([("other", "CAPTURED")]), reference: "current"))
    }
}
