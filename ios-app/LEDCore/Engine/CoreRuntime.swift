import Foundation
import JavaScriptCore

/// Un contexte JavaScriptCore isolé : le noyau et au plus un pilote. À utiliser sur un seul thread.
nonisolated final class CoreRuntime {
    private let context: JSContext
    private let invoke: JSValue
    private static let driverURL = URL(filePath: "/pilote.js")

    init(core: String, driver: DriverFile?, log: @escaping (String) -> Void) throws {
        guard let context = JSContext(virtualMachine: JSVirtualMachine()) else {
            throw CoreError.invalidDriver("JavaScriptCore indisponible")
        }
        self.context = context
        // Seul pont vers l'app : ni Bluetooth, ni stockage, ni réseau.
        let host = JSValue(newObjectIn: context)!
        let write: @convention(block) (String) -> Void = { log(String($0.prefix(500))) }
        host.setObject(write, forKeyedSubscript: "log" as NSString)
        context.setObject(host, forKeyedSubscript: "host" as NSString)

        context.evaluateScript(core)
        try Self.throwPending(context)
        guard let invoke = context.evaluateScript("""
            (function (path, args) {
              const value = path.split('.').reduce((target, key) => target[key], LEDCore);
              const result = typeof value === 'function' ? value(...JSON.parse(args)) : value;
              return JSON.stringify(result ?? null);
            })
            """) else { throw CoreError.invalidDriver("chargement impossible") }
        self.invoke = invoke
        guard let driver else { return }

        let factory = context.evaluateScript(
            "(function (kit) {\n\(driver.code)\n;return typeof driver === 'undefined' ? undefined : driver;\n})", withSourceURL: Self.driverURL
        )
        try Self.throwPending(context)
        context.evaluateScript("(function (factory, formulas) { LEDCore.install(factory(LEDCore.kit), JSON.parse(formulas)); })")?
            .call(withArguments: [factory as Any, String(decoding: try JSONEncoder().encode(driver.formulas), as: UTF8.self)])
        try Self.throwPending(context)
    }

    func call<Result: Decodable>(_ path: String, _ arguments: [JSONValue]) throws -> Result {
        try Self.call(invoke, context, path, arguments)
    }

    private static func call<Result: Decodable>(
        _ invoke: JSValue, _ context: JSContext, _ path: String, _ arguments: [JSONValue]
    ) throws -> Result {
        let json = String(decoding: try JSONEncoder().encode(arguments), as: UTF8.self)
        let result = invoke.call(withArguments: [path, json])
        try throwPending(context)
        guard let text = result?.toString(),
              let value = try? JSONDecoder().decode(Result.self, from: Data(text.utf8))
        else { throw CoreError.invalidResult(path) }
        return value
    }

    private static func throwPending(_ context: JSContext) throws {
        guard let exception = context.exception else { return }
        context.exception = nil
        let name = exception.forProperty("name")?.toString() ?? "Error"
        var message = exception.forProperty("message")?.toString() ?? exception.toString() ?? ""
        // Utile à qui écrit le pilote ; un refus volontaire s'adresse, lui, à l'utilisateur.
        if CoreError.faults.contains(name), exception.forProperty("sourceURL")?.toString()?.hasSuffix(driverURL.lastPathComponent) == true,
           let line = exception.forProperty("line")?.toInt32(), line > 1 { message += " (ligne \(line - 1))" }
        throw CoreError.script(name: name, message: message)
    }
}
