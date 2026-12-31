import Charts
import SwiftUI

/// A calm line as wide as the words of its card, with a soft light below it. All charts over time look like this, on Home and everywhere else.
struct FlowChart: View {
    struct Point: Identifiable, Equatable { let at: Date, value: Double; var id: Date { at } }
    let points: [Point], color: Color
    var height: CGFloat = 96
    /// The part that is usual for the person, as a quiet field behind the line.
    var usual: ClosedRange<Double>?
    /// What stands small in the lower corners.
    var ends: (String, String)?
    var touched: Binding<Date?>?
    /// The least that the height stands for, so that tiny changes don't look large.
    var least = 0.0
    /// Points that stand out get a small ring.
    var ringed: Set<Date> = []
    private struct Shown: Equatable { let points: [Point], ringed: Set<Date>, color: Color, usual: ClosedRange<Double>?, floor: Double, top: Double }

    var body: some View {
        let known = points.map(\.value) + (usual.map { [$0.lowerBound, $0.upperBound] } ?? [])
        let low = known.min() ?? 0, high = known.max() ?? 1, width = max(high - low, abs(high) * 0.02, 0.1, least), spare = (width - (high - low)) / 2, floor = low - spare - width * (ends == nil ? 0.45 : 0.85), top = high + spare + width * 0.15
        let first = points.first?.at ?? .now, last = max(points.last?.at ?? .now, first.addingTimeInterval(1))
        let picked = touched?.wrappedValue.flatMap { t in points.min { abs($0.at.timeIntervalSince(t)) < abs($1.at.timeIntervalSince(t)) } }
        let chart = Still(Shown(points: points, ringed: ringed, color: color, usual: usual, floor: floor, top: top)) { Chart {
            if let usual {
                RectangleMark(xStart: .value("Start", first), xEnd: .value("End", last), yStart: .value("Low", usual.lowerBound), yEnd: .value("High", usual.upperBound)).foregroundStyle(Color.primary.opacity(0.04))
            }
            ForEach(points) { p in
                AreaMark(x: .value("Time", p.at), yStart: .value("None", floor), yEnd: .value("Value", p.value)).interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", p.at), y: .value("Value", p.value)).interpolationMethod(.monotone)
                    .foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            ForEach(points.filter { ringed.contains($0.at) }) { p in
                PointMark(x: .value("Time", p.at), y: .value("Value", p.value)).symbol { Circle().fill(.white).stroke(color, lineWidth: 2).frame(width: 9, height: 9) }
            }
        }
        .chartXScale(domain: first...last).chartYScale(domain: floor...top).chartXAxis(.hidden).chartYAxis(.hidden) }.equatable()
        let finger = Chart {
            // Something has to be in it, or the chart has no size.
            RuleMark(x: .value("Time", first)).foregroundStyle(.clear)
            if let picked {
                RuleMark(x: .value("Time", picked.at)).foregroundStyle(Color.primary.opacity(0.2)).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", picked.at), y: .value("Value", picked.value)).symbolSize(60).foregroundStyle(color)
            }
        }
        .chartXScale(domain: first...last).chartYScale(domain: floor...top).chartXAxis(.hidden).chartYAxis(.hidden)
        Group { if let touched { chart.overlay { finger.chartXSelection(value: touched) }.keepsSwipes() } else { chart } }
            .frame(height: height - 14)
            .overlay(alignment: .bottom) {
                if let ends { HStack { Text(verbatim: ends.0); Spacer(minLength: 8); Text(verbatim: ends.1) }.font(.caption).foregroundStyle(Color.soft).allowsHitTesting(false) }
            }
            .environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

extension [FlowChart.Point] {
    /// Each point as the average of those around it, so that the line shows where things go. A few points stay as they are.
    func calm(_ reach: Int) -> [FlowChart.Point] {
        guard count > 9 else { return self }
        return indices.map { i in
            let near = self[Swift.max(0, i - reach)...Swift.min(count - 1, i + reach)]
            return .init(at: self[i].at, value: near.map(\.value).reduce(0, +) / Double(near.count))
        }
    }
}
