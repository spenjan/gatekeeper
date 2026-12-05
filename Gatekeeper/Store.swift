import Foundation
import Observation
import StoreKit

/// The subscription: $0.99 a month or $9.99 a year. Without one, Okie stops holding
/// (shields lifted, see `ShieldManager`) and the app shows the paywall, so a lapsed
/// subscription never leaves anyone locked out of their own apps.
@MainActor
@Observable
final class Store {
    static let shared = Store()

    static let monthly = "com.spencerjanis.gatekeeper.monthly"
    static let yearly = "com.spencerjanis.gatekeeper.yearly"
    static let productIDs = [yearly, monthly]

    /// nil until the first entitlement check finishes.
    private(set) var subscribed: Bool?
    private(set) var products: [Product] = []
    private(set) var loadFailed = false
    /// True when this Apple Account can still use a plan's free trial, if the plans have one.
    private(set) var trialEligible = false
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
        if subscribed != true { await loadProducts() }
    }

    func loadProducts() async {
        do {
            let found = try await Product.products(for: Self.productIDs)
            products = Self.productIDs.compactMap { id in found.first { $0.id == id } }
            loadFailed = products.isEmpty
            trialEligible = await products.first?.subscription?.isEligibleForIntroOffer ?? false
        } catch {
            loadFailed = true
        }
    }

    /// Re-reads the subscription and lifts or restores the shields to match.
    func refresh() async {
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
                return "Waiting for approval. Okie starts as soon as it goes through."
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
