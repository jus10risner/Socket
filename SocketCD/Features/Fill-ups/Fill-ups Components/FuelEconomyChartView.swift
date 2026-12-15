//
//  FuelEconomyChartView.swift
//  SocketCD
//
//  Created by Justin Risner on 6/30/25.
//

import Charts
import SwiftUI

struct FuelEconomyChartView: View {
    private struct Viewport {
        var position: Date
        var domainLength: TimeInterval
    }

    private enum Timing {
        static let fadeOut = 0.15
        static let fadeIn = 0.2
        static let scrollSettleDelay = Duration.milliseconds(350)
        static let transitionDelay = Duration.milliseconds(150)
        static let initialLayoutSettleDelay = Duration.milliseconds(350)
        static let resizeSettleDelay = Duration.milliseconds(150)
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let data: [ChartPoint]
    let fuelEconomyUnit: FuelEconomyUnits
    private let initialLatestDate: Date
    private let yAxisDomain: ClosedRange<Double>

    @Binding var selectedDateRange: DateRange
    @State private var selectedDate: Date?
    @State private var viewport: Viewport
    @State private var settledViewport: Viewport
    @State private var contentOpacity = 1.0
    @State private var displayedDateRange: DateRange

    @State private var chartLayoutSize: CGSize?
    @State private var availableChartSize: CGSize?
    @State private var chartLayoutID = 0
    @State private var isResizing = false
    @State private var rangeTransitionTask: Task<Void, Never>?
    @State private var isReturningToLatest = false

    // Add room after the latest reading so the scroll viewport doesn’t clip its marker.
    private static let trailingPaddingFraction = 0.02

    init(
        data: [ChartPoint],
        fuelEconomyUnit: FuelEconomyUnits,
        selectedDateRange: Binding<DateRange>,
        initialLatestDate: Date = .now
    ) {
        self.data = data
        if let first = data.first {
            let bounds = data.dropFirst().reduce(
                into: (minimum: first.value, maximum: first.value)
            ) { bounds, point in
                bounds.minimum = min(bounds.minimum, point.value)
                bounds.maximum = max(bounds.maximum, point.value)
            }
            self.yAxisDomain = (floor(bounds.minimum) - 1)...(ceil(bounds.maximum) + 1)
        } else {
            self.yAxisDomain = 0...10
        }
        self.fuelEconomyUnit = fuelEconomyUnit
        self.initialLatestDate = initialLatestDate
        self._selectedDateRange = selectedDateRange

        let range = selectedDateRange.wrappedValue
        let initialViewport = Self.latestViewport(
            for: range,
            endingAt: data.last?.date ?? initialLatestDate
        )
        _viewport = State(initialValue: initialViewport)
        _settledViewport = State(initialValue: initialViewport)
        _displayedDateRange = State(initialValue: range)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            GeometryReader { geometry in
                let layoutSize = chartLayoutSize ?? geometry.size
                chart
                    .id(chartLayoutID)
                    .frame(width: layoutSize.width, height: layoutSize.height)
                    .allowsHitTesting(!isResizing && !isReturningToLatest)
            }
            .frame(height: horizontalSizeClass == .regular ? 350 : 200)
            .clipped()
            .onGeometryChange(for: CGSize.self) { geometry in
                geometry.size
            } action: { size in
                guard size.width > 0, size.height > 0 else { return }
                availableChartSize = size
                isResizing = chartLayoutSize != nil
            }
            .task(id: availableChartSize) {
                guard let availableChartSize else { return }
                let delay = chartLayoutSize == nil ? Timing.initialLayoutSettleDelay : Timing.resizeSettleDelay
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }

                guard let chartLayoutSize else {
                    self.chartLayoutSize = availableChartSize
                    return
                }

                if chartLayoutSize != availableChartSize {
                    // Keep the scroll date while Charts creates the plot at its new size.
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        self.chartLayoutSize = availableChartSize
                        chartLayoutID += 1
                    }

                    try? await Task.sleep(for: .milliseconds(30))
                    guard !Task.isCancelled else { return }
                }
                isResizing = false
            }
        }
        .onAppear {
            resetChartPosition()
        }
        .onChange(of: selectedDateRange) {
            transitionRange()
        }
        .onChange(of: data) {
            resetChartPosition()
        }
        .task(id: viewport.position) {
            let newScrollPosition = viewport.position
            let newDomainLength = viewport.domainLength

            try? await Task.sleep(for: Timing.scrollSettleDelay)
            guard !Task.isCancelled else { return }

            withAnimation(reduceMotion ? nil : .easeOut(duration: Timing.fadeIn)) {
                settledViewport.position = newScrollPosition
                settledViewport.domainLength = newDomainLength
            }
        }
        .onDisappear {
            rangeTransitionTask?.cancel()
            isReturningToLatest = false
            isResizing = false
        }
    }

    private var header: some View {
        HStack {
            headerSummary
                .frame(maxWidth: .infinity, alignment: .leading)
            
            Spacer()
            
            Button("Show Latest Fill-up", systemImage: "chevron.forward") {
                scrollToLatest()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .tint(AppSection.fillups.color)
            .opacity(isViewingHistory ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: Timing.fadeIn), value: isViewingHistory)
            .disabled(!isViewingHistory || isReturningToLatest || contentOpacity < 1)
            .accessibilityHidden(!isViewingHistory)
        }
    }

    private var isViewingHistory: Bool {
        // Ignore subsecond rounding at the chart's trailing scroll boundary.
        let latestStart = trailingDate(for: viewport.domainLength).addingTimeInterval(-viewport.domainLength)
        return !data.isEmpty && viewport.position < latestStart.addingTimeInterval(-1)
    }

    private var headerSummary: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let selectedPoint {
                Text("Fuel Economy")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 5)

                fuelEconomyText(for: selectedPoint)

                Text(selectedPoint.date, format: .dateTime.month(.abbreviated).day().year())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Average Fuel Economy")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 5)

                visibleAverageFuelEconomyValue
                    .contentTransition(.numericText(value: visibleAverageFuelEconomy ?? 0))
                    .accessibilityLabel("Average fuel economy for the visible chart range, \(visibleAverageFuelEconomyValue)")

                Text(visibleAverageDateRangeText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var visibleAverageFuelEconomyValue: Text {
        guard let average = visibleAverageFuelEconomy else {
            return Text("Not available")
        }

        return Text(
            "\(Text(average.formatted(.number.precision(.fractionLength(1)))).monospacedDigit().font(.title.bold())) \(Text(fuelEconomyUnit.displayName).font(.title3.bold()).foregroundStyle(.secondary))"
        )
    }

    private var visibleAverageFuelEconomy: Double? {
        let window = settledWindow
        let startIndex = insertionIndex(for: window.lowerBound)
        let endIndex = insertionIndex(
            for: window.upperBound,
            afterMatches: true
        )

        guard startIndex < endIndex else { return nil }

        return ChartPoint.aggregateFuelEconomy(
            from: data[startIndex..<endIndex],
            unit: fuelEconomyUnit
        )
    }

    private var visibleAverageDateRangeText: String {
        settledWindow.formatted(
            .interval.day().month(.abbreviated).year()
        )
    }

    private var settledWindow: Range<Date> {
        let latestValidStart = trailingDate(for: settledViewport.domainLength).addingTimeInterval(
            -settledViewport.domainLength
        )
        let earliestValidStart = min(
            data.first?.date ?? latestDate,
            latestValidStart
        )
        let start = min(
            max(settledViewport.position, earliestValidStart),
            latestValidStart
        )

        return start..<min(latestDate, start.addingTimeInterval(settledViewport.domainLength))
    }

    private func insertionIndex(for date: Date, afterMatches: Bool = false) -> Int {
        var low = 0
        var high = data.count

        while low < high {
            let middle = (low + high) / 2
            let middleDate = data[middle].date
            if middleDate < date || (afterMatches && middleDate == date) {
                low = middle + 1
            } else {
                high = middle
            }
        }

        return low
    }

    private func fuelEconomyText(for point: ChartPoint) -> some View {
        Text(
            "\(Text("\(point.value, specifier: "%.1f")").monospacedDigit().font(.title.bold())) \(Text(fuelEconomyUnit.displayName).font(.title3.bold()).foregroundStyle(.secondary))"
        )
        .accessibilityLabel("\(point.value, specifier: "%.1f") \(fuelEconomyUnit.fullName)")
    }

    private var chart: some View {
        Chart {
            chartContent
        }
        .accessibilityLabel("Fuel economy history")
        .chartYScale(domain: yAxisDomain)
        .chartXScale(
            domain: xAxisDomain,
            range: .plotDimension(startPadding: 10, endPadding: 10)
        )
        .chartXAxis {
            AxisMarks(
                values: .stride(
                    by: .month,
                    count: displayedDateRange == .sixMonths ? 1 : 2
                )
            ) { value in
                AxisGridLine(
                    stroke: StrokeStyle(lineWidth: 0.5, dash: [5, 5])
                )
                AxisTick()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date, format: .dateTime.month(.abbreviated))
                            .opacity(contentOpacity)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing) {
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: viewport.domainLength)
        .chartScrollPosition(x: Binding(
            get: { viewport.position },
            set: { if !isResizing { viewport.position = $0 } }
        ))
        .chartXSelection(value: $selectedDate)
        .chartOverlay { proxy in
            pointOverlay(for: proxy)
        }
    }

    private var visiblePoints: ArraySlice<ChartPoint> {
        let latestStart = trailingDate(for: viewport.domainLength).addingTimeInterval(-viewport.domainLength)
        let start = min(max(viewport.position, xAxisDomain.lowerBound), latestStart)
        let end = start.addingTimeInterval(viewport.domainLength)
        let firstIndex = insertionIndex(for: start)
        let endIndex = insertionIndex(for: end, afterMatches: true)
        return data[firstIndex..<endIndex]
    }

    @ChartContentBuilder
    private var chartContent: some ChartContent {
        if data.count >= 2 {
            ForEach(data) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Fuel Economy", point.value)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(AppSection.fillups.color.gradient)
                .lineStyle(
                    StrokeStyle(
                        lineWidth: 3,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .opacity(contentOpacity)
            }
        }

        if data.count >= 3 {
            ForEach(data) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Minimum", yAxisDomain.lowerBound),
                    yEnd: .value("Fuel Economy", point.value)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            AppSection.fillups.color.opacity(0.3),
                            AppSection.fillups.color.opacity(0.1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .opacity(contentOpacity)
                .accessibilityHidden(true)
            }
        }

        // Keep the plot available to the marker overlay when there’s no line or area.
        if data.count == 1, let point = data.first {
            PointMark(
                x: .value("Date", point.date),
                y: .value("Fuel Economy", point.value)
            )
            .opacity(0)
            .accessibilityHidden(true)
        }

        if let selectedPoint {
            RuleMark(
                x: .value("Selected Date", selectedPoint.date)
            )
            .foregroundStyle(Color.secondary)
            .lineStyle(StrokeStyle(lineWidth: 1))
            .opacity(contentOpacity)
            .accessibilityHidden(true)
        }
    }

    private func pointOverlay(for proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            let points = visiblePoints
            let markerDiameter: CGFloat = 8
            if points.count <= 40,
               let plotFrame = proxy.plotFrame,
               let containerFrame = proxy.plotContainerFrame {
                let plot = geometry[plotFrame]
                let visiblePlot = geometry[containerFrame].insetBy(dx: markerDiameter / 2, dy: markerDiameter / 2)

                ForEach(points) { point in
                    if let x = proxy.position(forX: point.date),
                       let y = proxy.position(forY: point.value) {
                        let center = CGPoint(x: plot.minX + x, y: plot.minY + y)
                        if visiblePlot.contains(center) {
                            Circle()
                                .fill(Color(.systemBackground))
                                .strokeBorder(AppSection.fillups.color, lineWidth: 1.5)
                                .frame(width: markerDiameter, height: markerDiameter)
                                .position(center)
                                .opacity(contentOpacity)
                        }
                    }
                }
            }

            if let selectedPoint,
               let plotFrame = proxy.plotFrame,
               let xPosition = proxy.position(forX: selectedPoint.date),
               let yPosition = proxy.position(forY: selectedPoint.value) {
                let frame = geometry[plotFrame]

                Circle()
                    .fill(AppSection.fillups.color)
                    .frame(width: 14, height: 14)
                    .position(
                        x: frame.origin.x + xPosition,
                        y: frame.origin.y + yPosition
                    )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var latestDate: Date {
        data.last?.date ?? initialLatestDate
    }

    private func trailingDate(for domainLength: TimeInterval) -> Date {
        latestDate.addingTimeInterval(domainLength * Self.trailingPaddingFraction)
    }

    private var xAxisDomain: ClosedRange<Date> {
        let trailingDate = trailingDate(for: viewport.domainLength)
        let windowStart = trailingDate.addingTimeInterval(-viewport.domainLength)
        let earliestDate = data.first?.date ?? latestDate

        return min(earliestDate, windowStart)...trailingDate
    }

    private var targetViewport: Viewport {
        Self.latestViewport(for: selectedDateRange, endingAt: latestDate)
    }

    private static func latestViewport(for range: DateRange, endingAt latestDate: Date) -> Viewport {
        let start = range.chartStart(before: latestDate)
        let duration = latestDate.timeIntervalSince(start)
        return Viewport(
            position: start,
            domainLength: duration / (1 - trailingPaddingFraction)
        )
    }

    private var selectedPoint: ChartPoint? {
        guard let selectedDate else { return nil }
        let points = visiblePoints
        guard let firstPoint = points.first, let lastPoint = points.last else { return nil }

        let index = insertionIndex(for: selectedDate)
        if index <= points.startIndex { return firstPoint }
        if index >= points.endIndex { return lastPoint }

        let before = points[index - 1]
        let after = points[index]
        return abs(before.date.timeIntervalSince(selectedDate)) <
            abs(after.date.timeIntervalSince(selectedDate))
            ? before
            : after
    }

    private func scrollToLatest() {
        guard !reduceMotion else {
            resetChartPosition()
            return
        }

        rangeTransitionTask?.cancel()
        contentOpacity = 1
        selectedDate = nil

        let start = viewport.position
        let destination = targetViewport
        let distance = destination.position.timeIntervalSince(start)
        isReturningToLatest = true

        // Advance the scroll binding explicitly so the chart moves continuously.
        // Use elapsed time so a delayed frame doesn't extend the animation.
        rangeTransitionTask = Task { @MainActor in
            let clock = ContinuousClock()
            let began = clock.now
            let duration = Duration.milliseconds(450)

            while !Task.isCancelled {
                let progress = min(began.duration(to: clock.now) / duration, 1)
                let easedProgress = progress * progress * (3 - 2 * progress)
                viewport.position = start.addingTimeInterval(distance * easedProgress)

                if progress >= 1 { break }
                do {
                    try await Task.sleep(for: .milliseconds(16))
                } catch {
                    return
                }
            }

            guard !Task.isCancelled else { return }
            viewport = destination
            withAnimation(.easeOut(duration: Timing.fadeIn)) {
                settledViewport = destination
            }
            isReturningToLatest = false
        }
    }

    private func resetChartPosition() {
        rangeTransitionTask?.cancel()
        isReturningToLatest = false
        selectedDate = nil
        contentOpacity = 1
        displayedDateRange = selectedDateRange
        let newViewport = targetViewport
        viewport = newViewport
        settledViewport = newViewport
    }

    private func transitionRange() {
        rangeTransitionTask?.cancel()
        isReturningToLatest = false
        selectedDate = nil

        let newViewport = targetViewport

        guard !reduceMotion else {
            viewport = newViewport
            settledViewport = newViewport
            contentOpacity = 1
            displayedDateRange = selectedDateRange
            return
        }

        rangeTransitionTask = Task { @MainActor in
            withAnimation(.easeOut(duration: Timing.fadeOut)) {
                contentOpacity = 0
            }

            try? await Task.sleep(for: Timing.transitionDelay)
            guard !Task.isCancelled else { return }

            viewport = newViewport
            displayedDateRange = selectedDateRange

            withAnimation(.easeIn(duration: Timing.fadeIn)) {
                contentOpacity = 1
            }
        }
    }

}

private extension DateRange {
    func chartStart(before date: Date) -> Date {
        let months = switch self {
        case .threeMonths: 3
        case .sixMonths: 6
        case .year: 12
        }
        return Calendar.current.date(byAdding: .month, value: -months, to: date)
            ?? date.addingTimeInterval(-Double(months) * 30 * 24 * 60 * 60)
    }
}
