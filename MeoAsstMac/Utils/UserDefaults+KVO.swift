//
//  UserDefaults+KVO.swift
//  MAA
//
//  Created by hguandl on 2026/8/13.
//

import Foundation
import os

@propertyWrapper struct Defaults<Bridge: DefaultsBridge> {
    private let observer: UserDefaultsObserver<Bridge>
    var wrappedValue: Bridge.Value {
        get {
            observer.value
        }
        nonmutating set {
            observer.value = newValue
        }
    }
}

extension Defaults {
    init(wrappedValue: Bool, _ key: String, store: UserDefaults = .standard) where Bridge == NativeBridge<Bool> {
        observer = .init(key: key, store: store, value: wrappedValue)
    }

    init(wrappedValue: Int, _ key: String, store: UserDefaults = .standard) where Bridge == NativeBridge<Int> {
        observer = .init(key: key, store: store, value: wrappedValue)
    }

    init(wrappedValue: Double, _ key: String, store: UserDefaults = .standard) where Bridge == NativeBridge<Double> {
        observer = .init(key: key, store: store, value: wrappedValue)
    }

    init(wrappedValue: String, _ key: String, store: UserDefaults = .standard) where Bridge == NativeBridge<String> {
        observer = .init(key: key, store: store, value: wrappedValue)
    }

    init(wrappedValue: URL, _ key: String, store: UserDefaults = .standard) where Bridge == URLBridge {
        observer = .init(key: key, store: store, value: wrappedValue)
    }

    init(wrappedValue: Date, _ key: String, store: UserDefaults = .standard) where Bridge == NativeBridge<Date> {
        observer = .init(key: key, store: store, value: wrappedValue)
    }

    init(wrappedValue: Data, _ key: String, store: UserDefaults = .standard) where Bridge == NativeBridge<Data> {
        observer = .init(key: key, store: store, value: wrappedValue)
    }

    init(wrappedValue: [String], _ key: String, store: UserDefaults = .standard) where Bridge == StringArrayBridge {
        observer = .init(key: key, store: store, value: wrappedValue)
    }
}

extension Defaults {
    init<R: RawRepresentable & Equatable & Sendable>(
        wrappedValue: R, _ key: String, store: UserDefaults = .standard
    ) where Bridge == RawBridge<R>, R.RawValue == Int {
        observer = .init(key: key, store: store, value: wrappedValue)
    }

    init<R: RawRepresentable & Equatable & Sendable>(
        wrappedValue: R, _ key: String, store: UserDefaults = .standard
    ) where Bridge == RawBridge<R>, R.RawValue == String {
        observer = .init(key: key, store: store, value: wrappedValue)
    }
}

private final class UserDefaultsObserver<Bridge: DefaultsBridge>: NSObject, nonisolated Observable {
    typealias Value = Bridge.Value

    private let defaultValue: Value
    private let key: String
    private let store: UserDefaults

    var value: Value {
        get {
            registrar.access(self, keyPath: \.value)
            return _value.withLock { $0 }
        }
        set {
            guard _value.withLock({ $0 != newValue }) else { return }
            registrar.withMutation(of: self, keyPath: \.value) {
                _value.withLock { $0 = newValue }
            }
            Bridge.write(store, key, newValue)
        }
    }

    private let _value: OSAllocatedUnfairLock<Value>

    init(key: String, store: UserDefaults, value: Value) {
        defaultValue = value
        self.key = key
        self.store = store
        _value = .init(initialState: Bridge.read(store, key) ?? value)
        super.init()
        store.addObserver(self, forKeyPath: key, context: nil)
    }

    override func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard object as AnyObject? === store, keyPath == key else { return }
        let newValue = Bridge.read(store, key) ?? defaultValue
        guard _value.withLock({ $0 != newValue }) else { return }
        registrar.withMutation(of: self, keyPath: \.value) {
            _value.withLock { $0 = newValue }
        }
    }

    deinit {
        store.removeObserver(self, forKeyPath: key)
    }

    private let registrar = ObservationRegistrar()
}

protocol DefaultsBridge {
    associatedtype Value: Equatable & Sendable
    static func read(_ store: UserDefaults, _ key: String) -> Value?
    static func write(_ store: UserDefaults, _ key: String, _ value: Value)
}

enum NativeBridge<Value: Equatable & Sendable>: DefaultsBridge {
    static func read(_ store: UserDefaults, _ key: String) -> Value? {
        store.object(forKey: key) as? Value
    }

    static func write(_ store: UserDefaults, _ key: String, _ value: Value) {
        store.set(value, forKey: key)
    }
}

enum URLBridge: DefaultsBridge {
    static func read(_ store: UserDefaults, _ key: String) -> URL? {
        store.url(forKey: key)
    }

    static func write(_ store: UserDefaults, _ key: String, _ value: URL) {
        store.set(value, forKey: key)
    }
}

enum StringArrayBridge: DefaultsBridge {
    static func read(_ store: UserDefaults, _ key: String) -> [String]? {
        store.stringArray(forKey: key)
    }

    static func write(_ store: UserDefaults, _ key: String, _ value: [String]) {
        store.set(value, forKey: key)
    }
}

enum RawBridge<R: RawRepresentable & Equatable & Sendable>: DefaultsBridge {
    static func read(_ store: UserDefaults, _ key: String) -> R? {
        guard let value = store.object(forKey: key) as? R.RawValue else { return nil }
        return R(rawValue: value)
    }

    static func write(_ store: UserDefaults, _ key: String, _ value: R) {
        store.set(value.rawValue, forKey: key)
    }
}
