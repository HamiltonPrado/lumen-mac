import Foundation

/// Interruptor único do modo de teste.
/// Só existe nas compilações de teste (`./build-app.sh --tests`, define LUMEN_TESTS);
/// na app normal `isOn` é sempre falso e as variáveis TL_TEST_* são ignoradas.
enum TestMode {
    #if LUMEN_TESTS
    private static let env = ProcessInfo.processInfo.environment
    /// Há um teste a correr (TL_TEST_URL definido)
    static var isOn: Bool { env["TL_TEST_URL"] != nil }
    /// Valor de TL_TEST_<name>
    static func value(_ name: String) -> String? { env["TL_TEST_" + name] }
    static func log(_ s: @autoclosure () -> String) {
        guard isOn else { return }
        print(s()); fflush(stdout)
    }
    #else
    static let isOn = false
    static func value(_ name: String) -> String? { nil }
    static func log(_ s: @autoclosure () -> String) {}
    #endif

    /// TL_TEST_<name> == "1"
    static func flag(_ name: String) -> Bool { value(name) == "1" }

    /// Onde se guarda tudo. Em teste é um ficheiro à parte: a app de testes tem o mesmo identificador da
    /// verdadeira, e com UserDefaults.standard lia e mudava as definições de quem a usa.
    static let defaults: UserDefaults =
        isOn ? (UserDefaults(suiteName: "local.tubelimpo.mac.tests") ?? .standard) : .standard
}
