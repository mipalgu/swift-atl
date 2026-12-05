//
//  ATLNumberSpecialValueTests.swift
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

/// A number of one of the kinds that ATL computes with.
enum NumberKind: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// A small `Int`.
    case integer
    /// The smallest `Int`.
    case smallestInteger
    /// An ``EBigInteger`` within the range of `Int`.
    case bigIntegerWithinInt
    /// An ``EBigInteger`` beyond the range of `Int`.
    case bigIntegerBeyondInt
    /// An ``EBigInteger`` with more digits than a decimal number holds.
    case bigIntegerBeyondDecimal
    /// An ``EBigDecimal`` with thirty significant digits.
    case bigDecimal
    /// A `Double`.
    case real

    var testDescription: String { rawValue }

    /// The number.
    ///
    /// - Returns: A number of this kind.
    @MainActor
    func value() throws -> any EcoreValue {
        switch self {
        case .integer: return 7
        case .smallestInteger: return Int.min
        case .bigIntegerWithinInt: return try BigNumbers.integer("7")
        case .bigIntegerBeyondInt: return try BigNumbers.integer(BigNumbers.unsigned64)
        case .bigIntegerBeyondDecimal: return try BigNumbers.integer(BigNumbers.twoTo128)
        case .bigDecimal: return try BigNumbers.decimal(BigNumbers.longDecimal)
        case .real: return 2.5
        }
    }
}

/// A `Double` at the edges of floating point arithmetic.
enum SpecialReal: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// Positive infinity.
    case infinity
    /// Negative infinity.
    case negativeInfinity
    /// Not a number value (NaN).
    case notANumber
    /// The greatest finite `Double`.
    case greatestFinite
    /// The least positive `Double`, a subnormal number.
    case leastNonzero
    /// A finite `Double` beyond the range of decimal numbers.
    case large
    /// A positive `Double` below the range of decimal numbers.
    case small
    /// Negative zero.
    case negativeZero

    var testDescription: String { rawValue }

    /// The `Double`.
    var value: Double {
        switch self {
        case .infinity: return .infinity
        case .negativeInfinity: return -.infinity
        case .notANumber: return .nan
        case .greatestFinite: return .greatestFiniteMagnitude
        case .leastNonzero: return .leastNonzeroMagnitude
        case .large: return 1e200
        case .small: return 1e-200
        case .negativeZero: return -0.0
        }
    }
}

/// A number that a transformation writes into an attribute: a number of any kind or a special Real.
enum WrittenNumber: Sendable, CustomTestStringConvertible {
    /// A number of one of the kinds that ATL computes with.
    case number(NumberKind)
    /// A special Real.
    case special(SpecialReal)

    /// Every number of every kind, and every special Real.
    static let all = NumberKind.allCases.map(Self.number) + SpecialReal.allCases.map(Self.special)

    var testDescription: String {
        switch self {
        case .number(let kind): return kind.testDescription
        case .special(let special): return special.testDescription
        }
    }

    /// The number.
    ///
    /// - Returns: The number.
    @MainActor
    func value() throws -> any EcoreValue {
        switch self {
        case .number(let kind): return try kind.value()
        case .special(let special): return special.value
        }
    }
}

/// An arithmetic operator.
enum ArithmeticOperator: String, CaseIterable, Sendable {
    /// Addition.
    case plus = "+"
    /// Subtraction.
    case minus = "-"
    /// Multiplication.
    case times = "*"
    /// Division.
    case divide = "/"

    /// The result of IEEE floating point arithmetic.
    ///
    /// - Parameters:
    ///   - lhs: The left operand.
    ///   - rhs: The right operand.
    /// - Returns: The result.
    func ieee(_ lhs: Double, _ rhs: Double) -> Double {
        switch self {
        case .plus: return lhs + rhs
        case .minus: return lhs - rhs
        case .times: return lhs * rhs
        case .divide: return lhs / rhs
        }
    }
}

/// A comparison operator.
enum ComparisonOperator: String, CaseIterable, Sendable {
    /// Less than.
    case less = "<"
    /// Greater than.
    case greater = ">"
    /// Less than or equal to.
    case lessOrEqual = "<="
    /// Greater than or equal to.
    case greaterOrEqual = ">="
    /// Equal to.
    case equal = "="
    /// Not equal to.
    case notEqual = "<>"

    /// The result of the IEEE floating point comparison.
    ///
    /// - Parameters:
    ///   - lhs: The left operand.
    ///   - rhs: The right operand.
    /// - Returns: The result.
    func ieee(_ lhs: Double, _ rhs: Double) -> Bool {
        switch self {
        case .less: return lhs < rhs
        case .greater: return lhs > rhs
        case .lessOrEqual: return lhs <= rhs
        case .greaterOrEqual: return lhs >= rhs
        case .equal: return lhs == rhs
        case .notEqual: return lhs != rhs
        }
    }
}

/// What evaluating an expression gives: a value or an error of the package.
enum NumberOutcome {
    /// The value, or `nil` for the undefined value.
    case value((any EcoreValue)?)
    /// The error.
    case failure(ATLExecutionError)
}

/// Tests that operations over numbers of every kind and the special Reals give the IEEE
/// result, the exact result or an error of the package, and never stop the process.
///
/// The special Reals are far from every other number that the tests combine them with, so
/// the IEEE result for the nearest `Double` values of the operands is the exact result too.
@Suite("ATL Number Special Value Tests")
@MainActor
struct ATLNumberSpecialValueTests {

    // MARK: - Arithmetic

    @Test(
        "Arithmetic with a special Real gives the IEEE result, the exact result or a division by zero",
        arguments: NumberKind.allCases, SpecialReal.allCases)
    func arithmetic(kind: NumberKind, special: SpecialReal) async throws {
        for (left, right) in try operandPairs(kind, special) {
            for operation in ArithmeticOperator.allCases {
                let expression = "a \(operation.rawValue) b"
                checkArithmetic(expression, await outcome(expression, [left, right]), operation, left, right)
            }
            let sum = "Sequence{a, b}->sum()"
            checkArithmetic(sum, await outcome(sum, [left, right]), .plus, left, right)
        }
    }

    @Test(
        "Comparing a number with a special Real gives the IEEE result",
        arguments: NumberKind.allCases, SpecialReal.allCases)
    func comparison(kind: NumberKind, special: SpecialReal) async throws {
        for (left, right) in try operandPairs(kind, special) {
            for operation in ComparisonOperator.allCases {
                let expression = "a \(operation.rawValue) b"
                let expected = operation.ieee(Self.real(left), Self.real(right))
                guard case .value(let result)? = await outcome(expression, [left, right]) else {
                    Issue.record("\(expression) with a = \(left), b = \(right) gives no Boolean")
                    continue
                }
                #expect(result as? Bool == expected, "\(expression) with a = \(left), b = \(right)")
            }
        }
    }

    @Test(
        "Integer operations with a special Real are reported as errors",
        arguments: NumberKind.allCases, SpecialReal.allCases)
    func integerOperations(kind: NumberKind, special: SpecialReal) async throws {
        let expressions = ["a div b", "a mod b", "a.div(b)", "a.mod(b)", "a.power(b)"]
        for (left, right) in try operandPairs(kind, special) {
            for expression in expressions {
                guard case .failure? = await outcome(expression, [left, right]) else {
                    Issue.record("\(expression) with a = \(left), b = \(right) gives a value")
                    continue
                }
            }
        }
    }

    // MARK: - Choosing and collecting

    @Test(
        "max and min of a number and a special Real choose one of them unchanged",
        arguments: NumberKind.allCases, SpecialReal.allCases)
    func extremes(kind: NumberKind, special: SpecialReal) async throws {
        let expressions = [
            ("a.max(b)", true), ("a.min(b)", false), ("Sequence{a, b}->max()", true), ("Sequence{a, b}->min()", false),
        ]
        for (left, right) in try operandPairs(kind, special) {
            for (expression, largest) in expressions {
                let context = "\(expression) with a = \(left), b = \(right)"
                guard case .value(let chosen?)? = await outcome(expression, [left, right]) else {
                    Issue.record("\(context) gives no value")
                    continue
                }
                #expect(Self.isOperand(chosen, of: [left, right]), "\(context) gives \(chosen)")
                let (l, r) = (Self.real(left), Self.real(right))
                guard !l.isNaN, !r.isNaN else {
                    let unordered = expression == "a.min(b)" ? right : left
                    #expect(Self.isOperand(chosen, of: [unordered]), "\(context) gives \(chosen), as for unordered numbers")
                    continue
                }
                #expect(Self.real(chosen) == (largest ? Swift.max(l, r) : Swift.min(l, r)), "\(context) gives \(chosen)")
            }
        }
    }

    @Test(
        "Collections of a number and a special Real sort, de-duplicate and search as IEEE equality and order say",
        arguments: NumberKind.allCases, SpecialReal.allCases)
    func collections(kind: NumberKind, special: SpecialReal) async throws {
        for (left, right) in try operandPairs(kind, special) {
            let context = "a = \(left), b = \(right)"
            let (l, r) = (Self.real(left), Self.real(right))
            let isEqual = l == r
            let sorted = try await BigNumbers.evaluate("Sequence{a, b}->sortedBy(x | x)", [left, right])
            let elements: [any EcoreValue] = try #require(sorted.collectionElements)
            #expect(elements.count == 2, "\(context)")
            #expect(elements.allSatisfy { Self.isOperand($0, of: [left, right]) }, "\(context)")
            if !l.isNaN, !r.isNaN {
                #expect(Self.real(elements[0]) <= Self.real(elements[1]), "\(context) sorts as \(elements)")
            }
            let size = try await BigNumbers.evaluate("Sequence{a, b}->asSet()->size()", [left, right])
            #expect(size as? Int == (isEqual ? 1 : 2), "\(context)")
            let includes = try await BigNumbers.evaluate("Sequence{a}->includes(b)", [left, right])
            #expect(includes as? Bool == isEqual, "\(context)")
            let index = try await BigNumbers.evaluate("Sequence{a, b}->indexOf(b)", [left, right])
            #expect(index as? Int == (isEqual ? 1 : (r == r ? 2 : 0)), "\(context)")
        }
    }

    // MARK: - Operations on a special Real

    @Test("Operations on a special Real give the IEEE result, the exact Integer or an error", arguments: SpecialReal.allCases)
    func operations(special: SpecialReal) async throws {
        let value = special.value
        let operand: [any EcoreValue] = [value]
        guard case .value(let negated as Double)? = await outcome("-a", operand) else {
            Issue.record("-a with a = \(value) gives no Real")
            return
        }
        #expect(Self.isSame(negated, -value) && negated.sign == (-value).sign, "-(\(value)) gives \(negated)")
        guard case .value(let absolute as Double)? = await outcome("a.abs()", operand) else {
            Issue.record("a.abs() with a = \(value) gives no Real")
            return
        }
        #expect(Self.isSame(absolute, Swift.abs(value)), "abs(\(value)) gives \(absolute)")
        for (operation, rule) in [("floor", FloatingPointRoundingRule.down), ("round", .toNearestOrAwayFromZero)] {
            let outcome = await outcome("a.\(operation)()", operand)
            switch outcome {
            case .failure(.invalidOperation)? where !value.isFinite:
                break
            case .value(let rounded?)? where value.isFinite:
                #expect(EcoreNumber.kind(of: rounded) == .integer, "\(operation)(\(value)) gives \(rounded)")
                #expect(
                    EcoreNumber.compare(rounded, value.rounded(rule)) == .orderedSame,
                    "\(operation)(\(value)) gives \(rounded)")
            default:
                Issue.record("\(operation)(\(value)) gives \(String(describing: outcome))")
            }
        }
        guard case .value(let text as String)? = await outcome("a.toString()", operand) else {
            Issue.record("a.toString() with a = \(value) gives no String")
            return
        }
        #expect(text == "\(value)")
        for expression in ["a.power(2)", "2.power(a)"] {
            guard case .failure? = await outcome(expression, operand) else {
                Issue.record("\(expression) with a = \(value) gives a value")
                continue
            }
        }
    }

    // MARK: - Writing attributes

    @Test(
        "Writing a number into a number attribute stores the number or reports an error, and serialises",
        arguments: WrittenNumber.all, [EcoreDataType.eDouble, .eFloat, .eBigDecimal, .eBigInteger])
    func attributeWrite(number: WrittenNumber, type: EcoreDataType) async throws {
        let value = try number.value()
        let context = "\(value) written into \(type.rawValue)"
        let isReal = EcoreNumber.kind(of: value) == .real
        let written: (stored: (any EcoreValue)?, xmi: String, json: String?)
        do {
            written = try await Self.transform(value, into: type)
        } catch let error as ATLExecutionError {
            #expect(type == .eBigInteger && isReal, "\(context): \(error)")
            return
        }
        #expect(!(type == .eBigInteger && isReal), "\(context) is stored")
        let stored = try #require(written.stored, "\(context)")
        switch type {
        case .eDouble, .eFloat:
            #expect(stored is Double, "\(context) is stored as \(stored)")
            #expect(Self.isSame(Self.real(stored), Self.real(value)), "\(context) is stored as \(stored)")
        default:
            #expect(Self.isOperand(stored, of: [value]), "\(context) is stored as \(stored)")
        }
        #expect(written.xmi.contains("value="), "\(context): \(written.xmi)")
        let isFinite = Self.real(stored).isFinite
        #expect((written.json != nil) == isFinite, "\(context): \(String(describing: written.json))")
        #expect(written.json?.contains("value") ?? true, "\(context): \(String(describing: written.json))")
    }

    // MARK: - Real division of Integers

    @Test(
        "The Real quotient of Integers without a finite decimal expansion is near the IEEE quotient",
        arguments: [
            ("1", "3"), (BigNumbers.unsigned64, "7"), ("-18446744073709551615", "7"),
            ("99999999999999999999999999999999999999", "7"), ("1", "99999999999999999999999999999999999999"),
            (BigNumbers.twoTo128, "3"), ("-1", BigNumbers.twoTo128),
        ])
    func realQuotient(dividend: String, divisor: String) async throws {
        let left = try BigNumbers.integer(dividend)
        let right = try BigNumbers.integer(divisor)
        let quotient = try #require(try await BigNumbers.evaluate("a / b", [left, right], options: .standard))
        let expected = Self.real(left) / Self.real(right)
        #expect(EcoreNumber.kind(of: quotient) == .real, "\(dividend) / \(divisor) gives \(quotient)")
        #expect(
            Swift.abs(Self.real(quotient) - expected) <= Swift.abs(expected) * 1e-15,
            "\(dividend) / \(divisor) gives \(quotient)")
    }

    // MARK: - Helpers

    /// The pairs of a number of a kind and a special Real, in both orders.
    ///
    /// - Parameters:
    ///   - kind: The kind of the number.
    ///   - special: The special Real.
    /// - Returns: The number and the special Real, and the special Real and the number.
    private func operandPairs(_ kind: NumberKind, _ special: SpecialReal) throws -> [(any EcoreValue, any EcoreValue)] {
        let number = try kind.value()
        return [(number, special.value), (special.value, number)]
    }

    /// Evaluates an expression over values bound to `a` and `b`, with the standard options.
    ///
    /// - Parameters:
    ///   - expression: The expression.
    ///   - values: The values of `a` and `b`.
    ///   - sourceLocation: Where the evaluation is made.
    /// - Returns: The value or the error of the package, or `nil` after recording any other error.
    private func outcome(
        _ expression: String, _ values: [any EcoreValue], sourceLocation: SourceLocation = #_sourceLocation
    ) async -> NumberOutcome? {
        do {
            return .value(try await BigNumbers.evaluate(expression, values, options: .standard))
        } catch let error as ATLExecutionError {
            return .failure(error)
        } catch {
            Issue.record("\(expression) with \(values) fails with \(error)", sourceLocation: sourceLocation)
            return nil
        }
    }

    /// Checks the result of an arithmetic operation.
    ///
    /// The result is the IEEE result if it is a `Double`; it is exact only if an operand is a
    /// zero, the one special Real that a decimal number holds. Dividing by zero is reported.
    ///
    /// - Parameters:
    ///   - expression: The expression.
    ///   - outcome: What the expression gives.
    ///   - operation: The arithmetic operator that the expression applies.
    ///   - left: The left operand.
    ///   - right: The right operand.
    private func checkArithmetic(
        _ expression: String, _ outcome: NumberOutcome?, _ operation: ArithmeticOperator,
        _ left: any EcoreValue, _ right: any EcoreValue
    ) {
        let context = "\(expression) with a = \(left), b = \(right)"
        let (l, r) = (Self.real(left), Self.real(right))
        switch outcome {
        case nil:
            return
        case .failure(.divisionByZero)? where operation == .divide && r == 0:
            return
        case .failure(let error)?:
            Issue.record("\(context) fails with \(error)")
        case .value(nil)?:
            Issue.record("\(context) is undefined")
        case .value(let result?)?:
            if result is Double {
                let expected = operation.ieee(l, r)
                #expect(Self.isSame(Self.real(result), expected), "\(context) gives \(result), not \(expected)")
            } else {
                #expect(l == 0 || r == 0, "\(context) gives the exact \(result)")
                let expected = Self.exact(operation, left, right)
                #expect(EcoreNumber.compare(result, expected) == .orderedSame, "\(context) gives \(result), not \(expected)")
            }
        }
    }

    /// The exact result of an arithmetic operation of which one operand is zero.
    ///
    /// - Parameters:
    ///   - operation: The arithmetic operator.
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The exact result.
    private static func exact(_ operation: ArithmeticOperator, _ left: any EcoreValue, _ right: any EcoreValue)
        -> any EcoreValue
    {
        let leftIsZero = real(left) == 0
        switch operation {
        case .plus: return leftIsZero ? right : left
        case .minus: return leftIsZero ? negated(right) : left
        case .times, .divide: return 0
        }
    }

    /// The exact negation of an integer or a decimal number.
    ///
    /// - Parameter value: The number.
    /// - Returns: The number with the opposite sign.
    private static func negated(_ value: any EcoreValue) -> any EcoreValue {
        if let integer = EcoreNumber.bigInteger(value) { return -integer }
        if let decimal = value as? EBigDecimal { return -decimal }
        return -real(value)
    }

    /// The nearest `Double` to a number.
    ///
    /// - Parameter value: The number.
    /// - Returns: The `Double`, or not-a-number for a value that is not a number.
    static func real(_ value: any EcoreValue) -> Double {
        EcoreNumber.double(value) ?? .nan
    }

    /// Whether two `Double` values are the same, taking two not-a-number values as the same.
    ///
    /// - Parameters:
    ///   - lhs: The first value.
    ///   - rhs: The second value.
    /// - Returns: `true` when the values are equal or both are not-a-number.
    static func isSame(_ lhs: Double, _ rhs: Double) -> Bool {
        lhs == rhs || (lhs.isNaN && rhs.isNaN)
    }

    /// Whether a value is one of the given operands, of the same type and with the same text.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - operands: The operands.
    /// - Returns: `true` when the value is one of the operands, unchanged.
    static func isOperand(_ value: any EcoreValue, of operands: [any EcoreValue]) -> Bool {
        operands.contains { ObjectIdentifier(type(of: $0)) == ObjectIdentifier(type(of: value)) && "\($0)" == "\(value)" }
    }

    /// Transforms a source object holding a number into a target object with an attribute of
    /// the given type, and serialises the target model.
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - type: The type of the target attribute.
    /// - Returns: The number that the target holds, and the XMI and JSON text of the target;
    ///   no JSON text when JSON cannot express the number, as for an infinity.
    /// - Throws: ``ATLExecutionError`` when the transformation reports an error.
    private static func transform(_ value: any EcoreValue, into type: EcoreDataType) async throws
        -> (stored: (any EcoreValue)?, xmi: String, json: String?)
    {
        let sourceType: EcoreDataType
        switch value {
        case is Int: sourceType = .eInt
        case is EBigInteger: sourceType = .eBigInteger
        case is EBigDecimal: sourceType = .eBigDecimal
        default: sourceType = .eDouble
        }
        let source = EClass(
            name: "Source", eStructuralFeatures: [EAttribute(name: "value", eType: EDataType(name: sourceType.rawValue))])
        let target = EClass(
            name: "Target", eStructuralFeatures: [EAttribute(name: "value", eType: EDataType(name: type.rawValue))])
        let package = EPackage(
            name: "Numbers", nsURI: "http://example.org/numbers", nsPrefix: "num", eClassifiers: [source, target])
        let transformation = """
            module Copy;
            create OUT : Numbers from IN : Numbers;
            rule Copy {
                from s : Numbers!Source
                to t : Numbers!Target (
                    value <- s.value
                )
            }
            """
        let module = try await ATLParser(options: .standard)
            .parseContent(transformation, metamodelRegistry: ATLMetamodelRegistry(packages: [package]))
        let input = Resource(uri: "test://in")
        var object = DynamicEObject(eClass: source)
        object.eSet("value", value: value)
        await input.add(object)
        let output = Resource(uri: "test://out")
        try await ATLVirtualMachine(module: module, options: .standard)
            .execute(sources: ["IN": input], targets: ["OUT": output])
        let result = await output.getRootObjects().first as? DynamicEObject
        return (
            result?.eGet("value"), try await XMISerializer().serialize(output),
            try? await JSONSerializer().serialize(output)
        )
    }
}
