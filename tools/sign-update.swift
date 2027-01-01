// Assina as versões do Lumen. A chave privada fica no Porta-chaves deste Mac e nunca é mostrada.
//   swift tools/sign-update.swift criar            cria a chave (só se ainda não houver) e mostra a pública
//   swift tools/sign-update.swift publica          mostra a chave pública
//   swift tools/sign-update.swift assinar F.dmg    escreve F.dmg.sig
//   swift tools/sign-update.swift copia FICHEIRO   cópia de segurança da chave privada: guardar fora deste Mac e do GitHub
import CryptoKit
import Foundation
import Security

let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                           kSecAttrService as String: "Lumen: assinatura das atualizações", kSecAttrAccount as String: "lumen-update"]
func fail(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }

func load() -> Curve25519.Signing.PrivateKey? {
    var out: CFTypeRef?
    let status = SecItemCopyMatching(base.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let d = out as? Data, let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else {
        fail("O Porta-chaves não deu a chave (\(status)).")
    }
    return k
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "criar":
    if load() == nil {
        let k = Curve25519.Signing.PrivateKey()
        let status = SecItemAdd(base.merging([kSecValueData as String: k.rawRepresentation]) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { fail("Não foi possível guardar a chave (\(status)).") }
    }
    fallthrough
case "publica":
    guard let k = load() else { fail("Ainda não há chave.") }
    print(k.publicKey.rawRepresentation.base64EncodedString())
case "assinar":
    guard args.count == 2, let k = load() else { fail("Falta o ficheiro ou a chave.") }
    let file = URL(fileURLWithPath: args.last!)
    guard let d = try? Data(contentsOf: file), let s = try? k.signature(for: d) else { fail("Não foi possível assinar.") }
    try s.base64EncodedString().write(to: file.appendingPathExtension("sig"), atomically: true, encoding: .utf8)
case "copia":
    guard args.count == 2, let k = load() else { fail("Falta o ficheiro ou a chave.") }
    guard FileManager.default.createFile(atPath: args.last!, contents: Data(k.rawRepresentation.base64EncodedString().utf8),
                                         attributes: [.posixPermissions: 0o600]) else { fail("Não foi possível escrever a cópia.") }
default: fail("Uso: criar | publica | assinar F.dmg | copia FICHEIRO")
}
