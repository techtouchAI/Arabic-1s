#!/usr/bin/env python3
"""Strict integrity & accuracy audit for generated Arabic 1st Intermediate content.

Exits non-zero if:
- Part 1 does not have all 10 official units or Part 2 does not have all 9 units,
- Any unit lacks reading, grammar, grammar summary/taqwim, evaluative text, or
  its expected 3rd lesson (orthography / expression),
- Any text contains U+FFFD, unexpanded U+0750..U+0759 placeholders, or garbled
  'اهلل' / 'هللا' sequences,
- Any question lacks prompt/options/answer/support,
- Any SVG illustration or branding icon is missing or malformed,
- Any official Word exam template fails degree total (80 = 30 + 35 + 15) or has
  unbalanced underline markers '_'.
"""

from __future__ import annotations

import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from curriculum_data import UNIT_SPECS  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
CONTENT = ROOT / "assets" / "content"

errors: list[str] = []
checks = 0


def expect(condition: bool, message: str) -> None:
    global checks
    checks += 1
    if not condition:
        errors.append(message)


def load_json(name: str) -> dict:
    path = CONTENT / name
    expect(path.exists(), f"missing JSON asset: {path}")
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def check_clean_arabic(text: str, ctx: str) -> None:
    expect("\ufffd" not in text, f"[{ctx}] replacement character U+FFFD found")
    expect(
        not any(chr(c) in text for c in range(0x0750, 0x0760)),
        f"[{ctx}] unexpanded ligature placeholder found",
    )
    expect(
        not re.search(r"اهلل|هللا", text),
        f"[{ctx}] garbled Allah glyph sequence found",
    )


def main() -> int:
    curriculum = load_json("curriculum.json")
    lessons = load_json("lessons.json")
    glossary = load_json("glossary.json")
    exam_bank = load_json("exam_bank.json")

    units = curriculum["units"]
    unit_map = {u["id"]: u for u in units}
    expect(len(unit_map) == len(units), "duplicate unit ids in curriculum.json")

    p1_units = [u for u in units if u.get("sectionId") == "part1"]
    p2_units = [u for u in units if u.get("sectionId") == "part2"]
    expect(len(p1_units) == 10, f"expected 10 Part 1 units, found {len(p1_units)}")
    expect(len(p2_units) == 9, f"expected 9 Part 2 units, found {len(p2_units)}")
    expect("intro" in unit_map, "missing intro unit")
    expect("orthography-expression" in unit_map, "missing orthography-expression unit")

    # 1. Verify every official unit matches UNIT_SPECS structure & categories
    for spec in UNIT_SPECS:
        uid = spec["id"]
        expect(uid in unit_map, f"missing unit {uid}")
        if uid not in unit_map:
            continue
        u = unit_map[uid]
        expect(u["title"] == spec["title"], f"[{uid}] title mismatch")
        expect(u["part"] == spec["part"], f"[{uid}] part mismatch")
        categories = {t["category"] for t in u["topics"]}
        expect("reading" in categories, f"[{uid}] missing reading lesson")
        expect("grammar" in categories, f"[{uid}] missing grammar lesson")
        expect("evaluative" in categories, f"[{uid}] missing evaluative text")
        if spec["thirdLessonKind"] is not None:
            expect(
                spec["thirdLessonKind"] in categories,
                f"[{uid}] missing third lesson ({spec['thirdLessonKind']})",
            )
        has_taqwim = any(bool(t.get("taqwim")) for t in u["topics"])
        expect(has_taqwim, f"[{uid}] missing structured تقويم اللسان")

    # 2. Check all topics, bullets, questions across all units
    total_questions = 0
    for u in units:
        uid = u["id"]
        expect(bool(u["topics"]), f"[{uid}] unit has no topics")
        check_clean_arabic(u.get("unitText", ""), f"{uid}/unitText")
        t_ids = [t["id"] for t in u["topics"]]
        expect(len(set(t_ids)) == len(t_ids), f"[{uid}] duplicate topic ids")
        for t in u["topics"]:
            tid = f"{uid}/{t['id']}"
            expect(bool(t["title"].strip()), f"[{tid}] empty topic title")
            expect(bool(t["bullets"]), f"[{tid}] topic has no bullets")
            check_clean_arabic(t["title"], f"{tid}/title")
            for b in t["bullets"]:
                expect(bool(b.strip()), f"[{tid}] empty bullet")
                check_clean_arabic(b, f"{tid}/bullet")
            for li in t.get("listItems", []):
                check_clean_arabic(li, f"{tid}/listItem")

        q_ids = [q["id"] for q in u["questions"]]
        expect(len(set(q_ids)) == len(q_ids), f"[{uid}] duplicate question ids")
        total_questions += len(u["questions"])
        valid_exam_styles = {
            "mcq",
            "irab",
            "difference",
            "apply",
            "murab_mabni",
            "ishara",
            "extract",
            "five_verbs",
            "ortho",
        }
        for q in u["questions"]:
            qid = f"{uid}/{q['id']}"
            expect(bool(q["prompt"].strip()), f"[{qid}] empty prompt")
            expect(q["prompt"].count("_") % 2 == 0, f"[{qid}] unbalanced '_' underline marker")
            check_clean_arabic(q["prompt"], qid)
            expect(q["kind"] in ("choice", "open"), f"[{qid}] unsupported question kind {q['kind']} (trueFalse prohibited)")
            expect(q.get("examStyle") in valid_exam_styles, f"[{qid}] invalid or missing examStyle {q.get('examStyle')}")
            if q["kind"] == "choice":
                opts = q.get("options", [])
                idx = q.get("answerIndex")
                expect(len(opts) == 3, f"[{qid}] official exam choice must have 3 options, found {len(opts)}")
                expect(len(set(opts)) == len(opts), f"[{qid}] duplicate options")
                expect(idx is not None and 0 <= idx < len(opts), f"[{qid}] bad answerIndex")
                expect(bool(q.get("answerSupport", "").strip()), f"[{qid}] missing choice support")
                for opt in opts:
                    check_clean_arabic(opt, f"{qid}/opt")
            elif q["kind"] == "open":
                expect(bool(q.get("answer", "").strip()), f"[{qid}] empty open answer")
                check_clean_arabic(q["answer"], f"{qid}/answer")
                q_opts = q.get("quizOptions", [])
                q_idx = q.get("quizAnswerIndex")
                expect(len(q_opts) == 3, f"[{qid}] open question must have 3 quizOptions, found {len(q_opts)}")
                expect(len(set(q_opts)) == len(q_opts), f"[{qid}] duplicate quizOptions")
                expect(q_idx is not None and 0 <= q_idx < len(q_opts), f"[{qid}] bad quizAnswerIndex")
                for opt in q_opts:
                    check_clean_arabic(opt, f"{qid}/quizOpt")

    expect(total_questions == 228, f"expected 228 unit questions, found {total_questions}")

    # 3. Verify 19 Grammar & Taqwim reference lessons
    expect(len(lessons["lessons"]) == 19, f"expected 19 grammar lessons, found {len(lessons['lessons'])}")
    expect(
        len([l for l in lessons["lessons"] if l["part"] == "part1"]) == 10,
        "expected 10 Part 1 grammar lessons",
    )
    expect(
        len([l for l in lessons["lessons"] if l["part"] == "part2"]) == 9,
        "expected 9 Part 2 grammar lessons",
    )
    for lsn in lessons["lessons"]:
        expect(lsn["unitId"] in unit_map, f"[{lsn['id']}] unknown unitId {lsn['unitId']}")
        expect(len(lsn["plans"]) == 1 and bool(lsn["plans"][0]["body"]), f"[{lsn['id']}] empty lesson plan")

    # 4. Verify glossary
    expect(len(glossary["terms"]) >= 50, f"glossary too small: {len(glossary['terms'])}")
    for term in glossary["terms"]:
        expect(term["part"] in ("part1", "part2"), f"[{term['id']}] invalid part")
        expect(term["unitId"] in unit_map, f"[{term['id']}] unknown unitId")
        check_clean_arabic(term["term"] + " " + term["definition"], term["id"])

    # 5. Verify SVG illustrations & icons exist and are well-formed XML
    figures = [fig for u in units for fig in u.get("figures", [])]
    figures += [fig for lsn in lessons["lessons"] for fig in lsn.get("figures", [])]
    seen_svg: set[str] = set()
    for fig in figures:
        svg_path = ROOT / fig["asset"]
        expect(svg_path.exists(), f"missing SVG asset: {fig['asset']}")
        if svg_path.exists() and fig["asset"] not in seen_svg:
            seen_svg.add(fig["asset"])
            root_el = ET.fromstring(svg_path.read_text(encoding="utf-8"))
            expect(root_el.tag.endswith("svg"), f"invalid SVG root in {fig['asset']}")
            # Ensure zero <text> nodes so flutter_svg renders identically everywhere
            text_nodes = [el for el in root_el.iter() if el.tag.endswith("text")]
            expect(not text_nodes, f"{fig['asset']} must not contain <text> elements")
    expect(len(seen_svg) >= 14, f"expected >= 14 distinct SVG assets, found {len(seen_svg)}")

    expect((ROOT / "assets/branding/app_icon.png").exists(), "missing app_icon.png")
    expect((ROOT / "windows/runner/resources/app_icon.ico").exists(), "missing app_icon.ico")

    # 6. Verify Exam Bank & all 4 official Word exam templates
    expect(len(exam_bank["compositionTopics"]) >= 36, "expected >= 36 composition topics")
    expect(len(exam_bank["grammarItems"]) >= 330, "expected >= 330 grammar bank items")
    expect(len(exam_bank["orthographyItems"]) >= 60, "expected >= 60 orthography bank items")
    expect(len(exam_bank["officialTemplates"]) == 4, "expected all 4 official Word exam templates")

    valid_grammar_bank_styles = {
        "apply",
        "irab",
        "mcq",
        "difference",
        "murab_mabni",
        "ishara",
        "extract",
        "five_verbs",
    }
    valid_ortho_bank_styles = {
        "ortho_rule",
        "sun_moon",
        "tanween_reason",
        "ortho_correct",
    }
    seen_concepts: set[str] = set()

    comp_ids = [ci["id"] for ci in exam_bank["compositionTopics"]]
    expect(len(set(comp_ids)) == len(comp_ids), "duplicate compositionTopics ids")
    for ci in exam_bank["compositionTopics"]:
        expect(ci["part"] in ("part1", "part2"), f"[{ci['id']}] invalid part {ci['part']}")
        concept = ci.get("concept", "").strip()
        expect(bool(concept), f"[{ci['id']}] missing concept")
        expect(concept not in seen_concepts, f"[{ci['id']}] duplicate concept {concept}")
        seen_concepts.add(concept)
        check_clean_arabic(ci["title"] + " " + ci["text"], ci["id"])
        uid = ci.get("unitId", "")
        if uid:
            expect(uid in unit_map, f"[{ci['id']}] unknown unitId {uid}")
            expect(uid.startswith(f"p{ci['part'][-1]}-"), f"[{ci['id']}] cross-part unitId {uid}")

    gr_ids = [gi["id"] for gi in exam_bank["grammarItems"]]
    expect(len(set(gr_ids)) == len(gr_ids), "duplicate grammarItems ids")
    seen_gr_texts: set[str] = set()
    for gi in exam_bank["grammarItems"]:
        expect(gi["part"] in ("part1", "part2"), f"[{gi['id']}] invalid part {gi['part']}")
        expect(gi.get("style") in valid_grammar_bank_styles, f"[{gi['id']}] invalid grammar bank style {gi.get('style')}")
        concept = gi.get("concept", "").strip()
        expect(bool(concept), f"[{gi['id']}] missing concept")
        expect(concept not in seen_concepts, f"[{gi['id']}] duplicate concept {concept}")
        seen_concepts.add(concept)
        norm_txt = re.sub(r"\s+", " ", gi["text"].replace("_", "")).strip()
        expect(norm_txt not in seen_gr_texts, f"[{gi['id']}] duplicate grammar text")
        seen_gr_texts.add(norm_txt)
        expect(gi["text"].count("_") % 2 == 0, f"[{gi['id']}] unbalanced '_' underline marker")
        check_clean_arabic(gi["text"], gi["id"])
        uid = gi.get("unitId", "")
        if uid:
            expect(uid in unit_map, f"[{gi['id']}] unknown unitId {uid}")
            expect(uid.startswith(f"p{gi['part'][-1]}-"), f"[{gi['id']}] cross-part unitId {uid}")

    or_ids = [oi["id"] for oi in exam_bank["orthographyItems"]]
    expect(len(set(or_ids)) == len(or_ids), "duplicate orthographyItems ids")
    for oi in exam_bank["orthographyItems"]:
        expect(oi["part"] in ("part1", "part2"), f"[{oi['id']}] invalid part {oi['part']}")
        expect(oi.get("style") in valid_ortho_bank_styles, f"[{oi['id']}] invalid orthography bank style {oi.get('style')}")
        concept = oi.get("concept", "").strip()
        expect(bool(concept), f"[{oi['id']}] missing concept")
        expect(concept not in seen_concepts, f"[{oi['id']}] duplicate concept {concept}")
        seen_concepts.add(concept)
        expect(oi.get("unitId") == "orthography-expression", f"[{oi['id']}] missing orthography-expression unitId")
        expect(oi.get("itemLayout") in ("prose", "inline", "vertical"), f"[{oi['id']}] missing or invalid itemLayout")
        if not oi.get("items"):
            expect(oi.get("itemLayout") == "prose", f"[{oi['id']}] empty items must use prose itemLayout")
        expect(oi["prompt"].count("_") % 2 == 0, f"[{oi['id']}] unbalanced '_' in prompt")
        check_clean_arabic(oi["title"] + " " + oi["prompt"], oi["id"])
        for it in oi.get("items", []):
            expect(it.count("_") % 2 == 0, f"[{oi['id']}] unbalanced '_' in item")
            check_clean_arabic(it, f"{oi['id']}/item")
        if oi["part"] == "part2":
            expect(
                oi["style"] not in ("sun_moon", "tanween_reason"),
                f"[{oi['id']}] Part 1 orthography style {oi['style']} leaked into part2",
            )

    for tpl in exam_bank["officialTemplates"]:
        tid = tpl["id"]
        c_deg = tpl["composition"]["degree"]
        g_deg = tpl["grammar"]["degree"]
        o_deg = tpl["orthography"]["degree"]
        expect(c_deg == 30 and g_deg == 35 and o_deg == 15, f"[{tid}] official section degrees must be 30/35/15")
        g_sum = sum(
            br["degree"]
            for q in tpl["grammar"]["questions"]
            for br in q["branches"]
        )
        o_sum = sum(
            br["degree"]
            for q in tpl["orthography"]["questions"]
            for br in q["branches"]
        )
        expect(g_sum == g_deg, f"[{tid}] grammar branch sum {g_sum} != {g_deg}")
        expect(o_sum == o_deg, f"[{tid}] orthography branch sum {o_sum} != {o_deg}")
        for sec_key in ("grammar", "orthography"):
            for q in tpl[sec_key]["questions"]:
                for br in q["branches"]:
                    expect(br["prompt"].count("_") % 2 == 0, f"[{tid}] unbalanced '_' in prompt")
                    for it in br["items"]:
                        expect(it.count("_") % 2 == 0, f"[{tid}] unbalanced '_' in item")

    # The daily plan must print an official answer (or a documented note) for
    # every exercise it contains; see docs/daily-plan-exercise-audit.md.
    plan_solutions = load_json("daily_plan_exercise_solutions.json")
    expect(plan_solutions.get("schemaVersion") == 1,
           "daily_plan_exercise_solutions.json: unexpected schemaVersion")
    plan_entries = plan_solutions.get("entries", [])
    plan_totals = plan_solutions.get("totals", {})
    expect(plan_totals.get("insertions") == len(plan_entries),
           "daily plan solution insertions do not match totals")
    expect(plan_totals.get("guideAnswers") == sum(
        e.get("coverage") == "guide_answer" for e in plan_entries),
        "daily plan guide answer count does not match totals")
    expect(plan_totals.get("openExercises") == sum(
        e.get("coverage") == "no_guide_answer" for e in plan_entries),
        "daily plan open exercise count does not match totals")
    expect(plan_totals.get("mergedAnswerGroups") == sum(
        e.get("coverage") == "merged_guide_answer" for e in plan_entries),
        "daily plan merged answer count does not match totals")
    unit_topics = {(u["id"], t["id"], field, i): text
                   for u in units for t in u["topics"]
                   for field in ("bullets", "listItems")
                   for i, text in enumerate(t.get(field, []))}
    seen_plan_keys = set()
    for entry in plan_entries:
        key = (entry.get("unitId"), entry.get("topicId"),
               entry.get("field", "bullets"), entry.get("bulletIndex"))
        expect(key not in seen_plan_keys, f"duplicate daily plan insertion {key}")
        seen_plan_keys.add(key)
        expect(key in unit_topics, f"daily plan insertion has no textbook fragment: {key}")
        if key in unit_topics:
            expect(unit_topics[key] == entry.get("prompt"),
                   f"daily plan insertion prompt changed: {key}")
        expect(entry.get("status") in ("answered", "reference", "insufficient"),
               f"invalid daily plan solution status: {key}")
        expect(entry.get("coverage") in
               ("guide_answer", "merged_guide_answer", "no_guide_answer"),
               f"invalid daily plan solution coverage: {key}")
        display = entry.get("displayText", "")
        expect(bool(display.strip()), f"empty daily plan solution text: {key}")
        check_clean_arabic(display, f"daily-plan-solution/{key}")
        expect("دليل المدرس" in display, f"daily plan solution lacks its source: {key}")
        if entry.get("coverage") == "guide_answer":
            expect(bool(entry.get("answer", "").strip()), f"empty guide answer: {key}")
            expect(entry["answer"] in display, f"guide answer not printed verbatim: {key}")
        else:
            expect(not entry.get("answer"), f"non-guide answer must stay empty: {key}")
            expect(bool(entry.get("auditNote", "").strip()),
                   f"undocumented daily plan solution note: {key}")

    if errors:
        print(f"content verification FAILED ({len(errors)} problems / {checks} checks)")
        for err in errors[:40]:
            print(" -", err)
        return 1

    print(f"content verification passed ({checks} checks)")
    print(
        f"units={len(units)} topics={sum(len(u['topics']) for u in units)} "
        f"questions={total_questions} svgs={len(seen_svg)} glossary={len(glossary['terms'])}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
