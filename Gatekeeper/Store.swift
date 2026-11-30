import Foundation
import Observation
import StoreKit

/// The subscription: $0.99 a month or $9.99 a year, no trial. Without one, the gate is
/// paused (shields lifted, see `ShieldManager`) and the app shows the paywall, so a lapsed
/// subscription never leaves anyone locked out of their own apps.
@MainActor
@Observable
final class Store {
    static let shared = Store()

    static let monthly = "com.spencerjanis.gatekeeper.monthly"
    static let yearly = "com.spencerjanis.gatekeeper.yearly"
    static let productIDs = [yearly, monthly]

    /// nil until the first entitlement check finishes.
    private(set) var subscribed: Bool? = Screenshots.active ? Screenshots.scene != "paywall" : nil
    private(set) var products: [Product] = []
    private(set) var loadFailed = false
    var busy = false

    private var updates: Task<Void, Never>?

    private init() {
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let t) = update { await t.finish() }
                await self?.refresh()
            }
        }
    }

    func start() async {
        await refresh()
        if subscribed != true, !Screenshots.active { await loadProducts() }
    }

    func loadProducts() async {
        do {
            let found = try await Product.products(for: Self.productIDs)
            products = Self.productIDs.compactMap { id in found.first { $0.id == id } }
            loadFailed = products.isEmpty
        } catch {
            loadFailed = true
        }
    }

    /// Re-reads the entitlement and lifts or restores the gate to match.
    func refresh() async {
        if Screenshots.active { return }
        var active = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.productIDs.contains(t.productID),
                  t.revocationDate == nil else { continue }
            if let expires = t.expirationDate, expires < .now { continue }
            active = true
        }
        subscribed = active
        if SharedState.subscribed != active {
            SharedState.subscribed = active
            AppModel.shared.refresh()
        }
    }

    /// Returns an error message to show, or nil.
    func buy(_ product: Product) async -> String? {
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let t) = result else { return "The App Store couldn\u{2019}t verify that purchase." }
                await t.finish()
                await refresh()
                return nil
            case .pending:
                return "Waiting for approval. The gate opens as soon as it goes through."
            case .userCancelled:
                return nil
            @unknown default:
                return nil
            }
        } catch {
            return error.localizedDescription
        }
    }

    func restore() async -> String? {
        busy = true
        defer { busy = false }
        do { try await AppStore.sync() } catch { return error.localizedDescription }
        await refresh()
        return subscribed == true ? nil : "No subscription found for this Apple Account."
    }
}
