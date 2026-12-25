// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import SwiftUI

/// The sky of the logo, going on in all directions: its color, stars as bright
/// and as many as there, and thin clouds of the Milky Way that rise to the
/// right like the ring. The logo itself is transparent where it is sky
/// (scripts/make-icon.py), so no edge can be seen.
struct NightSky: View {
    /// The one around the moon in logo.png.
    static let color = Color(red: 0, green: 1.0 / 255, blue: 7.0 / 255)

    private struct Star {
        let x, y, radius, light: Double
    }

    private struct Cloud {
        let x, y, width, height, light: Double
    }

    /// Places are in points from the middle, so that the stars stay where they
    /// are around it when the window changes its size.
    private static let reach = CGSize(width: 3200, height: 2000)
    private static let slope = -0.46

    private static let stars: [Star] = {
        // Always the same sky.
        var state: UInt64 = 7
        func number() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var x = state
            x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
            x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((x ^ (x >> 31)) >> 11) / Double(UInt64(1) << 53)
        }
        var stars: [Star] = []
        for _ in 0..<3600 {
            let x = (number() - 0.5) * reach.width, y = (number() - 0.5) * reach.height, size = number()
            _ = number()
            stars.append(Star(x: x, y: y, radius: 0.35 + 0.55 * pow(size, 6), light: 0.1 + 0.85 * pow(size, 5)))
        }
        // The dust of the Milky Way.
        for _ in 0..<5200 {
            let along = (number() - 0.5) * 3400, across = (number() + number() + number() - 1.5) * 340
            stars.append(Star(x: along * cos(slope) - across * sin(slope) + 150, y: along * sin(slope) + across * cos(slope) + 40,
                              radius: 0.3, light: 0.05 + 0.22 * number()))
        }
        return stars
    }()

    private static let clouds = [
        Cloud(x: 520, y: -190, width: 430, height: 85, light: 0.2), Cloud(x: 330, y: 70, width: 520, height: 110, light: 0.17),
        Cloud(x: -60, y: 190, width: 460, height: 95, light: 0.12), Cloud(x: -440, y: 330, width: 470, height: 100, light: 0.17),
        Cloud(x: -520, y: -40, width: 300, height: 60, light: 0.1), Cloud(x: 900, y: -330, width: 480, height: 120, light: 0.17),
        Cloud(x: 860, y: 120, width: 360, height: 70, light: 0.1),
    ]

    var body: some View {
        Canvas(opaque: true) { context, size in
            let all = CGRect(origin: .zero, size: size), seen = all.insetBy(dx: -4, dy: -4)
            context.fill(Path(all), with: .color(Self.color))
            for cloud in Self.clouds {
                var place = context
                place.translateBy(x: size.width / 2 + cloud.x, y: size.height / 2 + cloud.y)
                place.rotate(by: .radians(Self.slope))
                place.scaleBy(x: cloud.width, y: cloud.height)
                // As soft at the edge as in the middle.
                let steps = stride(from: 0.0, through: 1, by: 0.125).map { step in
                    Gradient.Stop(color: Color(red: 24.0 / 255, green: 38.0 / 255, blue: 92.0 / 255).opacity(cloud.light * (1 - step * step * (3 - 2 * step))), location: step)
                }
                place.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                           with: .radialGradient(Gradient(stops: steps), center: .zero, startRadius: 0, endRadius: 1))
            }
            let silver = Color(red: 214.0 / 255, green: 224.0 / 255, blue: 1)
            for star in Self.stars {
                let middle = CGPoint(x: size.width / 2 + star.x, y: size.height / 2 + star.y)
                guard seen.contains(middle) else { continue }
                func dot(_ radius: Double, _ light: Double) {
                    context.fill(Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius)), with: .color(silver.opacity(light)))
                }
                // The brightest ones shine a little.
                if star.light > 0.6 {
                    dot(star.radius * 2.6, 0.07)
                    dot(star.radius * 1.7, 0.14)
                }
                dot(star.radius, star.light)
            }
        }
        .accessibilityHidden(true)
    }
}
