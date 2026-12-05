//
//  ATLOrdinaryNumberTests.swift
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

/// Tests of the results of number operations over Integers and Reals of ordinary
/// precision: their values, their Swift types and their text.
@Suite("ATL Ordinary Number Tests")
@MainActor
struct ATLOrdinaryNumberTests {

    /// An expression with the text and the Swift type of its value.
    struct Case: Sendable, CustomTestStringConvertible {
        /// The ATL expression.
        let expression: String
        /// The text of the value, as ATL writes it.
        let text: String
        /// The name of the Swift type of the value.
        let type: String

        var testDescription: String { expression }
    }

    @Test(
        "Number operations over Integers and Reals give these values and types",
        arguments: [
            Case(expression: "Sequence{1, 2}->sum()", text: "3", type: "Int"),
            Case(expression: "Sequence{1, 2.5}->sum()", text: "3.5", type: "Double"),
            Case(expression: "Sequence{}->sum()", text: "0", type: "Int"),
            Case(expression: "Sequence{0.1, 0.2}->sum()", text: "0.30000000000000004", type: "Double"),
            Case(expression: "Sequence{3, 1.5}->max()", text: "3", type: "Int"),
            Case(expression: "Sequence{3, 1.5}->min()", text: "1.5", type: "Double"),
            Case(expression: "Sequence{2, 2.0}->max()", text: "2", type: "Int"),
            Case(expression: "3.max(3.0)", text: "3", type: "Int"),
            Case(expression: "3.min(3.5)", text: "3", type: "Int"),
            Case(expression: "(-3).abs()", text: "3", type: "Int"),
            Case(expression: "(-2.5).abs()", text: "2.5", type: "Double"),
            Case(expression: "2.5.floor()", text: "2", type: "Int"),
            Case(expression: "(-2.5).floor()", text: "-3", type: "Int"),
            Case(expression: "(-2.5).round()", text: "-3", type: "Int"),
            Case(expression: "2.5.round()", text: "3", type: "Int"),
            Case(expression: "7.floor()", text: "7", type: "Int"),
            Case(expression: "7 / 2", text: "3", type: "Int"),
            Case(expression: "7.5 / 2", text: "3.75", type: "Double"),
            Case(expression: "7 div 2", text: "3", type: "Int"),
            Case(expression: "(-7).div(2)", text: "-3", type: "Int"),
            Case(expression: "7.mod(3)", text: "1", type: "Int"),
            Case(expression: "(-7).mod(3)", text: "-1", type: "Int"),
            Case(expression: "7 mod 3", text: "1", type: "Int"),
            Case(expression: "2.power(10)", text: "1024", type: "Int"),
            Case(expression: "2.power(\(Int.bitWidth - 2))", text: "\(1 << (Int.bitWidth - 2))", type: "Int"),
            Case(expression: "3.square()", text: "9", type: "Int"),
            Case(expression: "4.isEven()", text: "true", type: "Bool"),
            Case(expression: "3.longValue()", text: "3", type: "Int"),
            Case(expression: "4.sqrt()", text: "2.0", type: "Double"),
            Case(expression: "\(Int.max) + 0", text: "\(Int.max)", type: "Int"),
            Case(expression: "3 = 3.0", text: "true", type: "Bool"),
            Case(expression: "3 < 3.5", text: "true", type: "Bool"),
            Case(expression: "1.oclIsKindOf(Real)", text: "true", type: "Bool"),
            Case(expression: "1.oclIsTypeOf(Real)", text: "false", type: "Bool"),
            Case(expression: "1.5.oclIsKindOf(Integer)", text: "false", type: "Bool"),
            Case(expression: "1.oclAsType(Real)", text: "1.0", type: "Double"),
            Case(expression: "1.oclType()", text: "'Integer'", type: "String"),
            Case(expression: "1.5.oclType()", text: "'Real'", type: "String"),
            Case(expression: "5.toString()", text: "'5'", type: "String"),
            Case(expression: "2.5.toString()", text: "'2.5'", type: "String"),
            Case(expression: "1.0e20.toString()", text: "'1e+20'", type: "String"),
            Case(expression: "Sequence{1, 2.5}.toString()", text: "'Sequence{1, 2.5}'", type: "String"),
            Case(expression: "Sequence{3, 1.5, 2}->sortedBy(x | x)", text: "Sequence{1.5, 2, 3}", type: "EcoreValueArray"),
            Case(expression: "Sequence{10, 20, 30}->at(2)", text: "20", type: "Int"),
            Case(expression: "'hello'.substring(2, 3)", text: "'el'", type: "String"),
            Case(expression: "Set{1, 1.0, 2}->size()", text: "2", type: "Int"),
            Case(expression: "Set{1.0}->includingRange(1, 2)", text: "Set{1.0, 2}", type: "ATLCollectionValue"),
            Case(expression: "'12'.toInteger()", text: "12", type: "Int"),
            Case(expression: "'1.5'.toReal()", text: "1.5", type: "Double"),
        ])
    func ordinaryResults(_ testCase: Case) async throws {
        let value = try await LanguageHarness.evaluate(testCase.expression)
        #expect(ATLValueText.render(value) == testCase.text)
        #expect(value.map { "\(type(of: $0))" } ?? "nil" == testCase.type)
    }

    @Test("The division operator divides Integers into a Real with the standard options")
    func realDivision() async throws {
        let options = ATLOptions.standard
        #expect(try await LanguageHarness.evaluate("7 / 2", options: options) as? Double == 3.5)
        #expect(try await LanguageHarness.evaluate("6 / 3", options: options) as? Double == 2.0)
        #expect(try await LanguageHarness.evaluate("7.div(2)", options: options) as? Int == 3)
    }

    @Test("Ordinary values are converted to the types of number attributes")
    func attributeValues() throws {
        func attribute(_ type: EcoreDataType, many: Bool = false) -> EAttribute {
            EAttribute(name: "value", eType: EDataType(name: type.rawValue), upperBound: many ? -1 : 1)
        }
        #expect(try ATLValueConversion.prepare(3, for: attribute(.eDouble)) as? Double == 3.0)
        #expect(try ATLValueConversion.prepare(3, for: attribute(.eBigInteger)) as? Int == 3)
        #expect(try ATLValueConversion.prepare(3, for: attribute(.eBigDecimal)) as? Int == 3)
        #expect(try ATLValueConversion.prepare(2.5, for: attribute(.eBigDecimal)) as? Double == 2.5)
        #expect(
            try ATLValueConversion.prepare(EcoreValueArray([1, 2]), for: attribute(.eBigInteger, many: true))
                as? [Int] == [1, 2])
        #expect(throws: ATLExecutionError.self) {
            try ATLValueConversion.prepare(2.5, for: attribute(.eBigInteger))
        }
    }

    @Test("Module parameters of type Integer and Real validate ordinary values")
    func moduleParameters() throws {
        let integer = ATLModuleParameter(name: "n", type: .integer)
        let real = ATLModuleParameter(name: "r", type: .real)
        #expect(try integer.validated(3) as? Int == 3)
        #expect(try real.validated(3) as? Double == 3.0)
        #expect(try real.validated(2.5) as? Double == 2.5)
        #expect(throws: ATLExecutionError.self) { try integer.validated(2.5) }
        #expect(throws: ATLExecutionError.self) { try integer.validated(Int64(3)) }
    }

    @Test("The ECore bridge converts ordinary literal values")
    func expressionValues() {
        #expect(ECoreExpressionValue.from(3) == .int(3))
        #expect(ECoreExpressionValue.from(2.5) == .double(2.5))
        #expect(ECoreExpressionValue.from(Int64(3)) == .string(""))
        #expect(ATLLiteralExpression(value: 3).toECoreExpression() == .literal(value: .int(3)))
    }
}

/// Tests of Integer operations whose results lie beyond the range of `Int`.
///
/// Each result is the exact integer, which the OCL library of swift-ecore computes.
@Suite("ATL Integer Overflow Tests")
@MainActor
struct ATLIntegerOverflowTests {

    /// The exact value of an `Int` as an arbitrary precision integer.
    ///
    /// - Parameter value: The `Int`.
    /// - Returns: The integer.
    nonisolated private static func big(_ value: Int) -> EBigInteger {
        EBigInteger(value)
    }

    /// The smallest positive `Int` whose square lies beyond the range of `Int`.
    nonisolated private static let smallestOverflowingSquareRoot: Int = {
        var root = Int(Double(Int.max).squareRoot())
        while !root.multipliedReportingOverflow(by: root).overflow { root += 1 }
        return root
    }()

    @Test(
        "Integer operations that overflow Int give the exact integer",
        arguments: [
            ("Sequence{\(Int.max), 1}->sum()", "\(big(Int.max) + 1)"),
            ("Sequence{\(Int.min + 1), -2}->sum()", "\(big(Int.min) - 1)"),
            ("(\(Int.min + 1) - 1).abs()", "\(-big(Int.min))"),
            ("(\(Int.min + 1) - 1).mod(-1)", "0"),
            ("(\(Int.min + 1) - 1).div(-1)", "\(-big(Int.min))"),
            ("(\(Int.min + 1) - 1) div -1", "\(-big(Int.min))"),
            ("2.power(64)", "18446744073709551616"),
            ("(-3).power(41)", "-36472996377170786403"),
            ("\(smallestOverflowingSquareRoot).square()", "\(big(smallestOverflowingSquareRoot).power(2))"),
            ("3.power(40)", "12157665459056928801"),
            ("2.power(63)", "9223372036854775808"),
        ])
    func overflow(expression: String, digits: String) async throws {
        BigNumbers.expectInteger(try await LanguageHarness.evaluate(expression), digits)
    }

    @Test(
        "Integer powers beyond the precision of a Real are exact",
        arguments: [
            ("3.power(39)", "4052555153018976267"),
            ("7.power(20)", "79792266297612001"),
            ("(-3).power(39)", "-4052555153018976267"),
            ("(-2).power(\(Int.bitWidth - 1))", "\(Int.min)"),
            ("2.power(53)", "9007199254740992"),
            ("3.power(33)", "5559060566555523"),
        ])
    func exactPower(expression: String, digits: String) async throws {
        try BigNumbers.expectNormalisedInteger(try await LanguageHarness.evaluate(expression), digits)
    }

    @Test("Truncating division of the smallest Integer by -1 gives the exact integer")
    func truncatingDivision() async throws {
        let value = try await LanguageHarness.evaluate(
            "(\(Int.min + 1) - 1) / -1", options: ATLOptions(integerDivision: .truncating))
        BigNumbers.expectInteger(value, "\(-Self.big(Int.min))")
    }
}

/// Tests of operations on Reals and indices that lie beyond the range of `Int`.
@Suite("ATL Number Range Tests")
@MainActor
struct ATLNumberRangeTests {

    @Test(
        "floor and round of a Real beyond the range of Int give the exact Integer",
        arguments: [
            ("9223372036854775808.0.floor()", "9223372036854775808"),
            ("9223372036854775808.0.round()", "9223372036854775808"),
            ("(0.0 - 1180591620717411303424.0).floor()", "-1180591620717411303424"),
            ("(0.0 - 1180591620717411303424.0).round()", "-1180591620717411303424"),
        ])
    func roundingBeyondRange(expression: String, digits: String) async throws {
        BigNumbers.expectInteger(try await LanguageHarness.evaluate(expression), digits)
    }

    @Test(
        "floor and round of a Real within the range of Int give an Int",
        arguments: [
            ("(0.0 - \(Int.min.magnitude).0).floor()", Int.min),
            ("(0.0 - \(Int.min.magnitude).0).round()", Int.min),
            ("\(1 << (Int.bitWidth - 2)).0.round()", 1 << (Int.bitWidth - 2)),
            ("(0.0 - 2.5).round()", -3),
            ("(0.0 - 2.5).floor()", -3),
        ])
    func roundingWithinRange(expression: String, rounded: Int) async throws {
        #expect(try await LanguageHarness.evaluate(expression) as? Int == rounded)
    }

    @Test(
        "floor and round of an infinite Real or not-a-number are reported, not trapped",
        arguments: [
            "(1.0E308 * 10.0).floor()", "(0.0 - 1.0E308 * 10.0).round()",
            "(0.0 - 1.0).sqrt().floor()", "(0.0 - 1.0).sqrt().round()",
        ])
    func roundingNonFinite(expression: String) async throws {
        await #expect {
            _ = try await LanguageHarness.evaluate(expression)
        } throws: { error in
            guard case ATLExecutionError.invalidOperation(let message) = error else { return false }
            return message.contains("finite")
        }
    }

    @Test("at() with the smallest Int as its index is undefined, as any index out of range is")
    func atSmallestInt() async throws {
        #expect(try await LanguageHarness.evaluate("Sequence{1, 2, 3}->at(\(Int.min + 1) - 1)") == nil)
        #expect(try await BigNumbers.evaluate("Sequence{1, 2, 3}->at(a)", [Int.min]) == nil)
        #expect(try await BigNumbers.evaluate("Sequence{1, 2, 3}->at(a)", [0]) == nil)
        #expect(try await BigNumbers.evaluate("Sequence{1, 2, 3}->at(a)", [3]) as? Int == 3)
    }
}
