import Foundation
@testable import ApricotPlayer

extension Track {
    func with(address: String) -> Track {
        var copy = self
        copy.url = URL(string: address) ?? url
        return copy
    }
}
