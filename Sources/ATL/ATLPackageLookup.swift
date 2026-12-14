import ECore
import EMFBase
import Foundation

/// Resolves the classifier part of an ATL type in a single model binding.
///
/// The path starts at a root package. A simple name searches every package,
/// including nested packages. The result retains the package for object creation.
struct ATLPackageLookup: Sendable {
    /// Root packages in declaration order.
    let roots: [EPackage]

    /// Whether classifiers need to be distinguished across package boundaries.
    var isFamily: Bool { roots.count > 1 || roots.first?.eSubpackages.isEmpty == false }

    /// Indicates whether a reference requires classifier identity to match.
    ///
    /// - Parameter type: A classifier path or a complete ATL type reference.
    /// - Returns: True for a multi-package binding or an explicit package path.
    func requiresIdentity(_ type: String) -> Bool {
        isFamily || type.contains(ATLLanguage.packageSeparator)
    }

    /// The class and the package that creates its instances.
    typealias Resolution = (package: EPackage, type: EClass)

    /// Resolves a simple name or a package path without restricting the classifier kind.
    ///
    /// - Parameter name: The part of the type name following the exclamation mark.
    /// - Returns: The unique classifier and its package, or nil when absent.
    /// - Throws: A type error when several classifiers have the requested name.
    func owner(of name: String) throws -> (package: EPackage, classifier: any EClassifier)? {
        if !isFamily, let root = roots.first, !name.contains(ATLLanguage.packageSeparator) {
            return root.getClassifier(name).map { (root, $0) }
        }
        let parts = name.components(separatedBy: ATLLanguage.packageSeparator)
        guard let simple = parts.last, !parts.contains("") else { return nil }
        let packages: [EPackage]
        if parts.count == 1 {
            packages = roots.flatMap(\.allPackages)
        } else {
            var candidates = roots.filter { $0.name == parts[0] }
            for part in parts.dropFirst().dropLast() {
                candidates = candidates.flatMap(\.eSubpackages).filter { $0.name == part }
            }
            packages = candidates
        }
        let owners = packages.filter { $0.getClassifier(simple) != nil }
        if owners.count > 1 {
            let choices = owners.map(\.nsURI).joined(separator: ", ")
            throw ATLExecutionError.typeError("Ambiguous classifier '\(name)' in packages \(choices)")
        }
        guard let owner = owners.first, let classifier = owner.getClassifier(simple) else { return nil }
        return (owner, classifier)
    }

    /// Resolves a model class, preserving the universal EObject fallback.
    ///
    /// - Parameter name: The classifier path within this binding.
    /// - Returns: The class and the package to use for object creation.
    /// - Throws: A type error when more than one classifier matches.
    func resolve(_ name: String) throws -> Resolution? {
        if let (package, classifier) = try owner(of: name) {
            guard let type = ATLTypeMatching.eClass(named: classifier.name, in: package) else { return nil }
            return (package, type)
        }
        if name == EcoreClassifier.eObject.rawValue, let root = roots.first {
            return (root, ATLTypeMatching.universalEObject)
        }
        return nil
    }
}

/// The declaration or expression in which a type reference occurs.
///
/// A pattern requires a class in a particular model role. A helper annotation
/// may also refer to an enumeration or a data type.
enum ATLTypeUse {
    /// A class to match in an input model.
    case source
    /// A class to instantiate in an output model.
    case target
    /// An annotation on a helper or variable.
    case annotation
    /// A reference to a class in an expression.
    case expression
}

extension ATLModule {
    /// Finds the packages for a model alias, keeping source and target roles separate.
    ///
    /// - Parameters:
    ///   - alias: The model name.
    ///   - source: Whether to search the source models.
    /// - Returns: A lookup over the roots of this model, or nil for an unknown alias.
    func lookup(_ alias: String, source: Bool) -> ATLPackageLookup? {
        guard let first = source ? sourceMetamodels[alias] : targetMetamodels[alias] else { return nil }
        return ATLPackageLookup(roots: roots(for: alias, first: first))
    }

    /// Resolves a package-aware type, leaving simple singleton types to the standard ATL rules.
    ///
    /// - Parameters:
    ///   - typeName: An ATL type reference.
    ///   - use: The role of this reference in the module.
    /// - Returns: The resolved class for a family or explicit package path.
    /// - Throws: A type error for an unknown or ambiguous qualified class.
    func checkedType(_ typeName: String, use: ATLTypeUse = .expression) throws -> EClass? {
        let parts = typeName.split(separator: ATLLanguage.metamodelSeparator, maxSplits: 1)
        guard parts.count == 2, !parts[0].contains("(") else { return nil }
        let name = String(parts[0]), type = String(parts[1])
        let explicit = type.contains(ATLLanguage.packageSeparator)
        let source = sourceAlias(forMetamodel: name).flatMap { lookup($0, source: true) }
        let target = targetAlias(forMetamodel: name).flatMap { lookup($0, source: false) }
        guard explicit || source?.isFamily == true || target?.isFamily == true else { return nil }
        let binding: ATLPackageLookup?
        switch use {
        case .source: binding = source
        case .target: binding = target
        case .annotation, .expression: binding = source ?? target
        }
        if use == .annotation, let owner = try binding?.owner(of: type) {
            return owner.classifier as? EClass
        }
        guard let resolved = try binding?.resolve(type) else {
            throw ATLExecutionError.typeError("Unknown class '\(typeName)'")
        }
        return resolved.type
    }

    /// Measures the distance to a type using class identity within a package family.
    ///
    /// - Parameters:
    ///   - value: The receiver of a helper or type operation.
    ///   - name: The declared ATL type.
    /// - Returns: The minimum number of inheritance edges, or nil for unrelated types.
    /// - Throws: A type error for an invalid qualified type.
    func typeDistance(of value: (any EcoreValue)?, to name: String) throws -> Int? {
        guard let type = try checkedType(name) else {
            return ATLTypeMatching.distance(of: value, to: name, declaredEObject: declaresOwnEObject(name))
        }
        if type.isEObject {
            return ATLTypeMatching.distance(of: value, to: type.name)
        }
        guard let object = value as? any EObject, let actual = object.eClass as? EClass else { return nil }
        var level = [actual]
        var seen = Set<EUUID>()
        var distance = 0
        while !level.isEmpty {
            if level.contains(where: { $0.id == type.id }) { return distance }
            level = level.filter { seen.insert($0.id).inserted }.flatMap(\.eSuperTypes)
            distance += 1
        }
        return nil
    }
}
