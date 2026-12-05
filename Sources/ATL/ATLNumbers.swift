//
//  ATLNumbers.swift
//  ATL
//
//  Created by Rene Hexel on 4/12/2026.
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import OCL

/// Computation with the arbitrary precision numbers that model attributes hold.
///
/// An attribute typed `EBigInteger` holds an ``EBigInteger`` when its value lies beyond the
/// range of `Int`, and an attribute typed `EBigDecimal` holds an ``EBigDecimal`` when
/// neither an `Int` nor a `Double` holds its value. ATL treats such an integer as an
/// `Integer` and such a decimal number as a `Real`, as it treats an `Int` and a `Double` of
/// the same value, and computes with them through ``EcoreNumber`` and the operations of the
/// OCL library: exactly with Integers and decimal numbers, and with a `Double` as the OCL
/// library does, which gives the IEEE floating point result where a decimal number cannot
/// hold an operand, such as an infinity.
///
/// The operations that ATL applies to `Int` and `Double` values consult this type only for
/// values that are neither, and for the few results of `Int` and `Double` operations that
/// lie beyond the range of `Int` or the precision of a `Double`, which the OCL library and
/// ``EcoreNumber`` give exactly.
enum ATLNumbers {

    /// Whether a value is an arbitrary precision number.
    ///
    /// - Parameter value: The value, or `nil` for the undefined value.
    /// - Returns: `true` for an ``EBigInteger`` or an ``EBigDecimal``.
    static func isArbitraryPrecision(_ value: (any EcoreValue)?) -> Bool {
        value.map(EcoreNumber.isArbitraryPrecision) ?? false
    }

    /// Whether a value is a number that ATL computes with.
    ///
    /// - Parameter value: The value, or `nil` for the undefined value.
    /// - Returns: `true` for an `Int`, a `Double` or an arbitrary precision number.
    static func isNumber(_ value: (any EcoreValue)?) -> Bool {
        value is Int || value is Double || isArbitraryPrecision(value)
    }

    /// Whether two values are Integers, at least one of them of arbitrary precision.
    ///
    /// - Parameters:
    ///   - lhs: The first value.
    ///   - rhs: The second value.
    /// - Returns: `true` when each value is an `Int` or an ``EBigInteger`` and at least one of
    ///   them is an ``EBigInteger``.
    static func areIntegers(_ lhs: (any EcoreValue)?, _ rhs: (any EcoreValue)?) -> Bool {
        let leftIsBig = lhs is EBigInteger
        let rightIsBig = rhs is EBigInteger
        return (leftIsBig || rightIsBig) && (leftIsBig || lhs is Int) && (rightIsBig || rhs is Int)
    }

    /// The exact order of two numbers, at least one of which is of arbitrary precision.
    ///
    /// Numbers order as ``EcoreNumber/compare(_:_:)`` orders them, by their exact values,
    /// whatever their types: an arbitrary precision number and a `Double` compare by the
    /// exact value of the `Double`.
    ///
    /// - Parameters:
    ///   - lhs: The first value.
    ///   - rhs: The second value.
    /// - Returns: The order of the numbers, or `nil` when neither value is an arbitrary
    ///   precision number, either value is not a number or either number is not a number
    ///   value (NaN).
    static func order(_ lhs: (any EcoreValue)?, _ rhs: (any EcoreValue)?) -> ComparisonResult? {
        guard let lhs, let rhs, isArbitraryPrecision(lhs) || isArbitraryPrecision(rhs) else { return nil }
        return EcoreNumber.compare(lhs, rhs)
    }

    /// The `Int` that an arbitrary precision integer argument stands for.
    ///
    /// An index, a count or a bound needs an `Int`. An ``EBigInteger`` within the range of
    /// `Int` serves as that `Int`; one beyond it is reported rather than truncated.
    ///
    /// - Parameters:
    ///   - value: The argument.
    ///   - role: What the argument is, such as `at()`, for the error message.
    /// - Returns: The `Int`, or `nil` when the argument is not an ``EBigInteger``.
    /// - Throws: ``ATLExecutionError/invalidOperation(_:)`` when the integer lies beyond the
    ///   range of `Int`.
    static func integerArgument(_ value: (any EcoreValue)?, of role: String) throws -> Int? {
        guard let integer = value as? EBigInteger else { return nil }
        guard let int = EcoreNumber.int(integer) else {
            throw ATLExecutionError.invalidOperation(
                ATLExecutionMessage.integerBeyondRange(value: "\(integer)", role: role))
        }
        return int
    }

    /// The Real that an arbitrary precision integer converts to.
    ///
    /// - Parameter integer: The integer.
    /// - Returns: The ``EBigDecimal`` that holds the integer exactly, or the integer itself,
    ///   which is a Real as well, when it has more digits than a decimal number holds.
    static func exactReal(_ integer: any EcoreValue) -> any EcoreValue {
        EcoreNumber.bigDecimal(integer) ?? integer
    }

    /// The value of a number as the nearest `Double`, which the Real functions take.
    ///
    /// - Parameter value: The number.
    /// - Returns: The nearest `Double`, or not-a-number for a value that is not a number.
    static func double(_ value: any EcoreValue) -> Double {
        EcoreNumber.double(value) ?? .nan
    }

    // MARK: - Arithmetic

    /// The sum of two numbers.
    ///
    /// - Parameters:
    ///   - lhs: The first number.
    ///   - rhs: The second number.
    /// - Returns: The exact sum, as the OCL library gives it.
    /// - Throws: ``ATLExecutionError`` when the numbers cannot be added.
    static func sum(_ lhs: any EcoreValue, _ rhs: any EcoreValue) throws -> any EcoreValue {
        try evaluating { try OCL.add(lhs, rhs) }
    }

    /// The product of two numbers.
    ///
    /// - Parameters:
    ///   - lhs: The first number.
    ///   - rhs: The second number.
    /// - Returns: The exact product, as the OCL library gives it.
    /// - Throws: ``ATLExecutionError`` when the numbers cannot be multiplied.
    static func product(_ lhs: any EcoreValue, _ rhs: any EcoreValue) throws -> any EcoreValue {
        try evaluating { try OCL.multiply(lhs, rhs) }
    }

    /// The quotient of two Integers, truncated towards zero.
    ///
    /// - Parameters:
    ///   - dividend: The dividend.
    ///   - divisor: The divisor.
    /// - Returns: The exact quotient, as the OCL library gives it.
    /// - Throws: ``ATLExecutionError/divisionByZero`` when the divisor is zero.
    static func quotient(_ dividend: any EcoreValue, _ divisor: any EcoreValue) throws -> any EcoreValue {
        try evaluating { try OCL.divide(dividend, divisor) }
    }

    /// The Real quotient of two Integers.
    ///
    /// As `/` always gives a Real, the quotient is an ``EBigDecimal`` when both Integers
    /// convert to decimal numbers exactly: the exact quotient that the OCL library gives,
    /// or, if the quotient has no finite decimal expansion or a decimal number cannot hold
    /// it, the quotient rounded to the digits that a decimal number holds. Integers with
    /// more digits than a decimal number holds give the `Double` quotient of the nearest
    /// `Double` values.
    ///
    /// - Parameters:
    ///   - dividend: The dividend.
    ///   - divisor: The divisor.
    /// - Returns: The quotient.
    /// - Throws: ``ATLExecutionError/divisionByZero`` when the divisor is zero.
    static func realQuotient(_ dividend: any EcoreValue, _ divisor: any EcoreValue) throws -> any EcoreValue {
        guard let decimalDividend = EcoreNumber.bigDecimal(dividend),
            let decimalDivisor = EcoreNumber.bigDecimal(divisor)
        else {
            let realDividend = double(dividend)
            let realDivisor = double(divisor)
            return try evaluating { try OCL.divide(realDividend, realDivisor) }
        }
        let exact = try evaluating { () throws -> (any EcoreValue)? in
            do {
                return try OCL.divide(decimalDividend, decimalDivisor)
            } catch OCLError.invalidArguments {
                return nil
            }
        }
        return exact ?? decimalDividend / decimalDivisor
    }

    /// The remainder of dividing two Integers, with the sign of the dividend.
    ///
    /// - Parameters:
    ///   - dividend: The dividend.
    ///   - divisor: The divisor.
    /// - Returns: The exact remainder, as the OCL library gives it.
    /// - Throws: ``ATLExecutionError/divisionByZero`` when the divisor is zero, and
    ///   ``ATLExecutionError/invalidOperation(_:)`` when an operand is not an Integer.
    static func remainder(_ dividend: any EcoreValue, _ divisor: any EcoreValue) throws -> any EcoreValue {
        try evaluating { try OCL.modulo(dividend, divisor) }
    }

    /// The largest number of bits that a power of Integers may have.
    ///
    /// A power of Integers with more bits, such as `2.power(100000000)`, is reported as an
    /// error rather than computed, so that `power()` takes bounded time and memory. The bound
    /// is estimated as the number of bits of the base times the exponent.
    static let maximumPowerBits = 1 << 20

    /// The exact power of two Integers with a non-negative exponent.
    ///
    /// The power is an `Int` within the range of `Int`, as the other Integer operations of
    /// ATL give their results, and an ``EBigInteger`` beyond it. The power of a base of zero,
    /// one or minus one is computed for any exponent; the power of any other base for an
    /// exponent up to ``maximumPowerBits`` divided by the number of bits of the base.
    ///
    /// - Parameters:
    ///   - base: The base, an Integer.
    ///   - exponent: The exponent, a non-negative Integer.
    /// - Returns: The exact power.
    /// - Throws: ``ATLExecutionError/invalidOperation(_:)`` when the power would have more
    ///   than ``maximumPowerBits`` bits.
    static func power(_ base: any EcoreValue, _ exponent: any EcoreValue) throws -> any EcoreValue {
        let tooLarge = ATLExecutionError.invalidOperation(
            ATLExecutionMessage.powerBeyondBound(base: "\(base)", exponent: "\(exponent)", bits: maximumPowerBits))
        guard let magnitude = EcoreNumber.bigInteger(base)?.magnitude else { throw tooLarge }
        var reducedExponent = exponent
        if magnitude <= 1 {
            if EcoreNumber.int(exponent) == nil { reducedExponent = try isEven(exponent) ? 2 : 3 }
        } else {
            guard let count = EcoreNumber.int(exponent), count <= maximumPowerBits / Swift.max(magnitude.bitWidth, 1)
            else { throw tooLarge }
        }
        let power = try evaluating { try OCL.power(base, reducedExponent) }
        guard let integer = EcoreNumber.bigInteger(power) else { throw tooLarge }
        return EcoreNumber.normalised(integer)
    }

    /// The absolute value of a number.
    ///
    /// - Parameter value: The number.
    /// - Returns: The exact absolute value, as the OCL library gives it.
    /// - Throws: ``ATLExecutionError`` when the value is not a number.
    static func absolute(_ value: any EcoreValue) throws -> any EcoreValue {
        try evaluating { try OCL.abs(value) }
    }

    /// Whether an Integer is even.
    ///
    /// - Parameter value: The Integer.
    /// - Returns: `true` when the Integer is a multiple of two.
    /// - Throws: ``ATLExecutionError`` when the value is not an Integer.
    static func isEven(_ value: any EcoreValue) throws -> Bool {
        EcoreNumber.compare(try remainder(value, 2), 0) == .orderedSame
    }

    /// The Integer that a number rounds to, exactly.
    ///
    /// An integer is its own rounded value. A Real of any precision rounds by its exact
    /// value, and the Integer is an `Int` within the range of `Int` and an ``EBigInteger``
    /// beyond it.
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - rule: ``EcoreNumberRoundingRule/down`` for `floor()`,
    ///     ``EcoreNumberRoundingRule/toNearestOrAwayFromZero`` for `round()` and
    ///     ``EcoreNumberRoundingRule/towardZero`` for `longValue()`.
    /// - Returns: The Integer.
    /// - Throws: ``ATLExecutionError/invalidOperation(_:)`` when the value is an infinity or
    ///   not a number value (NaN).
    static func integer(rounding value: any EcoreValue, _ rule: EcoreNumberRoundingRule) throws -> any EcoreValue {
        try evaluating { try EcoreNumber.normalisedInteger(rounding: value, rule) }
    }

    // MARK: - Errors

    /// Evaluates an operation of the OCL library or of ``EcoreNumber``, reporting its errors
    /// as ATL errors.
    ///
    /// The errors are reported as the operators of ATL report the errors of the OCL library.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The result of the operation.
    /// - Throws: ``ATLExecutionError/divisionByZero`` for a division by zero,
    ///   ``ATLExecutionError/typeError(_:)`` for an operand of the wrong type,
    ///   ``ATLExecutionError/invalidOperation(_:)`` for invalid arguments and for a number
    ///   that cannot be rounded, and ``ATLExecutionError/runtimeError(_:)`` for any other
    ///   error.
    static func evaluating<Result>(_ operation: () throws -> Result) throws -> Result {
        do {
            return try operation()
        } catch let error as OCLError {
            switch error {
            case .divisionByZero:
                throw ATLExecutionError.divisionByZero
            case .typeError(let message):
                throw ATLExecutionError.typeError(message)
            case .invalidArguments(let message):
                throw ATLExecutionError.invalidOperation(message)
            default:
                throw ATLExecutionError.runtimeError(error.description)
            }
        } catch let error as EcoreNumberError {
            throw ATLExecutionError.invalidOperation(error.description)
        }
    }
}
