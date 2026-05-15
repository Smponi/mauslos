import ApplicationServices

// swiftlint:disable modifier_order
/// Wrapper-Klasse für AXUIElement mit korrektem Memory Management.
///
/// **Problem:**
/// AXUIElement ist ein Core Foundation Typ (CFTypeRef) mit manueller Referenzzählung.
/// Swift's ARC verwaltet CF-Typen NICHT automatisch. Wenn ein AXUIElement in einem
/// Swift-Struct gespeichert wird, passiert folgendes:
///
/// 1. Struct wird kopiert (Value Semantics)
/// 2. Der AXUIElement-Pointer wird kopiert, aber Retain wird NICHT aufgerufen
/// 3. Original-Struct wird zerstört → Release wird aufgerufen
/// 4. Kopie hält jetzt einen ungültigen Pointer
/// 5. Kopie wird zerstört → Double-Free Crash 💥
///
/// **Lösung:**
/// Diese Klasse wrapped den AXUIElement und verwaltet den Retain/Release Zyklus korrekt
/// mittels Swift's `Unmanaged` API:
/// - init: `passRetained` erhöht den Reference Count
/// - deinit: `release` verringert den Reference Count
///
/// Da es eine Klasse ist (Reference Type), wird bei Kopien nur der Pointer zur
/// Klassen-Instanz kopiert, nicht der AXUIElement selbst. Swift's ARC verwaltet
/// dann die Klassen-Instanz korrekt.
///
/// **Verwendung:**
/// ```swift
/// struct HintableElement {
///     let elementRef: AXElementRef  // Statt: let element: AXUIElement
///     var element: AXUIElement { elementRef.element }  // Convenience accessor
/// }
/// ```
final nonisolated class AXElementRef: @unchecked Sendable {
    // swiftlint:enable modifier_order

    // MARK: - Lifecycle

    /// Erstellt einen neuen Wrapper und erhöht den Reference Count.
    ///
    /// - Parameter element: Der zu wrappende AXUIElement
    ///
    /// **Wie es funktioniert:**
    /// `Unmanaged.passRetained()` macht zwei Dinge:
    /// 1. Erhöht den Reference Count des CF-Objekts (+1 retain)
    /// 2. Gibt eine `Unmanaged`-Referenz zurück die wir speichern
    ///
    /// Das stellt sicher, dass der Element nicht vorzeitig freigegeben wird,
    /// auch wenn die ursprüngliche Referenz verschwindet.
    nonisolated init(_ element: AXUIElement) {
        // passRetained: "Ich übernehme die Verantwortung für dieses Objekt"
        // Der Reference Count wird um 1 erhöht.
        unmanagedElement = Unmanaged.passRetained(element)
    }

    /// Gibt den Reference Count frei wenn die Instanz zerstört wird.
    ///
    /// **Warum brauchen wir das?**
    /// - Structs haben keinen deinit → können CF-Typen nicht korrekt freigeben
    /// - Klassen haben deinit → perfekt für Cleanup-Code
    ///
    /// **Was passiert hier:**
    /// `release()` verringert den Reference Count um 1.
    /// Wenn der Count auf 0 fällt, wird das CF-Objekt freigegeben.
    deinit {
        // release: "Ich bin fertig mit diesem Objekt"
        // Muss genau einmal aufgerufen werden für jedes passRetained().
        unmanagedElement.release()
    }

    // MARK: - Internal

    /// Direkter Zugriff auf den AXUIElement für API-Aufrufe.
    /// `takeUnretainedValue()` gibt den Wert zurück OHNE den Reference Count zu ändern.
    nonisolated var element: AXUIElement {
        unmanagedElement.takeUnretainedValue()
    }

    // MARK: - Private

    /// Der gewrappte AXUIElement als Unmanaged-Referenz.
    /// `Unmanaged` ist Swift's Weg um CF-Typen mit manueller Referenzzählung zu handhaben.
    private let unmanagedElement: Unmanaged<AXUIElement>
}
