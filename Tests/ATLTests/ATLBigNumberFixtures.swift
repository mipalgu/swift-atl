//
//  ATLBigNumberFixtures.swift
//  ATLTests
//
//  Created by Rene Hexel on 4/12/2026.
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Testing

@testable import ATL

/// Numbers beyond the range of `Int` and `Double` precision, and how to evaluate expressions
/// over them.
///
/// The numbers are written as text so that each one is built exactly, as a model reader
/// builds it from a document.
@MainActor
enum BigNumbers {
    /// The largest unsigned 64-bit integer, one beyond the range of `Int` on the positive side.
    nonisolated static let unsigned64 = "18446744073709551615"

    /// One less than the smallest `Int`.
    nonisolated static let belowInt = "-9223372036854775809"

    /// Two to the power of 128, which has more digits than a decimal number holds exactly.
    nonisolated static let twoTo128 = "340282366920938463463374607431768211456"

    /// A decimal number with thirty significant digits.
    nonisolated static let longDecimal = "12345678901234567890.1234567891"

    /// A negative decimal number with thirty significant digits whose integer part is an `Int`.
    nonisolated static let smallLongDecimal = "-1234567890.12345678901234567891"

    /// The names of the parameters that ``evaluate(_:_:declarations:options:)`` binds the
    /// values to, in order.
    nonisolated static let parameterNames = ["a", "b", "c", "d"]

    /// The name of the helper that ``evaluate(_:_:declarations:options:)`` calls.
    nonisolated static let helperName = "numbers"

    /// The arbitrary precision integer that a text denotes.
    ///
    /// - Parameter text: The digits, with an optional sign.
    /// - Returns: The integer.
    static func integer(_ text: String) throws -> EBigInteger {
        try #require(EcoreNumber.bigInteger(parsing: text))
    }

    /// The decimal number that a text denotes exactly.
    ///
    /// - Parameter text: The digits, with an optional sign and decimal point.
    /// - Returns: The decimal number, which holds every digit of the text.
    static func decimal(_ text: String) throws -> EBigDecimal {
        try #require(EcoreNumber.bigDecimal(parsing: text))
    }

    /// Evaluates an expression with values bound to the parameters `a`, `b`, `c` and `d`.
    ///
    /// - Parameters:
    ///   - expression: The ATL expression.
    ///   - values: The values of the parameters, in order.
    ///   - declarations: Further helper declarations of the module.
    ///   - options: The options of the parser and the execution context.
    /// - Returns: The value of the expression.
    static func evaluate(
        _ expression: String, _ values: [any EcoreValue] = [], declarations: String = "",
        options: ATLOptions? = nil
    ) async throws -> (any EcoreValue)? {
        let parameters = zip(parameterNames, values).map { name, _ in "\(name) : OclAny" }
        let helper =
            "helper def : \(helperName)(\(parameters.joined(separator: ", "))) : OclAny = \(expression);"
        let harness = try await LanguageHarness.make(
            declarations: declarations + "\n" + helper, options: options)
        return try await harness.context.callHelper(helperName, arguments: values)
    }

    /// Checks that a value is an integer with the given digits.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - digits: The expected digits, with an optional sign.
    ///   - sourceLocation: Where the check is made.
    static func expectInteger(
        _ value: (any EcoreValue)?, _ digits: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        guard let value else {
            Issue.record("expected the integer \(digits), not the undefined value", sourceLocation: sourceLocation)
            return
        }
        #expect(EcoreNumber.kind(of: value) == .integer, "\(type(of: value))", sourceLocation: sourceLocation)
        #expect("\(value)" == digits, sourceLocation: sourceLocation)
    }

    /// Checks that a value is an integer with the given digits in the representation that
    /// expressions compute with.
    ///
    /// The representation is that of `EcoreNumber.normalised(_:)`: an `Int` where `Int` holds
    /// the integer on the platform, and an ``EBigInteger`` otherwise.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - digits: The expected digits, with an optional sign.
    ///   - sourceLocation: Where the check is made.
    /// - Throws: An error if the digits do not denote an integer.
    static func expectNormalisedInteger(
        _ value: (any EcoreValue)?, _ digits: String, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let expected = EcoreNumber.normalised(try integer(digits))
        guard let value else {
            Issue.record("expected the integer \(digits), not the undefined value", sourceLocation: sourceLocation)
            return
        }
        #expect(
            ObjectIdentifier(type(of: value)) == ObjectIdentifier(type(of: expected)),
            "\(type(of: value)) instead of \(type(of: expected))", sourceLocation: sourceLocation)
        #expect("\(value)" == digits, sourceLocation: sourceLocation)
    }

    /// Checks that a value is a real number with the given digits.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - digits: The expected digits, with an optional sign and decimal point.
    ///   - sourceLocation: Where the check is made.
    static func expectReal(
        _ value: (any EcoreValue)?, _ digits: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        guard let value else {
            Issue.record("expected the real \(digits), not the undefined value", sourceLocation: sourceLocation)
            return
        }
        #expect(EcoreNumber.kind(of: value) == .real, "\(type(of: value))", sourceLocation: sourceLocation)
        #expect("\(value)" == digits, sourceLocation: sourceLocation)
    }
}
