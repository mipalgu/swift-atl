import ECore
import EMFBase
import Foundation
import Testing

@testable import ATL

/// A metamodel may span several packages whose classifier names overlap.
///
/// The inputs include two unrelated States and a subtype from another package.
/// The target class must come from the package named by the rule.
@Suite("ATL bindings of package families")
@MainActor
struct ATLPackageBindingTests {
    /// The shared class of the first package.
    private let base = EClass(name: "State")
    /// An unrelated class with the same simple name.
    private let other = EClass(name: "State")

    /// Builds a cross-package subtype and binds all packages to the same name.
    ///
    /// - Returns: The package registry and the subtype for the source fixture.
    private func fixture() -> (ATLMetamodelRegistry, EClass) {
        let child = EClass(name: "Composite", eSuperTypes: [base])
        let first = EPackage(name: "core", nsURI: "urn:example:core", eClassifiers: [base])
        let second = EPackage(name: "chart", nsURI: "urn:example:chart", eClassifiers: [child, other])
        var registry = ATLMetamodelRegistry()
        registry.register(packages: [first, second], named: "Family")
        return (registry, child)
    }

    /// The source and target share a package binding but use different classifiers.
    @Test("Qualified patterns use package identities and follow cross-package inheritance")
    func transformation() async throws {
        let (registry, child) = fixture()
        let module = try await ATLParser(options: .legacy).parseContent("""
            module Translate;
            create OUT : Family from IN : Family;
            rule TranslateState {
                from s : Family!core::State
                to t : Family!chart::State
            }
            """, metamodelRegistry: registry)
        #expect(module.sourcePackages["IN"]?.map(\.name) == ["core", "chart"])
        #expect(module.refining().withParameters([]).targetPackages["OUT"]?.map(\.name) == ["core", "chart"])
        let input = Resource(uri: "memory:/source")
        let output = Resource(uri: "memory:/target")
        for type in [base, child, other] { await input.add(DynamicEObject(eClass: type)) }
        try await ATLVirtualMachine(module: module, options: .legacy).execute(sources: ["IN": input], targets: ["OUT": output])
        let created = await output.getAllObjectsIncludingContents()
        #expect(created.count == 2)
        #expect(created.allSatisfy { $0.eClass.id == other.id })
    }

    /// A simple name remains valid only if exactly one classifier matches.
    @Test("Missing and ambiguous pattern names fail before any rule runs", arguments: [
        ("State", "chart::State"), ("missing::State", "Composite"),
        ("core::Missing", "Composite"), ("Composite", "State"), ("Composite", "chart::Missing"),
    ])
    func invalidPatterns(source: String, target: String) async throws {
        let (registry, _) = fixture()
        await #expect(throws: ATLParseError.self) {
            try await ATLParser(options: .legacy).parseContent("""
                module Bad;
                create OUT : Family from IN : Family;
                rule Bad { from s : Family!\(source) to t : Family!\(target) }
                """, metamodelRegistry: registry)
        }
    }

    /// A qualified helper, an extent and a cast agree about the owner of a class.
    @Test("Cross-package type operations preserve package identity")
    func typeOperations() async throws {
        let (registry, child) = fixture()
        let module = try await ATLParser(options: .legacy).parseContent("""
            module Query;
            create OUT : Family from IN : Family;
            helper context Family!core::State def : owner : String = 'core';
            helper context Family!chart::State def : owner : String = 'chart';
            helper def : check() : Boolean =
              obj.oclIsKindOf(Family!core::State) and not obj.oclIsTypeOf(Family!core::State)
              and not obj.oclIsKindOf(Family!chart::State) and obj.oclIsTypeOf(Family!Composite)
              and obj.oclAsType(Family!core::State).owner = 'core'
              and Family!chart::State.allInstances()->size() = 1
              and Family!core::State.allInstancesFrom('IN')->size() = 2;
            """, metamodelRegistry: registry)
        let resource = Resource(uri: "memory:/source")
        let object = DynamicEObject(eClass: child)
        await resource.add(contentsOf: [object, DynamicEObject(eClass: base), DynamicEObject(eClass: other)])
        let context = ATLExecutionContext(module: module, sources: ["IN": resource], executionEngine: ECoreExecutionEngine(models: [:]))
        context.setVariable("obj", value: object)
        #expect(try await context.callHelper("check", arguments: []) as? Bool == true)
    }

    /// A nested expression classifier is reachable by its full package path.
    @Test("Nested packages and the second root in an Ecore document are bound together")
    func document() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = """
            <xmi:XMI xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore">
              <ecore:EPackage name="root" nsURI="urn:example:root" nsPrefix="root">
                <eSubpackages name="nested" nsURI="urn:example:nested" nsPrefix="nested">
                  <eClassifiers xsi:type="ecore:EClass" name="Literal"/>
                </eSubpackages>
              </ecore:EPackage>
              <ecore:EPackage name="result" nsURI="urn:example:result" nsPrefix="result">
                <eClassifiers xsi:type="ecore:EClass" name="Value"/>
              </ecore:EPackage>
            </xmi:XMI>
            """
        try model.write(to: directory.appendingPathComponent("Family.ecore"), atomically: testWritesAtomically, encoding: .utf8)
        let module = try await ATLParser(options: .legacy).parseContent("""
            -- @path Family=Family.ecore
            module Copy;
            create OUT : Family from IN : Family;
            rule R { from s : Family!root::nested::Literal to t : Family!result::Value }
            """, filename: directory.appendingPathComponent("Copy.atl").path)
        #expect(module.sourcePackages["IN"]?.map(\.name) == ["root", "nested", "result"])
        #expect(module.targetPackages["OUT"]?.map(\.id) == module.sourcePackages["IN"]?.map(\.id))
    }

    /// Registry bindings supplied explicitly by namespace keep their declared order.
    @Test("Repeated namespace directives bind both packages")
    func namespaceDirectives() async throws {
        let (registry, _) = fixture()
        let module = try await ATLParser(options: .legacy).parseContent("""
            -- @nsURI Both=urn:example:core
            -- @nsURI Both=urn:example:chart
            module Bound;
            create OUT : Both from IN : Both;
            rule R { from s : Both!core::State to t : Both!chart::State }
            """, metamodelRegistry: registry)
        #expect(module.targetPackages["OUT"]?.map(\.name) == ["core", "chart"])
        #expect(module.sourceMetamodels["IN"]?.name == "core")
    }

    /// Qualified names must identify the same classes in model adapters and the virtual machine.
    @Test("Adapter caches and factories distinguish unrelated classes of one name")
    func adapters() async throws {
        let (registry, child) = fixture()
        let module = try await ATLParser(options: .legacy).parseContent(
            "module Bound; create OUT : Family from IN : Family;", metamodelRegistry: registry)
        let input = Resource(uri: "memory:/source")
        let first = DynamicEObject(eClass: child)
        let second = DynamicEObject(eClass: other)
        await input.add(contentsOf: [first, second])
        let context = ATLExecutionContext(
            module: module, sources: ["IN": input], targets: ["OUT": Resource(uri: "memory:/target")],
            executionEngine: ECoreExecutionEngine(models: [:]))
        let source = try #require(ATLModelAdapterFactory.createSourceModels(from: context)["IN"])
        let target = try #require(ATLModelAdapterFactory.createTargetModels(from: context)["OUT"])
        #expect(Array(await source.getElementsByType(base)) == [first.id])
        #expect(Array(await source.getElementsByType(other)) == [second.id])
        #expect(source.referenceModel.getClassifier("chart::State")?.id == other.id)
        #expect(source.referenceModel.getClassifier("State") == nil)
        #expect(try target.createElement(ofType: child).eClass.id == child.id)
        #expect(await target.getElementsByType(base).isEmpty)
        let created = try await target.createElement(child)
        #expect(Array(await target.getElementsByType(base)) == [created.id])
        #expect(await target.getElementsByType(other).isEmpty)
    }

    /// Matching again after deleting the subtype must leave unrelated objects alone.
    @Test("An incremental deletion preserves package-specific extents")
    func incremental() async throws {
        let (registry, child) = fixture()
        let module = try await ATLParser(options: .legacy).parseContent("""
            module Copy;
            create OUT : Family from IN : Family;
            rule CopyState { from s : Family!core::State to t : Family!chart::State }
            """, metamodelRegistry: registry)
        let input = Resource(uri: "memory:/source")
        let removed = DynamicEObject(eClass: child)
        await input.add(contentsOf: [removed, DynamicEObject(eClass: base), DynamicEObject(eClass: other)])
        let output = Resource(uri: "memory:/target")
        let transformation = ATLIncrementalTransformation(module: module, options: .standard)
        try await transformation.execute(sources: ["IN": input], targets: ["OUT": output])
        #expect(transformation.matchCount == 2)
        await input.delete([removed.id])
        let update = try await transformation.update()
        #expect(update.matchesRemoved == 1)
        #expect(transformation.matchCount == 1)
        let objects = await output.getAllObjectsIncludingContents()
        #expect(objects.map { $0.eClass.id } == [other.id])
    }

    /// The recovering parser retains the module and the locations of the bad references.
    @Test("Missing and ambiguous class names give separate diagnostics")
    func diagnostics() async throws {
        let (registry, _) = fixture()
        let result = await ATLParser(options: .legacy).parseDiagnosing("""
            module Broken;
            create OUT : Family from IN : Family;
            rule Copy { from s : Family!State to t : Family!chart::Absent }
            """, name: "Broken.atl", metamodelRegistry: registry)
        #expect(result.module != nil)
        #expect(result.diagnostics.count == 2)
        #expect(result.diagnostics.allSatisfy { $0.range != nil })
        #expect(result.diagnostics.first?.message.contains("Ambiguous") == true)
        #expect(result.diagnostics.last?.message.contains("Absent") == true)
    }

    /// Pattern classes must belong to the appropriate side of a transformation.
    @Test("A qualified pattern rejects a metamodel declared only on the opposite side", arguments: [
        ("Output!chart::State", "Output!chart::State"),
        ("Input!core::State", "Input!core::State"),
    ])
    func patternRoles(source: String, target: String) async throws {
        var (registry, _) = fixture()
        registry.register(packages: registry.packages(named: "Family"), named: "Input")
        registry.register(packages: registry.packages(named: "Family"), named: "Output")
        await #expect(throws: ATLParseError.self) {
            try await ATLParser(options: .standard).parseContent("""
                module WrongRole;
                create OUT : Output from IN : Input;
                rule R { from s : \(source) to t : \(target) }
                """, metamodelRegistry: registry)
        }
    }

    /// An annotation can name a data type, but a pattern must name a class.
    @Test("Qualified data types are valid in helper declarations only")
    func dataTypes() async throws {
        let types = EPackage(name: "types", nsURI: "urn:example:types", eClassifiers: [EDataType(name: "Label")])
        var registry = ATLMetamodelRegistry()
        registry.register(packages: [types], named: "Family")
        let parser = ATLParser(options: .standard)
        let module = try await parser.parseContent("""
            module Labels;
            create OUT : Family from IN : Family;
            helper def : label : Family!types::Label = 'example';
            """, metamodelRegistry: registry)
        #expect(module.helpers["label"]?.returnType == "Family!types::Label")
        await #expect(throws: ATLParseError.self) {
            try await parser.parseContent("""
                module Labels;
                create OUT : Family from IN : Family;
                rule R { from s : Family!types::Label to t : Family!types::Label }
                """, metamodelRegistry: registry)
        }
    }

    /// A declared EObject remains distinct from the universal Ecore class.
    @Test("A later package can declare EObject")
    func explicitEObject() async throws {
        var registry = ATLMetamodelRegistry()
        let local = EClass(name: "EObject")
        let package = EPackage(name: "local", nsURI: "urn:example:local", eClassifiers: [local])
        let first = EPackage(name: "base", nsURI: "urn:example:base", eClassifiers: [base])
        registry.register(packages: [first, package], named: "Family")
        let module = try await ATLParser(options: .standard).parseContent(
            "module Local; create OUT : Family from IN : Family;", metamodelRegistry: registry)
        #expect(module.declaresOwnEObject("Family!local::EObject"))
        #expect(module.declaresOwnEObject("Family!EObject"))
        #expect(try module.typeDistance(of: DynamicEObject(eClass: base), to: "Family!EObject") == nil)
        #expect(try module.typeDistance(of: DynamicEObject(eClass: local), to: "Family!local::EObject") == 0)
    }

    /// Explicit qualification requests classifier identity even for a single root.
    @Test("A single qualified package excludes unrelated instances with the same name")
    func singleRoot() async throws {
        let root = EPackage(name: "core", nsURI: "urn:example:core", eClassifiers: [base])
        let registry = ATLMetamodelRegistry(packages: [root])
        let module = try await ATLParser(options: .standard).parseContent("""
            module Copy;
            create OUT : core from IN : core;
            rule R { from s : core!core::State to t : core!core::State }
            """, metamodelRegistry: registry)
        let source = Resource(uri: "memory:/source")
        let target = Resource(uri: "memory:/target")
        await source.add(contentsOf: [DynamicEObject(eClass: base), DynamicEObject(eClass: other)])
        let vm = ATLVirtualMachine(module: module, options: .standard)
        try await vm.execute(sources: ["IN": source], targets: ["OUT": target])
        #expect(await target.getRootObjects().count == 1)
    }
}
