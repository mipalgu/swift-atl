//
//  ATLBigNumberOperationTests.swift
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

/// Tests that the operators and operations of ATL compute exactly with arbitrary precision
/// integers and decimal numbers, alone and mixed with Integers, Reals and literals.
@Suite("ATL Big Number Operation Tests")
@MainActor
struct ATLBigNumberOperationTests {

    // MARK: - Operators

    @Test("Arithmetic operators compute exactly with arbitrary precision integers")
    func integerOperators() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let below = try BigNumbers.integer(BigNumbers.belowInt)
        let huge = try BigNumbers.integer(BigNumbers.twoTo128)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a + 1", [unsigned]), "18446744073709551616")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a - b", [huge, 1]), "340282366920938463463374607431768211455")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a * 2", [below]), "-18446744073709551618")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("-a", [below]), "9223372036854775809")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a + b", [below, unsigned]), "9223372036854775806")
    }

    @Test("Arithmetic operators compute exactly with decimal numbers")
    func decimalOperators() async throws {
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        BigNumbers.expectReal(try await BigNumbers.evaluate("a + 1", [decimal]), "12345678901234567891.1234567891")
        BigNumbers.expectReal(
            try await BigNumbers.evaluate("a + 0.5", [decimal]), "12345678901234567890.6234567891")
        BigNumbers.expectReal(try await BigNumbers.evaluate("a * 2", [decimal]), "24691357802469135780.2469135782")
        BigNumbers.expectReal(try await BigNumbers.evaluate("-a", [decimal]), "-12345678901234567890.1234567891")
    }

    @Test("Comparison operators order arbitrary precision numbers exactly")
    func comparisons() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let below = try BigNumbers.integer(BigNumbers.belowInt)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        #expect(try await BigNumbers.evaluate("a > 9223372036854775807", [unsigned]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a < b", [below, Int.min]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a > 1.0e19", [unsigned]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a < b", [decimal, unsigned]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a >= b", [unsigned, decimal]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a < 18446744073709551616.0", [unsigned]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a = 18446744073709551616.0", [unsigned]) as? Bool == false)
        #expect(try await BigNumbers.evaluate("a.max(18446744073709551616.0)", [unsigned]) as? Double != nil)
    }

    @Test("Equality compares arbitrary precision numbers by value")
    func equality() async throws {
        let twoTo64 = try BigNumbers.integer("18446744073709551616")
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let two = try BigNumbers.integer("2")
        let half = try BigNumbers.decimal("2.5")
        #expect(try await BigNumbers.evaluate("a = 18446744073709551616.0", [twoTo64]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a = b", [unsigned, twoTo64]) as? Bool == false)
        #expect(try await BigNumbers.evaluate("a <> b", [unsigned, twoTo64]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a = 2", [two]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a = 2.5", [half]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("Sequence{1, 2}->includes(a)", [two]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("Sequence{a, 1}->includes(b)", [twoTo64, twoTo64]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("Set{a, b, 2}->size()", [two, two]) as? Int == 1)
    }

    // MARK: - Division

    @Test("The division operator gives the exact Real quotient of arbitrary precision integers")
    func realDivision() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let huge = try BigNumbers.integer(BigNumbers.twoTo128)
        let options = ATLOptions.standard
        BigNumbers.expectReal(
            try await BigNumbers.evaluate("a / 2", [unsigned], options: options), "9223372036854775807.5")
        let tiny = try await BigNumbers.evaluate("7 / a", [huge], options: options)
        #expect(EcoreNumber.kind(of: try #require(tiny)) == .real)
        #expect(EcoreNumber.double(try #require(tiny)) == 7 / 340282366920938463463374607431768211456.0)
        BigNumbers.expectReal(
            try await BigNumbers.evaluate("a / 7", [unsigned], options: options),
            "2635249153387078802.14285714285714285714")
        BigNumbers.expectReal(try await BigNumbers.evaluate("1 / a", [try BigNumbers.integer("3")], options: options),
            "0.33333333333333333333333333333333333333")
    }

    @Test("Truncating division of arbitrary precision integers gives an Integer")
    func truncatingDivision() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let huge = try BigNumbers.integer(BigNumbers.twoTo128)
        let options = ATLOptions.legacy
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a / 2", [unsigned], options: options), "9223372036854775807")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a div 2", [unsigned]), "9223372036854775807")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.div(2)", [unsigned]), "9223372036854775807")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a div 3", [huge]), "113427455640312821154458202477256070485")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("7.div(a)", [huge]), "0")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a div b", [huge, huge]), "1")
    }

    @Test("Dividing an arbitrary precision integer by zero is reported")
    func divisionByZero() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let zero = try BigNumbers.integer("0")
        let expressions = ["a div 0", "a.div(0)", "a / 0", "a.mod(0)", "7.div(b)", "7.mod(b)"]
        for (expression, options) in expressions.flatMap({ e in [ATLOptions.standard, .legacy].map { (e, $0) } }) {
            await #expect("\(expression)") {
                _ = try await BigNumbers.evaluate(expression, [unsigned, zero], options: options)
            } throws: { error in
                guard case ATLExecutionError.divisionByZero = error else { return false }
                return true
            }
        }
    }

    @Test("Integer division needs Integer operands, whatever their precision")
    func divisionTypes() async throws {
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        await #expect(throws: ATLExecutionError.self) {
            try await BigNumbers.evaluate("a div 2", [decimal])
        }
    }

    // MARK: - Number operations

    @Test("The remainder of arbitrary precision integers is exact")
    func remainder() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let below = try BigNumbers.integer(BigNumbers.belowInt)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.mod(10)", [unsigned]), "5")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a mod 10", [unsigned]), "5")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.mod(10)", [below]), "-9")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("100.mod(a)", [unsigned]), "100")
    }

    @Test("abs, floor and round are exact for arbitrary precision numbers")
    func roundingOperations() async throws {
        let below = try BigNumbers.integer(BigNumbers.belowInt)
        let decimal = try BigNumbers.decimal(BigNumbers.smallLongDecimal)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.abs()", [below]), "9223372036854775809")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.floor()", [below]), BigNumbers.belowInt)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.round()", [below]), BigNumbers.belowInt)
        BigNumbers.expectReal(try await BigNumbers.evaluate("a.abs()", [decimal]), "1234567890.12345678901234567891")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.floor()", [decimal]), "-1234567891")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.round()", [decimal]), "-1234567890")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.longValue()", [decimal]), "-1234567890")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.longValue()", [below]), BigNumbers.belowInt)
    }

    @Test("floor and round give the exact Integer for a decimal number beyond the range of Int")
    func roundingBeyondRange() async throws {
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.floor()", [decimal]), "12345678901234567890")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.round()", [decimal]), "12345678901234567890")
        let negative = try BigNumbers.decimal("-12345678901234567890.5")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.floor()", [negative]), "-12345678901234567891")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.round()", [negative]), "-12345678901234567891")
        await #expect(throws: ATLExecutionError.self) {
            try await BigNumbers.evaluate("a.longValue()", [decimal])
        }
    }

    @Test(
        "round() of a decimal number rounds halves away from zero, as it does for a Real",
        arguments: [("-2.5", -3), ("2.5", 3), ("-0.5", -1), ("-1.5", -2), ("-2.4", -2)])
    func roundingHalves(text: String, rounded: Int) async throws {
        let decimal = try BigNumbers.decimal(text)
        #expect(try await BigNumbers.evaluate("a.round()", [decimal]) as? Int == rounded)
        #expect(try await BigNumbers.evaluate("(0.0 + \(text)).round()") as? Int == rounded)
    }

    @Test("max and min choose exactly between numbers of any precision")
    func maxAndMin() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let below = try BigNumbers.integer(BigNumbers.belowInt)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.max(5)", [unsigned]), BigNumbers.unsigned64)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("5.max(a)", [unsigned]), BigNumbers.unsigned64)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("5.min(a)", [below]), BigNumbers.belowInt)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.min(2.5)", [below]), BigNumbers.belowInt)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.max(b)", [decimal, unsigned]), BigNumbers.unsigned64)
        BigNumbers.expectReal(try await BigNumbers.evaluate("a.min(b)", [decimal, unsigned]), BigNumbers.longDecimal)
        await #expect(throws: ATLExecutionError.self) {
            try await BigNumbers.evaluate("a.max('x')", [unsigned])
        }
    }

    @Test("Collection max, min and sum are exact for numbers of any precision")
    func collectionAggregates() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let below = try BigNumbers.integer(BigNumbers.belowInt)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("Sequence{1, a, 2.5}->max()", [unsigned]), BigNumbers.unsigned64)
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("Sequence{1, a, b}->min()", [unsigned, below]), BigNumbers.belowInt)
        BigNumbers.expectReal(
            try await BigNumbers.evaluate("Sequence{a, b}->min()", [decimal, unsigned]), BigNumbers.longDecimal)
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("Sequence{a, b, 7}->sum()", [unsigned, below]), "9223372036854775813")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("Sequence{1, a}->sum()", [unsigned]), "18446744073709551616")
        BigNumbers.expectReal(
            try await BigNumbers.evaluate("Sequence{a, 1}->sum()", [decimal]), "12345678901234567891.1234567891")
        let mixed = try #require(try await BigNumbers.evaluate("Sequence{1, a, 0.5}->sum()", [unsigned]))
        #expect(EcoreNumber.kind(of: mixed) == .real)
        await #expect(throws: ATLExecutionError.self) {
            try await BigNumbers.evaluate("Sequence{a, 'x'}->sum()", [unsigned])
        }
        await #expect(throws: ATLExecutionError.self) {
            try await BigNumbers.evaluate("Sequence{a, 'x'}->max()", [unsigned])
        }
    }

    @Test("sortedBy orders numbers of any precision exactly")
    func sorting() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let below = try BigNumbers.integer(BigNumbers.belowInt)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        let sorted = try await BigNumbers.evaluate(
            "Sequence{a, 1, b, 2.5, c}->sortedBy(x | x)", [unsigned, below, decimal])
        let elements: [any EcoreValue] = try #require(sorted.collectionElements)
        let texts = elements.map { "\($0)" }
        #expect(texts == [BigNumbers.belowInt, "1", "2.5", BigNumbers.longDecimal, BigNumbers.unsigned64])
    }

    @Test("power, square and isEven are exact for arbitrary precision integers")
    func powers() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let huge = try BigNumbers.integer(BigNumbers.twoTo128)
        let two = try BigNumbers.integer("2")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a.power(2)", [unsigned]), "340282366920938463426481119284349108225")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("2.power(a)", [two]), "4")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a.square()", [unsigned]), "340282366920938463426481119284349108225")
        #expect(try await BigNumbers.evaluate("a.isEven()", [unsigned]) as? Bool == false)
        #expect(try await BigNumbers.evaluate("a.isEven()", [huge]) as? Bool == true)
        await #expect(throws: ATLExecutionError.self) {
            try await BigNumbers.evaluate("a.power(-1)", [unsigned])
        }
        await #expect(throws: ATLExecutionError.self) {
            try await BigNumbers.evaluate("2.power(a)", [try BigNumbers.decimal("2.5")])
        }
    }

    @Test("power() computes exact powers up to the bound on their bits and reports larger ones")
    func powerBound() async throws {
        let bits = ATLNumbers.maximumPowerBits
        let largest = try #require(try await BigNumbers.evaluate("2.power(\(bits / 2))"))
        #expect(EcoreNumber.bigInteger(largest) == EBigInteger(1) << (bits / 2))
        for expression in ["2.power(\(bits / 2 + 1))", "2.power(100000000)", "a.power(\(bits))"] {
            await #expect("\(expression)") {
                _ = try await BigNumbers.evaluate(expression, [try BigNumbers.integer(BigNumbers.twoTo128)])
            } throws: { error in
                guard case ATLExecutionError.invalidOperation(let message) = error else { return false }
                return message.contains("\(bits) bits")
            }
        }
    }

    @Test(
        "power() of zero, one and minus one is exact for any exponent",
        arguments: [
            ("1", BigNumbers.unsigned64, 1), ("-1", BigNumbers.unsigned64, -1), ("-1", BigNumbers.twoTo128, 1),
            ("0", BigNumbers.unsigned64, 0), ("1", "100000000", 1), ("-1", "100000001", -1), ("0", "0", 1),
        ])
    func trivialPowers(base: String, exponent: String, power: Int) async throws {
        let values: [any EcoreValue] = [try BigNumbers.integer(base), try BigNumbers.integer(exponent)]
        #expect(try await BigNumbers.evaluate("a.power(b)", values) as? Int == power)
        let ordinary = values.map { EcoreNumber.normalised($0) }
        #expect(try await BigNumbers.evaluate("a.power(b)", ordinary) as? Int == power)
    }

    @Test("Real functions take arbitrary precision numbers as Reals")
    func realFunctions() async throws {
        let huge = try BigNumbers.integer(BigNumbers.twoTo128)
        #expect(try await BigNumbers.evaluate("a.sqrt()", [huge]) as? Double == 18446744073709551616.0)
        let decimal = try BigNumbers.decimal("0.25")
        #expect(try await BigNumbers.evaluate("a.sqrt()", [decimal]) as? Double == 0.5)
    }

    // MARK: - Text

    @Test("Arbitrary precision numbers print as plain digits")
    func text() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        #expect(try await BigNumbers.evaluate("a.toString()", [unsigned]) as? String == BigNumbers.unsigned64)
        #expect(try await BigNumbers.evaluate("a.toString()", [decimal]) as? String == BigNumbers.longDecimal)
        #expect(
            try await BigNumbers.evaluate("'n=' + a.toString()", [unsigned]) as? String
                == "n=\(BigNumbers.unsigned64)")
        #expect(
            try await BigNumbers.evaluate("Sequence{a, b}.toString()", [unsigned, decimal]) as? String
                == "Sequence{\(BigNumbers.unsigned64), \(BigNumbers.longDecimal)}")
    }

    // MARK: - Integer arguments

    @Test("An arbitrary precision integer within the range of Integer indexes collections and strings")
    func integerArguments() async throws {
        let one = try BigNumbers.integer("1")
        let two = try BigNumbers.integer("2")
        let three = try BigNumbers.integer("3")
        #expect(try await BigNumbers.evaluate("Sequence{10, 20, 30}->at(a)", [two]) as? Int == 20)
        #expect(try await BigNumbers.evaluate("'hello'.substring(a, b)", [two, three]) as? String == "el")
        #expect(try await BigNumbers.evaluate("'hello'.substring(a)", [three]) as? String == "llo")
        #expect(
            try await BigNumbers.evaluate("Sequence{10, 20, 30}->subSequence(a, b)", [one, two]).integers
                == [10, 20])
        #expect(
            try await BigNumbers.evaluate("Sequence{10, 20}->insertAt(a, 15)", [two]).integers == [10, 15, 20])
        #expect(
            try await BigNumbers.evaluate("Sequence{10}->includingAll(Sequence{5}, a)", [one]).integers
                == [5, 10])
        #expect(try await BigNumbers.evaluate("Sequence{}->includingRange(a, b)", [one, three]).integers == [1, 2, 3])
        #expect(
            try await BigNumbers.evaluate("Sequence{a..b}", [one, three], options: .standard).integers == [1, 2, 3])
    }

    @Test(
        "An integer argument beyond the range of Integer is reported, not trapped",
        arguments: [
            "Sequence{10, 20, 30}->at(a)",
            "'hello'.substring(a, 2)",
            "'hello'.substring(1, a)",
            "'hello'.substring(a)",
            "Sequence{10, 20, 30}->subSequence(1, a)",
            "Sequence{10, 20}->insertAt(a, 15)",
            "Sequence{10}->includingAll(Sequence{5}, a)",
            "Sequence{}->includingRange(1, a)",
            "Sequence{1..a}",
        ])
    func integerArgumentsBeyondRange(expression: String) async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        await #expect(throws: ATLExecutionError.self, "\(expression)") {
            try await BigNumbers.evaluate(expression, [unsigned], options: .standard)
        }
    }

    @Test("A set holds an integer once, whatever its precision")
    func uniqueIntegers() async throws {
        let one = try BigNumbers.integer("1")
        #expect(try await BigNumbers.evaluate("Set{a}->includingRange(1, 2)->size()", [one]) as? Int == 2)
        let integral = try BigNumbers.decimal("2")
        #expect(try await BigNumbers.evaluate("Set{a}->includingRange(1, 2)->size()", [integral]) as? Int == 2)
    }
}
