import Foundation

/// Texto da interface na língua do Mac (português por omissão; inglês com o dicionário en.lproj).
/// O texto em português é a própria chave: se faltar a tradução, aparece em português.
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

/// Com valores: L("A ver em %@", nome). No dicionário a chave tem %@ (texto) ou %lld (número).
func L(_ key: String, _ args: CVarArg...) -> String { String(format: NSLocalizedString(key, comment: ""), arguments: args) }
