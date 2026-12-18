//
//  ATLOverflowDeterminismTests.swift
//  ATLTests
//
//  Created by Rene Hexel on 17/12/2026.
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Testing

@testable import ATL

/// Boundary tests that verify arithmetic overflow, conversion, indexing and parsing
/// produce deterministic outcomes across debug, optimised and unchecked builds.
@Suite("ATL Overflow Determinism Tests")
@MainActor
struct ATLOverflowDeterminismTests {

    /// Returns a value through an opaque boundary so the optimiser cannot constant-fold it.
    ///
    /// - Parameter value: The value to pass through.
    /// - Returns: The same value.
    @inline(never)
    private static func runtime<T>(_ value: T) -> T {
        value
    }

    /// The largest integer whose square lies within the range of `Int`.
    ///
    /// The root is found by a binary search in integer arithmetic, which compares each
    /// candidate with `Int.max` divided by the candidate so that no square is formed that
    /// could overflow.
    nonisolated static let intMaxSquareRoot: Int = {
        var low = 1
        var high = 1 << (Int.bitWidth / 2)
        while low < high {
            let candidate = low + (high - low + 1) / 2
            if candidate <= Int.max / candidate {
                low = candidate
            } else {
                high = candidate - 1
            }
        }
        return low
    }()

    /// A power of two exponent that a `Double` cannot hold together with its odd successor.
    ///
    /// The exponent is two to the number of significand bits of a `Double` plus one, the
    /// first point beyond which a `Double` no longer holds every integer, where `Int` reaches
    /// that far, and otherwise the largest power of two that leaves room for two successors
    /// within the range of `Int`.
    nonisolated static let largePowerOfTwoExponent =
        1 << Swift.min(Double.significandBitCount + 1, Int.bitWidth - 2)

    /// The number of magnitude bits of `Int`, the exponent of two just beyond `Int.max`.
    nonisolated static let intMagnitudeBits = Int.bitWidth - 1

    /// The largest exponent for which a power of a base lies within the range of `Int`.
    ///
    /// - Parameter base: The base, whose magnitude is at least two.
    /// - Returns: The largest exponent whose power of `base` an `Int` holds.
    nonisolated static func largestIntExponent(of base: Int) -> Int {
        var exponent = 0
        var power = 1
        while true {
            let (next, overflow) = power.multipliedReportingOverflow(by: base)
            if overflow { return exponent }
            power = next
            exponent += 1
        }
    }

    /// Bases and exponents whose powers lie around the precision of a `Double` and the range
    /// of `Int`, including the squares on either side of the integer square root of `Int.max`.
    nonisolated static let powerComparisonCases: [(base: Int, exponent: Int)] = [
        (2, 52), (2, 53), (2, 54), (2, intMagnitudeBits - 1), (2, intMagnitudeBits),
        (-2, 52), (-2, 53), (-2, intMagnitudeBits - 1), (-2, intMagnitudeBits), (-2, intMagnitudeBits + 1),
        (3, 33), (3, 34), (3, largestIntExponent(of: 3)), (3, largestIntExponent(of: 3) + 1),
        (-3, largestIntExponent(of: 3)), (-3, largestIntExponent(of: 3) + 1),
        (5, 23), (7, 20), (10, 16), (10, largestIntExponent(of: 10)), (10, largestIntExponent(of: 10) + 1),
        (intMaxSquareRoot, 2), (intMaxSquareRoot + 1, 2),
        (Int.max, 1), (Int.max, 2), (Int.min, 1), (Int.min, 2),
    ]

    // MARK: - Power

    @Test(
        "power() with unit and boundary bases and exponents beyond Double precision is exact",
        arguments: [
            (-1, Int.max, -1),
            (-1, largePowerOfTwoExponent + 1, -1),
            (-1, largePowerOfTwoExponent + 2, 1),
            (-1, Int.max - 1, 1),
            (-1, 0, 1),
            (1, Int.max, 1),
            (0, Int.max, 0),
            (0, 0, 1),
            (Int.max, 1, Int.max),
            (Int.min, 1, Int.min),
            (Int.min, 0, 1),
        ])
    func exactBoundaryPowers(base: Int, exponent: Int, expected: Int) async throws {
        let value = try await BigNumbers.evaluate("a.power(b)", [Self.runtime(base), Self.runtime(exponent)])
        #expect(value as? Int == expected)
    }

    @Test("power() reports negative exponents and powers beyond the bit limit")
    func powerErrorBoundaries() async throws {
        for (base, exponent) in [(2, -1), (2, Int.min), (-1, Int.min)] {
            await #expect(throws: ATLExecutionError.self) {
                _ = try await BigNumbers.evaluate("a.power(b)", [Self.runtime(base), Self.runtime(exponent)])
            }
        }
        await #expect {
            _ = try await BigNumbers.evaluate("a.power(b)", [Self.runtime(2), Self.runtime(Int.max)])
        } throws: { error in
            if case ATLExecutionError.invalidOperation = error { return true }
            return false
        }
    }

    @Test(
        "power() matches ATLNumbers.power in value and dynamic type across Double precision and past Int.max",
        arguments: powerComparisonCases)
    func powerMatchesExactPathInValueAndType(base: Int, exponent: Int) async throws {
        let actual = try #require(
            try await BigNumbers.evaluate("a.power(b)", [Self.runtime(base), Self.runtime(exponent)]))
        let expected = try ATLNumbers.power(Self.runtime(base), Self.runtime(exponent))
        #expect(EcoreNumber.compare(actual, expected) == .orderedSame)
        #expect(ObjectIdentifier(type(of: actual)) == ObjectIdentifier(type(of: expected)))
    }

    @Test("power() keeps the square of the integer square root of Int.max an Int and promotes its successor's")
    func powerAtIntSquareRootBoundary() async throws {
        let root = Self.intMaxSquareRoot
        #expect(!root.multipliedReportingOverflow(by: root).overflow)
        #expect((root + 1).multipliedReportingOverflow(by: root + 1).overflow)
        #expect(try await BigNumbers.evaluate("a.power(b)", [Self.runtime(root), Self.runtime(2)]) as? Int == root * root)
        try BigNumbers.expectNormalisedInteger(
            try await BigNumbers.evaluate("a.power(b)", [Self.runtime(root + 1), Self.runtime(2)]),
            "\(EBigInteger(root + 1) * EBigInteger(root + 1))")
    }

    // MARK: - Arithmetic, division, remainder, square, abs, isEven

    @Test("Integer arithmetic, division, remainder, square and abs are exact at Int boundaries")
    func integerArithmeticBoundaries() async throws {
        let minInt = Self.runtime(Int.min)
        let maxInt = Self.runtime(Int.max)
        let minusOne = Self.runtime(-1)
        let zero = Self.runtime(0)
        let one = Self.runtime(1)
        let two = Self.runtime(2)

        BigNumbers.expectInteger(try await BigNumbers.evaluate("a + b", [maxInt, one]), "\(EBigInteger(Int.max) + 1)")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a - b", [minInt, one]), "\(EBigInteger(Int.min) - 1)")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a * b", [minInt, minusOne]), "\(-EBigInteger(Int.min))")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a * b", [maxInt, two]), "\(EBigInteger(Int.max) * 2)")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("-a", [minInt]), "\(-EBigInteger(Int.min))")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.abs()", [minInt]), "\(-EBigInteger(Int.min))")
        #expect(try await BigNumbers.evaluate("a.abs()", [Self.runtime(Int.min + 1)]) as? Int == Int.max)
        #expect(try await BigNumbers.evaluate("a.abs()", [maxInt]) as? Int == Int.max)
        #expect(try await BigNumbers.evaluate("a.abs()", [zero]) as? Int == 0)

        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.div(b)", [minInt, minusOne]), "\(-EBigInteger(Int.min))")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a div b", [minInt, minusOne]), "\(-EBigInteger(Int.min))")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a / b", [minInt, minusOne], options: ATLOptions(integerDivision: .truncating)),
            "\(-EBigInteger(Int.min))")
        #expect(try await BigNumbers.evaluate("a.div(b)", [maxInt, minusOne]) as? Int == -Int.max)
        #expect(try await BigNumbers.evaluate("a.div(b)", [minInt, one]) as? Int == Int.min)

        #expect(try await BigNumbers.evaluate("a.mod(b)", [minInt, minusOne]) as? Int == 0)
        #expect(try await BigNumbers.evaluate("a mod b", [minInt, minusOne]) as? Int == 0)
        #expect(try await BigNumbers.evaluate("a.mod(b)", [maxInt, minusOne]) as? Int == 0)
        #expect(try await BigNumbers.evaluate("a.mod(b)", [minInt, two]) as? Int == 0)
        #expect(try await BigNumbers.evaluate("a.mod(b)", [maxInt, two]) as? Int == 1)

        #expect(try await BigNumbers.evaluate("a.isEven()", [minInt]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.isEven()", [maxInt]) as? Bool == false)
        #expect(try await BigNumbers.evaluate("a.isEven()", [zero]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.isEven()", [minusOne]) as? Bool == false)

        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a.square()", [minInt]), "\(EBigInteger(Int.min) * EBigInteger(Int.min))")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a.square()", [maxInt]), "\(EBigInteger(Int.max) * EBigInteger(Int.max))")
        #expect(try await BigNumbers.evaluate("a.square()", [minusOne]) as? Int == 1)
        #expect(try await BigNumbers.evaluate("a.square()", [zero]) as? Int == 0)

        for expression in ["a / b", "a div b", "a.div(b)", "a mod b", "a.mod(b)"] {
            await #expect {
                _ = try await BigNumbers.evaluate(expression, [minInt, zero], options: .standard)
            } throws: { error in
                if case ATLExecutionError.divisionByZero = error { return true }
                return false
            }
        }
    }

    // MARK: - Floating point to integer conversions

    @Test(
        "longValue() reports non-finite and out-of-range Reals and converts boundary Reals",
        arguments: [
            Double.nan, .infinity, -.infinity, -Double(Int.min), -1e30, 1e30,
        ])
    func longValueOutOfRange(value: Double) async throws {
        await #expect {
            _ = try await BigNumbers.evaluate("a.longValue()", [Self.runtime(value)])
        } throws: { error in
            if case ATLExecutionError.runtimeError = error { return true }
            return false
        }
    }

    @Test("longValue() converts in-range boundary Reals deterministically")
    func longValueInRange() async throws {
        #expect(try await BigNumbers.evaluate("a.longValue()", [Self.runtime(Double(Int.min))]) as? Int == Int.min)
        #expect(try await BigNumbers.evaluate("a.longValue()", [Self.runtime(0.0)]) as? Int == 0)
        #expect(try await BigNumbers.evaluate("a.longValue()", [Self.runtime(-0.0)]) as? Int == 0)
        #expect(try await BigNumbers.evaluate("a.longValue()", [Self.runtime(-1.9)]) as? Int == -1)
    }

    @Test(
        "floor() and round() reject non-finite Reals and return exact integers beyond Int range",
        arguments: [Double.nan, .infinity, -.infinity])
    func floorAndRoundNonFinite(value: Double) async throws {
        for expression in ["a.floor()", "a.round()"] {
            await #expect {
                _ = try await BigNumbers.evaluate(expression, [Self.runtime(value)])
            } throws: { error in
                guard case ATLExecutionError.invalidOperation(let message) = error else { return false }
                return message.contains("finite")
            }
        }
    }

    @Test("floor() and round() promote finite Reals beyond Int range and keep Int at Int.min")
    func floorAndRoundBoundaries() async throws {
        let minReal = Self.runtime(Double(Int.min))
        #expect(try await BigNumbers.evaluate("a.floor()", [minReal]) as? Int == Int.min)
        #expect(try await BigNumbers.evaluate("a.round()", [minReal]) as? Int == Int.min)

        let justAboveMax = Self.runtime(-Double(Int.min))
        let justAboveMaxDigits = "\(EBigInteger(Int.max) + 1)"
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.floor()", [justAboveMax]), justAboveMaxDigits)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.round()", [justAboveMax]), justAboveMaxDigits)

        let belowMin = Self.runtime(-1_180_591_620_717_411_303_424.0)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.floor()", [belowMin]), "-1180591620717411303424")
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.round()", [belowMin]), "-1180591620717411303424")
    }

    @Test("Real functions, comparisons, toString, size and count behave deterministically at boundaries")
    func remainingNumericOperations() async throws {
        let minInt = Self.runtime(Int.min)
        let maxInt = Self.runtime(Int.max)
        #expect(try await BigNumbers.evaluate("a.max(b)", [minInt, maxInt]) as? Int == Int.max)
        #expect(try await BigNumbers.evaluate("a.min(b)", [minInt, maxInt]) as? Int == Int.min)
        #expect(try await BigNumbers.evaluate("a < b", [minInt, Self.runtime(Double.infinity)]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a <= b", [maxInt, Self.runtime(Double.infinity)]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a > b", [minInt, Self.runtime(-Double.infinity)]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a >= b", [maxInt, Self.runtime(-Double.infinity)]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a = b", [minInt, Self.runtime(Double(Int.min))]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a <> b", [maxInt, Self.runtime(Double.nan)]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.toString()", [minInt]) as? String == "\(Int.min)")
        #expect(try await BigNumbers.evaluate("Sequence{a, b}->size()", [minInt, maxInt]) as? Int == 2)
        #expect(try await BigNumbers.evaluate("Sequence{a, b}->count(a)", [minInt, maxInt]) as? Int == 1)

        #expect((try await BigNumbers.evaluate("a.sqrt()", [Self.runtime(-1.0)]) as? Double)?.isNaN == true)
        #expect((try await BigNumbers.evaluate("a.exp()", [Self.runtime(1000.0)]) as? Double)?.isInfinite == true)
        #expect((try await BigNumbers.evaluate("a.log()", [Self.runtime(0.0)]) as? Double) == -.infinity)
        #expect((try await BigNumbers.evaluate("a.sin()", [Self.runtime(Double.infinity)]) as? Double)?.isNaN == true)
        #expect((try await BigNumbers.evaluate("a.cos()", [Self.runtime(Double.infinity)]) as? Double)?.isNaN == true)
        #expect((try await BigNumbers.evaluate("a.tan()", [Self.runtime(Double.infinity)]) as? Double)?.isNaN == true)
        #expect((try await BigNumbers.evaluate("a.asin()", [Self.runtime(2.0)]) as? Double)?.isNaN == true)
        #expect((try await BigNumbers.evaluate("a.acos()", [Self.runtime(2.0)]) as? Double)?.isNaN == true)
        #expect((try await BigNumbers.evaluate("a.atan()", [Self.runtime(Double.infinity)]) as? Double)?.isFinite == true)
        #expect((try await BigNumbers.evaluate("a.toDegrees()", [Self.runtime(Double.infinity)]) as? Double)?.isInfinite == true)
        #expect((try await BigNumbers.evaluate("a.toRadians()", [Self.runtime(Double.infinity)]) as? Double)?.isInfinite == true)
    }

    // MARK: - Collection operations with integer bounds and sum

    @Test("sum() promotes on overflow in either direction and stays Int when in range")
    func sumBoundaries() async throws {
        let minInt = Self.runtime(Int.min)
        let maxInt = Self.runtime(Int.max)
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("Sequence{a, b}->sum()", [maxInt, maxInt]),
            "\(EBigInteger(Int.max) + EBigInteger(Int.max))")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("Sequence{a, b}->sum()", [minInt, minInt]),
            "\(EBigInteger(Int.min) + EBigInteger(Int.min))")
        #expect(try await BigNumbers.evaluate("Sequence{a, b}->sum()", [maxInt, minInt]) as? Int == -1)
    }

    @Test("Collection indexing operations handle Int.min, zero, Int.max and valid boundaries")
    func collectionIndexBoundaries() async throws {
        let minInt = Self.runtime(Int.min)
        let maxInt = Self.runtime(Int.max)
        let zero = Self.runtime(0)

        for index in [minInt, Self.runtime(Int.min + 1), Self.runtime(-1), zero, Self.runtime(4), maxInt] {
            #expect(try await BigNumbers.evaluate("Sequence{10, 20, 30}->at(a)", [index]) == nil)
        }
        #expect(try await BigNumbers.evaluate("Sequence{10, 20, 30}->at(a)", [Self.runtime(1)]) as? Int == 10)

        for badIndex in [minInt, zero, Self.runtime(5), maxInt] {
            await #expect(throws: ATLExecutionError.self) {
                _ = try await BigNumbers.evaluate("Sequence{1, 2, 3}->insertAt(a, 9)", [badIndex])
            }
            await #expect(throws: ATLExecutionError.self) {
                _ = try await BigNumbers.evaluate("Sequence{1, 2, 3}->includingAll(Sequence{9}, a)", [badIndex])
            }
        }

        for (low, high) in [(minInt, Self.runtime(1)), (zero, Self.runtime(1)), (Self.runtime(1), maxInt), (maxInt, maxInt)] {
            await #expect(throws: ATLExecutionError.self) {
                _ = try await BigNumbers.evaluate("Sequence{1, 2, 3}->subSequence(a, b)", [low, high])
            }
            await #expect(throws: ATLExecutionError.self) {
                _ = try await BigNumbers.evaluate("'abc'.substring(a, b)", [low, high])
            }
        }
    }

    @Test("includingRange and collection ranges handle Int.min, Int.max and span overflow")
    func rangeBoundaries() async throws {
        let minInt = Self.runtime(Int.min)
        let maxInt = Self.runtime(Int.max)
        let limit = Self.runtime(ATLBuiltinOperations.maximumRangeLength)

        for expression in ["Sequence{}->includingRange(a, b)", "Sequence{a..b}"] {
            for (low, high) in [(minInt, maxInt), (Self.runtime(-1), maxInt), (Self.runtime(0), limit)] {
                await #expect {
                    _ = try await BigNumbers.evaluate(expression, [low, high], options: .standard)
                } throws: { error in
                    if case ATLExecutionError.runtimeError = error { return true }
                    return false
                }
            }

            let maxOnly = try await BigNumbers.evaluate(expression, [maxInt, maxInt], options: .standard)
            #expect(maxOnly.collectionElements as? [Int] == [Int.max])

            let minOnly = try await BigNumbers.evaluate(expression, [minInt, minInt], options: .standard)
            #expect(minOnly.collectionElements as? [Int] == [Int.min])

            let empty = try await BigNumbers.evaluate(expression, [maxInt, minInt], options: .standard)
            #expect(empty.collectionElements?.isEmpty == true)
        }

        // Set includingRange with non-finite and out-of-range Doubles already present
        let withSpecials = try await BigNumbers.evaluate(
            "Set{a, b}->includingRange(1, 2)", [Self.runtime(Double.infinity), Self.runtime(Double.nan)], options: .standard)
        #expect(withSpecials.collectionElements?.count == 4)
    }

    // MARK: - XMI serialiser constant range rewriting

    @Test("XMI serialiser handles Int.min negation and Int.min..Int.max span overflow without trapping")
    func xmiSerializerRangeBoundaries() {
        let minToMax = ATLCollectionRangeExpression(
            first: ATLLiteralExpression(value: Self.runtime(Int.min)),
            last: ATLLiteralExpression(value: Self.runtime(Int.max)))
        #expect(ATLPortableRanges.constantIntegers(of: minToMax) == nil)

        let negatedMin = ATLCollectionRangeExpression(
            first: ATLUnaryExpression(operator: .minus, operand: ATLLiteralExpression(value: Self.runtime(Int.min))),
            last: ATLLiteralExpression(value: Self.runtime(Int.max)))
        #expect(ATLPortableRanges.constantIntegers(of: negatedMin) == nil)

        let maxSingleton = ATLCollectionRangeExpression(
            first: ATLLiteralExpression(value: Self.runtime(Int.max)),
            last: ATLLiteralExpression(value: Self.runtime(Int.max)))
        #expect(ATLPortableRanges.constantIntegers(of: maxSingleton) == [Int.max])

        let minSingleton = ATLCollectionRangeExpression(
            first: ATLLiteralExpression(value: Self.runtime(Int.min)),
            last: ATLLiteralExpression(value: Self.runtime(Int.min)))
        #expect(ATLPortableRanges.constantIntegers(of: minSingleton) == [Int.min])
    }

    // MARK: - Number parsing

    @Test("String, lexer, parameter and XMI integer parsing handle out-of-range values without trapping")
    func numberParsingBoundaries() async throws {
        let aboveMax = "\(EBigInteger(Int.max) + 1)"
        let belowMin = "\(EBigInteger(Int.min) - 1)"
        #expect(try await BigNumbers.evaluate("a.toInteger()", [Self.runtime("\(Int.max)")]) as? Int == Int.max)
        #expect(try await BigNumbers.evaluate("a.toInteger()", [Self.runtime("\(Int.min)")]) as? Int == Int.min)
        #expect(try await BigNumbers.evaluate("a.toInteger()", [Self.runtime(aboveMax)]) == nil)
        #expect(try await BigNumbers.evaluate("a.toInteger()", [Self.runtime(belowMin)]) == nil)
        #expect((try await BigNumbers.evaluate("a.toReal()", [Self.runtime("1e400")]) as? Double)?.isInfinite == true)

        let param = ATLModuleParameter(name: "n", type: .integer)
        #expect(try param.value(fromText: Self.runtime("\(Int.min)")) == .integer(Int.min))
        #expect(try param.value(fromText: Self.runtime("\(Int.max)")) == .integer(Int.max))
        #expect(throws: ATLExecutionError.self) {
            _ = try param.value(fromText: Self.runtime(aboveMax))
        }

        let lexed = try ATLLexer(content: Self.runtime(aboveMax)).tokenize()
        #expect(lexed.first?.type == .realLiteral(-Double(Int.min)))
        let hugeLexed = try ATLLexer(content: Self.runtime("1e400")).tokenize()
        #expect(hugeLexed.first?.type == .realLiteral(.infinity))

        let xml = #"<expression xsi:type="ocl:IntegerExp" integerSymbol="\#(aboveMax)"/>"#
        #expect(throws: Error.self) {
            _ = try ATLExpressionXMIParser().parse(Self.runtime(xml))
        }
    }

    // MARK: - Reader validation against empty AST names

    @Test(
        "ATLExpressionXMIParser rejects empty identifier and type attributes with ExpressionParseError",
        arguments: [
            #"<expression xsi:type="ocl:EnumLiteralExp" name=""/>"#,
            #"<expression xsi:type="ocl:VariableExp" varName=""/>"#,
            #"<expression xsi:type="ocl:TypeExp" typeName=""/>"#,
            #"<expression xsi:type="ocl:NavigationOrAttributeCallExp" name=""><source><expression xsi:type="ocl:VariableExp" varName="x"/></source></expression>"#,
            #"<expression xsi:type="ocl:HelperCallExp" helperName=""/>"#,
            #"<expression xsi:type="ocl:LetExp"><variable name=""><initExpression><expression xsi:type="ocl:IntegerExp" integerSymbol="1"/></initExpression></variable><in_><expression xsi:type="ocl:IntegerExp" integerSymbol="2"/></in_></expression>"#,
            #"<expression xsi:type="ocl:LambdaExp"><body><expression xsi:type="ocl:IntegerExp" integerSymbol="1"/></body></expression>"#,
        ])
    func expressionXMIParserRejectsEmptyNames(xml: String) {
        #expect(throws: ExpressionParseError.self) {
            _ = try ATLExpressionXMIParser().parse(Self.runtime(xml))
        }
    }

    @Test("ATLExpressionXMIParser accepts empty string literals")
    func expressionXMIParserAllowsEmptyStringLiteral() throws {
        let xml = #"<expression xsi:type="ocl:StringExp" stringSymbol=""/>"#
        let parsed = try ATLExpressionXMIParser().parse(Self.runtime(xml)) as? ATLLiteralExpression
        #expect(parsed?.value as? String == "")
    }

    @Test(
        "ATLXMIParser rejects empty module, helper and rule names with ATLResourceError",
        arguments: [
            #"<atl:Module name=""/>"#,
            #"<atl:Module name="M"><helpers name=""/></atl:Module>"#,
            #"<atl:Module name="M"><elements xsi:type="atl:MatchedRule" name=""/></atl:Module>"#,
            #"<atl:Module name="M"><elements xsi:type="atl:CalledRule" name=""/></atl:Module>"#,
            #"<atl:Module name="M"><elements xsi:type="atl:LazyRule" name=""/></atl:Module>"#,
        ])
    func moduleXMIParserRejectsEmptyNames(xmi: String) {
        #expect(throws: ATLResourceError.self) {
            _ = try ATLXMIParser().parse(Self.runtime(xmi))
        }
    }

    @Test("ATLXMIParser ignores an elements entry of an unrecognised type with an empty name")
    func moduleXMIParserIgnoresUnknownElementWithEmptyName() throws {
        let xmi = #"<atl:Module name="M"><elements xsi:type="atl:Helper" name=""/></atl:Module>"#
        let module = try ATLXMIParser().parse(Self.runtime(xmi))
        #expect(module.name == "M")
        #expect(module.matchedRules.isEmpty)
        #expect(module.calledRules.isEmpty)
    }

    @Test(
        "ATLParser rejects source documents with missing module, rule, helper or enum literal names",
        arguments: [
            "module ; create OUT : M from IN : M;",
            "module M; create OUT : M from IN : M; rule { from s : M!A to t : M!B }",
            "module M; create OUT : M from IN : M; helper def : = 1;",
            "query Q = #;",
            "query Q = let = 1 in 2;",
        ])
    func atlParserRejectsMissingNames(source: String) async {
        await #expect(throws: ATLParseError.self) {
            _ = try await ATLParser(options: .standard).parseContent(Self.runtime(source))
        }
    }
}
