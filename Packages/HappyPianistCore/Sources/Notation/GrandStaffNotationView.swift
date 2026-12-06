import SwiftUI
import MusicXML
import Practice

public struct GrandStaffNotationView: View {
    let projection: ScoreNotationProjection
    let overlay: ScoreNotationProjection.Overlay
    let measureSpans: [MusicXMLMeasureSpan]
    let context: GrandStaffNotationContext?
    let practiceHandMode: PracticeHandMode
    var scrollTickProvider: (() -> Double?)?

    private let lineSpacing: CGFloat = 14
    private let presentationViewModel: GrandStaffNotationPresentationViewModel
    private let renderer: GrandStaffNotationRenderer

    @Environment(\.displayScale) private var displayScale
    @State private var centeredForFirstOccurrenceID: String?
    @State private var preparation = GrandStaffNotationPreparation()

    public init(
        projection: ScoreNotationProjection,
        overlay: ScoreNotationProjection.Overlay = .empty,
        measureSpans: [MusicXMLMeasureSpan],
        context: GrandStaffNotationContext?,
        practiceHandMode: PracticeHandMode = .both,
        scrollTickProvider: (() -> Double?)? = nil
    ) {
        self.init(
            projection: projection,
            overlay: overlay,
            measureSpans: measureSpans,
            context: context,
            practiceHandMode: practiceHandMode,
            scrollTickProvider: scrollTickProvider,
            layoutService: GrandStaffNotationLayoutService(),
            viewportLayoutService: GrandStaffNotationViewportLayoutService(),
            renderer: GrandStaffNotationRenderer()
        )
    }

    init(
        projection: ScoreNotationProjection,
        overlay: ScoreNotationProjection.Overlay,
        measureSpans: [MusicXMLMeasureSpan],
        context: GrandStaffNotationContext?,
        practiceHandMode: PracticeHandMode,
        scrollTickProvider: (() -> Double?)?,
        layoutService: GrandStaffNotationLayoutService = GrandStaffNotationLayoutService(),
        viewportLayoutService: GrandStaffNotationViewportLayoutService = GrandStaffNotationViewportLayoutService(),
        renderer: GrandStaffNotationRenderer = GrandStaffNotationRenderer()
    ) {
        self.projection = projection
        self.overlay = overlay
        self.measureSpans = measureSpans
        self.context = context
        self.practiceHandMode = practiceHandMode
        self.scrollTickProvider = scrollTickProvider
        presentationViewModel = GrandStaffNotationPresentationViewModel(
            layoutService: layoutService,
            viewportLayoutService: viewportLayoutService
        )
        self.renderer = renderer
    }

    public var body: some View {
        let input = GrandStaffNotationLayoutService.Input(projection: projection, measureSpans: measureSpans)
        // KEEP_GEOMETRYREADER: needs exact viewport size for notation layout + scroll anchoring.
        GeometryReader { proxy in
            if let prepared = preparation.prepared, prepared.input == input {
                notation(prepared: prepared, size: proxy.size)
            } else {
                ProgressView("正在准备乐谱")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: input) {
            guard !Task.isCancelled else { return }
            centeredForFirstOccurrenceID = nil
            await preparation.load(input: input, using: presentationViewModel.prepareOffMain)
        }
        .onDisappear {
            preparation.clear()
        }
    }

    private func notation(
        prepared: GrandStaffNotationLayoutService.Prepared,
        size: CGSize
    ) -> some View {
        let scrollTick = scrollTickProvider?()
        let presentation = presentationViewModel.makePresentation(
            size: size,
            lineSpacing: lineSpacing,
            prepared: prepared,
            overlay: overlay,
            context: context,
            practiceHandMode: practiceHandMode,
            scrollTick: scrollTick
        )
        let viewportLayout = presentation.viewportLayout

        return ScrollViewReader { scrollProxy in
            ScrollView(.vertical) {
                ZStack(alignment: .topLeading) {
                    Canvas { context, _ in
                        renderer.draw(
                            presentation: presentation,
                            in: context,
                            displayScale: displayScale
                        )
                    }
                    .frame(width: size.width, height: viewportLayout.requiredHeight)

                    VStack(spacing: 0) {
                        Color.clear.frame(height: presentation.defaultScrollAnchorY)
                        Color.clear
                            .frame(width: 1, height: 1)
                            .id(DefaultScrollAnchorID.value)
                        Spacer(minLength: 0)
                    }
                    .frame(width: 1, height: viewportLayout.requiredHeight, alignment: .top)
                }
            }
            .scrollIndicators(.hidden)
            .onAppear {
                centerIfNeeded(
                    firstOccurrenceID: firstVisibleOccurrenceID,
                    scrollProxy: scrollProxy
                )
            }
            .onChange(of: firstVisibleOccurrenceID) {
                centerIfNeeded(
                    firstOccurrenceID: firstVisibleOccurrenceID,
                    scrollProxy: scrollProxy
                )
            }
        }
    }

    private enum DefaultScrollAnchorID {
        static let value = "grandstaff-default-anchor"
    }

    private var firstVisibleOccurrenceID: String? {
        projection.performedOccurrences.first {
            overlay.activeTickRange?.contains($0.writtenOnTick) ?? true
        }?.id.description
    }

    private func centerIfNeeded(firstOccurrenceID: String?, scrollProxy: ScrollViewProxy) {
        guard centeredForFirstOccurrenceID != firstOccurrenceID else { return }
        centeredForFirstOccurrenceID = firstOccurrenceID
        Task { @MainActor in
            await Task.yield()
            scrollProxy.scrollTo(DefaultScrollAnchorID.value, anchor: .center)
        }
    }
}

#Preview("Grand Staff") {
    GrandStaffNotationView(
        projection: .empty,
        measureSpans: [],
        context: GrandStaffNotationContext()
    )
    .frame(width: 800, height: 300)
    .padding()
}
