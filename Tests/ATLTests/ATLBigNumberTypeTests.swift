//
//  ATLBigNumberTypeTests.swift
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

/// Tests that arbitrary precision integers are Integers and decimal numbers are Reals
/// wherever ATL matches values against types.
@Suite("ATL Big Number Type Tests")
@MainActor
struct ATLBigNumberTypeTests {

    @Test("oclIsKindOf and oclIsTypeOf treat arbitrary precision integers as Integers")
    func integerConformance() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        #expect(try await BigNumbers.evaluate("a.oclIsKindOf(Integer)", [unsigned]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.oclIsTypeOf(Integer)", [unsigned]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.oclIsKindOf(Real)", [unsigned]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.oclIsTypeOf(Real)", [unsigned]) as? Bool == false)
        #expect(try await BigNumbers.evaluate("a.oclIsKindOf(String)", [unsigned]) as? Bool == false)
        #expect(try await BigNumbers.evaluate("a.oclIsKindOf(OclAny)", [unsigned]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.oclType()", [unsigned]) as? String == "Integer")
    }

    @Test("oclIsKindOf and oclIsTypeOf treat decimal numbers as Reals")
    func realConformance() async throws {
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        #expect(try await BigNumbers.evaluate("a.oclIsKindOf(Real)", [decimal]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.oclIsTypeOf(Real)", [decimal]) as? Bool == true)
        #expect(try await BigNumbers.evaluate("a.oclIsKindOf(Integer)", [decimal]) as? Bool == false)
        #expect(try await BigNumbers.evaluate("a.oclType()", [decimal]) as? String == "Real")
    }

    @Test("Type names describe arbitrary precision numbers as Integers and Reals")
    func typeNames() throws {
        #expect(ATLTypeMatching.typeName(of: try BigNumbers.integer(BigNumbers.twoTo128)) == "Integer")
        #expect(ATLTypeMatching.typeName(of: try BigNumbers.decimal(BigNumbers.longDecimal)) == "Real")
        #expect(ATLTypeMatching.distance(of: try BigNumbers.integer(BigNumbers.twoTo128), to: "Real") == 1)
        #expect(ATLTypeMatching.distance(of: try BigNumbers.decimal(BigNumbers.longDecimal), to: "Integer") == nil)
    }

    @Test("oclAsType(Real) keeps every digit of an arbitrary precision integer")
    func castToReal() async throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        BigNumbers.expectReal(try await BigNumbers.evaluate("a.oclAsType(Real)", [unsigned]), BigNumbers.unsigned64)
        BigNumbers.expectInteger(try await BigNumbers.evaluate("a.oclAsType(Integer)", [unsigned]), BigNumbers.unsigned64)
        let huge = try BigNumbers.integer(BigNumbers.twoTo128)
        let cast = try #require(try await BigNumbers.evaluate("a.oclAsType(Real)", [huge]))
        #expect("\(cast)" == BigNumbers.twoTo128)
        #expect(try await BigNumbers.evaluate("a.oclAsType(Real).oclIsKindOf(Real)", [huge]) as? Bool == true)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        await #expect(throws: ATLExecutionError.self) {
            try await BigNumbers.evaluate("a.oclAsType(Integer)", [decimal])
        }
    }

    @Test("Contextual helpers for Integer and Real apply to arbitrary precision numbers")
    func contextHelpers() async throws {
        let declarations = """
            helper context Integer def : twice() : Integer = self * 2;
            helper context Real def : describe() : String = 'Real ' + self.toString();
            helper context Integer def : describe() : String = 'Integer ' + self.toString();
            helper context Integer def : successor : Integer = self + 1;
            """
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a.twice()", [unsigned], declarations: declarations), "36893488147419103230")
        #expect(
            try await BigNumbers.evaluate("a.describe()", [unsigned], declarations: declarations) as? String
                == "Integer \(BigNumbers.unsigned64)")
        #expect(
            try await BigNumbers.evaluate("a.describe()", [decimal], declarations: declarations) as? String
                == "Real \(BigNumbers.longDecimal)")
        BigNumbers.expectInteger(
            try await BigNumbers.evaluate("a.successor + a.successor", [unsigned], declarations: declarations),
            "36893488147419103232")
    }

    @Test("Module parameters of type Integer and Real take arbitrary precision numbers")
    func moduleParameters() throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        let integer = ATLModuleParameter(name: "limit", type: .integer)
        let real = ATLModuleParameter(name: "rate", type: .real)
        BigNumbers.expectInteger(try integer.validated(unsigned), BigNumbers.unsigned64)
        BigNumbers.expectReal(try real.validated(decimal), BigNumbers.longDecimal)
        BigNumbers.expectReal(try real.validated(unsigned), BigNumbers.unsigned64)
        #expect(throws: ATLExecutionError.self) { try integer.validated(decimal) }
    }

    @Test("Attributes of the integer and real Ecore types take arbitrary precision numbers")
    func attributeConformance() throws {
        let unsigned = try BigNumbers.integer(BigNumbers.unsigned64)
        let decimal = try BigNumbers.decimal(BigNumbers.longDecimal)
        func attribute(_ type: EcoreDataType) -> EAttribute {
            EAttribute(name: "value", eType: EDataType(name: type.rawValue))
        }
        BigNumbers.expectInteger(
            try ATLValueConversion.prepare(unsigned, for: attribute(.eBigInteger)), BigNumbers.unsigned64)
        BigNumbers.expectReal(
            try ATLValueConversion.prepare(decimal, for: attribute(.eBigDecimal)), BigNumbers.longDecimal)
        BigNumbers.expectInteger(
            try ATLValueConversion.prepare(unsigned, for: attribute(.eBigDecimal)), BigNumbers.unsigned64)
        #expect(
            try ATLValueConversion.prepare(unsigned, for: attribute(.eDouble)) as? Double
                == 18446744073709551615.0)
        #expect(try ATLValueConversion.prepare(try BigNumbers.decimal("2.5"), for: attribute(.eDouble)) as? Double == 2.5)
        #expect(try ATLValueConversion.prepare(try BigNumbers.decimal("2.5"), for: attribute(.eFloat)) as? Double == 2.5)
        #expect(
            try ATLValueConversion.prepare(EcoreValueArray([try BigNumbers.decimal("2.5")]), for: EAttribute(
                name: "values", eType: EDataType(name: EcoreDataType.eDouble.rawValue), upperBound: -1))
                as? [Double] == [2.5])
        #expect {
            try ATLValueConversion.prepare(decimal, for: attribute(.eBigInteger))
        } throws: { error in
            guard case ATLExecutionError.typeError(let message) = error else { return false }
            return message.contains("Real")
        }
        let many = EAttribute(
            name: "values", eType: EDataType(name: EcoreDataType.eBigInteger.rawValue), upperBound: -1)
        let stored = try ATLValueConversion.prepare(EcoreValueArray([unsigned, 1]), for: many)
        #expect(ATLCollections.elements(of: stored).map { "\($0)" } == [BigNumbers.unsigned64, "1"])
    }

    @Test("Expression values of the ECore bridge keep arbitrary precision integers within the range of Int")
    func expressionValues() throws {
        let five = try BigNumbers.integer("5")
        #expect(ECoreExpressionValue.from(five) == .int(5))
        #expect(ATLLiteralExpression(value: five).toECoreExpression() == .literal(value: .int(5)))
    }
}
