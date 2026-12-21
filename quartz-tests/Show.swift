import Foundation
@main struct Show {static func main() throws {
    var images = Data()
    for n in [2,1,0] { images.append(contentsOf: VGAurora.rgba(n)) }
    try images.write(to:URL(fileURLWithPath:"sky.rgba"))
}}