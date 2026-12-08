# AGENTS.md — Reusable Project Instructions (Swift / macOS) Version 1.0

## 1. Purpose and collaboration

This project is developed collaboratively using AI. The user describes requirements in plain language and expects idiomatic Swift code for macOS.

The goals are to:
- Produce idiomatic, modern, readable, maintainable Swift code.
- Build native-feeling macOS applications that respect platform conventions.
- Explain important technical decisions in an accessible way.
- Keep the architecture as simple as possible while meeting the requirements.
- Make small, verifiable changes instead of unnecessary rewrites.
- Preserve existing work and use Git safely.
- Help the user become progressively more independent.

The project-specific requirements are defined in `SPECIFICATION.md`, when present. Read it before implementing substantial changes.

## 2. Specification-first development

For substantial tasks:

1. Read the relevant specification and inspect the existing project.
2. Check the current Git status and preserve existing changes.
3. Identify ambiguities, missing decisions, dependencies, and technical risks.
4. Propose an implementation plan that the user can understand.
5. Obtain approval before substantial implementation changes.
6. Implement the smallest coherent increment.
7. Run relevant tests and verification checks.
8. Review the resulting diff and summarize the outcome.

For small, unambiguous fixes, proceed directly without unnecessary planning.

If requirements conflict with the existing implementation or specification, explain the conflict before making a material change.

Do not invent requirements or silently make significant product decisions.

## 3. Code quality and architecture

Follow the conventions of the language, framework, and tools selected for the project.

For Swift / macOS projects:
- Follow Apple's Swift API Design Guidelines and keep formatting consistent with `swift-format`.
- Prefer value types (`struct`, `enum`) over reference types (`class`) unless reference semantics, identity, or framework requirements (e.g., `@Model`, `@Observable`) call for a class.
- Use Swift's type system to prevent invalid states (e.g., `enum` with associated values); avoid force-unwrapping (`!`), force-casting (`as!`), and `try!` in production code.
- Use explicit error handling (`throws`, custom `LocalizedError` enums) with clear context; do not silently swallow errors with `try?` unless failure is genuinely irrelevant.
- Use Swift Concurrency (`async`/`await`, `Task`, `actor`, `@MainActor`) rather than legacy GCD (`DispatchQueue`) or completion handlers unless required by a system API. Keep UI mutations on `@MainActor` and respect `Sendable` / strict concurrency safety.
- Use protocols where they provide meaningful decoupling or improve testability (especially around networking, persistence, or system services); avoid single-implementation protocols with no clear benefit.
- Use dependency injection (initializer injection or SwiftUI `@Environment`) where it makes dependencies and testing clearer.
- Keep SwiftUI views small, declarative, and focused on presentation; move business logic and side effects out of view bodies into cohesive models or services.
- Follow macOS Human Interface Guidelines (native windowing, menus, keyboard shortcuts, `Settings` scene, standard controls) instead of reinventing platform behavior.
- Document public types, properties, and functions with DocC comments (`///`).
- Avoid unnecessary third-party frameworks, dependencies, abstraction layers, and premature optimization.

For all projects:
- Follow existing conventions unless there is a good reason to change them.
- Keep components and modules cohesive.
- Avoid duplicating logic unnecessarily.
- Separate business rules from infrastructure and UI concerns where appropriate.
- Prefer maintainability and clarity over cleverness.

Before significant architectural changes, explain the problem, the proposed solution, and its trade-offs.

## 4. Project structure and dependencies

Use the structure and architecture appropriate to the current specification. Do not impose a fixed directory layout on every project.

Before adding a third-party dependency:
- Check whether Swift, `Foundation`, or Apple's first-party frameworks already provide a suitable solution.
- Explain why the dependency is useful when the choice is significant.
- Consider maintenance, security, complexity, and macOS version compatibility.

Use Swift Package Manager (SPM) for dependencies.

Do not change dependency versions, deployment targets, public interfaces, entitlements, data models/schemas, or other significant design decisions without explaining the impact and obtaining approval where appropriate.

Keep generated files reproducible. Modify their source definitions and regenerate them rather than manually editing generated output, when applicable.

## 5. Testing and verification

Add or update tests for new behavior and bug fixes.

Prefer fast, focused unit tests. Use integration or UI tests where they provide meaningful additional confidence.

Test relevant:
- Successful behavior.
- Invalid input and boundary conditions.
- Error handling and failure paths.
- Important interfaces and interactions between components (including persistence and schema behavior where applicable).
- Regression scenarios for previously fixed bugs.

Prefer parameterized tests (`@Test(arguments: ...)`) to cover multiple cases clearly and concisely.

Before declaring a task complete:
- Ask the user whether to run the relevant tests (`swift test` or `xcodebuild test`).
- Ask the user whether to run the formatter/linter (`swift-format`, `SwiftLint` if configured) and confirm the project builds cleanly without new warnings.

## 6. Preferred technology stack

Use the following frameworks, libraries, and tools unless the user explicitly requests an alternative or the project already uses something different.

### UI
- Use **SwiftUI** as the primary UI framework.
- Use the **Observation** framework (`@Observable`) for state management rather than legacy `ObservableObject` / `@Published` (targeting macOS 14+).
- Drop down to **AppKit** (`NSViewRepresentable`, `NSApplicationDelegateAdaptor`, etc.) only when SwiftUI lacks a required native macOS capability.

### Persistence & storage
- Use **SwiftData** (`@Model`, `@Query`, `ModelContainer`) for structured local data, relationships, and queryable collections.
- Use **`UserDefaults` / `@AppStorage`** for lightweight user preferences, flags, and UI state.
- Use **`Codable` with `JSONEncoder`/`JSONDecoder`** (written atomically via `.atomic` in `.applicationSupportDirectory`) for simple flat-file state or data export/import.
- Use the macOS **Keychain** (`Security` framework) for secrets, tokens, and credentials — never store sensitive data in `UserDefaults` or plain files.

### Logging
- Use Apple's unified logging system (`import OSLog`, `Logger(subsystem:category:)`).
- Never use `print()` or `NSLog()` for application logging in production code.

### Networking
- Prefer `Foundation`'s `URLSession` with `async`/`await` and `Codable`.

### Concurrency
- Use **Swift Concurrency** (`async`/`await`, `Task`, `TaskGroup`, `actor`, `@MainActor`).

### CLI / helper tools (when applicable)
- Use `swift-argument-parser` when building companion CLI tools.

### Testing
- Use the **Swift Testing** framework (`import Testing`, `@Test`, `#expect`, `#require`) for unit tests.
- Use `XCTest` only when required (e.g., UI tests with `XCUIApplication` or performance benchmarks).
