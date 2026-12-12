# Arabic typography audit and parity plan

Public iPhone and iPad source at 8adc16e, reviewed 12 December 2026. This comparison uses vendor documentation and a source trace from editing through shaping and drawing. It does not measure visual equivalence with desktop output. Word's historical typography page describes particular releases, so feature availability varies with version and font.

## What a designer can do

| Task | Reference behavior | Makhtoot baseline and work in 1.3 |
| --- | --- | --- |
| Mix an Arabic heading with dates and Latin names | [Photoshop Arabic type](https://helpx.adobe.com/photoshop/desktop/effects-filters/blur-sharpen-filters/work-with-arabic-and-hebrew-type.html) and [Office RTL](https://support.microsoft.com/en-us/office/languages/using-right-to-left-languages-in-office) expose paragraph direction. | The style already stored direction. The inspector now changes it without reversing characters. Mixed-direction runs still go through Core Text. |
| Select ornamental ligatures | [Word ligatures](https://support.microsoft.com/en-us/word/about-ligatures-and-compatibility) and Photoshop support font-dependent OpenType choices. | InspectorPanelView.swift:86 previously displayed a label. The new menu selects defaults, optional ligatures or required-only shaping. FontFeatureControl.swift:35 never disables required ligatures. No guarantee that a particular font supplies discretionary forms. |
| Extend a connected word | Photoshop provides adjustable kashida during justification. | The insertion sheet now permits manual U+0640 at a valid join. Lam–alif, nonjoining letters and selected ranges are protected. Manual insertion changes the draft string. |
| Change digits or individual vowels | Adobe exposes digit forms. [Word search](https://support.microsoft.com/en-us/word/training/find-and-replace-text-in-word) and Office RTL cover replacement and individual marks. | The insertion sheet converts Western, Arabic-Indic and Persian digits. Literal search counts nonoverlapping matches including individual marks. Empty replacement removes matches. Replacement output is limited to 1 MiB. No normalization or document-wide edits. |
| Repeat a typographic treatment | [Photoshop paragraph styles](https://helpx.adobe.com/photoshop/desktop/text-typography/characters-glyphs/create-and-manage-paragraph-styles.html) store reusable formatting. | Copy one base style within an editor and apply it as one undoable operation to editable live or path text. Existing range overrides, highlight, pair kerning and source content stay with the destination. This is a temporary snapshot. |
| Place letters and marks precisely | [Photoshop character controls](https://helpx.adobe.com/photoshop/desktop/text-typography/characters-glyphs/format-characters.html) include character metrics. [Glyphs](https://helpx.adobe.com/photoshop/desktop/text-typography/characters-glyphs/add-glyphs.html) provides a glyph browser. | Existing controls cover tracking, baseline and line height. Arrange Mode retains a source backup and supports independent mark placement. Path text is separate from envelope warping. No general glyph browser was found. |

## Review outcomes and remaining work

The plan review identified lam–alif across transparent marks, byte-exact matching, stale selection indices and locked descendants as regression risks. Tests cover joining, mixed digit sets, combining marks, locked groups and undo. Bulk replacement stays in the insertion draft because TextEditingOverlay.swift:84 updates the string directly and cannot safely rebase arbitrary saved style runs.

1. **Live editing and search.** Define range transformations for UTF-16 style spans and cluster pairs. Preview each match and support undo across unlocked objects. Reject ambiguous edits in arranged nodes. Test composed and decomposed sequences separately.
2. **Paragraph composition.** Add named styles, indents, spacing and justification as backward-compatible model fields. Compare line breaks, marks and glyphs against Core Text for mixed paragraphs. Automatic kashida must leave source text unchanged, keep selection mapping and use the same positions for layout, arrangement and export.
3. **Advanced font controls.** Discover font-supported alternates, stylistic sets and axes. Preview in context, hide unsupported operations and retain required joining. Verify reopening with a missing font and PDF, SVG and raster output at multiple sizes.
4. **Geometry.** Evaluate editable warp envelopes and per-mark offsets against the current arrange and path workflows. Gate on hit testing, undo, source recovery and matching export. Replay on Android once its editor exists.

Desktop publishing, spelling services, document collaboration, Photoshop raster editing and Android implementation are outside this iOS typography comparison.
