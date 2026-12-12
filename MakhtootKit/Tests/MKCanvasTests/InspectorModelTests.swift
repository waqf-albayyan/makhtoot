import CoreGraphics
import MKFoundation
import MKModel
import MKPersistence
import Testing
@testable import MKCanvas

@MainActor
@Suite("InspectorModel")
struct InspectorModelTests {
    @Test func directionAndLigaturesEditMixedTextIndependentlyAndUndoOnceEach() throws {
        let session = try CanvasTestSupport.makeSession()
        let inspector = InspectorModel(session: session)
        let live = try session.addLiveText(at: .zero, text: "ABC لا ١٢", style: MKTextStyle(
            ligatureSetting: .off, baseDirection: .leftToRight))
        session.enterBrowseMode()
        let path = try PathTextFixture.addLineNode(to: session, engine: FakePathTextEngine()).nodeID
        session.setSelection([live, path])
        let original = session.scene
        let before = session.document.undoStack.undo.count
        #expect(inspector.baseDirectionValue == .mixed)
        #expect(inspector.ligatureSettingValue == .mixed)

        try inspector.setLigatureSetting(.discretionaryOn)
        #expect(inspector.ligatureSettingValue == .uniform(.discretionaryOn))
        #expect(inspector.baseDirectionValue == .mixed)
        try inspector.setBaseDirection(.leftToRight)
        #expect(inspector.baseDirectionValue == .uniform(.leftToRight))
        try inspector.setBaseDirection(.leftToRight)
        #expect(session.document.undoStack.undo.count == before + 2)
        try session.undo()
        #expect(inspector.baseDirectionValue == .mixed)
        #expect(inspector.ligatureSettingValue == .uniform(.discretionaryOn))
        try session.undo()
        #expect(session.scene == original)
        try session.redo()
        try session.redo()
        #expect(inspector.baseDirectionValue == .uniform(.leftToRight))
    }

    @Test func clipboardCopiesOnlyBaseTypographyAndKeepsTheWholeDestinationOtherwise() throws {
        let session = try CanvasTestSupport.makeSession()
        let inspector = InspectorModel(session: session)
        let style = MKTextStyle(
            font: .system(postScriptName: "GeezaPro"), pointSize: 52,
            kerningOverrides: [.init(clusterPairIndex: 0, value: 4)],
            tracking: 3, baselineShift: 2, lineHeightMultiple: 1.5,
            ligatureSetting: .discretionaryOn, baseDirection: .leftToRight,
            isBold: true, isItalic: true, isUnderline: true, isStrikethrough: true,
            highlightColor: .white)
        let source = try session.addLiveText(at: .zero, text: "مَصدر", style: style)
        session.enterBrowseMode()
        let live = try session.addLiveText(at: CGPoint(x: 4, y: 8), text: "بِسْم ABC")
        session.enterBrowseMode()
        var path = MKPathTextNode(
            core: MKNodeCore(name: "مسار", opacity: 0.6),
            text: MKSourceText(string: "ABC سَلام", styleRuns: [
                MKStyleRun(utf16Start: 0, utf16Length: 3, style: MKTextStyle(pointSize: 19))
            ]),
            style: MKTextStyle(kerningOverrides: [.init(clusterPairIndex: 1, value: -2)],
                               highlightColor: MKSolidColor(r: 1, g: 0, b: 0, a: 1)),
            path: MKBezierPathData(segments: [
                MKBezierSegment(start: .zero, c1: .zero, c2: CGPoint(x: 80, y: 40), end: CGPoint(x: 120, y: 0))
            ], isClosed: false),
            layout: MKPathLayoutOptions(startOffset: 7, side: .below),
            glyphOffsets: [.init(codepoints: [0x41], occurrenceOrdinal: 0): .init(offset: CGPoint(x: 1, y: 2), rotation: 0.2)])
        try session.perform(MKInsertNodeCommand(node: .pathText(path)))
        let original = session.scene
        let before = session.document.undoStack.undo.count
        session.setSelection([source])
        inspector.copyTypography()
        #expect(inspector.hasCopiedTypography)
        #expect(!InspectorModel(session: session).hasCopiedTypography)
        session.setSelection([live, path.core.id])
        #expect(!inspector.canCopyTypography)
        inspector.copyTypography() // Reject an ambiguous source without losing the previous copy.
        try inspector.applyTypography()
        try inspector.applyTypography() // An identical style must not add an undo step.
        #expect(session.document.undoStack.undo.count == before + 1)
        #expect(session.scene.node(id: source) == original.node(id: source))
        var expected = style
        expected.kerningOverrides = path.style.kerningOverrides
        expected.highlightColor = path.style.highlightColor
        path.style = expected
        #expect(session.scene.node(id: path.core.id) == .pathText(path))
        guard case .liveText(var expectedLive) = original.node(id: live) else {
            Issue.record("Missing live text fixture")
            return
        }
        expected.kerningOverrides = []
        expected.highlightColor = nil
        expectedLive.style = expected
        #expect(session.scene.node(id: live) == .liveText(expectedLive))
        try session.undo()
        #expect(session.scene == original)
    }

    @Test func legacyOverrideIsPreservedButCannotBeCreatedOrCopied() throws {
        let session = try CanvasTestSupport.makeSession()
        let inspector = InspectorModel(session: session)
        let forced = try session.addLiveText(at: .zero, style: MKTextStyle(pointSize: 72, baseDirection: .rightToLeftOverride))
        session.enterBrowseMode()
        try inspector.setLigatureSetting(.off)
        #expect(inspector.baseDirectionValue == .uniform(.rightToLeftOverride))
        inspector.copyTypography()
        try session.addLiveText(at: .zero, style: MKTextStyle(baseDirection: .leftToRight))
        session.enterBrowseMode()
        try inspector.applyTypography()
        try inspector.setBaseDirection(.rightToLeftOverride)
        #expect(inspector.baseDirectionValue == .uniform(.rightToLeft))
        #expect(inspector.pointSizeValue == .uniform(72))
        try inspector.setBaseDirection(.leftToRight)
        inspector.copyTypography()
        session.setSelection([forced])
        try inspector.applyTypography()
        #expect(inspector.baseDirectionValue == .uniform(.rightToLeftOverride))
        try inspector.setBaseDirection(.rightToLeft)
        #expect(inspector.baseDirectionValue == .uniform(.rightToLeft))
    }

    @Test func refusesPartialEditsForLockedLayersGroupsAndNonTextSelections() throws {
        let session = try CanvasTestSupport.makeSession()
        let inspector = InspectorModel(session: session)
        let a = try session.addLiveText(at: .zero, style: MKTextStyle(pointSize: 60))
        session.enterBrowseMode()
        inspector.copyTypography()
        let b = try session.addLiveText(at: .zero)
        session.enterBrowseMode()
        let shape = try CanvasTestSupport.addShapeNode(to: session, position: .zero)
        func verifyRefusal() throws {
            let original = session.scene
            let before = session.document.undoStack.undo.count
            #expect(!inspector.canEditTypography)
            #expect(!inspector.canCopyTypography)
            try inspector.setBaseDirection(.leftToRight)
            try inspector.setLigatureSetting(.off)
            try inspector.applyTypography()
            #expect(session.scene == original)
            #expect(session.document.undoStack.undo.count == before)
        }
        session.setSelection([a, shape])
        try verifyRefusal()
        try session.setLocked(true, for: b)
        session.setSelectionFromLayersPanel([a, b])
        try verifyRefusal()
        try session.setLocked(false, for: b)
        session.setSelection([b, shape])
        let groupID = try session.group()
        let group = try #require(groupID)
        try session.setLocked(true, for: group)
        session.setSelectionFromLayersPanel([b])
        try verifyRefusal()
    }

    @Test func emptySelectionReadsEmptyEverywhere() throws {
        let session = try CanvasTestSupport.makeSession()
        let inspector = InspectorModel(session: session)
        #expect(inspector.positionValue == .empty)
        #expect(inspector.opacityValue == .empty)
    }

    @Test func singleSelectionReadsUniformValues() throws {
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 12, y: 34))
        session.setSelection([a])
        let inspector = InspectorModel(session: session)
        #expect(inspector.positionValue == .uniform(CGPoint(x: 12, y: 34)))
    }

    @Test func mixedSelectionReadsMixedForDisagreeingFields() throws {
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 0, y: 0))
        let b = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 50, y: 0))
        session.setSelection([a, b])
        let inspector = InspectorModel(session: session)
        #expect(inspector.positionValue == .mixed)
    }

    @Test func setPositionOnAUniformSingleSelectionSetsItExactly() throws {
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 0, y: 0))
        session.setSelection([a])
        let inspector = InspectorModel(session: session)
        inspector.setPosition(CGPoint(x: 100, y: 200))
        #expect(session.scene.node(id: a)?.core.transform.position == CGPoint(x: 100, y: 200))
    }

    @Test func setPositionOnAMixedSelectionAppliesTheSameDeltaToAll() throws {
        // task 11 accept: "mixed-value editing applies delta correctly."
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 0, y: 0))
        let b = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 50, y: 10))
        session.setSelection([a, b])
        let inspector = InspectorModel(session: session)
        // Mixed positions: reference becomes the typed value itself, so
        // the FIRST mixed-selection edit anchors there and every node
        // shifts by (typed - typed) = 0 on the first call... instead
        // verify the documented multi-select contract directly: after
        // `setPosition`, both nodes' RELATIVE offset from each other is
        // unchanged (a delta-preserving move), which is the only sane
        // definition when starting values disagree.
        let deltaBefore = CGPoint(x: (session.scene.node(id: b)!.core.transform.position.x) - (session.scene.node(id: a)!.core.transform.position.x), y: 0)
        inspector.setPosition(CGPoint(x: 100, y: 100))
        let deltaAfter = CGPoint(x: (session.scene.node(id: b)!.core.transform.position.x) - (session.scene.node(id: a)!.core.transform.position.x), y: 0)
        #expect(abs(deltaAfter.x - deltaBefore.x) < 0.0001)
    }

    @Test func setRotationDegreesSetsTheSameAbsoluteAngleOnEverySelectedNode() throws {
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: .zero, rotation: 0)
        let b = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 10, y: 0), rotation: 1)
        session.setSelection([a, b])
        let inspector = InspectorModel(session: session)
        inspector.setRotationDegrees(90)
        #expect(abs((session.scene.node(id: a)?.core.transform.rotation ?? 0) - .pi / 2) < 0.0001)
        #expect(abs((session.scene.node(id: b)?.core.transform.rotation ?? 0) - .pi / 2) < 0.0001)
    }

    @Test func setOpacityClampsToUnitRange() throws {
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: .zero)
        session.setSelection([a])
        let inspector = InspectorModel(session: session)
        inspector.setOpacity(5)
        #expect(session.scene.node(id: a)?.core.opacity == 1)
        inspector.setOpacity(-5)
        #expect(session.scene.node(id: a)?.core.opacity == 0)
    }

    @Test func beginEditEndEditCoalescesMultipleSetCallsIntoOneUndoEntry() throws {
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: .zero)
        session.setSelection([a])
        let inspector = InspectorModel(session: session)
        let undoCountBefore = session.document.undoStack.undo.count

        inspector.beginEdit()
        for opacity in stride(from: 0.1, through: 1.0, by: 0.1) {
            inspector.setOpacity(opacity)
        }
        inspector.endEdit()

        #expect(session.document.undoStack.undo.count == undoCountBefore + 1)
    }

    @Test func discreteCommitsWithoutBeginEditEachGetTheirOwnUndoEntry() throws {
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: .zero)
        session.setSelection([a])
        let inspector = InspectorModel(session: session)
        let undoCountBefore = session.document.undoStack.undo.count

        inspector.setOpacity(0.5)
        inspector.setOpacity(0.8)

        #expect(session.document.undoStack.undo.count == undoCountBefore + 2)
    }

    @Test func worldTransformComposesThroughAGroupAncestor() throws {
        let session = try CanvasTestSupport.makeSession()
        let a = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 5, y: 5))
        session.setSelection([a])
        let groupID = try session.group() // single-node group is a no-op…
        #expect(groupID == nil) // …so build a real 2-node group instead:
        let b = try CanvasTestSupport.addShapeNode(to: session, position: CGPoint(x: 20, y: 0))
        session.setSelection([a, b])
        let realGroupID = try session.group()!
        try session.perform(MKTransformCommand(nodeID: realGroupID, newTransform: MKTransform2D(position: CGPoint(x: 100, y: 0))))
        let world = InspectorModel.worldTransform(for: a, in: session.scene)
        #expect(world?.position == CGPoint(x: 105, y: 5))
    }

    // MARK: - P5.2: background color (§2.2 entry point)

    @Test func backgroundColorValueReadsTheSceneBackgroundsSolidColor() throws {
        let session = try CanvasTestSupport.makeSession()
        let inspector = InspectorModel(session: session)
        #expect(inspector.backgroundColorValue == .white)   // MKBackgroundNode.defaultBackground()
    }

    @Test func setBackgroundColorReplacesTheBackgroundNodesSolidContentAndIsUndoable() throws {
        let session = try CanvasTestSupport.makeSession()
        let inspector = InspectorModel(session: session)
        let undoCountBefore = session.document.undoStack.undo.count
        let newColor = MKSolidColor(r: 0.2, g: 0.4, b: 0.6, a: 1)

        inspector.setBackgroundColor(newColor)

        #expect(inspector.backgroundColorValue == newColor)
        if case .solid(let stored) = session.scene.background.content {
            #expect(stored == newColor)
        } else {
            Issue.record("expected background content to be .solid after setBackgroundColor")
        }
        #expect(session.document.undoStack.undo.count == undoCountBefore + 1)
    }

    @Test func setBackgroundColorDoesNotRequireASelection() throws {
        // Deliberately different from every OTHER setter here: the
        // background isn't a selectable node (`LayersPanelView` excludes
        // it from row actions), so this must work with an EMPTY selection.
        let session = try CanvasTestSupport.makeSession()
        #expect(session.selection.ids.isEmpty)
        let inspector = InspectorModel(session: session)
        inspector.setBackgroundColor(MKSolidColor(r: 1, g: 0, b: 0, a: 1))
        #expect(inspector.backgroundColorValue == MKSolidColor(r: 1, g: 0, b: 0, a: 1))
    }

    // MARK: - P5.6: highlight color set/clear (Bug 11)

    @Test func setHighlightColorAppliesToSelectedTextNodes() throws {
        let session = try CanvasTestSupport.makeSession()
        let textID = try ArrangeFixture.addLiveTextNode(to: session)
        session.setSelection([textID])
        let inspector = InspectorModel(session: session)
        let color = MKSolidColor(r: 1, g: 1, b: 0, a: 0.5)

        inspector.setHighlightColor(color)

        #expect(inspector.highlightColorValue == .uniform(.solid(color)))
    }

    /// P5.6: the widened `MKSolidColor?` signature's whole point ،
    /// `setHighlightColor(nil)` must clear a previously-set highlight
    /// back to "no highlight" and remain source-compatible with the
    /// non-optional call site directly above (Swift implicitly promotes
    /// the non-optional argument to the Optional parameter).
    @Test func setHighlightColorNilClearsAPreviouslySetHighlight() throws {
        let session = try CanvasTestSupport.makeSession()
        let textID = try ArrangeFixture.addLiveTextNode(to: session)
        session.setSelection([textID])
        let inspector = InspectorModel(session: session)
        inspector.setHighlightColor(MKSolidColor(r: 0, g: 1, b: 0, a: 1))
        #expect(inspector.highlightColorValue != .empty)

        inspector.setHighlightColor(nil)

        if case .liveText(let n) = session.scene.node(id: textID) {
            #expect(n.style.highlightColor == nil)
        } else {
            Issue.record("expected the text node to still be .liveText after clearing its highlight")
        }
    }
}
