//
//  ATLBigNumberTransformationTests.swift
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

/// A ledger metamodel whose accounts hold arbitrary precision numbers, and a report
/// metamodel that summarises them.
///
/// `Ledger!Book` contains `Ledger!Account` elements, each with a name, an `EBigInteger`
/// balance, an `EBigDecimal` rate, a many-valued `EBigInteger` history and an `EInt` count.
/// `Report!Summary` records what the transformation computes from an account.
struct LedgerFixture {
    /// The namespace URI of the source metamodel.
    static let sourceURI = "http://example.org/ledger"

    /// The namespace URI of the target metamodel.
    static let targetURI = "http://example.org/report"

    /// The source metamodel.
    let source: EPackage

    /// The target metamodel.
    let target: EPackage

    init() {
        let string = EDataType(name: EcoreDataType.eString.rawValue)
        let boolean = EDataType(name: EcoreDataType.eBoolean.rawValue)
        let integer = EDataType(name: EcoreDataType.eInt.rawValue)
        let bigInteger = EDataType(name: EcoreDataType.eBigInteger.rawValue)
        let bigDecimal = EDataType(name: EcoreDataType.eBigDecimal.rawValue)
        let account = EClass(
            name: "Account",
            eStructuralFeatures: [
                EAttribute(name: "name", eType: string),
                EAttribute(name: "balance", eType: bigInteger),
                EAttribute(name: "rate", eType: bigDecimal),
                EAttribute(name: "history", eType: bigInteger, upperBound: -1),
                EAttribute(name: "count", eType: integer),
            ])
        let book = EClass(
            name: "Book",
            eStructuralFeatures: [
                EReference(name: "accounts", eType: account, upperBound: -1, containment: true)
            ])
        let summary = EClass(
            name: "Summary",
            eStructuralFeatures: [
                EAttribute(name: "name", eType: string),
                EAttribute(name: "balance", eType: bigInteger),
                EAttribute(name: "doubled", eType: bigInteger),
                EAttribute(name: "rate", eType: bigDecimal),
                EAttribute(name: "ratePlus", eType: bigDecimal),
                EAttribute(name: "total", eType: bigInteger),
                EAttribute(name: "largest", eType: bigInteger),
                EAttribute(name: "label", eType: string),
                EAttribute(name: "history", eType: bigInteger, upperBound: -1),
                EAttribute(name: "isLarge", eType: boolean),
                EAttribute(name: "count", eType: integer),
            ])
        let report = EClass(
            name: "Report",
            eStructuralFeatures: [
                EReference(name: "summaries", eType: summary, upperBound: -1, containment: true)
            ])
        self.source = EPackage(
            name: "Ledger", nsURI: Self.sourceURI, nsPrefix: "ledger", eClassifiers: [account, book])
        self.target = EPackage(
            name: "Report", nsURI: Self.targetURI, nsPrefix: "report", eClassifiers: [summary, report])
    }

    /// The source model: one account with numbers beyond the range of `Int` and `Double`
    /// precision, and one with ordinary numbers.
    static let model = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ledger:Book xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:ledger="\(sourceURI)">
          <accounts name="big" balance="340282366920938463463374607431768211457" \
        rate="-1234567890.12345678901234567891" count="3">
            <history>18446744073709551615</history>
            <history>-9223372036854775809</history>
            <history>7</history>
          </accounts>
          <accounts name="ordinary" balance="42" rate="2.5" count="3">
            <history>3</history>
            <history>1</history>
            <history>2</history>
          </accounts>
        </ledger:Book>
        """

    /// The transformation, which copies and computes with the numbers of each account.
    static let transformation = """
        module Summaries;
        create OUT : Report from IN : Ledger;
        rule Book2Report {
            from b : Ledger!Book
            to r : Report!Report (
                summaries <- b.accounts
            )
        }
        rule Account2Summary {
            from a : Ledger!Account
            to s : Report!Summary (
                name <- a.name,
                balance <- a.balance,
                doubled <- a.balance * 2,
                rate <- a.rate,
                ratePlus <- a.rate + 1,
                total <- a.history->sum(),
                largest <- a.history->max(),
                label <- a.balance.toString() + '/' + a.rate.toString(),
                history <- a.history->sortedBy(h | h),
                isLarge <- (a.balance > 9223372036854775807) and a.balance.oclIsKindOf(Integer),
                count <- a.count + 1
            )
        }
        """

    /// Loads the source model through swift-ecore.
    ///
    /// - Returns: The source model.
    func load() async throws -> Resource {
        let resourceSet = ResourceSet()
        await resourceSet.registerMetamodel(source, uri: Self.sourceURI)
        return try await XMIParser(resourceSet: resourceSet).parse(Self.model, uri: "test://ledger.xmi")
    }

    /// Runs the transformation over the source model.
    ///
    /// - Returns: The target model.
    @MainActor
    func run() async throws -> Resource {
        let parsed = try await ATLParser(options: .legacy).parseContent(Self.transformation)
        let module = ATLModule(
            name: parsed.name, sourceMetamodels: ["IN": source], targetMetamodels: ["OUT": target],
            helpers: parsed.helpers, matchedRules: parsed.matchedRules)
        let targetResource = Resource(uri: "test://report.xmi")
        try await ATLVirtualMachine(module: module, options: .legacy).execute(
            sources: ["IN": try await load()], targets: ["OUT": targetResource])
        return targetResource
    }
}

/// End-to-end tests of a transformation over a model with arbitrary precision attribute values.
@Suite("ATL Big Number Transformation Tests")
@MainActor
struct ATLBigNumberTransformationTests {

    /// The serialised summary element of the named account.
    ///
    /// - Parameters:
    ///   - name: The name of the account.
    ///   - xml: The serialised target model.
    /// - Returns: The text of the summary element, from its start tag to its end tag.
    private func summary(named name: String, in xml: String) throws -> Substring {
        let start = try #require(xml.range(of: "<summaries name=\"\(name)\""))
        let end = try #require(xml.range(of: "</summaries>", range: start.upperBound..<xml.endIndex))
        return xml[start.lowerBound..<end.upperBound]
    }

    @Test("The source model holds the numbers digit for digit")
    func sourceValues() async throws {
        let source = try await LedgerFixture().load()
        let accounts = await source.getAllObjects().compactMap { $0 as? DynamicEObject }
            .filter { $0.eClass.name == "Account" }
        let big = try #require(accounts.first { $0.eGet("name") as? String == "big" })
        #expect(big.eGet("balance") is EBigInteger)
        #expect(big.eGet("rate") is EBigDecimal)
        let ordinary = try #require(accounts.first { $0.eGet("name") as? String == "ordinary" })
        #expect(ordinary.eGet("balance") as? Int == 42)
        #expect(ordinary.eGet("rate") as? Double == 2.5)
    }

    @Test("A transformation writes arbitrary precision numbers digit for digit")
    func bigNumbers() async throws {
        let xml = try await XMISerializer().serialize(try await LedgerFixture().run())
        let big = try summary(named: "big", in: xml)
        #expect(big.contains(#"balance="340282366920938463463374607431768211457""#), "\(big)")
        #expect(big.contains(#"doubled="680564733841876926926749214863536422914""#), "\(big)")
        #expect(big.contains(#"rate="-1234567890.12345678901234567891""#), "\(big)")
        #expect(big.contains(#"ratePlus="-1234567889.12345678901234567891""#), "\(big)")
        #expect(big.contains(#"total="9223372036854775813""#), "\(big)")
        #expect(big.contains(#"largest="18446744073709551615""#), "\(big)")
        #expect(
            big.contains(#"label="340282366920938463463374607431768211457/-1234567890.12345678901234567891""#),
            "\(big)")
        #expect(big.contains(#"isLarge="true""#), "\(big)")
        #expect(big.contains(#"count="4""#), "\(big)")
        #expect(
            big.contains(
                """
                <history>-9223372036854775809</history>
                """), "\(big)")
        let history = big.components(separatedBy: "<history>").dropFirst().map {
            $0.components(separatedBy: "</history>")[0]
        }
        #expect(history == ["-9223372036854775809", "7", "18446744073709551615"])
    }

    @Test("A transformation writes ordinary numbers as Int and Double values")
    func ordinaryNumbers() async throws {
        let xml = try await XMISerializer().serialize(try await LedgerFixture().run())
        let ordinary = try summary(named: "ordinary", in: xml)
        let start = try #require(ordinary.range(of: ">")).lowerBound
        #expect(
            ordinary[..<start]
                == #"<summaries name="ordinary" balance="42" doubled="84" rate="2.5" ratePlus="3.5" total="6" largest="3" label="42/2.5" isLarge="false" count="4""#)
        let history = ordinary.components(separatedBy: "<history>").dropFirst().map {
            $0.components(separatedBy: "</history>")[0]
        }
        #expect(history == ["1", "2", "3"])
    }

    @Test("The serialised target model loads back with the same values")
    func roundTrip() async throws {
        let fixture = LedgerFixture()
        let xml = try await XMISerializer().serialize(try await fixture.run())
        let prefix = #"xmlns:\#(fixture.target.nsPrefix)=""#
        let declaration = try #require(xml.range(of: prefix))
        let end = try #require(xml[declaration.upperBound...].firstIndex(of: "\""))
        let resourceSet = ResourceSet()
        await resourceSet.registerMetamodel(fixture.target, uri: String(xml[declaration.upperBound..<end]))
        let loaded = try await XMIParser(resourceSet: resourceSet).parse(xml, uri: "test://loaded.xmi")
        let summaries = await loaded.getAllObjects().compactMap { $0 as? DynamicEObject }
            .filter { $0.eClass.name == "Summary" }
        let big = try #require(summaries.first { $0.eGet("name") as? String == "big" })
        #expect(big.eGet("balance") as? EBigInteger == (try BigNumbers.integer("340282366920938463463374607431768211457")))
        #expect(big.eGet("rate") as? EBigDecimal == (try BigNumbers.decimal(BigNumbers.smallLongDecimal)))
        #expect(big.eGet("total") as? EBigInteger == (try BigNumbers.integer("9223372036854775813")))
    }
}
