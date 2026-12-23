// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import MLX
import MLXNN

public struct MusicError: LocalizedError {
    public let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum Weights {
    /// The arrays of a file whose names begin with one of the prefixes. They
    /// are read when they are used.
    static func read(_ file: URL, under prefixes: [String] = [""]) throws -> [String: MLXArray] {
        try loadArrays(url: file).filter { name, _ in prefixes.contains { name.hasPrefix($0) } }
    }

    /// Gives the module its weights: exactly those it has, or it is an error.
    /// With `bits`, linear layers for which `quantized` says so are made
    /// smaller while they are read, so that the full weights are never all in
    /// memory.
    static func apply(_ arrays: [String: MLXArray], to module: Module, bits: Int? = nil, quantized: (String) -> Bool = { _ in false }) throws {
        guard Set(arrays.keys) == Set(module.parameters().flattened().map(\.0)) else { throw MusicError("the model is a different one") }
        try module.update(parameters: ModuleParameters.unflattened(arrays), verify: [.noUnusedKeys, .shapeMismatch])
        if let bits { quantize(model: module, groupSize: 64, bits: bits, filter: { $1 is Linear && quantized($0) }) }
        module.train(false)
    }

    /// Reads what `apply` has only prepared, a little at a time.
    static func load(_ module: Module) {
        for (_, array) in module.parameters().flattened() { eval(array) }
    }

    static func configuration<T: Decodable>(_ type: T.Type, in folder: URL) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: folder.appending(path: "config.json")))
    }
}
