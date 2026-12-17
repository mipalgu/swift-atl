//
//  ATLExpression.swift
//  ATL
//
//  Created by Rene Hexel on 6/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import OCL

// MARK: - Async Utilities

extension Array {
    /// Asynchronously maps over the array elements using a throwing transform function.
    func asyncMap<T>(_ transform: (Element) async throws -> T) async rethrows -> [T] {
        var results: [T] = []
        results.reserveCapacity(count)

        for element in self {
            let result = try await transform(element)
            results.append(result)
        }

        return results
    }

    /// Asynchronously maps over the array elements using a MainActor transform function.
    @MainActor
    func asyncMapMainActor<T>(_ transform: @MainActor (Element) async throws -> T) async rethrows
        -> [T]
    {
        var results: [T] = []
        results.reserveCapacity(count)

        for element in self {
            let result = try await transform(element)
            results.append(result)
        }

        return results
    }
}

// MARK: - ATL Expression Protocol

/// Protocol for ATL expressions that can be evaluated within transformation contexts.
///
/// ATL expressions form the computational foundation of the Atlas Transformation Language,
/// providing a rich expression system built upon OCL (Object Constraint Language) with
/// extensions for model transformation. Expressions are evaluated within execution contexts
/// that provide access to source and target models, variables, and helper functions.
///
/// ## Overview
///
/// ATL expressions support multiple evaluation paradigms:
/// - **Navigation expressions**: Property access and reference traversal
/// - **Operation calls**: Method invocation on objects and collections
/// - **Helper invocations**: Custom function calls defined in ATL modules
/// - **Literal values**: Constants and primitive data
/// - **Collection operations**: OCL-style collection manipulation
/// - **Conditional logic**: If-then-else expressions for branching
///
/// ## Implementation Notes
///
/// All expressions conform to `Sendable` to enable safe concurrent evaluation within
/// the ATL virtual machine's actor-based architecture. Expression evaluation is
/// asynchronous to support complex model traversals and transformation operations.
///
/// ## Example Usage
///
/// ```swift
/// let navigationExpr = ATLNavigationExpression(
///     source: ATLVariableExpression(name: "self"),
///     property: "firstName"
/// )
///
/// let result = try await navigationExpr.evaluate(in: executionContext)
/// ```
public protocol ATLExpression: Sendable, Equatable, Hashable {

    /// The source range the node was parsed from, or an empty origin for a node built in code.
    var origin: SourceOrigin { get }

    /// Evaluates the expression within the specified execution context.
    ///
    /// - Parameter context: The execution context providing model access and variable bindings
    /// - Returns: The result of evaluating the expression, or `nil` if undefined
    /// - Throws: ATL execution errors if expression evaluation failures
    @MainActor
    func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)?
}

extension ATLExpression {
    /// The source range the node was parsed from, or an empty origin for a node built in code.
    public var origin: SourceOrigin { SourceOrigin() }
}

// MARK: - Variable Expression

/// Represents a variable reference expression in ATL.
///
/// Variable expressions provide access to named variables within the current execution
/// scope, including rule parameters, pattern variables, helper parameters, and local
/// variable bindings. They form the foundation for data flow within ATL transformations.
///
/// ## Example Usage
///
/// ```swift
/// // Reference to source pattern variable
/// let sourceRef = ATLVariableExpression(name: "s")
///
/// // Reference to helper parameter
/// let paramRef = ATLVariableExpression(name: "inputValue")
/// ```
public struct ATLVariableExpression: ATLExpression, Equatable, Hashable {

    // MARK: - Properties

    /// The name of the variable to reference.
    ///
    /// Variable names must correspond to valid bindings within the current
    /// execution context, including pattern variables, parameters, and local bindings.
    public let name: String

    // MARK: - Initialisation

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new variable reference expression.
    ///
    /// - Parameters:
    ///   - name: The variable name to reference
    ///   - origin: The source range the node was parsed from.
    /// - Precondition: The variable name must be a non-empty string
    public init(name: String, origin: SourceOrigin = .init()) {
        precondition(!name.isEmpty, "Variable name must not be empty")
        self.name = name
        self.origin = origin
    }

    // MARK: - Expression Evaluation

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        return try context.getVariable(name)
    }
}

// MARK: - Navigation Expression

/// Represents property navigation expressions in ATL.
///
/// Navigation expressions provide access to object properties and references, enabling
/// traversal of model structures according to metamodel specifications. They support
/// both single-valued and multi-valued property access with automatic collection handling.
///
/// ## Overview
///
/// Navigation expressions handle several navigation patterns:
/// - **Attribute access**: Simple property value retrieval
/// - **Reference navigation**: Traversal of object relationships
/// - **Collection navigation**: Access to multi-valued properties
/// - **Opposite navigation**: Reverse reference traversal
/// - **Meta-property access**: Reflection-based property queries
///
/// ## Example Usage
///
/// ```swift
/// // Navigate to firstName property
/// let firstNameExpr = ATLNavigationExpression(
///     source: ATLVariableExpression(name: "member"),
///     property: "firstName"
/// )
///
/// // Navigate to family reference
/// let familyExpr = ATLNavigationExpression(
///     source: ATLVariableExpression(name: "member"),
///     property: "family"
/// )
/// ```
public struct ATLNavigationExpression: ATLExpression, Sendable, Equatable, Hashable {

    // MARK: - Properties

    /// The source expression to navigate from.
    ///
    /// The source expression is evaluated first, and its result serves as the
    /// starting point for property navigation.
    public let source: any ATLExpression

    /// The property name to navigate to.
    ///
    /// Property names must correspond to valid features defined in the source
    /// object's metamodel class specification.
    public let property: String

    // MARK: - Initialisation

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new navigation expression.
    ///
    /// - Parameters:
    ///   - source: The source expression to navigate from
    ///   - property: The property name to navigate to
    ///   - origin: The source range the node was parsed from.
    ///
    /// - Precondition: The property name must be a non-empty string
    public init(source: any ATLExpression, property: String, origin: SourceOrigin = .init()) {
        precondition(!property.isEmpty, "Property name must not be empty")
        self.source = source
        self.property = property
        self.origin = origin
    }

    // MARK: - Expression Evaluation

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        // Intercept thisModule.attribute as a context-free helper attribute
        if let varExpr = source as? ATLVariableExpression, varExpr.name == "thisModule" {
            return try await context.dispatchThisModuleAttribute(property)
        }

        guard let sourceObject = try await source.evaluate(in: context) else {
            return nil
        }

        return try await context.navigate(from: sourceObject, property: property)
    }

    // MARK: - Equatable

    public static func == (lhs: ATLNavigationExpression, rhs: ATLNavigationExpression) -> Bool {
        return lhs.property == rhs.property && AnyHashable(lhs.source) == AnyHashable(rhs.source)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(property)
        hasher.combine(AnyHashable(source))
    }
}

// MARK: - Helper Call Expression

/// Represents helper function invocation expressions in ATL.
///
/// Helper call expressions enable invocation of custom functions defined within ATL
/// modules, providing extensibility beyond the standard OCL library. They support
/// both contextual and context-free helper invocation with parameter passing.
///
/// ## Example Usage
///
/// ```swift
/// // Call context-free helper
/// let utilityCall = ATLHelperCallExpression(
///     helperName: "formatName",
///     arguments: [firstNameExpr, lastNameExpr]
/// )
///
/// // Call contextual helper (context provided by execution environment)
/// let contextualCall = ATLHelperCallExpression(
///     helperName: "familyName",
///     arguments: []
/// )
/// ```
public struct ATLHelperCallExpression: ATLExpression, Equatable, Hashable {

    // MARK: - Properties

    /// The name of the helper function to invoke.
    ///
    /// Helper names must correspond to valid helper definitions within the
    /// current ATL module's helper registry.
    public let helperName: String

    /// The argument expressions to pass to the helper function.
    ///
    /// Arguments are evaluated in order and passed to the helper function
    /// according to its parameter specification.
    public let arguments: [any ATLExpression]

    // MARK: - Initialisation

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new helper call expression.
    ///
    /// - Parameters:
    ///   - helperName: The name of the helper function to invoke
    ///   - arguments: The argument expressions to pass
    ///   - origin: The source range the node was parsed from.
    ///
    /// - Precondition: The helper name must be a non-empty string
    public init(helperName: String, arguments: [any ATLExpression] = [], origin: SourceOrigin = .init()) {
        precondition(!helperName.isEmpty, "Helper name must not be empty")
        self.helperName = helperName
        self.arguments = arguments
        self.origin = origin
    }

    // MARK: - Expression Evaluation

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        // Evaluate all arguments
        var evaluatedArgs: [(any EcoreValue)?] = []
        for argument in arguments {
            let value = try await argument.evaluate(in: context)
            evaluatedArgs.append(value)
        }

        return try await context.callHelper(helperName, arguments: evaluatedArgs)
    }

    // MARK: - Equatable

    public static func == (lhs: ATLHelperCallExpression, rhs: ATLHelperCallExpression) -> Bool {
        guard lhs.helperName == rhs.helperName && lhs.arguments.count == rhs.arguments.count else {
            return false
        }

        // Compare each argument using proper Equatable conformance
        for (leftArg, rightArg) in zip(lhs.arguments, rhs.arguments) {
            if AnyHashable(leftArg) != AnyHashable(rightArg) {
                return false
            }
        }

        return true
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(helperName)
        hasher.combine(arguments.count)
        for argument in arguments {
            hasher.combine(AnyHashable(argument))
        }
    }
}

// MARK: - Literal Expression

/// Represents literal value expressions in ATL.
///
/// Literal expressions provide direct access to constant values within ATL transformations,
/// including primitive types, strings, collections, and special values like `null`.
/// They form the foundation for constant data within transformation specifications.
///
/// ## Example Usage
///
/// ```swift
/// // String literal
/// let stringLiteral = ATLLiteralExpression(value: "Hello, World!")
///
/// // Number literal
/// let numberLiteral = ATLLiteralExpression(value: 42)
///
/// // Boolean literal
/// let boolLiteral = ATLLiteralExpression(value: true)
///
/// // Null literal
/// let nullLiteral = ATLLiteralExpression(value: nil)
/// ```
public struct ATLLiteralExpression: ATLExpression, Equatable, Hashable {

    // MARK: - Properties

    /// The literal value represented by this expression.
    ///
    /// Supported literal types include `String`, `Int`, `Double`, `Bool`,
    /// and `nil` for null values. Complex literals like collections are
    /// handled through specialised expression types.
    public let value: (any EcoreValue)?

    // MARK: - Initialisation

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new literal expression.
    ///
    /// - Parameters:
    ///   - value: The literal value to represent
    ///   - origin: The source range the node was parsed from.
    public init(value: (any EcoreValue)?, origin: SourceOrigin = .init()) {
        self.value = value
        self.origin = origin
    }

    // MARK: - Expression Evaluation

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        return value
    }

    // MARK: - Equatable

    public static func == (lhs: ATLLiteralExpression, rhs: ATLLiteralExpression) -> Bool {
        // Handle nil cases
        guard let lhsValue = lhs.value, let rhsValue = rhs.value else {
            return lhs.value == nil && rhs.value == nil
        }

        // Use string representation for comparison of arbitrary types
        return String(describing: lhsValue) == String(describing: rhsValue)
    }

    public func hash(into hasher: inout Hasher) {
        if let value = value {
            hasher.combine(String(describing: value))
        } else {
            hasher.combine("nil")
        }
    }
}

// MARK: - Type Literal Expression

/// Represents type literal expressions in ATL/OCL.
///
/// Type literals represent references to types that can be used in operations like
/// `oclIsKindOf()` or as generic type parameters. They support both simple types
/// and metamodel-qualified types.
///
/// ## Overview
///
/// Type literals can represent:
/// - **Simple types**: `String`, `Integer`, `Boolean`
/// - **Metamodel-qualified types**: `Class!Class`, `UML!Package`
/// - **Generic types**: `Sequence(Integer)`, `Set(String)`
///
/// ## Example Usage
///
/// ```swift
/// // Simple type literal
/// let stringType = ATLTypeLiteralExpression(typeName: "String")
///
/// // Metamodel-qualified type literal
/// let classType = ATLTypeLiteralExpression(typeName: "Class!Class")
///
/// // Generic type literal
/// let seqType = ATLTypeLiteralExpression(typeName: "Sequence(Integer)")
/// ```
public struct ATLTypeLiteralExpression: ATLExpression, Sendable, Equatable, Hashable {

    // MARK: - Properties

    /// The type name represented by this expression.
    ///
    /// This can be a simple type name, a metamodel-qualified type (Model!Type),
    /// or a generic type with parameters.
    public let typeName: String

    // MARK: - Initialisation

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new type literal expression.
    ///
    /// - Parameters:
    ///   - typeName: The type name to represent
    ///   - origin: The source range the node was parsed from.
    public init(typeName: String, origin: SourceOrigin = .init()) {
        precondition(!typeName.isEmpty, "Type name must not be empty")
        self.typeName = typeName
        self.origin = origin
    }

    // MARK: - Expression Evaluation

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        // Type literals evaluate to their string representation
        // This allows them to be used in type-checking operations
        return typeName
    }

    // MARK: - Equatable & Hashable

    public static func == (lhs: ATLTypeLiteralExpression, rhs: ATLTypeLiteralExpression) -> Bool {
        return lhs.typeName == rhs.typeName
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(typeName)
    }
}

// MARK: - Binary Operation Expression

/// Represents binary operation expressions in ATL.
///
/// Binary operation expressions support arithmetic, logical, comparison, and collection
/// operations between two operand expressions. They provide the computational foundation
/// for complex transformation logic and conditional evaluation.
///
/// ## Overview
///
/// Supported operation categories include:
/// - **Arithmetic**: Addition, subtraction, multiplication, division, modulo
/// - **Comparison**: Equality, inequality, relational comparisons
/// - **Logical**: Boolean AND, OR operations
/// - **Collection**: Union, intersection, difference operations
/// - **String**: Concatenation and pattern matching
///
/// ## Division
///
/// `/` divides two Integers into a Real, as in OCL and Eclipse ATL, unless the
/// ``ATLExecutionContext/options`` select the truncating division of swift-atl 0.6.
/// `div` and `mod` take Integer operands: `div` truncates the quotient towards zero
/// and `mod` gives the remainder with the sign of the dividend, so `-7 div 2` is `-3`
/// and `-7 mod 2` is `-1`. Division by zero is an error.
///
/// ## Example Usage
///
/// ```swift
/// // Arithmetic operation
/// let addition = ATLBinaryExpression(
///     left: ATLVariableExpression(name: "x"),
///     operator: .plus,
///     right: ATLLiteralExpression(value: 10)
/// )
///
/// // Comparison operation
/// let comparison = ATLBinaryExpression(
///     left: ATLVariableExpression(name: "age"),
///     operator: .greaterThan,
///     right: ATLLiteralExpression(value: 18)
/// )
/// ```
public struct ATLBinaryExpression: ATLExpression, Sendable, Equatable, Hashable {

    // MARK: - Properties

    /// The left operand expression.
    public let left: any ATLExpression

    /// The binary operator to apply.
    public let `operator`: ATLBinaryOperator

    /// The right operand expression.
    public let right: any ATLExpression

    // MARK: - Initialisation

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new binary operation expression.
    ///
    /// - Parameters:
    ///   - left: The left operand expression
    ///   - operator: The binary operator to apply
    ///   - right: The right operand expression
    ///   - origin: The source range the node was parsed from.
    public init(left: any ATLExpression, `operator`: ATLBinaryOperator, right: any ATLExpression, origin: SourceOrigin = .init()) {
        self.left = left
        self.`operator` = `operator`
        self.right = right
        self.origin = origin
    }

    // MARK: - Expression Evaluation

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        let leftValue = try await left.evaluate(in: context)
        if let decided = ATLOperatorSemantics.shortCircuit(self.`operator`, left: leftValue) {
            return decided.value
        }
        let rightValue = try await right.evaluate(in: context)

        if let result = try ATLOperatorSemantics.evaluate(
            self.`operator`, left: leftValue, right: rightValue,
            integerDivision: context.options.integerDivision)
        {
            return result.value
        }
        return try await evaluateOperation(leftValue, self.`operator`, rightValue)
    }

    /// Evaluates the binary operation with the given operands using swift-ecore's OCL library.
    ///
    /// - Parameters:
    ///   - leftValue: The evaluated left operand
    ///   - operator: The binary operator
    ///   - rightValue: The evaluated right operand
    /// - Returns: The result of the operation
    /// - Throws: ATL execution errors for invalid operations
    private func evaluateOperation(
        _ leftValue: (any EcoreValue)?, _ operator: ATLBinaryOperator,
        _ rightValue: (any EcoreValue)?
    )
        async throws -> (any EcoreValue)?
    {
        guard let left = leftValue, let right = rightValue else {
            throw ATLExecutionError.invalidOperation("Binary operation requires non-nil operands")
        }

        do {
            switch `operator` {
            case .plus:
                return try add(left, right)
            case .minus:
                return try subtract(left, right)
            case .multiply:
                return try multiply(left, right)
            case .divide:
                return try divide(left, right)
            case .modulo:
                return try modulo(left, right)
            case .equals:
                return equals(left, right)
            case .notEquals:
                return notEquals(left, right)
            case .lessThan:
                return try lessThan(left, right)
            case .lessThanOrEqual:
                return try lessThanOrEqual(left, right)
            case .greaterThan:
                return try greaterThan(left, right)
            case .greaterThanOrEqual:
                return try greaterThanOrEqual(left, right)
            case .and:
                return try and(left, right)
            case .or:
                return try or(left, right)
            case .implies:
                return try implies(left, right)
            case .xor, .integerDivide:
                throw ATLExecutionError.unsupportedOperation(
                    "Operator '\(`operator`.rawValue)' is evaluated before the OCL library is consulted")
            case .union:
                return EcoreValueArray(try union(left, right))
            case .intersection:
                return EcoreValueArray(try intersection(left, right))
            case .difference:
                return EcoreValueArray(try difference(left, right))
            case .includes:
                return try includes(left, right)
            case .excludes:
                return try excludes(left, right)
            }
        } catch let error as OCLError {
            // Convert OCL errors to ATL errors for consistent error handling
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
        }
    }

    // MARK: - Equatable

    public static func == (lhs: ATLBinaryExpression, rhs: ATLBinaryExpression)
        -> Bool
    {
        return lhs.`operator` == rhs.`operator`
            && AnyHashable(lhs.left) == AnyHashable(rhs.left)
            && AnyHashable(lhs.right) == AnyHashable(rhs.right)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(`operator`)
        hasher.combine(AnyHashable(left))
        hasher.combine(AnyHashable(right))
    }
}

// MARK: - Additional Expression Types

/// Conditional expression for if-then-else constructs.
public struct ATLConditionalExpression: ATLExpression, Sendable, Equatable, Hashable {
    /// The condition expression to evaluate.
    public let condition: any ATLExpression

    /// The expression to evaluate if condition is true.
    public let thenExpression: any ATLExpression

    /// The expression to evaluate if condition is false.
    public let elseExpression: any ATLExpression

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a conditional expression.
    ///
    /// - Parameters:
    ///   - condition: Expression that evaluates to a boolean
    ///   - thenExpression: Expression for true condition
    ///   - elseExpression: Expression for false condition
    ///   - origin: The source range the node was parsed from.
    public init(
        condition: any ATLExpression, thenExpression: any ATLExpression,
        elseExpression: any ATLExpression,
        origin: SourceOrigin = .init()
    ) {
        self.condition = condition
        self.thenExpression = thenExpression
        self.elseExpression = elseExpression
        self.origin = origin
    }

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        let conditionValue = try await condition.evaluate(in: context)
        let conditionBool = (conditionValue as? Bool) ?? false

        if conditionBool {
            return try await thenExpression.evaluate(in: context)
        } else {
            return try await elseExpression.evaluate(in: context)
        }
    }

    public static func == (lhs: ATLConditionalExpression, rhs: ATLConditionalExpression) -> Bool {
        return AnyHashable(lhs.condition) == AnyHashable(rhs.condition)
            && AnyHashable(lhs.thenExpression) == AnyHashable(rhs.thenExpression)
            && AnyHashable(lhs.elseExpression) == AnyHashable(rhs.elseExpression)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(AnyHashable(condition))
        hasher.combine(AnyHashable(thenExpression))
        hasher.combine(AnyHashable(elseExpression))
    }
}

/// Unary operation expression for not, minus, etc.
public struct ATLUnaryExpression: ATLExpression, Sendable, Equatable, Hashable {
    /// The unary operator.
    public let `operator`: ATLUnaryOperator

    /// The operand expression.
    public let operand: any ATLExpression

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a unary operation expression.
    ///
    /// - Parameters:
    ///   - operator: The unary operator
    ///   - operand: The operand expression
    ///   - origin: The source range the node was parsed from.
    public init(`operator`: ATLUnaryOperator, operand: any ATLExpression, origin: SourceOrigin = .init()) {
        self.`operator` = `operator`
        self.operand = operand
        self.origin = origin
    }

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        guard let operandValue = try await operand.evaluate(in: context) else {
            throw ATLExecutionError.invalidOperation("Unary operation requires non-nil operand")
        }

        do {
            switch `operator` {
            case .not:
                return try not(operandValue)
            case .minus:
                return try negate(operandValue)
            }
        } catch let error as OCLError {
            // Convert OCL errors to ATL errors for consistent error handling
            switch error {
            case .typeError(let message):
                throw ATLExecutionError.typeError(message)
            case .invalidArguments(let message):
                throw ATLExecutionError.invalidOperation(message)
            default:
                throw ATLExecutionError.runtimeError(error.description)
            }
        }
    }

    public static func == (lhs: ATLUnaryExpression, rhs: ATLUnaryExpression)
        -> Bool
    {
        return lhs.`operator` == rhs.`operator`
            && AnyHashable(lhs.operand) == AnyHashable(rhs.operand)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(`operator`)
        hasher.combine(AnyHashable(operand))
    }
}

// MARK: - Let Expression

/// Represents let expressions in ATL/OCL for local variable bindings.
///
/// Let expressions introduce local variable bindings that are visible within
/// the `in` expression scope, following the OCL syntax:
/// ```
/// let varName : Type = initExpression in bodyExpression
/// ```
///
/// ## Example Usage
///
/// ```swift
/// let letExpr = ATLLetExpression(
///     variableName: "avgPages",
///     variableType: "Real",
///     initExpression: ATLBinaryExpression(...),
///     inExpression: bodyExpression
/// )
/// ```
public struct ATLLetExpression: ATLExpression, Sendable, Equatable, Hashable {
    /// The variable name for the let binding.
    public let variableName: String

    /// The optional type annotation for the variable.
    public let variableType: String?

    /// The initialisation expression for the variable.
    public let initExpression: any ATLExpression

    /// The body expression evaluated with the variable binding in scope.
    public let inExpression: any ATLExpression

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a let expression.
    ///
    /// - Parameters:
    ///   - variableName: The name of the variable to bind
    ///   - variableType: Optional type annotation
    ///   - initExpression: Expression to initialise the variable
    ///   - inExpression: Expression evaluated with the binding in scope
    ///   - origin: The source range the node was parsed from.
    public init(
        variableName: String,
        variableType: String? = nil,
        initExpression: any ATLExpression,
        inExpression: any ATLExpression,
        origin: SourceOrigin = .init()
    ) {
        precondition(!variableName.isEmpty, "Variable name must not be empty")
        self.variableName = variableName
        self.variableType = variableType
        self.initExpression = initExpression
        self.inExpression = inExpression
        self.origin = origin
    }

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        // Evaluate the initialisation expression
        let initValue = try await initExpression.evaluate(in: context)

        // Create new scope for the let binding
        context.pushScope()
        defer {
            context.popScope()
        }

        // Bind the variable in the new scope
        context.setVariable(variableName, value: initValue)

        // Evaluate the in expression with the binding
        return try await inExpression.evaluate(in: context)
    }

    public static func == (lhs: ATLLetExpression, rhs: ATLLetExpression) -> Bool {
        return lhs.variableName == rhs.variableName
            && lhs.variableType == rhs.variableType
            && AnyHashable(lhs.initExpression) == AnyHashable(rhs.initExpression)
            && AnyHashable(lhs.inExpression) == AnyHashable(rhs.inExpression)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(variableName)
        hasher.combine(variableType)
        hasher.combine(AnyHashable(initExpression))
        hasher.combine(AnyHashable(inExpression))
    }
}

// MARK: - Tuple Expression

/// Represents an ATL/OCL tuple expression with typed fields.
///
/// Tuple expressions create structured composite values with named fields, which
/// evaluate to an ``ATLTupleValue``, following the OCL syntax:
/// ```
/// Tuple{field1 : Type1 = value1, field2 : Type2 = value2, ...}
/// ```
///
/// ## Example Usage
///
/// ```swift
/// let tupleExpr = ATLTupleExpression(
///     fields: [
///         ("author", "String", ATLNavigationExpression(...)),
///         ("pages", "Integer", ATLNavigationExpression(...))
///     ]
/// )
/// ```
public struct ATLTupleExpression: ATLExpression, Sendable, Equatable, Hashable {
    /// Tuple field definition.
    public typealias TupleField = (name: String, type: String?, value: any ATLExpression)

    /// The fields of the tuple.
    public let fields: [TupleField]

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new tuple expression.
    ///
    /// - Parameters:
    ///   - fields: The tuple fields with names, optional types, and value expressions
    ///   - origin: The source range the node was parsed from.
    public init(fields: [TupleField], origin: SourceOrigin = .init()) {
        self.fields = fields
        self.origin = origin
    }

    /// Evaluates the fields into a tuple value.
    ///
    /// - Parameter context: The execution context.
    /// - Returns: An ``ATLTupleValue`` with one part per field, in field order; a field
    ///   whose value is undefined gives an undefined part.
    /// - Throws: The errors of evaluating a field.
    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        var parts: [(name: String, value: (any EcoreValue)?)] = []
        parts.reserveCapacity(fields.count)
        for field in fields {
            parts.append((field.name, try await field.value.evaluate(in: context)))
        }
        return ATLTupleValue(parts: parts)
    }

    public static func == (lhs: ATLTupleExpression, rhs: ATLTupleExpression) -> Bool {
        guard lhs.fields.count == rhs.fields.count else { return false }

        for (lField, rField) in zip(lhs.fields, rhs.fields) {
            guard lField.name == rField.name && lField.type == rField.type else {
                return false
            }
            guard AnyHashable(lField.value) == AnyHashable(rField.value) else {
                return false
            }
        }

        return true
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(fields.count)
        for field in fields {
            hasher.combine(field.name)
            hasher.combine(field.type)
            hasher.combine(AnyHashable(field.value))
        }
    }
}

/// Method call expression for OCL-style method invocations.
public struct ATLMethodCallExpression: ATLExpression, Sendable, Equatable, Hashable {
    /// The receiver expression.
    public let receiver: any ATLExpression

    /// The method name.
    public let methodName: String

    /// The method arguments.
    public let arguments: [any ATLExpression]

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a method call expression.
    ///
    /// - Parameters:
    ///   - receiver: The object on which to call the method
    ///   - methodName: The name of the method
    ///   - arguments: The method arguments
    ///   - origin: The source range the node was parsed from.
    public init(
        receiver: any ATLExpression, methodName: String, arguments: [any ATLExpression] = [],
        origin: SourceOrigin = .init()
    ) {
        self.receiver = receiver
        self.methodName = methodName
        self.arguments = arguments
        self.origin = origin
    }

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        // Intercept thisModule.method() before evaluating the receiver
        if let varExpr = receiver as? ATLVariableExpression, varExpr.name == "thisModule" {
            let argumentValues = try await evaluateArguments(in: context)
            return try await context.dispatchThisModuleMethod(methodName, arguments: argumentValues)
        }

        let receiverValue = try await receiver.evaluate(in: context)

        // Operations whose arguments are type names or iterator lambdas
        if let result = try await ATLTypeOperations.evaluate(
            methodName: methodName, receiver: receiverValue, arguments: arguments, context: context)
        {
            return result.value
        }
        if arguments.count == 1, let lambdaArg = arguments[0] as? ATLLambdaExpression,
            let result = try await ATLLambdaOperations.evaluate(
                methodName: methodName, receiver: receiverValue, lambda: lambdaArg, context: context)
        {
            return result.value
        }
        // An iterator body cannot be evaluated without its iterator variables
        if arguments.contains(where: { $0 is ATLLambdaExpression }) {
            throw ATLExecutionError.unsupportedOperation(
                ATLExecutionMessage.unknownIteratorOperation(methodName))
        }

        // For collection operations that need lambda expressions, pass them directly
        if isCollectionOperation(methodName) && arguments.count == 1 {
            if let lambdaArg = arguments[0] as? ATLLambdaExpression {
                return try await dispatchCollectionMethod(
                    methodName: methodName,
                    receiver: receiverValue,
                    lambdaExpression: lambdaArg,
                    context: context
                )
            }
        }

        let argumentValues = try await evaluateArguments(in: context)

        // Handle built-in OCL methods with proper overloading support
        return try await dispatchMethod(
            methodName: methodName,
            receiver: receiverValue,
            arguments: argumentValues,
            context: context
        )
    }

    private func evaluateArguments(in context: ATLExecutionContext) async throws -> [(
        any EcoreValue
    )?] {
        var results: [(any EcoreValue)?] = []
        for arg in arguments {
            results.append(try await arg.evaluate(in: context))
        }
        return results
    }

    /// Check if a method name is a collection operation that requires lambda expressions.
    private func isCollectionOperation(_ methodName: String) -> Bool {
        return ["select", "reject", "collect", "exists", "forAll", "one"].contains(methodName)
    }

    /// Dispatch collection methods that work with lambda expressions directly.
    private func dispatchCollectionMethod(
        methodName: String,
        receiver: (any EcoreValue)?,
        lambdaExpression: ATLLambdaExpression,
        context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        switch methodName {
        case "select":
            return try await handleSelectWithLambda(receiver, lambdaExpression, context)
        case "reject":
            return try await handleRejectWithLambda(receiver, lambdaExpression, context)
        case "collect":
            return try await handleCollectWithLambda(receiver, lambdaExpression, context)
        case "exists":
            return try await handleExistsWithLambda(receiver, lambdaExpression, context)
        case "forAll":
            return try await handleForAllWithLambda(receiver, lambdaExpression, context)
        case "one":
            return try await handleOneWithLambda(receiver, lambdaExpression, context)
        default:
            throw ATLExecutionError.invalidOperation("Unknown collection operation: \(methodName)")
        }
    }

    /// Dispatches method calls with proper ATL/OCL overloading support.
    ///
    /// This method handles method resolution based on both method name and argument types,
    /// ensuring compliance with ATL/OCL method overloading semantics.
    @MainActor
    private func dispatchMethod(
        methodName: String,
        receiver: (any EcoreValue)?,
        arguments: [(any EcoreValue)?],
        context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {

        // Debug: Track method dispatch
        if context.debug {
            let receiverType = receiver.map { "\(type(of: $0))" } ?? "nil"
            print("[ATL DEBUG] Dispatching method '\(methodName)' on receiver: \(receiverType)")
            print("[ATL DEBUG] Arguments count: \(arguments.count)")
        }

        if let result = try await ATLBuiltinOperations.evaluate(
            methodName: methodName, receiver: receiver, arguments: arguments, context: context)
        {
            return result.value
        }

        // Method signature: methodName + argument count + argument types
        let signature = createMethodSignature(methodName: methodName, arguments: arguments)

        switch signature {
        // ATL-specific operations that cannot be delegated
        case let sig where sig.starts(with: "allInstances"):
            return try await handleAllInstances(receiver, in: context)

        // Complex collection operations requiring ATL context
        case let sig where sig.starts(with: "select") && arguments.count == 1:
            return try await handleSelect(receiver, arguments[0], context)
        case let sig where sig.starts(with: "reject") && arguments.count == 1:
            return try await handleReject(receiver, arguments[0], context)
        case let sig where sig.starts(with: "collect") && arguments.count == 1:
            return try await handleCollect(receiver, arguments[0], context)
        case let sig where sig.starts(with: "exists") && arguments.count == 1:
            return try await handleExists(receiver, arguments[0], context)
        case let sig where sig.starts(with: "forAll") && arguments.count == 1:
            return try await handleForAll(receiver, arguments[0], context)
        case let sig where sig.starts(with: "one") && arguments.count == 1:
            return try await handleOne(receiver, arguments[0], context)
        case let sig where sig.starts(with: "iterate") && arguments.count == 2:
            return try await handleIterate(receiver, arguments[0], arguments[1], context)
        case let sig where sig.starts(with: "sortedBy") && arguments.count == 1:
            return try await handleSortedBy(receiver, arguments[0], context)

        // Collection query operations
        case let sig where sig.starts(with: "size"):
            return try handleSize(receiver)
        case let sig where sig.starts(with: "isEmpty"):
            return try handleIsEmpty(receiver)
        case let sig where sig.starts(with: "notEmpty"):
            return try handleNotEmpty(receiver)
        case let sig where sig.starts(with: "first") && arguments.isEmpty:
            return try handleFirst(receiver)
        case let sig where sig.starts(with: "last") && arguments.isEmpty:
            return try handleLast(receiver)
        case let sig where sig.starts(with: "includes") && arguments.count == 1:
            return try handleIncludes(receiver, arguments[0])
        case let sig where sig.starts(with: "excludes") && arguments.count == 1:
            return try handleExcludes(receiver, arguments[0])
        case let sig where sig.starts(with: "union") && arguments.count == 1:
            return try handleUnion(receiver, arguments[0])
        case let sig where sig.starts(with: "intersection") && arguments.count == 1:
            return try handleIntersection(receiver, arguments[0])
        case let sig where sig.starts(with: "flatten"):
            return try handleFlatten(receiver)
        case let sig where sig.starts(with: "asSequence"):
            return try handleAsSequence(receiver)
        case let sig where sig.starts(with: "asSet"):
            return try handleAsSet(receiver)
        case let sig where sig.starts(with: "asBag"):
            return try handleAsBag(receiver)
        case let sig where sig.starts(with: "asOrderedSet"):
            return try handleAsOrderedSet(receiver)

        // OCL meta-operations
        case let sig where sig.starts(with: "oclIsUndefined"):
            return handleOclIsUndefined(receiver)
        case let sig where sig.starts(with: "oclIsKindOf") && arguments.count == 1:
            return try handleOclIsKindOf(receiver, arguments[0], context)

        // Numeric operations
        case let sig where sig.starts(with: "mod") && arguments.count == 1:
            return try handleMod(receiver, arguments[0])
        case let sig where sig.starts(with: "power") && arguments.count == 1:
            return try handlePower(receiver, arguments[0])

        // String operations
        case let sig where sig.starts(with: "toUpperCase"):
            return try handleToUpperCase(receiver)

        // ATL-specific operations not in OCL standard library
        case let sig where sig.starts(with: "isEven"):
            return try handleIsEven(receiver)
        case let sig where sig.starts(with: "square"):
            return try handleSquare(receiver)
        case let sig where sig.starts(with: "toString"):
            return try handleToString(receiver)
        case let sig where sig.starts(with: "reverse"):
            return try handleReverse(receiver)

        default:
            // First try to delegate to ECoreExecutionEngine for standard OCL methods
            do {
                // Build context for ECore evaluation
                var ecoreContext: [String: any EcoreValue] = [:]
                ecoreContext["__receiver"] = receiver
                for (index, argument) in arguments.enumerated() {
                    ecoreContext["__arg\(index)"] = argument
                }

                // Create a method call expression that the ECore engine can handle
                let methodCallExpr = ECoreExpression.methodCall(
                    receiver: ECoreExpression.variable(name: "__receiver"),
                    methodName: methodName,
                    arguments: arguments.enumerated().map { index, _ in
                        ECoreExpression.variable(name: "__arg\(index)")
                    }
                )

                return try await context.executionEngine.evaluate(methodCallExpr, context: ecoreContext)
            } catch {
                // If ECoreExecutionEngine doesn't support the method, fall through to helper dispatch
            }

            // If not an OCL method, try to call as a context-free helper with the receiver as 'self'
            if let receiver = receiver {
                if context.debug {
                    print("[ATL DEBUG] Using regular helper call path for '\(methodName)'")
                }
                context.setVariable("self", value: receiver)
                defer { context.setVariable("self", value: nil) }

                do {
                    return try await context.callHelper(methodName, arguments: arguments)
                } catch ATLExecutionError.helperNotFound(_) {
                    // Helper not found, fall through to error
                } catch {
                    // Other helper evaluation error, rethrow
                    throw error
                }
            }

            throw ATLExecutionError.unsupportedOperation(
                "Method signature '\(signature)' not supported")
        }
    }

    /// Creates a method signature string for proper overloading resolution.
    ///
    /// Each argument is named by its ATL type: an Integer or a Real of any precision, a
    /// String, a Boolean, a collection, the undefined value or any other value.
    ///
    /// - Parameters:
    ///   - methodName: The name of the method.
    ///   - arguments: The evaluated arguments.
    /// - Returns: The signature, such as `max(Integer)`.
    private func createMethodSignature(methodName: String, arguments: [(any EcoreValue)?]) -> String
    {
        let argTypes = arguments.map { arg in
            guard let arg = arg else { return "OclVoid" }
            switch arg {
            case is String: return "String"
            case is Int: return "Integer"
            case is Double: return "Real"
            case is Bool: return "Boolean"
            case is EBigInteger: return "Integer"
            case is EBigDecimal: return "Real"
            case is EcoreValueArray: return "Collection"
            case is [Any]: return "Collection"
            default: return "OclAny"
            }
        }

        return "\(methodName)(\(argTypes.joined(separator: ",")))"
    }

    @MainActor
    private func handleAllInstances(
        _ receiverValue: (any EcoreValue)?, in context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        // Extract type name from receiver (should be a type reference)
        guard let typeName = receiverValue as? String else {
            throw ATLExecutionError.typeError("allInstances() requires type name as receiver")
        }

        // Parse type specification (e.g., "MyMetamodel!MyClass")
        let typeComponents = typeName.split(separator: "!")
        guard typeComponents.count == 2 else {
            throw ATLExecutionError.typeError(
                "Invalid type specification for allInstances(): '\(typeName)'"
            )
        }

        let metamodelName = String(typeComponents[0])
        let className = String(typeComponents[1])

        // Find the model alias that uses this metamodel
        guard let modelAlias = context.module.sourceAlias(forMetamodel: metamodelName) else {
            throw ATLExecutionError.invalidOperation("No source model found for metamodel '\(metamodelName)'")
        }

        // Get the source resource for the specified model
        guard let sourceResource = context.getSource(modelAlias) else {
            throw ATLExecutionError.invalidOperation("Source model '\(modelAlias)' not found")
        }

        // Get the module to access metamodels
        guard let lookup = context.module.lookup(modelAlias, source: true) else {
            throw ATLExecutionError.invalidOperation("Source metamodel '\(modelAlias)' not found")
        }

        // Find the specified class in the metamodel
        guard let eClass = try lookup.resolve(className)?.type else {
            throw ATLExecutionError.typeError(
                "Class '\(className)' not found in metamodel '\(modelAlias)'"
            )
        }

        // Get all instances of this class from the source resource
        if context.dependencyRecorder.isRecording { context.recordExtent(eClass.name, isSource: true) }
        let instances = await ATLTypeMatching.instances(of: eClass, in: sourceResource, byIdentity: lookup.requiresIdentity(className))

        // Return an EcoreValueArray containing all instances
        return EcoreValueArray(instances.map { $0 as any EcoreValue })
    }

    private func handleSize(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        if let stringValue = receiverValue as? String {
            return stringValue.count
        }
        return toCollection(receiverValue).count
    }

    private func handleIsEmpty(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        if let stringValue = receiverValue as? String {
            return stringValue.isEmpty
        }
        return toCollection(receiverValue).isEmpty
    }

    /// Handles `mod(divisor)`, the remainder of dividing two Integers.
    ///
    /// The remainder has the sign of the dividend. Integers of arbitrary precision, and the
    /// smallest `Int` divided by -1, give their remainder exactly, as the OCL library does.
    ///
    /// - Parameters:
    ///   - receiverValue: The dividend.
    ///   - argument: The divisor.
    /// - Returns: The remainder.
    /// - Throws: ``ATLExecutionError/typeError(_:)`` when an operand is not an Integer, and
    ///   ``ATLExecutionError/divisionByZero`` when the divisor is zero.
    private func handleMod(_ receiverValue: (any EcoreValue)?, _ argument: (any EcoreValue)?) throws
        -> (any EcoreValue)?
    {
        guard let leftInt = receiverValue as? Int,
            let rightInt = argument as? Int
        else {
            guard ATLNumbers.areIntegers(receiverValue, argument), let receiverValue, let argument else {
                throw ATLExecutionError.typeError("Modulo requires integer operands")
            }
            return try ATLNumbers.remainder(receiverValue, argument)
        }

        guard rightInt != 0 else {
            throw ATLExecutionError.divisionByZero
        }

        let (remainder, overflow) = leftInt.remainderReportingOverflow(dividingBy: rightInt)
        return overflow ? try ATLNumbers.remainder(leftInt, rightInt) : remainder
    }

    // MARK: - Additional OCL Method Implementations

    /// Handles `toString()`.
    ///
    /// A collection is written as a collection literal and a tuple as ATL writes a tuple,
    /// as ``ATLValueText`` writes them for `debug` and query results, and any other value
    /// as its text.
    ///
    /// - Parameter receiverValue: The receiver.
    /// - Returns: The text of the receiver.
    @MainActor
    private func handleToString(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        guard let value = receiverValue else {
            return "null"
        }
        if ATLCollections.isCollection(value) || value is ATLTupleValue {
            return ATLValueText.render(value)
        }
        return "\(value)"
    }

    private func handleToUpperCase(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        guard let stringValue = receiverValue as? String else {
            throw ATLExecutionError.typeError("toUpperCase() requires String receiver")
        }
        return stringValue.uppercased()
    }

    private func handleReverse(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        guard let stringValue = receiverValue as? String else {
            throw ATLExecutionError.typeError("reverse() requires String receiver")
        }
        return String(stringValue.reversed())
    }

    /// The error for a negative exponent of `power()`.
    private static let negativeExponent = ATLExecutionError.typeError("power() requires non-negative exponent")

    /// Raises an `Int` to a non-negative `Int` power using exact integer arithmetic.
    ///
    /// Returns `nil` on the first overflow so the caller can promote to arbitrary precision.
    ///
    /// - Parameters:
    ///   - base: The integer base.
    ///   - exponent: The non-negative integer exponent.
    /// - Returns: The exact power as an `Int`, or `nil` when the result lies beyond `Int`.
    private static func exactIntPower(_ base: Int, _ exponent: Int) -> Int? {
        if exponent == 0 { return 1 }
        switch base {
        case 0: return 0
        case 1: return 1
        case -1: return exponent & 1 == 0 ? 1 : -1
        default: break
        }
        var result = 1
        var factor = base
        var remaining = exponent
        while remaining > 0 {
            if remaining & 1 != 0 {
                let (product, overflow) = result.multipliedReportingOverflow(by: factor)
                guard !overflow else { return nil }
                result = product
            }
            remaining >>= 1
            if remaining > 0 {
                let (squared, overflow) = factor.multipliedReportingOverflow(by: factor)
                guard !overflow else { return nil }
                factor = squared
            }
        }
        return result
    }

    /// Handles `power(exponent)`, an Integer raised to a non-negative Integer power.
    ///
    /// The power is the exact Integer, as ``ATLNumbers/power(_:_:)`` describes: an `Int`
    /// within the range of `Int` and an ``EBigInteger`` beyond it. A power with more than
    /// ``ATLNumbers/maximumPowerBits`` bits is reported as an error.
    ///
    /// - Parameters:
    ///   - receiverValue: The base.
    ///   - argument: The exponent.
    /// - Returns: The power.
    /// - Throws: ``ATLExecutionError/typeError(_:)`` when an operand is not an Integer or the
    ///   exponent is negative, and ``ATLExecutionError/invalidOperation(_:)`` when the power
    ///   would have more than ``ATLNumbers/maximumPowerBits`` bits.
    private func handlePower(_ receiverValue: (any EcoreValue)?, _ argument: (any EcoreValue)?)
        throws -> (any EcoreValue)?
    {
        guard let base = receiverValue as? Int,
            let exponent = argument as? Int
        else {
            guard ATLNumbers.areIntegers(receiverValue, argument), let receiverValue, let argument else {
                throw ATLExecutionError.typeError("power() requires Integer operands")
            }
            guard EcoreNumber.compare(argument, 0) != .orderedAscending else {
                throw Self.negativeExponent
            }
            return try ATLNumbers.power(receiverValue, argument)
        }

        guard exponent >= 0 else {
            throw Self.negativeExponent
        }

        if let exact = Self.exactIntPower(base, exponent) {
            return exact
        }
        return try ATLNumbers.power(base, exponent)
    }

    /// Handles `isEven()`, whether an Integer is a multiple of two.
    ///
    /// - Parameter receiverValue: The Integer, of any precision.
    /// - Returns: `true` when the Integer is even.
    /// - Throws: ``ATLExecutionError/typeError(_:)`` when the receiver is not an Integer.
    private func handleIsEven(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        guard let intValue = receiverValue as? Int else {
            guard let integer = receiverValue as? EBigInteger else {
                throw ATLExecutionError.typeError("isEven() requires Integer receiver")
            }
            return try ATLNumbers.isEven(integer)
        }
        return intValue % 2 == 0
    }

    /// Handles `square()`, an Integer multiplied by itself.
    ///
    /// A square beyond the range of `Int`, and the square of an Integer of arbitrary
    /// precision, is the exact integer that the OCL library computes.
    ///
    /// - Parameter receiverValue: The Integer.
    /// - Returns: The square.
    /// - Throws: ``ATLExecutionError/typeError(_:)`` when the receiver is not an Integer.
    private func handleSquare(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        guard let intValue = receiverValue as? Int else {
            guard let integer = receiverValue as? EBigInteger else {
                throw ATLExecutionError.typeError("square() requires Integer receiver")
            }
            return try ATLNumbers.product(integer, integer)
        }
        let (square, overflow) = intValue.multipliedReportingOverflow(by: intValue)
        return overflow ? try ATLNumbers.product(intValue, intValue) : square
    }

    // MARK: - OCL Meta Operations

    /// Handles `oclIsUndefined()`, returns `true` if the receiver is `nil`.
    private func handleOclIsUndefined(_ receiverValue: (any EcoreValue)?) -> (any EcoreValue)? {
        return receiverValue == nil
    }

    /// Handles `oclIsKindOf(typeName)`, returns `true` if the receiver's class matches
    /// or is a subtype of the named class.
    ///
    /// - Parameters:
    ///   - receiverValue: The value to test.
    ///   - typeName: The name of the type, as a String.
    ///   - context: The execution context, whose module decides what `MM!EObject` names.
    /// - Returns: Whether the value conforms to the type.
    /// - Throws: ``ATLExecutionError/typeError(_:)`` when the type name is not a String.
    private func handleOclIsKindOf(
        _ receiverValue: (any EcoreValue)?, _ typeName: (any EcoreValue)?, _ context: ATLExecutionContext
    ) throws -> (any EcoreValue)? {
        guard let typeName = typeName as? String else {
            throw ATLExecutionError.typeError("oclIsKindOf() requires String type name argument")
        }
        return try context.module.typeDistance(of: receiverValue, to: typeName) != nil
    }

    /// Handles `notEmpty()`, returns `true` when the collection or string is non-empty.
    private func handleNotEmpty(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        if let stringValue = receiverValue as? String {
            return !stringValue.isEmpty
        }
        return !toCollection(receiverValue).isEmpty
    }

    // MARK: - OCL Collection Operations

    /// Handles collection `includes` operation.
    private func handleIncludes(_ receiverValue: (any EcoreValue)?, _ element: (any EcoreValue)?)
        throws -> (any EcoreValue)?
    {
        let collection = toCollection(receiverValue)

        return collection.contains { item in
            return areValuesEqual(item, element)
        }
    }

    /// Handles collection `excludes` operation.
    private func handleExcludes(_ receiverValue: (any EcoreValue)?, _ element: (any EcoreValue)?)
        throws -> (any EcoreValue)?
    {
        guard let includes = try handleIncludes(receiverValue, element) as? Bool else {
            return false
        }
        return !includes
    }

    /// Handles collection `first` operation.
    private func handleFirst(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        guard !collection.isEmpty else {
            throw ATLExecutionError.runtimeError("first() on empty collection")
        }
        return collection.first
    }

    /// Handles collection `last` operation.
    private func handleLast(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        guard !collection.isEmpty else {
            throw ATLExecutionError.runtimeError("last() on empty collection")
        }
        return collection.last
    }

    /// Handles collection `select` operation with lambda expression.
    private func handleSelectWithLambda(
        _ receiverValue: (any EcoreValue)?,
        _ lambdaExpression: ATLLambdaExpression,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        var results: [any EcoreValue] = []

        for item in collection {
            let result = try await lambdaExpression.evaluateWith(
                parameterValue: item,
                in: context
            )

            if let boolResult = result as? Bool, boolResult {
                results.append(item)
            }
        }

        return EcoreValueArray(results)
    }

    /// Handles collection `select` operation with fallback for non-lambda expressions.
    @MainActor
    private func handleSelect(
        _ receiverValue: (any EcoreValue)?,
        _ predicate: (any EcoreValue)?,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        // Fallback: without a re-evaluatable predicate, include all items
        return EcoreValueArray(collection)
    }

    /// Handles collection `reject` operation with lambda expression.
    private func handleRejectWithLambda(
        _ receiverValue: (any EcoreValue)?,
        _ lambdaExpression: ATLLambdaExpression,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        var results: [any EcoreValue] = []

        for item in collection {
            let result = try await lambdaExpression.evaluateWith(
                parameterValue: item,
                in: context
            )

            if let boolResult = result as? Bool, !boolResult {
                results.append(item)
            }
        }

        return EcoreValueArray(results)
    }

    /// Handles collection `reject` operation with fallback for non-lambda expressions.
    @MainActor
    private func handleReject(
        _ receiverValue: (any EcoreValue)?,
        _ predicate: (any EcoreValue)?,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        // Fallback without re-evaluatable predicate: return full collection
        return EcoreValueArray(toCollection(receiverValue))
    }

    /// Handles collection `collect` operation with fallback for non-lambda expressions.
    @MainActor
    private func handleCollect(
        _ receiverValue: (any EcoreValue)?,
        _ transformer: (any EcoreValue)?,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        // Fallback without re-evaluatable transformer: return full collection
        return EcoreValueArray(toCollection(receiverValue))
    }

    /// Handles collection `collect` operation with lambda expression.
    private func handleCollectWithLambda(
        _ receiverValue: (any EcoreValue)?,
        _ lambdaExpression: ATLLambdaExpression,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        var results: [any EcoreValue] = []

        for item in collection {
            let result = try await lambdaExpression.evaluateWith(
                parameterValue: item,
                in: context
            )

            if let transformedValue = result {
                results.append(transformedValue)
            }
        }

        return EcoreValueArray(results)
    }

    /// Handles collection `exists` operation with lambda expression.
    private func handleExistsWithLambda(
        _ receiverValue: (any EcoreValue)?,
        _ lambdaExpression: ATLLambdaExpression,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)

        for item in collection {
            let result = try await lambdaExpression.evaluateWith(
                parameterValue: item,
                in: context
            )

            if let boolResult = result as? Bool, boolResult {
                return true
            }
        }

        return false
    }

    /// Handles collection `exists` operation with fallback.
    @MainActor
    private func handleExists(
        _ receiverValue: (any EcoreValue)?,
        _ predicate: (any EcoreValue)?,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        return !toCollection(receiverValue).isEmpty
    }

    /// Handles collection `forAll` operation with lambda expression.
    private func handleForAllWithLambda(
        _ receiverValue: (any EcoreValue)?,
        _ lambdaExpression: ATLLambdaExpression,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)

        for item in collection {
            let result = try await lambdaExpression.evaluateWith(
                parameterValue: item,
                in: context
            )

            if let boolResult = result as? Bool, !boolResult {
                return false
            }
        }

        return true
    }

    /// Handles collection `forAll` operation with fallback.
    @MainActor
    private func handleForAll(
        _ receiverValue: (any EcoreValue)?,
        _ predicate: (any EcoreValue)?,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        return true  // Fallback assumes all pass
    }

    /// Handles collection `one` operation with lambda expression.
    private func handleOneWithLambda(
        _ receiverValue: (any EcoreValue)?,
        _ lambdaExpression: ATLLambdaExpression,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        var matchCount = 0

        for item in collection {
            let result = try await lambdaExpression.evaluateWith(
                parameterValue: item,
                in: context
            )

            if let boolResult = result as? Bool, boolResult {
                matchCount += 1
                if matchCount > 1 {
                    return false
                }
            }
        }

        return matchCount == 1
    }

    /// Handles collection `one` operation with fallback.
    @MainActor
    private func handleOne(
        _ receiverValue: (any EcoreValue)?,
        _ predicate: (any EcoreValue)?,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        return toCollection(receiverValue).count == 1
    }

    /// Handles collection `iterate` operation.
    @MainActor
    private func handleIterate(
        _ receiverValue: (any EcoreValue)?,
        _ accumulator: (any EcoreValue)?,
        _ iterator: (any EcoreValue)?,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)

        guard let iteratorExpr = iterator as? any ATLExpression else {
            throw ATLExecutionError.typeError("iterate() requires expression argument")
        }

        var accValue = accumulator

        context.pushScope()
        defer {
            context.popScope()
        }

        for item in collection {
            context.setVariable("it", value: item)
            context.setVariable("acc", value: accValue)
            accValue = try await iteratorExpr.evaluate(in: context)
        }

        return accValue
    }

    /// Handles collection type conversion to Sequence (ordered, allows duplicates).
    private func handleAsSequence(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        return EcoreValueArray(toCollection(receiverValue))
    }

    /// Handles collection type conversion to Set (unordered, no duplicates).
    private func handleAsSet(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        var seen = Set<String>()
        var unique: [any EcoreValue] = []
        for item in collection {
            let key = String(describing: item)
            if seen.insert(key).inserted {
                unique.append(item)
            }
        }
        return EcoreValueArray(unique)
    }

    /// Handles collection type conversion to Bag (unordered, allows duplicates).
    private func handleAsBag(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        return EcoreValueArray(toCollection(receiverValue))
    }

    /// Handles collection type conversion to OrderedSet (ordered, no duplicates).
    private func handleAsOrderedSet(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        return try handleAsSet(receiverValue)
    }

    /// Handles collection `union` operation.
    private func handleUnion(_ receiverValue: (any EcoreValue)?, _ other: (any EcoreValue)?)
        throws -> (any EcoreValue)?
    {
        let collection1 = toCollection(receiverValue)
        let collection2 = toCollection(other)
        return EcoreValueArray(collection1 + collection2)
    }

    /// Handles collection `intersection` operation.
    private func handleIntersection(_ receiverValue: (any EcoreValue)?, _ other: (any EcoreValue)?)
        throws -> (any EcoreValue)?
    {
        let collection1 = toCollection(receiverValue)
        let collection2 = toCollection(other)

        let result = collection1.filter { item in
            collection2.contains { areValuesEqual($0, item) }
        }
        return EcoreValueArray(result)
    }

    /// Handles collection `flatten` operation.
    private func handleFlatten(_ receiverValue: (any EcoreValue)?) throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)
        var flattened: [any EcoreValue] = []
        for item in collection {
            if let nested = item as? EcoreValueArray {
                flattened.append(contentsOf: nested.values)
            } else if let anyArray = item as? [Any] {
                flattened.append(contentsOf: anyArray.compactMap { $0 as? (any EcoreValue) })
            } else {
                flattened.append(item)
            }
        }
        return EcoreValueArray(flattened)
    }

    /// Handles collection `sortedBy` operation.
    @MainActor
    private func handleSortedBy(
        _ receiverValue: (any EcoreValue)?,
        _ keySelector: (any EcoreValue)?,
        _ context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        let collection = toCollection(receiverValue)

        guard let keySelectorExpr = keySelector as? any ATLExpression else {
            throw ATLExecutionError.typeError("sortedBy() requires expression argument")
        }

        context.pushScope()
        defer { context.popScope() }

        var itemsWithKeys: [(item: any EcoreValue, key: Any)] = []

        for item in collection {
            context.setVariable("it", value: item)
            let key = try await keySelectorExpr.evaluate(in: context)
            itemsWithKeys.append((item: item, key: key as Any))
        }

        let sortedItems = itemsWithKeys.sorted { lhs, rhs in
            compareAnyValues(lhs.key, rhs.key) < 0
        }

        return EcoreValueArray(sortedItems.map { $0.item })
    }

    // MARK: - Utility Methods

    /// Converts a value to a flat `[any EcoreValue]` for collection operations.
    ///
    /// Handles both `EcoreValueArray` (returned by `allInstances()`) and typed arrays
    /// (e.g. `[String]`) stored as `(any EcoreValue)?`. Returns an empty array for `nil`.
    private func toCollection(_ value: (any EcoreValue)?) -> [any EcoreValue] {
        return ATLCollections.elements(of: value)
    }

    /// Wraps a `[any EcoreValue]` as an `EcoreValueArray` result.
    private func wrapCollection(_ values: [any EcoreValue]) -> (any EcoreValue)? {
        return EcoreValueArray(values)
    }

    /// Compares two values for equality, handling different types appropriately.
    ///
    /// Values of the same primitive type compare by value, and a number of arbitrary
    /// precision compares with any number by value; other values are not equal.
    ///
    /// - Parameters:
    ///   - left: The first value, or `nil` for the undefined value.
    ///   - right: The second value, or `nil` for the undefined value.
    /// - Returns: `true` when the values are equal.
    private func areValuesEqual(_ left: (any EcoreValue)?, _ right: (any EcoreValue)?) -> Bool {
        switch (left, right) {
        case (nil, nil):
            return true
        case (nil, _), (_, nil):
            return false
        case (let l as String, let r as String):
            return l == r
        case (let l as Int, let r as Int):
            return l == r
        case (let l as Double, let r as Double):
            return l == r
        case (let l as Bool, let r as Bool):
            return l == r
        case (let l?, let r?) where ATLNumbers.isArbitraryPrecision(l) || ATLNumbers.isArbitraryPrecision(r):
            return ATLNumbers.order(l, r) == .orderedSame
        default:
            return false
        }
    }

    /// Compares two Any values for sorting purposes.
    ///
    /// Strings and numbers of the same type compare by value, and a number of arbitrary
    /// precision compares with any number by value; other values compare by their text.
    ///
    /// - Parameters:
    ///   - left: The first value.
    ///   - right: The second value.
    /// - Returns: A negative number when `left` sorts first, zero when the values are equal
    ///   numbers or strings or numbers that do not order, such as a number that is not a
    ///   number value (NaN), and a positive number otherwise.
    private func compareAnyValues(_ left: Any, _ right: Any) -> Int {
        switch (left, right) {
        case (let l as String, let r as String):
            return l < r ? -1 : (l > r ? 1 : 0)
        case (let l as Int, let r as Int):
            return l < r ? -1 : (l > r ? 1 : 0)
        case (let l as Double, let r as Double):
            return l < r ? -1 : (l > r ? 1 : 0)
        default:
            let (l, r) = (left as? any EcoreValue, right as? any EcoreValue)
            if let order = ATLNumbers.order(l, r) {
                return order == .orderedAscending ? -1 : (order == .orderedSame ? 0 : 1)
            }
            if ATLNumbers.isArbitraryPrecision(l) || ATLNumbers.isArbitraryPrecision(r),
                ATLNumbers.isNumber(l) && ATLNumbers.isNumber(r)
            {
                return 0
            }
            return String(describing: left) < String(describing: right) ? -1 : 1
        }
    }

    public static func == (lhs: ATLMethodCallExpression, rhs: ATLMethodCallExpression) -> Bool {
        guard
            AnyHashable(lhs.receiver) == AnyHashable(rhs.receiver)
                && lhs.methodName == rhs.methodName
                && lhs.arguments.count == rhs.arguments.count
        else {
            return false
        }

        // Compare each argument for full ATL/OCL method signature compliance
        for (lhsArg, rhsArg) in zip(lhs.arguments, rhs.arguments) {
            if AnyHashable(lhsArg) != AnyHashable(rhsArg) {
                return false
            }
        }

        return true
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(AnyHashable(receiver))
        hasher.combine(methodName)
        hasher.combine(arguments.count)
        // Include argument hashes for proper ATL method overloading support
        for argument in arguments {
            hasher.combine(AnyHashable(argument))
        }
    }
}

/// Unary operators supported in ATL expressions.
public enum ATLUnaryOperator: String, Sendable, CaseIterable, Equatable {
    case not = "not"
    case minus = "-"
}

// MARK; - Helper Types

/// A phantom type representing an ATL expression that can never be instantiated.
///
/// This type is used for generic contexts where an optional expression type
/// is needed but no actual expression will be present (e.g., matched rules
/// without guard expressions).
public enum ATLExpressionNever: ATLExpression {
    // This enum has no cases and can never be instantiated

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        // This can never be called since no instances can exist
        fatalError("ATLExpressionNever cannot be evaluated")
    }
}

/// Binary operators supported in ATL expressions.
public enum ATLBinaryOperator: String, Sendable, CaseIterable, Equatable {
    // Arithmetic operators
    case plus = "+"
    case minus = "-"
    case multiply = "*"
    case divide = "/"
    case modulo = "mod"

    // Comparison operators
    case equals = "="
    case notEquals = "<>"
    case lessThan = "<"
    case lessThanOrEqual = "<="
    case greaterThan = ">"
    case greaterThanOrEqual = ">="

    // Logical operators
    case and = "and"
    case or = "or"
    case implies = "implies"
    case xor = "xor"

    // Integer division
    case integerDivide = "div"

    // Collection operators
    case union = "union"
    case intersection = "intersection"
    case difference = "--"
    case includes = "includes"
    case excludes = "excludes"
}

// MARK: - ATL Execution Error

/// Errors that can occur during ATL expression evaluation.
public enum ATLExecutionError: Error, LocalizedError, Sendable {
    case variableNotFound(String)
    case helperNotFound(String)
    case invalidOperation(String)
    case unsupportedOperation(String)
    case divisionByZero
    case typeError(String)
    case runtimeError(String)

    /// A required module parameter was not supplied.
    case missingParameter(String)

    /// A supplied parameter is not declared by the module.
    case unknownParameter(String)

    /// A value is not a literal of the enumeration it is assigned to.
    case invalidEnumerationLiteral(String)

    public var errorDescription: String? {
        switch self {
        case .variableNotFound(let name):
            return "Variable '\(name)' not found in execution context"
        case .helperNotFound(let name):
            return "Helper '\(name)' not found in module"
        case .invalidOperation(let message):
            return "Invalid operation: \(message)"
        case .unsupportedOperation(let message):
            return "Unsupported operation: \(message)"
        case .divisionByZero:
            return "Division by zero"
        case .typeError(let message):
            return "Type error: \(message)"
        case .runtimeError(let message):
            return "Runtime error: \(message)"
        case .missingParameter(let name):
            return "Required module parameter '\(name)' was not supplied"
        case .unknownParameter(let name):
            return "Module parameter '\(name)' is not declared (use '-- @param \(name) : Type')"
        case .invalidEnumerationLiteral(let message):
            return "Invalid enumeration literal: \(message)"
        }
    }
}

/// The messages of the errors and warnings that a transformation run reports.
enum ATLExecutionMessage {

    /// The prefix of a warning written to the console.
    static let warningPrefix = "Warning: "

    /// Describes an Integer argument that lies beyond the range of the indices, counts and
    /// bounds that an operation takes.
    ///
    /// - Parameters:
    ///   - value: The text of the Integer.
    ///   - role: What the argument is, such as `at()`.
    /// - Returns: The message.
    static func integerBeyondRange(value: String, role: String) -> String {
        "\(role) requires an Integer from \(Int.min) to \(Int.max), but was given \(value)"
    }

    /// Describes a power of Integers with more bits than `power()` computes.
    ///
    /// - Parameters:
    ///   - base: The text of the base.
    ///   - exponent: The text of the exponent.
    ///   - bits: The largest number of bits of a power.
    /// - Returns: The message.
    static func powerBeyondBound(base: String, exponent: String, bits: Int) -> String {
        "power() of \(base) to the power of \(exponent) would have more than \(bits) bits"
    }

    /// Describes a value whose type does not suit the attribute it is assigned to.
    ///
    /// - Parameters:
    ///   - value: The text of the value, as ATL writes it.
    ///   - valueType: The ATL type of the value.
    ///   - attribute: The name of the attribute.
    ///   - className: The name of the class of the element being assigned, if known.
    ///   - attributeType: The name of the data type of the attribute.
    ///   - suggestsInteger: Whether to suggest the operations that give an Integer.
    /// - Returns: The message.
    static func attributeType(
        value: String, valueType: String, attribute: String, className: String?, attributeType: String,
        suggestsInteger: Bool
    ) -> String {
        let owner = className.map { " of class '\($0)'" } ?? ""
        let message =
            "cannot assign the \(valueType) value \(value) to attribute '\(attribute)'\(owner), "
            + "whose type is \(attributeType)"
        return suggestsInteger
            ? message + "; use 'div', 'floor()' or 'round()' to obtain an Integer" : message
    }

    /// Describes a source element left out of a containment reference because no rule
    /// transforms it.
    ///
    /// - Parameters:
    ///   - element: The text of the element, as ATL writes it.
    ///   - reference: The name of the containment reference.
    ///   - className: The name of the class of the element being assigned.
    /// - Returns: The message.
    static func untransformedContainedElement(element: String, reference: String, className: String) -> String {
        "\(element) is left out of containment reference '\(reference)' of class '\(className)', "
            + "because no matched rule transforms it and a target element cannot contain an "
            + "element of a source model"
    }

    /// Describes a source element, or a tuple of source elements, that more than one
    /// matched rule transforms.
    ///
    /// - Parameters:
    ///   - elements: The text of the matched source element, as ATL writes it, or the
    ///     text of ``boundSourceElements(_:)`` for a tuple of source elements.
    ///   - first: The name of the rule that matched the elements first.
    ///   - second: The name of the other rule that matched them.
    /// - Returns: The message.
    static func severalRules(elements: String, first: String, second: String) -> String {
        "Rules '\(first)' and '\(second)' both match \(elements); "
            + "a source element, or a tuple of source elements bound to the same variables, "
            + "can be transformed by only one matched rule"
    }

    /// Describes a tuple of source elements by the variables they are bound to.
    ///
    /// - Parameter bindings: The name of each source pattern variable and the text of the
    ///   element bound to it, as ATL writes it, in declaration order.
    /// - Returns: The description, such as `the source elements s = Task 't1', p = Project 'p'`.
    static func boundSourceElements(_ bindings: [(variable: String, element: String)]) -> String {
        "the source elements " + bindings.map { "\($0.variable) = \($0.element)" }.joined(separator: ", ")
    }

    /// Describes an abstract rule that no rule extends and that matches source elements.
    ///
    /// - Parameters:
    ///   - rule: The name of the abstract rule.
    ///   - elements: The text of the matched source element, as ATL writes it, or the
    ///     description of the matched tuple.
    /// - Returns: The message.
    static func abstractRuleWithoutSubRules(_ rule: String, elements: String) -> String {
        "Abstract rule '\(rule)' matches \(elements), but no rule extends it, so it cannot "
            + "transform it; declare the rule without '\(ATLReservedNames.abstract)', or add a rule "
            + "that extends it"
    }

    /// The words for a tuple of source elements that the message does not list.
    static let sameSourceElements = "the same source elements"

    /// Describes sub-rules of one rule that match the same source element, or bind the same
    /// tuple of source elements to the same variables, and the one of them that is applied.
    ///
    /// - Parameters:
    ///   - elements: The text of the matched source element, as ATL writes it, or the
    ///     text of ``boundSourceElements(_:)`` for a tuple of source elements.
    ///   - parent: The name of the rule that the sub-rules extend.
    ///   - siblings: The names of the sub-rules, in the order in which they are tried.
    ///   - applied: The name of the sub-rule that is applied.
    /// - Returns: The message.
    static func siblingRules(elements: String, parent: String, siblings: [String], applied: String) -> String {
        let quoted = siblings.map { "'\($0)'" }
        let names = quoted.count > 1
            ? quoted.dropLast().joined(separator: ", ") + " and " + (quoted.last ?? "") : quoted.joined()
        let quantifier = siblings.count > 2 ? "all" : "both"
        return "Rules \(names), which extend rule '\(parent)', \(quantifier) match \(elements); "
            + "only '\(applied)' is applied, because sub-rules with a guard are tried before those "
            + "without one, each in declaration order"
    }

    /// Describes source pattern variables of a rule that a rule extending it does not declare.
    ///
    /// - Parameters:
    ///   - variables: The names of the variables.
    ///   - rule: The name of the rule extending the other.
    ///   - extended: The name of the rule it extends.
    /// - Returns: The message.
    static func missingSourceVariables(_ variables: [String], rule: String, extended: String) -> String {
        "Rule '\(rule)' extends rule '\(extended)' but does not declare its source pattern "
            + "\(variableList(variables)); a rule must declare the source pattern variables of the "
            + "rule it extends, by name"
    }

    /// Describes source pattern variables of a rule that the rule it extends does not declare.
    ///
    /// - Parameters:
    ///   - variables: The names of the variables.
    ///   - rule: The name of the rule extending the other.
    ///   - extended: The name of the rule it extends.
    /// - Returns: The message.
    static func extraSourceVariables(_ variables: [String], rule: String, extended: String) -> String {
        "Rule '\(rule)' declares the source pattern \(variableList(variables)), which rule "
            + "'\(extended)' that it extends does not declare; a rule must declare the source "
            + "pattern variables of the rule it extends, and no others"
    }

    /// Describes a source pattern variable of a rule whose type does not conform to the type
    /// of the variable it stands for in the rule it extends.
    ///
    /// - Parameters:
    ///   - variable: The name of the variable.
    ///   - type: The qualified type of the variable.
    ///   - rule: The name of the rule extending the other.
    ///   - extendedVariable: The name of the variable of the rule extended.
    ///   - extendedType: The qualified type of that variable.
    ///   - extended: The name of the rule extended.
    /// - Returns: The message.
    static func nonConformingSourceVariable(
        _ variable: String, type: String, rule: String, extendedVariable: String, extendedType: String,
        extended: String
    ) -> String {
        let counterpart = extendedVariable == variable ? "" : " '\(extendedVariable)'"
        return "Source pattern variable '\(variable)' of rule '\(rule)' has type '\(type)', which does not "
            + "conform to the type '\(extendedType)' of variable\(counterpart) of rule '\(extended)' that it extends"
    }

    /// Names one or more variables.
    ///
    /// - Parameter variables: The names of the variables.
    /// - Returns: `variable 'a'` or `variables 'a', 'b'`.
    private static func variableList(_ variables: [String]) -> String {
        (variables.count == 1 ? "variable " : "variables ") + variables.map { "'\($0)'" }.joined(separator: ", ")
    }

    /// Describes a part that a tuple does not have.
    ///
    /// - Parameters:
    ///   - part: The name of the part.
    ///   - tuple: The text of the tuple, as ATL writes it.
    /// - Returns: The message.
    static func missingTuplePart(_ part: String, tuple: String) -> String {
        "\(tuple) has no part '\(part)'"
    }

    /// Describes a tuple given to `resolveTemp` that identifies no match.
    ///
    /// - Parameter tuple: The text of the tuple, as ATL writes it.
    /// - Returns: The message.
    static func unresolvedTemporaryTuple(_ tuple: String) -> String {
        "resolveTemp() found no match of a rule with several source elements that binds "
            + "them as \(tuple) does"
    }

    /// Describes a tuple bound to a reference that identifies no match.
    ///
    /// - Parameters:
    ///   - tuple: The text of the tuple, as ATL writes it.
    ///   - reference: The name of the reference.
    ///   - className: The name of the class of the element being assigned.
    /// - Returns: The message.
    static func unresolvedTuple(_ tuple: String, reference: String, className: String) -> String {
        "cannot assign \(tuple) to reference '\(reference)' of class '\(className)': no matched rule "
            + "with several source elements binds them as the tuple does"
    }

    /// Describes an iterator operation that the engine does not provide.
    ///
    /// - Parameter operation: The name of the operation.
    /// - Returns: The message.
    static func unknownIteratorOperation(_ operation: String) -> String {
        "unknown iterator operation '\(operation)'"
    }
}

/// ATL Lambda Expression for OCL iterator operations.
///
/// Lambda expressions represent function-like constructs used in OCL collection
/// operations such as `select`, `collect`, `exists`, and `forAll`. They encapsulate
/// both parameter binding and expression evaluation within iterator contexts.
///
/// ## Overview
///
/// Lambda expressions in ATL follow OCL semantics where an iterator variable
/// is bound to each collection element during evaluation. The lambda body
/// is evaluated once for each element with the parameter bound to that element.
///
/// ## Example Usage
///
/// ```swift
/// // Equivalent to OCL: collection->select(item | item.age > 18)
/// let lambda = ATLLambdaExpression(
///     parameter: "item",
///     body: ATLNavigationExpression(
///         source: ATLVariableExpression(name: "item"),
///         property: "age"
///     )
/// )
/// ```
public struct ATLLambdaExpression: ATLExpression, Sendable, Equatable, Hashable {
    /// The parameter name for the lambda variable.
    ///
    /// For a lambda with several iterator variables this is the first one.
    public let parameter: String

    /// The names of the iterator variables after the first, as in `exists(a, b | ...)`.
    public let additionalParameters: [String]

    /// The expression body of the lambda.
    public let body: any ATLExpression

    /// All iterator variable names in declaration order.
    public var parameters: [String] { [parameter] + additionalParameters }

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a lambda expression.
    ///
    /// - Parameters:
    ///   - parameter: The name of the lambda parameter
    ///   - body: The expression to evaluate with the parameter bound
    ///   - origin: The source range the node was parsed from.
    public init(parameter: String, body: any ATLExpression, origin: SourceOrigin = .init()) {
        self.parameter = parameter
        self.additionalParameters = []
        self.body = body
        self.origin = origin
    }

    /// Creates a lambda expression with one or more iterator variables.
    ///
    /// - Parameters:
    ///   - parameters: The iterator variable names; at least one is required
    ///   - body: The expression to evaluate with the variables bound
    ///   - origin: The source range the node was parsed from.
    /// - Precondition: `parameters` must not be empty
    public init(parameters: [String], body: any ATLExpression, origin: SourceOrigin = .init()) {
        precondition(!parameters.isEmpty, "A lambda needs at least one parameter")
        self.parameter = parameters[0]
        self.additionalParameters = Array(parameters.dropFirst())
        self.body = body
        self.origin = origin
    }

    /// Evaluates the lambda expression in the standard context.
    ///
    /// This method provides compatibility with the general ATLExpression protocol
    /// but lambda expressions are typically evaluated using `evaluateWith` instead.
    ///
    /// - Parameter context: The execution context
    /// - Returns: The evaluation result
    /// - Throws: ATL execution errors
    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        // Lambda expressions need parameter binding, so this is typically not used directly
        return try await body.evaluate(in: context)
    }

    /// Evaluates the lambda expression with a parameter value bound.
    ///
    /// This is the primary evaluation method for lambda expressions, used by
    /// collection operations to bind the iterator variable to collection elements.
    ///
    /// - Parameters:
    ///   - parameterValue: The value to bind to the lambda parameter
    ///   - context: The execution context
    /// - Returns: The evaluation result
    /// - Throws: ATL execution errors
    @MainActor
    public func evaluateWith(
        parameterValue: (any EcoreValue)?,
        in context: ATLExecutionContext
    ) async throws -> (any EcoreValue)? {
        // Create new scope and bind parameter
        context.pushScope()
        defer {
            context.popScope()
        }

        context.setVariable(parameter, value: parameterValue)
        return try await body.evaluate(in: context)
    }

    public static func == (lhs: ATLLambdaExpression, rhs: ATLLambdaExpression) -> Bool {
        return lhs.parameters == rhs.parameters && areATLExpressionsEqual(lhs.body, rhs.body)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(parameters)
        hashATLExpression(body, into: &hasher)
    }
}

// MARK: - ATL Operation Expression

/// Represents an ATL operation call expression.
///
/// Operation expressions handle both contextual and context-free operation calls,
/// supporting the full range of ATL/OCL operations including helper functions,
/// built-in operations, and metamodel-specific operations.
///
/// ## Example Usage
///
/// ```swift
/// // Context-free operation call
/// let helperCall = ATLOperationExpression(
///     source: nil,
///     operationName: "myHelper",
///     arguments: [ATLLiteralExpression(value: "test")]
/// )
///
/// // Contextual operation call
/// let methodCall = ATLOperationExpression(
///     source: ATLVariableExpression(name: "self"),
///     operationName: "toString",
///     arguments: []
/// )
/// ```
public struct ATLOperationExpression: ATLExpression, Sendable, Equatable, Hashable {

    // MARK: - Properties

    /// The source expression (receiver) for the operation call.
    ///
    /// For contextual operations, this is the object on which the operation
    /// is invoked. For context-free operations, this may be `nil`.
    public let source: (any ATLExpression)?

    /// The name of the operation to invoke.
    public let operationName: String

    /// The argument expressions for the operation call.
    public let arguments: [any ATLExpression]

    // MARK: - Initialisation

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new operation expression.
    ///
    /// - Parameters:
    ///   - source: The source expression (receiver)
    ///   - operationName: The operation name
    ///   - arguments: The operation arguments
    ///   - origin: The source range the node was parsed from.
    public init(source: (any ATLExpression)?, operationName: String, arguments: [any ATLExpression], origin: SourceOrigin = .init())
    {
        self.source = source
        self.operationName = operationName
        self.arguments = arguments
        self.origin = origin
    }

    // MARK: - Expression Evaluation

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        let sourceValue = try await source?.evaluate(in: context)

        let argumentValues = try await arguments.asyncMapMainActor { arg in
            try await arg.evaluate(in: context)
        }

        // For now, delegate to navigation if source exists, otherwise treat as helper call
        if sourceValue != nil {
            // This would need proper OCL operation implementation
            return nil  // Placeholder
        } else {
            // Context-free operation - treat as helper call
            return try await context.callHelper(operationName, arguments: argumentValues)
        }
    }

    public static func == (lhs: ATLOperationExpression, rhs: ATLOperationExpression) -> Bool {
        // Compare operation names
        guard lhs.operationName == rhs.operationName else { return false }

        // Compare source expressions
        switch (lhs.source, rhs.source) {
        case (nil, nil):
            break
        case (let lhsSource?, let rhsSource?):
            guard type(of: lhsSource) == type(of: rhsSource) else { return false }
            // Use ATLExpression equality (both conform to Equatable)
            guard areATLExpressionsEqual(lhsSource, rhsSource) else { return false }
        default:
            return false
        }

        // Compare arguments
        guard lhs.arguments.count == rhs.arguments.count else { return false }
        for (lhsArg, rhsArg) in zip(lhs.arguments, rhs.arguments) {
            guard type(of: lhsArg) == type(of: rhsArg) else { return false }
            guard areATLExpressionsEqual(lhsArg, rhsArg) else { return false }
        }

        return true
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(operationName)

        // Hash source using string representation
        if let source = source {
            hasher.combine(String(describing: type(of: source)))
            hashATLExpression(source, into: &hasher)
        } else {
            hasher.combine("nil")
        }

        // Hash arguments using string representation
        hasher.combine(arguments.count)
        for arg in arguments {
            hasher.combine(String(describing: type(of: arg)))
            hashATLExpression(arg, into: &hasher)
        }
    }
}

// MARK: - ATL Iterate Expression

/// Represents an ATL iterate expression with complex syntax.
///
/// The iterate expression supports the OCL-style iterate syntax:
/// ```
/// collection->iterate(param; accumulator : Type = defaultValue | body_expression)
/// ```
///
/// ## Example Usage
///
/// ```swift
/// let iterateExpr = ATLIterateExpression(
///     source: ATLVariableExpression(name: "numbers"),
///     parameter: "n",
///     accumulator: "sum",
///     accumulatorType: "Integer",
///     defaultValue: ATLLiteralExpression(value: 0),
///     body: ATLBinaryExpression(
///         left: ATLVariableExpression(name: "sum"),
///         operator: .add,
///         right: ATLVariableExpression(name: "n")
///     )
/// )
/// ```
public struct ATLIterateExpression: ATLExpression, Sendable, Equatable, Hashable {

    // MARK: - Properties

    /// The source collection expression.
    public let source: any ATLExpression

    /// The iteration parameter name.
    public let parameter: String

    /// The accumulator variable name.
    public let accumulator: String

    /// The accumulator type (optional).
    public let accumulatorType: String?

    /// The default value for the accumulator.
    public let defaultValue: any ATLExpression

    /// The body expression that computes the new accumulator value.
    public let body: any ATLExpression

    // MARK: - Initialization

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new iterate expression.
    ///
    /// - Parameters:
    ///   - source: The source collection expression
    ///   - parameter: The iteration parameter name
    ///   - accumulator: The accumulator variable name
    ///   - accumulatorType: The accumulator type (optional)
    ///   - defaultValue: The default value for the accumulator
    ///   - body: The body expression
    ///   - origin: The source range the node was parsed from.
    public init(
        source: any ATLExpression,
        parameter: String,
        accumulator: String,
        accumulatorType: String? = nil,
        defaultValue: any ATLExpression,
        body: any ATLExpression,
        origin: SourceOrigin = .init()
    ) {
        self.source = source
        self.parameter = parameter
        self.accumulator = accumulator
        self.accumulatorType = accumulatorType
        self.defaultValue = defaultValue
        self.body = body
        self.origin = origin
    }

    // MARK: - ATLExpression Protocol

    /// Evaluates the iterate expression in the given execution context.
    ///
    /// - Parameter context: The execution context
    /// - Returns: The final accumulator value after iteration
    /// - Throws: ATLExecutionError if evaluation fails
    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        // Evaluate the source collection
        guard let sourceValue = try await source.evaluate(in: context) else {
            throw ATLExecutionError.typeError("iterate() requires non-nil collection")
        }

        guard ATLCollections.isCollection(sourceValue) else {
            throw ATLExecutionError.typeError("iterate() requires Collection receiver")
        }
        let collection = ATLCollections.elements(of: sourceValue)

        // Evaluate the default accumulator value
        var accValue = try await defaultValue.evaluate(in: context)

        // Create a new scope for iteration
        context.pushScope()
        defer {
            context.popScope()
        }

        // Iterate over the collection
        for item in collection {
            // Set the iteration parameter
            context.setVariable(parameter, value: item)
            // Set the accumulator variable
            context.setVariable(accumulator, value: accValue)
            // Evaluate the body expression to get the new accumulator value
            accValue = try await body.evaluate(in: context)
        }

        return accValue
    }

    // MARK: - Equatable

    public static func == (lhs: ATLIterateExpression, rhs: ATLIterateExpression) -> Bool {
        return areATLExpressionsEqual(lhs.source, rhs.source) && lhs.parameter == rhs.parameter
            && lhs.accumulator == rhs.accumulator && lhs.accumulatorType == rhs.accumulatorType
            && areATLExpressionsEqual(lhs.defaultValue, rhs.defaultValue)
            && areATLExpressionsEqual(lhs.body, rhs.body)
    }

    // MARK: - Hashable

    public func hash(into hasher: inout Hasher) {
        hashATLExpression(source, into: &hasher)
        hasher.combine(parameter)
        hasher.combine(accumulator)
        hasher.combine(accumulatorType)
        hashATLExpression(defaultValue, into: &hasher)
        hashATLExpression(body, into: &hasher)
    }
}

// MARK: - ATL Collection Expression

/// Represents an ATL collection operation expression.
///
/// Collection expressions handle OCL-style collection operations such as select,
/// collect, exists, forAll, and other iterator-based operations on collections.
/// They support both simple operations and complex iterator expressions.
///
/// ## Example Usage
///
/// ```swift
/// // Simple collection operation
/// let sizeExpr = ATLCollectionExpression(
///     source: ATLVariableExpression(name: "items"),
///     operation: .size
/// )
///
/// // Iterator-based operation
/// let selectExpr = ATLCollectionExpression(
///     source: ATLVariableExpression(name: "numbers"),
///     operation: .select,
///     iterator: "n",
///     body: ATLBinaryExpression(
///         left: ATLVariableExpression(name: "n"),
///         operator: .greaterThan,
///         right: ATLLiteralExpression(value: 0)
///     )
/// )
/// ```
public struct ATLCollectionExpression: ATLExpression, Sendable, Equatable, Hashable {

    // MARK: - Properties

    /// The source collection expression.
    public let source: any ATLExpression

    /// The collection operation to perform.
    public let operation: ATLCollectionOperation

    /// The iterator variable name for operations that require one.
    public let iterator: String?

    /// The body expression for iterator-based operations.
    public let body: (any ATLExpression)?

    // MARK: - Initialisation

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new collection expression.
    ///
    /// - Parameters:
    ///   - source: The source collection
    ///   - operation: The collection operation
    ///   - iterator: Optional iterator variable name
    ///   - body: Optional body expression for iterator operations
    ///   - origin: The source range the node was parsed from.
    public init(
        source: any ATLExpression,
        operation: ATLCollectionOperation,
        iterator: String? = nil,
        body: (any ATLExpression)? = nil,
        origin: SourceOrigin = .init()
    ) {
        self.source = source
        self.operation = operation
        self.iterator = iterator
        self.body = body
        self.origin = origin
    }

    // MARK: - Expression Evaluation

    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        let sourceValue = try await source.evaluate(in: context)

        // For now, return placeholder - full implementation would handle each operation type
        switch operation {
        case .size:
            if let collection = sourceValue as? [any EcoreValue] {
                return collection.count
            } else if let string = sourceValue as? String {
                return string.count
            }
            return 0

        case .isEmpty:
            if let collection = sourceValue as? [any EcoreValue] {
                return collection.isEmpty
            } else if let string = sourceValue as? String {
                return string.isEmpty
            }
            return true

        case .notEmpty:
            if let collection = sourceValue as? [any EcoreValue] {
                return !collection.isEmpty
            } else if let string = sourceValue as? String {
                return !string.isEmpty
            }
            return false

        default:
            // Complex operations would need full iterator support
            return nil
        }
    }

    public static func == (lhs: ATLCollectionExpression, rhs: ATLCollectionExpression) -> Bool {
        // Compare operations and iterators
        guard lhs.operation == rhs.operation && lhs.iterator == rhs.iterator else { return false }

        // Compare source expressions (non-optional)
        guard type(of: lhs.source) == type(of: rhs.source) else { return false }
        guard areATLExpressionsEqual(lhs.source, rhs.source) else { return false }

        // Compare body expressions (optional)
        switch (lhs.body, rhs.body) {
        case (nil, nil):
            return true
        case (let lhsBody?, let rhsBody?):
            guard type(of: lhsBody) == type(of: rhsBody) else { return false }
            return areATLExpressionsEqual(lhsBody, rhsBody)
        default:
            return false
        }
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(operation)
        hasher.combine(iterator)

        // Hash source using string representation (non-optional)
        hasher.combine(String(describing: type(of: source)))
        hashATLExpression(source, into: &hasher)

        // Hash body using string representation (optional)
        if let body = body {
            hasher.combine(String(describing: type(of: body)))
            hashATLExpression(body, into: &hasher)
        } else {
            hasher.combine("nil")
        }
    }
}

/// Collection operations supported by ATL expressions.
public enum ATLCollectionOperation: String, Sendable, CaseIterable, Equatable, Hashable {
    case select, reject, collect, exists, forAll, any, one, iterate
    case size, isEmpty, notEmpty, first, last
    case union, intersection, difference
    case asSet, asSequence, asBag, flatten
    case including, excluding
    case sortedBy
}

// MARK: - Collection Literal Expression

/// Represents an ATL collection literal expression.
///
/// Collection literals create collections with explicit element values,
/// supporting the standard OCL collection types: Sequence, OrderedSet, Set, and Bag.
///
/// In ATL, collection literals are expressed using the syntax:
/// - `Sequence{elements}` for ordered collections
/// - `OrderedSet{elements}` for ordered collections without duplicates
/// - `Set{elements}` for unique collections
/// - `Bag{elements}` for multiset collections
///
/// Each element is either an expression or an integer range written
/// `first..last` (see ``ATLCollectionRangeExpression``), which contributes every
/// integer it spans, as in `Sequence{0, 2..4, 9}`.
///
/// This expression evaluates to the appropriate Swift collection type
/// with the evaluated element values.
public struct ATLCollectionLiteralExpression: ATLExpression, Sendable, Equatable, Hashable {
    /// The type of collection (e.g., "Sequence", "Set", "Bag").
    public let collectionType: String

    /// The expressions for the collection elements.
    ///
    /// An element that is an ``ATLCollectionRangeExpression`` stands for the
    /// integers of the range rather than for a nested collection.
    public let elements: [any ATLExpression]

    /// The source range the node was parsed from, if it was parsed.
    ///
    /// The origin never takes part in equality or hashing, so nodes that differ only
    /// in where they were written compare equal.
    public let origin: SourceOrigin

    /// Creates a new collection literal expression.
    /// - Parameters:
    ///   - collectionType: The collection type identifier
    ///   - elements: The element expressions
    ///   - origin: The source range the node was parsed from.
    public init(collectionType: String, elements: [any ATLExpression], origin: SourceOrigin = .init()) {
        self.collectionType = collectionType
        self.elements = elements
        self.origin = origin
    }

    /// Evaluates the collection literal by creating the appropriate collection type
    /// and evaluating all element expressions.
    ///
    /// Elements are evaluated in order; an undefined element is left out and a range
    /// contributes each integer it spans. A `Set` or an `OrderedSet` keeps only the
    /// first occurrence of each element. A `Bag` is a Bag or, when the
    /// ``ATLOptions/bagRepresentation`` of the context is
    /// ``ATLBagRepresentation/sequence``, a Sequence.
    ///
    /// - Parameter context: The execution context in which the elements are evaluated.
    /// - Returns: The collection of the evaluated elements.
    /// - Throws: ``ATLExecutionError`` when the collection type is unknown or an
    ///   element, including a range bound, cannot be evaluated.
    @MainActor
    public func evaluate(in context: ATLExecutionContext) async throws -> (any EcoreValue)? {
        guard let kind = ATLCollectionKind(rawValue: collectionType) else {
            throw ATLExecutionError.unsupportedOperation(
                "Unknown collection type: \(collectionType)")
        }

        // Evaluate all element expressions, keeping the elements themselves and their order
        var evaluatedElements: [any EcoreValue] = []
        for elementExpr in elements {
            if let range = elementExpr as? ATLCollectionRangeExpression {
                evaluatedElements += try await range.integers(in: context)
            } else if let value = try await elementExpr.evaluate(in: context) {
                evaluatedElements.append(value)
            }
        }

        return ATLCollections.make(
            kind: context.options.bagRepresentation.kind(for: kind), evaluatedElements)
    }

    /// Equality comparison for collection literal expressions.
    public static func == (lhs: ATLCollectionLiteralExpression, rhs: ATLCollectionLiteralExpression)
        -> Bool
    {
        guard lhs.collectionType == rhs.collectionType && lhs.elements.count == rhs.elements.count
        else {
            return false
        }

        for (leftElement, rightElement) in zip(lhs.elements, rhs.elements) {
            if type(of: leftElement) != type(of: rightElement) {
                return false
            }
        }
        return true
    }

    /// Hash computation for collection literal expressions.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(collectionType)
        hasher.combine(elements.count)
        for element in elements {
            hasher.combine(ObjectIdentifier(type(of: element)))
        }
    }
}

// MARK: - ATL Expression Utilities

/// Safely compares two ATL expressions for equality
internal func areATLExpressionsEqual(_ lhs: any ATLExpression, _ rhs: any ATLExpression) -> Bool {
    // Compare types first
    guard type(of: lhs) == type(of: rhs) else { return false }

    // Use type erasure to compare - all ATLExpression types are Equatable
    switch (lhs, rhs) {
    case (let l as ATLLiteralExpression, let r as ATLLiteralExpression):
        return l == r
    case (let l as ATLVariableExpression, let r as ATLVariableExpression):
        return l == r
    case (let l as ATLNavigationExpression, let r as ATLNavigationExpression):
        return l == r
    case (let l as ATLHelperCallExpression, let r as ATLHelperCallExpression):
        return l == r
    case (let l as ATLBinaryExpression, let r as ATLBinaryExpression):
        return l == r
    case (let l as ATLConditionalExpression, let r as ATLConditionalExpression):
        return l == r
    case (let l as ATLUnaryExpression, let r as ATLUnaryExpression):
        return l == r
    case (let l as ATLMethodCallExpression, let r as ATLMethodCallExpression):
        return l == r
    case (let l as ATLLambdaExpression, let r as ATLLambdaExpression):
        return l == r
    case (let l as ATLOperationExpression, let r as ATLOperationExpression):
        return l == r
    case (let l as ATLCollectionExpression, let r as ATLCollectionExpression):
        return l == r
    case (let l as ATLCollectionLiteralExpression, let r as ATLCollectionLiteralExpression):
        return l == r
    case (let l as ATLCollectionRangeExpression, let r as ATLCollectionRangeExpression):
        return l == r
    case (let l as ATLEnumLiteralExpression, let r as ATLEnumLiteralExpression):
        return l == r
    default:
        return false
    }
}

/// Safely hashes an ATL expression
internal func hashATLExpression(_ expression: any ATLExpression, into hasher: inout Hasher) {
    // Hash based on concrete type
    switch expression {
    case let expr as ATLLiteralExpression:
        expr.hash(into: &hasher)
    case let expr as ATLVariableExpression:
        expr.hash(into: &hasher)
    case let expr as ATLNavigationExpression:
        expr.hash(into: &hasher)
    case let expr as ATLHelperCallExpression:
        expr.hash(into: &hasher)
    case let expr as ATLBinaryExpression:
        expr.hash(into: &hasher)
    case let expr as ATLConditionalExpression:
        expr.hash(into: &hasher)
    case let expr as ATLUnaryExpression:
        expr.hash(into: &hasher)
    case let expr as ATLMethodCallExpression:
        expr.hash(into: &hasher)
    case let expr as ATLLambdaExpression:
        expr.hash(into: &hasher)
    case let expr as ATLOperationExpression:
        expr.hash(into: &hasher)
    case let expr as ATLCollectionExpression:
        expr.hash(into: &hasher)
    case let expr as ATLCollectionLiteralExpression:
        expr.hash(into: &hasher)
    case let expr as ATLCollectionRangeExpression:
        expr.hash(into: &hasher)
    case let expr as ATLEnumLiteralExpression:
        expr.hash(into: &hasher)
    default:
        // Fallback to type information
        hasher.combine(String(describing: type(of: expression)))
    }
}
