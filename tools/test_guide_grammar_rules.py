"""Checks that the guide grammar rules are quoted verbatim and reach lessons.json."""
import json
import re
import unittest
from pathlib import Path

from curriculum_data import GRAMMAR_LESSONS
from guide_grammar_rules import GUIDE_GRAMMAR_RULES

ROOT = Path(__file__).resolve().parents[1]
GUIDE_DIR = ROOT / 'docs' / 'teacher-guide'
LESSONS = ROOT / 'assets' / 'content' / 'lessons.json'


def _normalise(text: str) -> str:
    return re.sub(r'\s+', ' ', text.replace('**', '')).strip()


class GuideGrammarRulesTest(unittest.TestCase):
    def test_every_grammar_lesson_has_guide_rules(self):
        self.assertEqual(
            sorted(GUIDE_GRAMMAR_RULES),
            sorted(item['unitId'] for item in GRAMMAR_LESSONS),
        )
        for unit_id, entry in GUIDE_GRAMMAR_RULES.items():
            self.assertTrue(entry['pages'], unit_id)
            self.assertTrue(entry['rules'], unit_id)

    def test_rules_are_quoted_verbatim_from_the_guide(self):
        for unit_id, entry in GUIDE_GRAMMAR_RULES.items():
            guide = _normalise((GUIDE_DIR / f'{unit_id}.md').read_text(encoding='utf8'))
            for rule in entry['rules']:
                with self.subTest(unit=unit_id, rule=rule[:40]):
                    self.assertIn(_normalise(rule), guide)

    def test_lessons_json_opens_with_the_guide_rules(self):
        lessons = json.loads(LESSONS.read_text(encoding='utf8'))['lessons']
        self.assertEqual(len(lessons), len(GUIDE_GRAMMAR_RULES))
        for lesson in lessons:
            entry = GUIDE_GRAMMAR_RULES[lesson['unitId']]
            body = lesson['plans'][0]['body']
            self.assertEqual(
                body[0],
                {'kind': 'heading', 'text': f"القاعدة كما وردت في دليل المدرس (ص {entry['pages']})"},
            )
            quoted = [block['text'] for block in body[1:1 + len(entry['rules'])]]
            self.assertEqual(quoted, entry['rules'])


if __name__ == '__main__':
    unittest.main()
