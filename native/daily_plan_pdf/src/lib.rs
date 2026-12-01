//! Candidate native daily-plan renderer. Not enabled for production until the
//! application's full visual, print and platform acceptance suite passes.
//!
//! Layout uses Parley (Unicode BiDi, HarfRust shaping, and line breaking).
//! Krilla serializes the *same visible glyphs* and their source byte ranges;
//! there is no bitmap page or separate invisible text overlay.

use std::borrow::Cow;
use std::collections::VecDeque;
use std::ffi::{c_char, CStr, CString};
use std::sync::Arc;

use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use krilla::color::rgb;
use krilla::geom::Point;
use krilla::page::PageSettings;
use krilla::paint::Fill;
use krilla::text::{Font, GlyphId, KrillaGlyph};
use krilla::Document;
use parley::fontique::{Blob, Collection, CollectionOptions};
use parley::style::{FontFamily, FontStack, FontWeight, StyleProperty};
use parley::{Alignment, AlignmentOptions, FontContext, LayoutContext, LineHeight};
use serde::Deserialize;

const PAGE_W: f32 = 595.276;
const PAGE_H: f32 = 841.89;
const MARGIN: f32 = 28.0;
const FOOTER_SPACE: f32 = 24.0;
const CONTENT_W: f32 = PAGE_W - MARGIN * 2.0;
const BOTTOM: f32 = PAGE_H - MARGIN - FOOTER_SPACE;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Request {
    pub regular_font: String,
    pub bold_font: String,
    pub body_size: f32,
    pub heading_size: f32,
    pub line_spacing: f32,
    pub include_cover: bool,
    pub teacher_name: Option<String>,
    pub sheets: Vec<Sheet>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Sheet {
    pub title: String,
    pub metadata_rows: Vec<MetadataRow>,
    pub focus: Option<Field>,
    pub separator: String,
    pub blocks: Vec<Block>,
}

#[derive(Deserialize)]
pub struct MetadataRow {
    pub right: Field,
    pub left: Field,
}

#[derive(Deserialize)]
pub struct Field {
    pub label: String,
    pub value: String,
}

#[derive(Deserialize)]
pub struct Block {
    pub kind: BlockKind,
    pub label: Option<String>,
    pub text: String,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum BlockKind {
    Goals,
    Field,
    DisplayHeading,
    Content,
}

struct PaintRun {
    font: Font,
    glyphs: Vec<KrillaGlyph>,
    text: Arc<str>,
    size: f32,
    x: f32,
    baseline: f32,
    color: rgb::Color,
}

struct Line {
    height: f32,
    runs: Vec<PaintRun>,
}

/// Refine Parley's ranges using HarfRust's character clusters. Parley splits
/// grapheme clusters into logical components for caret placement, so an
/// individual Parley glyph range is not necessarily the full source range of
/// that glyph (e.g. a shadda-plus-fatha mark ligature). We instead verify the
/// full glyph sequence and positioning against a second, character-level
/// shape of the exact run. A mismatch is an error, never a guessed mapping.
#[cfg(test)]
fn refine_ranges(text: &str, mut range: std::ops::Range<usize>, font_data: &[u8],
                 font_index: u32, rtl: bool, size: f32, units_per_em: f32,
                 glyphs: &mut [KrillaGlyph]) -> Result<(), String> {
    if glyphs.is_empty() { return Ok(()); }
    let run_text = text.get(range.clone()).ok_or("invalid run text range")?;
    // Parley includes a hard line terminator in the preceding run's byte
    // range but does not paint it as a glyph. It is represented by the line
    // break, not by a font's missing-glyph box.
    let input = run_text.trim_end_matches(['\r', '\n', '\u{2028}', '\u{2029}']);
    range.end = range.start + input.len();
    let face = skrifa::FontRef::from_index(font_data, font_index).map_err(|e| e.to_string())?;
    let data = harfrust::ShaperData::new(&face);
    let shaper = data.shaper(&face).point_size(Some(size)).build();
    let mut buffer = harfrust::UnicodeBuffer::new();
    buffer.push_str(input);
    buffer.set_direction(if rtl { harfrust::Direction::RightToLeft } else { harfrust::Direction::LeftToRight });
    buffer.set_cluster_level(harfrust::BufferClusterLevel::Characters);
    buffer.guess_segment_properties();
    let output = shaper.shape(buffer, &[]);
    let infos = output.glyph_infos();
    if infos.len() != glyphs.len() || infos.iter().zip(glyphs.iter())
        .any(|(info, glyph)| info.glyph_id != glyph.glyph_id.to_u32()) {
        let shaped_ids: Vec<u32> = infos.iter().take(12).map(|info| info.glyph_id).collect();
        let layout_ids: Vec<u32> = glyphs.iter().take(12).map(|glyph| glyph.glyph_id.to_u32()).collect();
        return Err(format!("character-level shape differs from layout glyphs: run_range={range:?}, rtl={rtl}, shaped={shaped_ids:?}, layout={layout_ids:?}"));
    }
    let positions = output.glyph_positions();
    let epsilon = 0.0001;
    for (position, glyph) in positions.iter().zip(glyphs.iter()) {
        if (position.x_advance as f32 / units_per_em - glyph.x_advance).abs() > epsilon
            || (position.x_offset as f32 / units_per_em - glyph.x_offset).abs() > epsilon
            || (position.y_offset as f32 / units_per_em - glyph.y_offset).abs() > epsilon {
            return Err(format!("character-level positioning differs from layout: run_range={range:?}, rtl={rtl}, glyph={}", glyph.glyph_id.to_u32()));
        }
    }
    let mut boundaries: Vec<usize> = infos.iter().map(|info| info.cluster as usize).collect();
    boundaries.push(input.len());
    boundaries.sort_unstable();
    boundaries.dedup();
    for (info, glyph) in infos.iter().zip(glyphs.iter_mut()) {
        let start = info.cluster as usize;
        let next = boundaries.iter().copied().find(|end| *end > start)
            .ok_or("character cluster has no end")?;
        let refined = (range.start + start)..(range.start + next);
        if !text.is_char_boundary(refined.start) || !text.is_char_boundary(refined.end)
            || refined.start < range.start || refined.end > range.end {
            return Err(format!("invalid character cluster: glyph={}, refined={:?}, run_range={:?}",
                               info.glyph_id, refined, range));
        }
        glyph.text_range = refined;
    }
    Ok(())
}

struct Planner {
    font_context: FontContext,
    layout_context: LayoutContext<[u8; 4]>,
    family: String,
    pages: Vec<Vec<PaintRun>>,
    cursor: f32,
    line_spacing: f32,
}

impl Planner {
    fn new(regular: Vec<u8>, bold: Vec<u8>, line_spacing: f32) -> Result<Self, String> {
        let mut collection = Collection::new(CollectionOptions {
            shared: false,
            system_fonts: false,
        });
        let families = collection.register_fonts(Blob::from(regular), None);
        let family_id = families.first().ok_or("regular font cannot be registered")?.0;
        let family = collection.family_name(family_id).ok_or("font has no family name")?.to_owned();
        if collection.register_fonts(Blob::from(bold), None).is_empty() {
            return Err("bold font cannot be registered".into());
        }
        Ok(Self {
            font_context: FontContext { collection, source_cache: Default::default() },
            layout_context: LayoutContext::new(),
            family,
            pages: Vec::new(),
            cursor: MARGIN,
            line_spacing,
        })
    }

    fn page(&mut self) {
        self.pages.push(Vec::new());
        self.cursor = MARGIN;
    }

    fn ensure_space(&mut self, height: f32) -> Result<(), String> {
        if !height.is_finite() || height <= 0.0 || height > BOTTOM - MARGIN {
            return Err(format!("invalid or oversized line height: {height}"));
        }
        if self.pages.is_empty() || self.cursor + height > BOTTOM + 0.001 {
            self.page();
        }
        Ok(())
    }

    /// Resolve hard-separated paragraphs independently, as required by the
    /// bidi algorithm. Passing multiple paragraphs to one resolver can let a
    /// following LTR line affect neutral punctuation at the preceding end.
    fn shape(&mut self, text: &str, size: f32, width: f32, align: Alignment,
             bold: bool, color: rgb::Color) -> Result<Vec<Line>, String> {
        if text.is_empty() { return Ok(Vec::new()); }
        let mut parts = Vec::new();
        let mut chars = text.char_indices().peekable();
        let mut start = 0;
        while let Some((index, ch)) = chars.next() {
            if matches!(ch, '\n' | '\r' | '\u{2028}' | '\u{2029}') {
                parts.push(&text[start..index]);
                start = index + ch.len_utf8();
                if ch == '\r' && chars.peek().is_some_and(|(_, next)| *next == '\n') {
                    let (next_index, _) = chars.next().unwrap();
                    start = next_index + 1;
                }
            }
        }
        parts.push(&text[start..]);
        let mut lines = Vec::new();
        for part in parts {
            // A single space supplies font line metrics for empty hard lines.
            lines.extend(self.shape_paragraph(if part.is_empty() { " " } else { part },
                                              size, width, align, bold, color)?);
        }
        Ok(lines)
    }

    /// Shape one bidi paragraph using Parley's visual glyph positions.
    /// Source ranges are passed through for serialization only; extraction is
    /// not an acceptance criterion for this experimental renderer.
    fn shape_paragraph(&mut self, text: &str, size: f32, width: f32, align: Alignment,
                       bold: bool, color: rgb::Color) -> Result<Vec<Line>, String> {
        // Parley 0.6 chooses paragraph direction from the first strong
        // character and has no public base-direction setting. The application's
        // Flutter preview explicitly uses RTL, including when the first text is
        // a Latin identifier. An RLM establishes the same paragraph base
        // without changing the caller's stored content or visible glyphs.
        let source: Arc<str> = Arc::from(format!("\u{200f}{text}"));
        let text = source.as_ref();
        let mut builder = self.layout_context.ranged_builder(&mut self.font_context, text, 1.0, false);
        builder.push_default(StyleProperty::FontSize(size));
        builder.push_default(StyleProperty::LineHeight(LineHeight::FontSizeRelative(
            1.2 + self.line_spacing / size,
        )));
        builder.push_default(StyleProperty::FontStack(FontStack::List(Cow::Owned(vec![
            FontFamily::Named(Cow::Owned(self.family.clone())),
        ]))));
        if bold {
            builder.push_default(StyleProperty::FontWeight(FontWeight::BOLD));
        }
        let mut layout = builder.build(text);
        layout.break_all_lines(Some(width));
        layout.align(Some(width), align, AlignmentOptions::default());
        let mut lines = Vec::new();
        for line in layout.lines() {
            let metrics = line.metrics();
            let mut x = metrics.offset;
            let mut runs = Vec::new();
            for run in line.runs() {
                if !run.normalized_coords().is_empty() {
                    return Err("variable font coordinates are not yet supported".into());
                }
                let run_font = run.font();
                let (font_data, _) = run_font.data.clone().into_raw_parts();
                let font = Font::new(font_data.into(), run_font.index)
                    .ok_or("unable to embed shaped font")?;
                let mut glyphs: Vec<KrillaGlyph> = Vec::new();
                for cluster in run.visual_clusters() {
                    if cluster.is_ligature_continuation() {
                        if let Some(last) = glyphs.last_mut() {
                            let range = cluster.text_range();
                            last.text_range.start = last.text_range.start.min(range.start);
                            last.text_range.end = last.text_range.end.max(range.end);
                        } else {
                            return Err("unattached ligature continuation".into());
                        }
                        continue;
                    }
                    for glyph in cluster.glyphs() {
                        if glyph.id == 0 {
                            return Err(format!("font lacks a glyph for {:?}", &text[cluster.text_range()]));
                        }
                        glyphs.push(KrillaGlyph::new(
                            GlyphId::new(glyph.id), glyph.advance / size,
                            glyph.x / size, glyph.y / size, 0.0,
                            cluster.text_range(), None,
                        ));
                    }
                }
                // The painted glyphs and positions come directly from Parley's
                // contextual layout. Re-shaping an isolated run to refine its
                // source mapping can disagree (e.g. Arabic-Indic digits) and
                // is irrelevant to this visual-only candidate. Text extraction
                // is deliberately not promised by this path.
                let start = x;
                x += run.advance();
                if !glyphs.is_empty() {
                    runs.push(PaintRun {
                        font, glyphs, text: Arc::clone(&source), size,
                        x: start, baseline: metrics.baseline - metrics.min_coord, color,
                    });
                }
            }
            lines.push(Line { height: metrics.line_height, runs });
        }
        Ok(lines)
    }

    fn place_line(&mut self, mut line: Line, x: f32) -> Result<(), String> {
        self.ensure_space(line.height)?;
        for run in &mut line.runs {
            run.x += x;
            run.baseline += self.cursor;
        }
        self.pages.last_mut().ok_or("missing page")?.extend(line.runs);
        self.cursor += line.height;
        Ok(())
    }

    fn paragraph(&mut self, text: &str, size: f32, align: Alignment,
                 bold: bool, color: rgb::Color, gap: f32) -> Result<(), String> {
        for line in self.shape(text, size, CONTENT_W, align, bold, color)? {
            self.place_line(line, MARGIN)?;
        }
        self.cursor += gap;
        Ok(())
    }

    /// Rebalance the final two pages only when trailing fields would spill.
    /// Every shaped line is retained, and neither font size nor page count is
    /// reduced by clipping content.
    fn content_with_following(&mut self, text: &str, size: f32, following: f32) -> Result<(), String> {
        let mut lines: VecDeque<Line> = self.shape(text, size, CONTENT_W, Alignment::Right, false, ink())?.into();
        let mut continued = false;
        let capacity = BOTTOM - MARGIN;
        while !lines.is_empty() {
            let available = BOTTOM - self.cursor;
            let mut fit = 0usize;
            let mut height = 0.0;
            for line in &lines {
                if !line.height.is_finite() || line.height <= 0.0 || line.height > capacity {
                    return Err(format!("invalid or oversized line height: {}", line.height));
                }
                if height + line.height > available + 0.001 { break; }
                height += line.height;
                fit += 1;
            }
            if fit == 0 {
                self.page();
                continue;
            }
            if continued && fit == lines.len() && fit >= 2 && following > 0.0
                && following + 6.0 <= capacity && height + following + 6.0 > available + 0.001 {
                let mut retained = 0.0;
                let mut best = f32::INFINITY;
                for split in 1..fit {
                    retained += lines[split - 1].height;
                    let moved = height - retained;
                    if moved + following + 6.0 > capacity + 0.001 { continue; }
                    let difference = (self.cursor - MARGIN + retained - moved - following - 6.0).abs();
                    if difference < best { best = difference; fit = split; }
                }
            }
            for _ in 0..fit {
                self.place_line(lines.pop_front().ok_or("missing content line")?, MARGIN)?;
            }
            if !lines.is_empty() { self.page(); continued = true; }
        }
        self.cursor += 6.0;
        Ok(())
    }

    fn field(&mut self, field: &Field, size: f32) -> Result<(), String> {
        let value = if field.value.is_empty() { "—" } else { &field.value };
        self.paragraph(&format!("{} :- {}", field.label, value), size,
                       Alignment::Right, false, ink(), 3.0)
    }

    fn metadata(&mut self, row: &MetadataRow, size: f32) -> Result<(), String> {
        let gap = 12.0;
        let width = (CONTENT_W - gap) / 2.0;
        let render_field = |field: &Field| {
            format!("{} :- {}", field.label, if field.value.is_empty() { "—" } else { &field.value })
        };
        let right = self.shape(&render_field(&row.right), size, width, Alignment::Right, false, ink())?;
        let left = self.shape(&render_field(&row.left), size, width, Alignment::Right, false, ink())?;
        let mut right = right.into_iter();
        let mut left = left.into_iter();
        loop {
            let (r, l) = (right.next(), left.next());
            if r.is_none() && l.is_none() { break; }
            let height = r.as_ref().map_or(0.0, |line| line.height)
                .max(l.as_ref().map_or(0.0, |line| line.height));
            self.ensure_space(height)?;
            for (line, x) in [(r, MARGIN + width + gap), (l, MARGIN)] {
                if let Some(mut line) = line {
                    for run in &mut line.runs {
                        run.x += x;
                        run.baseline += self.cursor;
                    }
                    self.pages.last_mut().ok_or("missing page")?.extend(line.runs);
                }
            }
            self.cursor += height;
        }
        self.cursor += 3.0;
        Ok(())
    }
}

fn ink() -> rgb::Color { rgb::Color::new(35, 34, 41) }
fn red() -> rgb::Color { rgb::Color::new(158, 59, 38) }
fn muted() -> rgb::Color { rgb::Color::new(92, 88, 102) }

pub fn render(request: Request) -> Result<Vec<u8>, String> {
    if !(9.0..=20.0).contains(&request.body_size)
        || !(9.0..=20.0).contains(&request.heading_size)
        || !(0.0..=12.0).contains(&request.line_spacing) {
        return Err("invalid font size or line spacing".into());
    }
    let regular = STANDARD.decode(&request.regular_font).map_err(|e| format!("regular font: {e}"))?;
    let bold = STANDARD.decode(&request.bold_font).map_err(|e| format!("bold font: {e}"))?;
    let mut planner = Planner::new(regular, bold, request.line_spacing)?;
    if request.include_cover {
        planner.page();
        planner.cursor = PAGE_H * 0.36;
        planner.paragraph("خطة يومية", request.heading_size * 2.0, Alignment::Center, true, red(), 16.0)?;
        planner.paragraph("اللغة العربية", request.heading_size * 1.6, Alignment::Center, true, ink(), 10.0)?;
        planner.paragraph("للصف الأول المتوسط", request.body_size * 1.3, Alignment::Center, false, ink(), 20.0)?;
        if let Some(name) = &request.teacher_name {
            if !name.trim().is_empty() {
                planner.paragraph(&format!("الأستاذ: {}", name.trim()), request.body_size * 1.2,
                                  Alignment::Center, false, ink(), 0.0)?;
            }
        }
    }
    if request.sheets.is_empty() {
        planner.page();
        planner.paragraph("لا توجد أيام مجدولة بعد — أضف يوماً من التطبيق.", request.body_size,
                          Alignment::Right, false, ink(), 0.0)?;
    }
    for sheet in &request.sheets {
        planner.page();
        planner.paragraph(&sheet.title, request.heading_size * 1.5, Alignment::Center, true, ink(), 10.0)?;
        for row in &sheet.metadata_rows { planner.metadata(row, request.body_size)?; }
        if let Some(focus) = &sheet.focus { planner.field(focus, request.body_size)?; }
        planner.paragraph(&sheet.separator, request.body_size, Alignment::Center, false, muted(), 8.0)?;
        for (index, block) in sheet.blocks.iter().enumerate() {
            match block.kind {
                BlockKind::Goals => planner.paragraph(&block.text, request.body_size, Alignment::Right, true, red(), 5.0)?,
                BlockKind::Field => planner.field(&Field {
                    label: block.label.clone().ok_or("field has no label")?, value: block.text.clone(),
                }, request.body_size)?,
                BlockKind::DisplayHeading => planner.paragraph(&block.text, request.body_size, Alignment::Right, true, red(), 3.0)?,
                BlockKind::Content => {
                    let tail = &sheet.blocks[index + 1..];
                    let mut following = 0.0;
                    if tail.iter().all(|item| matches!(item.kind, BlockKind::Field)) {
                        for item in tail {
                            let label = item.label.as_ref().ok_or("field has no label")?;
                            let value = if item.text.is_empty() { "—" } else { &item.text };
                            let field = format!("{label} :- {value}");
                            let lines = planner.shape(&field, request.body_size, CONTENT_W,
                                                      Alignment::Right, false, ink())?;
                            following += lines.iter().map(|line| line.height).sum::<f32>() + 3.0;
                        }
                    }
                    planner.content_with_following(&block.text, request.body_size, following)?;
                },
            }
        }
    }
    let mut document = Document::new();
    for page in planner.pages {
        let mut pdf_page = document.start_page_with(PageSettings::from_wh(PAGE_W, PAGE_H).ok_or("invalid page")?);
        let mut surface = pdf_page.surface();
        for run in page {
            surface.set_fill(Some(Fill { paint: run.color.into(), ..Default::default() }));
            surface.draw_glyphs(Point::from_xy(run.x, run.baseline), &run.glyphs,
                                run.font, &run.text, run.size, false);
        }
        surface.finish();
        pdf_page.finish();
    }
    document.finish().map_err(|e| format!("PDF serialization failed: {e:?}"))
}

/// Opaque ownership boundary for FFI. The caller only accesses it through the
/// accessor functions and must always release it with `bayan_pdf_result_free`.
pub struct NativeResult { data: Vec<u8>, error: Option<CString> }

#[no_mangle]
pub unsafe extern "C" fn bayan_pdf_generate(json: *const c_char) -> *mut NativeResult {
    let outcome = std::panic::catch_unwind(|| -> Result<Vec<u8>, String> {
        if json.is_null() { return Err("null request".into()); }
        let input = CStr::from_ptr(json).to_str().map_err(|e| e.to_string())?;
        let request: Request = serde_json::from_str(input).map_err(|e| e.to_string())?;
        render(request)
    });
    let result = match outcome {
        Ok(Ok(data)) => NativeResult { data, error: None },
        Ok(Err(error)) => NativeResult { data: Vec::new(), error: CString::new(error).ok() },
        Err(_) => NativeResult { data: Vec::new(), error: CString::new("native renderer panic").ok() },
    };
    Box::into_raw(Box::new(result))
}

#[no_mangle]
pub unsafe extern "C" fn bayan_pdf_data(result: *const NativeResult) -> *const u8 {
    result.as_ref().map_or(std::ptr::null(), |result| result.data.as_ptr())
}
#[no_mangle]
pub unsafe extern "C" fn bayan_pdf_length(result: *const NativeResult) -> usize {
    result.as_ref().map_or(0, |result| result.data.len())
}
#[no_mangle]
pub unsafe extern "C" fn bayan_pdf_error(result: *const NativeResult) -> *const c_char {
    result.as_ref().and_then(|result| result.error.as_ref()).map_or(std::ptr::null(), |error| error.as_ptr())
}
#[no_mangle]
pub unsafe extern "C" fn bayan_pdf_result_free(result: *mut NativeResult) {
    if !result.is_null() { drop(Box::from_raw(result)); }
}

#[cfg(test)]
mod tests {
    use super::*;

    const FONT: &[u8] = include_bytes!("../../../assets/fonts/IBMPlexSansArabic-Regular.ttf");
    const SOURCE: &str = "أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.";

    fn layout_glyphs() -> Vec<KrillaGlyph> {
        let face = skrifa::FontRef::from_index(FONT, 0).unwrap();
        let data = harfrust::ShaperData::new(&face);
        let shaper = data.shaper(&face).point_size(Some(14.0)).build();
        let mut buffer = harfrust::UnicodeBuffer::new();
        buffer.push_str(SOURCE);
        buffer.set_direction(harfrust::Direction::RightToLeft);
        buffer.guess_segment_properties();
        let output = shaper.shape(buffer, &[]);
        let infos = output.glyph_infos();
        let mut boundaries: Vec<usize> = infos.iter().map(|i| i.cluster as usize).collect();
        boundaries.push(SOURCE.len());
        boundaries.sort_unstable();
        boundaries.dedup();
        let units = Font::new(FONT.to_vec().into(), 0).unwrap().units_per_em();
        infos.iter().zip(output.glyph_positions()).map(|(info, position)| {
            let start = info.cluster as usize;
            let end = *boundaries.iter().find(|end| **end > start).unwrap();
            KrillaGlyph::new(GlyphId::new(info.glyph_id), position.x_advance as f32 / units,
                             position.x_offset as f32 / units, position.y_offset as f32 / units,
                             0.0, start..end, None)
        }).collect()
    }

    #[test]
    fn refined_ranges_cover_the_original_without_duplicate_marks() {
        let mut glyphs = layout_glyphs();
        let units = Font::new(FONT.to_vec().into(), 0).unwrap().units_per_em();
        refine_ranges(SOURCE, 0..SOURCE.len(), FONT, 0, true, 14.0, units, &mut glyphs).unwrap();
        let mut covered = vec![0u8; SOURCE.len()];
        for glyph in glyphs {
            for byte in &mut covered[glyph.text_range] { *byte += 1; }
        }
        assert!(covered.iter().all(|count| *count == 1));
    }

    #[test]
    fn line_terminator_is_not_treated_as_a_glyph() {
        let mut glyphs = layout_glyphs();
        let units = Font::new(FONT.to_vec().into(), 0).unwrap().units_per_em();
        let with_newline = format!("{SOURCE}\n");
        refine_ranges(&with_newline, 0..with_newline.len(), FONT, 0, true, 14.0,
                      units, &mut glyphs).unwrap();
        assert!(glyphs.iter().all(|glyph| glyph.text_range.end <= SOURCE.len()));
    }

    #[test]
    fn mixed_script_paragraph_shapes_without_requiring_isolated_reshaping() {
        let mut planner = Planner::new(
            FONT.to_vec(),
            include_bytes!("../../../assets/fonts/IBMPlexSansArabic-Bold.ttf").to_vec(),
            0.0,
        ).unwrap();
        let lines = planner.shape(
            "هذا مثال: اللغة العربية ABC 123، ثم نكتب ٤٥ و(2026).\nالتاريخ ٢٠٢٦ / ١١ / ٢٩",
            14.0, CONTENT_W, Alignment::Right, false, ink(),
        ).unwrap();
        assert!(!lines.is_empty());
        assert!(lines.iter().any(|line| !line.runs.is_empty()));
    }

    #[test]
    fn mixed_latin_first_line_has_rtl_visual_order() {
        let mut planner = Planner::new(
            FONT.to_vec(),
            include_bytes!("../../../assets/fonts/IBMPlexSansArabic-Bold.ttf").to_vec(),
            0.0,
        ).unwrap();
        let lines = planner.shape("L047 أَقْسَامُ الكلام ABC 123، الرقم ٤٥.",
                                  14.0, CONTENT_W, Alignment::Right, false, ink()).unwrap();
        let line = &lines[0];
        let source = &line.runs[0].text;
        let latin = source.find("L047").unwrap();
        let arabic = source.find("أَ").unwrap();
        let mut latin_x = None;
        let mut arabic_x = None;
        for run in &line.runs {
            let mut x = run.x;
            for glyph in &run.glyphs {
                if glyph.text_range.contains(&latin) { latin_x = Some(x); }
                if glyph.text_range.contains(&arabic) { arabic_x = Some(x); }
                x += glyph.x_advance * run.size;
            }
        }
        assert!(latin_x.unwrap() > arabic_x.unwrap(), "RTL starts on the right");
    }

    #[test]
    fn balanced_content_preserves_all_shaped_glyphs() {
        let mut planner = Planner::new(
            FONT.to_vec(),
            include_bytes!("../../../assets/fonts/IBMPlexSansArabic-Bold.ttf").to_vec(),
            0.0,
        ).unwrap();
        let text = (0..100).map(|i| format!("L{i:03} العربية ABC 123، الرقم ٤٥."))
            .collect::<Vec<_>>().join("\n");
        let shaped = planner.shape(&text, 14.0, CONTENT_W, Alignment::Right, false, ink()).unwrap();
        let expected: usize = shaped.iter().flat_map(|line| &line.runs).map(|run| run.glyphs.len()).sum();
        planner.page();
        planner.cursor += 150.0;
        planner.content_with_following(&text, 14.0, 60.0).unwrap();
        let actual: usize = planner.pages.iter().flatten().map(|run| run.glyphs.len()).sum();
        assert_eq!(actual, expected);
        assert!(planner.pages.len() >= 2);
    }

    #[test]
    fn rtl_multiline_latin_arabic_digits_and_punctuation() {
        let mut planner = Planner::new(
            FONT.to_vec(),
            include_bytes!("../../../assets/fonts/IBMPlexSansArabic-Bold.ttf").to_vec(),
            0.0,
        ).unwrap();
        let input = "A1 العربية (12)، ABC!\nB2 العربية (34)، XYZ؟";
        let lines = planner.shape(input, 14.0, CONTENT_W, Alignment::Right, false, ink()).unwrap();
        assert_eq!(lines.len(), 2);
        for (line, marker, digits, latin, punctuation) in [
            (&lines[0], "A1", "12", "ABC", "!"),
            (&lines[1], "B2", "34", "XYZ", "؟"),
        ] {
            let source = &line.runs[0].text;
            let marker_index = source.find(marker).unwrap();
            let arabic = source.find("العربية").unwrap();
            let digits_index = source.find(digits).unwrap();
            let latin_index = source.find(latin).unwrap();
            let punctuation_index = source.find(punctuation).unwrap();
            let mut positions = [None; 6];
            for run in &line.runs {
                let mut x = run.x;
                for glyph in &run.glyphs {
                    for (i, byte) in [marker_index, arabic, digits_index, digits_index + 1,
                                      latin_index, punctuation_index].iter().enumerate() {
                        if glyph.text_range.contains(byte) { positions[i] = Some(x); }
                    }
                    x += glyph.x_advance * run.size;
                }
            }
            assert!(positions[0].unwrap() > positions[1].unwrap(), "{marker} must start at the RTL right edge");
            assert!(positions[2].unwrap() < positions[3].unwrap(), "digits must remain left-to-right");
            assert!(positions[5].unwrap() < positions[4].unwrap(), "terminal punctuation must be at the RTL left edge");
        }
    }

    #[test]
    fn hard_breaks_keep_blank_lines_and_crlf_is_single_break() {
        let mut planner = Planner::new(
            FONT.to_vec(),
            include_bytes!("../../../assets/fonts/IBMPlexSansArabic-Bold.ttf").to_vec(),
            0.0,
        ).unwrap();
        let lines = planner.shape("أ\n\nب\r\nج\u{2028}د\u{2029}ه", 14.0,
                                  CONTENT_W, Alignment::Right, false, ink()).unwrap();
        assert_eq!(lines.len(), 6);
        assert!(lines.iter().all(|line| line.height > 0.0));
    }

    #[test]
    fn refuses_to_attach_ranges_to_different_glyphs() {
        let mut glyphs = layout_glyphs();
        glyphs[0].glyph_id = GlyphId::new(0);
        let units = Font::new(FONT.to_vec().into(), 0).unwrap().units_per_em();
        assert!(refine_ranges(SOURCE, 0..SOURCE.len(), FONT, 0, true, 14.0, units, &mut glyphs).is_err());
    }
}
