import Foundation

/// Project folded light sheets along a fan of field lines once per process.
/// Result is premultiplied RGBA. The compositor moves the sheets independently.
enum VGAurora {
    static let width = 540
    static let height = 660

    // Base of the curtain. Reversals in x let several folds meet in the same ray.
    private static let paths: [[SIMD2<Double>]] = [
        [[-30,176],[58,219],[156,295],[286,342],[309,371],[239,310],
         [216,274],[243,226],[288,215],[308,235],[366,215],[405,155],[465,123],[570,78]],
        [[-25,295],[91,266],[162,219],[193,142],[245,138],[264,182],
         [247,216],[279,248],[341,297],[403,313],[440,340],[414,365],[585,455]],
        [[-20,384],[60,340],[143,334],[213,361],[322,413],[341,457],
         [319,431],[358,379],[427,353],[489,284],[575,257]]
    ]

    private static func point(_ nodes: [SIMD2<Double>], _ u: Double) -> SIMD2<Double> {
        let i = Int(u)
        let t = u - Double(i)
        let p = nodes[i], q = nodes[i+1]
        let a = (q - nodes[max(0, i-1)]) * 0.5
        let b = (nodes[min(i+2, nodes.count-1)] - p) * 0.5
        let delta = (q - p) * (t*t*(3 - 2*t))
        let tangent = (a * (1-t) - b * t) * (t*(1-t))
        return p + delta + tangent
    }

    private static func blur(_ pixels: [SIMD4<Float>], radius: Int) -> [SIMD4<Float>] {
        var row = pixels, result = pixels
        let scale = 1 / Float(radius*2 + 1)
        for y in 0..<height {
            let base = y*width
            var value = SIMD4<Float>.zero
            for x in -radius..<width {
                if x+radius < width { value += pixels[base+x+radius] }
                if x > radius { value -= pixels[base+x-radius-1] }
                if x >= 0 { row[base+x] = value * scale }
            }
        }
        for x in 0..<width {
            var value = SIMD4<Float>.zero
            for y in -radius..<height {
                if y+radius < height { value += row[(y+radius)*width+x] }
                if y > radius { value -= row[(y-radius-1)*width+x] }
                if y >= 0 { result[y*width+x] = value * scale }
            }
        }
        return result
    }

    static func rgba(_ index: Int) -> [UInt8] {
        let nodes = paths[index]
        var light = [SIMD4<Float>](repeating:.zero, count: width*height)
        let mint = SIMD4<Float>(0.22,1.0,0.68,0)
        let blue = SIMD4<Float>(0.11,0.72,1,0)
        let violet = SIMD4<Float>(0.51,0.26,1,0)
        let samples = 1680
        for k in 0..<samples {
            let u = Double(k) / Double(samples) * Double(nodes.count-1)
            let p = point(nodes, u)
            let x = p.x + 2.3*sin(8*u) + 0.7*sin(17*u)
            let y = p.y + 3.8*cos(6*u) + 1.8*sin(13*u)
            let slope = (x-265) * 0.00048 + 0.034*sin(u*1.84)
            let length = 116 + 31 * cos(2.4*u) + 14*sin(u*5.7)
            let rays = 0.67 + 0.23*sin(u*32) + 0.14*cos(u*71) + 0.13*sin(u*15.1)
            let envelope = 0.68 + 0.22*cos(u*1.76) + 0.13*sin(u*3.1)
            let energy = Float(rays * envelope * [0.45,0.18,0.075][index])
            let mix = Float(0.20 + 0.17 * sin(u*1.5))
            let green = mint * (1-mix) + blue * mix
            let base = index == 0 ? green : (index == 1 ? violet * 0.78 + blue * 0.22 : blue)
            let top = index == 1 ? violet : blue * 0.44 + violet * 0.56
            for row in 0...min(height-1,Int(y)+26) {
                let distance = y - Double(row)
                let dx = x - slope * distance
                let col = Int(floor(dx))
                if col < 0 || col+1 >= width { continue }
                let h = max(0, distance / length)
                let shine = distance < 0 ? exp(-distance*distance/91) : exp(-1.28*h)
                let color = base * Float(shine) + top * Float(0.35*h*exp(-h*h*0.72))
                let f = Float(dx - Double(col))
                light[row*width+col] += color * (energy * (1-f))
                light[row*width+col+1] += color * (energy * f)
            }
        }
        let soft = blur(light, radius: 3)
        let halo = blur(blur(soft, radius: 19), radius: 28)
        var result = [UInt8](repeating:0, count: width*height*4)
        for i in light.indices {
            let beam = light[i] * 0.18 + soft[i] * 0.56 + halo[i] * 0.85
            let energy = max(beam.x, max(beam.y, beam.z))
            let fade = min(1,Float(i/width)/102) * min(1,Float(height-i/width)/170)
            let gain = fade * (index == 0 ? 0.68 : 0.52) / (1 + energy)
            let pixel = beam * (255 * gain)
            result[i*4] = UInt8(pixel.x)
            result[i*4+1] = UInt8(pixel.y)
            result[i*4+2] = UInt8(pixel.z)
            result[i*4+3] = UInt8(energy * gain * 255)
        }
        return result
    }
}
