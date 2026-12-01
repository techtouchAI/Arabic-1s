#!/usr/bin/env python3
"""Exercise actual desktop PDF viewers with X11 mouse, keyboard and clipboard.

Runs under Xvfb + a window manager. It double-clicks a real word and drags
across a real paragraph, copies through the viewer's keyboard shortcut or
viewer-specific mouse action, and checks the X11 clipboard. It also enters a
search query via the actual UI and saves screenshots; a changed word-region is
only a visual signal, not an asserted search pass. This is a Linux *desktop*
research screen, not Android/Windows touch or a production acceptance waiver.
"""
from __future__ import annotations

import argparse
import json
import os
import signal
import shutil
import subprocess
import tempfile
import time
import unicodedata
from pathlib import Path

from PIL import Image
from pdf_reader_audit import BIDI_CONTROLS


def run(*args, check=True, **kwargs):
    return subprocess.run(args, check=check, capture_output=True, **kwargs)


def xdo(*args):
    return run('xdotool', *map(str, args), text=True).stdout.strip()


def snapshot(path):
    run('scrot', str(path))
    return Image.open(path).convert('RGB')


def page_box(image):
    """Find a light A4 page in a dark viewer canvas; refuse uncertain results."""
    width, height = image.size
    pixels = image.load()
    candidates = []
    for y in range(190, height - 100, 20):
        start = None
        for x in range(width + 1):
            is_white = x < width and min(pixels[x, y]) >= 245
            if is_white and start is None:
                start = x
            elif not is_white and start is not None:
                length = x - start
                if 350 <= length <= 1200:
                    candidates.append((length, start, x - 1))
                start = None
    if not candidates:
        raise RuntimeError('no unambiguous white PDF page found')
    candidates.sort(reverse=True)
    length, left, right = candidates[0]
    # Page edge is the transition to a long white interval at a blank left
    # margin; use several points because viewer scrollbars can overlap edges.
    tops = []
    for x in (left + 8, left + 15, left + 25):
        for y in range(40, min(height - 320, 400)):
            if min(pixels[x, y]) >= 245 and all(min(pixels[x, y + dy]) >= 245 for dy in range(0, 251, 2)):
                tops.append(y)
                break
    if not tops:
        raise RuntimeError('could not locate top margin of page')
    top = sorted(tops)[len(tops) // 2]
    scale = length / 595.0
    if not 0.5 <= scale <= 2.1:
        raise RuntimeError(f'implausible PDF scale {scale}')
    return {'left': left, 'top': top, 'right': right, 'width': length, 'scale': scale}


def point(page, xy):
    return [round(page['left'] + xy[0] * page['scale']), round(page['top'] + xy[1] * page['scale'])]


def raw_normal(text):
    # A separate line-ending diagnostic, never used to claim byte equality.
    return text.replace('\r\n', '\n').replace('\r', '\n')


def normal(text, original):
    # Secondary diagnostic only; never remove controls present in the source.
    if not any(c in BIDI_CONTROLS for c in original):
        text = ''.join(c for c in text if c not in BIDI_CONTROLS)
    return unicodedata.normalize('NFC', raw_normal(text)).strip(' \t\n\f')


def clipboard_result(copied, expected):
    updated = copied != 'PDF_LAB_SENTINEL'
    return {'raw': copied, 'clipboard_updated': updated,
            'status': 'observed' if updated else 'inconclusive_clipboard_not_updated',
            'exact': copied == expected,
            'line_ending_equivalent': raw_normal(copied) == raw_normal(expected),
            'canonical_exact_without_reader_controls_and_edge_whitespace': normal(copied, expected) == normal(expected, expected)}


def clipboard_set(text):
    # xclip keeps a background X11 selection owner; do not give that child
    # inherited capture pipes that would keep communicate() waiting forever.
    subprocess.run(['xclip', '-selection', 'clipboard', '-i'], input=text.encode('utf-8'),
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True, timeout=10)


def clipboard_get():
    result = run('xclip', '-selection', 'clipboard', '-o', timeout=10, check=False)
    return result.stdout.decode('utf-8', errors='replace')


def drag(start, end, button, capture=None):
    xdo('mousemove', '--sync', *start)
    xdo('mousedown', button)
    for i in range(1, 19):
        xy = [round(start[j] + (end[j] - start[j]) * i / 18) for j in (0, 1)]
        xdo('mousemove', '--sync', *xy)
        time.sleep(0.025)
    if capture is not None:
        snapshot(capture)
    xdo('mouseup', button)


def wait_window(title, process):
    for _ in range(60):
        if process.poll() is not None:
            raise RuntimeError(f'viewer exited with {process.returncode}')
        found = run('xdotool', 'search', '--onlyvisible', '--name', title, text=True, check=False)
        if found.returncode == 0 and found.stdout.strip():
            return found.stdout.strip().splitlines()[-1]
        time.sleep(0.25)
    raise RuntimeError('viewer window did not appear')


def open_viewer(kind, command, file, log_path):
    profile = None
    if kind == 'chrome':
        url = file.resolve().as_uri() + '#view=Fit'
        profile = tempfile.mkdtemp(prefix='pdf-lab-chrome-')
        args = [command, '--no-sandbox', '--disable-gpu', '--disable-dev-shm-usage',
                '--no-first-run', '--no-default-browser-check', '--disable-background-networking',
                f'--user-data-dir={profile}', '--new-window', url]
    elif kind == 'evince':
        args = [command, '--new-window', str(file.resolve())]
    else:
        args = [command, '-r', '72', str(file.resolve())]
    log = open(log_path, 'wb')
    env = os.environ.copy()
    if kind == 'evince':
        # The CI desktop is Xvfb without a desktop accessibility service.
        # This is a setup workaround, not evidence that it will open.
        env.update(GDK_BACKEND='x11', GTK_A11Y='none')
    process = subprocess.Popen(args, stdout=log, stderr=log, start_new_session=True, env=env)
    process.lab_profile = profile
    try:
        window = wait_window(file.stem, process)
        xdo('windowsize', '--sync', window, 1400, 1100)
        xdo('windowmove', '--sync', window, 20, 20)
        xdo('windowactivate', '--sync', window)
        time.sleep(3)
        if kind == 'mupdf':
            xdo('key', 'Z')  # fit page to window
            time.sleep(2)
        return process, log, window
    except Exception:
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            try: os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError: pass
            process.wait()
        log.close()
        if profile:
            shutil.rmtree(profile, ignore_errors=True)
        raise


def viewer_info():
    viewers = {}
    for kind, names in {'chrome': ('google-chrome', 'google-chrome-stable', 'chromium'),
                        'evince': ('evince',), 'mupdf': ('mupdf-gl',)}.items():
        command = next((shutil.which(name) for name in names if shutil.which(name)), None)
        version = None
        if command:
            try:
                p = run(command, '-v' if kind == 'mupdf' else '--version', text=True, check=False, timeout=15)
                version = (p.stdout or p.stderr).strip().split('\n')[0]
            except subprocess.TimeoutExpired:
                version = 'version command timed out'
        viewers[kind] = {'command': command, 'version': version}
    # Chromium's embedded PDFium revision is not the pypdfium2 version. We
    # explicitly do not infer it from the programmatic PDFium package.
    viewers['chrome']['embedded_pdfium_version'] = 'not independently identified'
    p = run('pdftotext', '-v', text=True, check=False) if shutil.which('pdftotext') else None
    viewers['evince']['poppler_cli_version'] = (p.stderr or p.stdout).splitlines()[0] if p else None
    if shutil.which('dpkg-query'):
        packages = run('dpkg-query', '-W', '-f=${db:Status-Abbrev}\t${binary:Package}=${Version}\n',
                       'libpoppler*', text=True, check=False)
        viewers['evince']['installed_poppler_packages'] = [line.strip() for line in packages.stdout.splitlines()
                                                          if line.startswith('ii ')]
    return viewers


def test_case(kind, command, case, file, out, name):
    result = {'source': case['source'], 'expected_word': case['word'], 'status': 'setup_error'}
    process = log = None
    try:
        process, log, window = open_viewer(kind, command, file, out / f'{kind}-{name}-viewer.log')
        initial = snapshot(out / f'{kind}-{name}-initial.png')
        page = page_box(initial)
        result['page_box'] = page
        wclick = point(page, case['word_click'])
        left, top, right, bottom = case['word_bounds']
        clipboard_set('PDF_LAB_SENTINEL')
        if kind == 'mupdf':
            # MuPDF's GL viewer selects/copies with right-drag. Ctrl snaps to
            # words. It is not equivalent to double-click in Chrome/Evince.
            xdo('keydown', 'ctrl')
            drag(point(page, [right + 2, (top + bottom) / 2]),
                 point(page, [left - 2, (top + bottom) / 2]), 3,
                 capture=out / f'{kind}-{name}-word-selection.png')
            xdo('keyup', 'ctrl')
        else:
            xdo('mousemove', '--sync', *wclick)
            xdo('click', '--repeat', 2, '--delay', 100, 1)
            time.sleep(0.5)
            snapshot(out / f'{kind}-{name}-word-selection.png')
            xdo('key', 'ctrl+c')
        time.sleep(0.7)
        copied = clipboard_get()
        result['word_copy'] = clipboard_result(copied, case['word'])
        clipboard_set('PDF_LAB_SENTINEL')
        drag(point(page, case['paragraph_drag_start']), point(page, case['paragraph_drag_end']),
             3 if kind == 'mupdf' else 1,
             capture=out / f'{kind}-{name}-paragraph-selection.png' if kind == 'mupdf' else None)
        if kind != 'mupdf':
            time.sleep(0.5)
            snapshot(out / f'{kind}-{name}-paragraph-selection.png')
            xdo('key', 'ctrl+c')
        time.sleep(0.7)
        copied = clipboard_get()
        result['paragraph_copy'] = clipboard_result(copied, case['source'])
        # Search using the actual viewer UI. Screenshots permit human review;
        # extracting the result count from arbitrary viewer chrome is not
        # assumed to be robust, so no boolean search pass is fabricated.
        if kind == 'mupdf':
            xdo('key', 'slash')
        else:
            xdo('key', 'ctrl+f')
        clipboard_set(case['word'])
        xdo('key', 'ctrl+v')
        xdo('key', 'Return')
        time.sleep(1)
        snapshot(out / f'{kind}-{name}-search.png')
        result['interactive_search'] = ('attempted; screenshot requires review; query entry and result not automatically asserted' +
                                        ('; MuPDF clipboard integration is unverified' if kind == 'mupdf' else ''))
        result['status'] = ('measured' if result['word_copy']['clipboard_updated'] and
                            result['paragraph_copy']['clipboard_updated'] else 'inconclusive_clipboard_not_updated')
    except Exception as error:
        result['error'] = str(error)
        try:
            windows = run('xdotool', 'search', '--onlyvisible', '--name', '.', text=True, check=False)
            result['visible_windows'] = [run('xdotool', 'getwindowname', wid, text=True, check=False).stdout.strip()
                                         for wid in windows.stdout.splitlines()[-12:]]
            log_path = out / f'{kind}-{name}-viewer.log'
            if log_path.exists():
                result['viewer_log_tail'] = log_path.read_text(encoding='utf-8', errors='replace')[-2000:]
            snapshot(out / f'{kind}-{name}-error.png')
        except Exception:
            pass
    finally:
        if process is not None:
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try: process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                try: os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError: pass
                process.wait()
            if process.lab_profile:
                shutil.rmtree(process.lab_profile, ignore_errors=True)
        if log is not None: log.close()
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fixtures', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((args.fixtures / 'selection-manifest.json').read_text(encoding='utf-8'))
    manager = subprocess.Popen(['openbox'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(2)
    info = viewer_info()
    report = {'display': os.environ.get('DISPLAY'), 'viewers': info, 'cases': {}}
    try:
        for kind, detail in info.items():
            report['cases'][kind] = {}
            if not detail['command']:
                print(f'::warning::Interactive {kind}: viewer unavailable, not a pass')
                continue
            for name, case in manifest['cases'].items():
                file = args.fixtures / case['pdf']
                result = test_case(kind, detail['command'], case, file, args.out, name)
                report['cases'][kind][name] = result
                print(f'Interactive {kind} {name}: ' + json.dumps(result, ensure_ascii=False), flush=True)
            def compact_copy(value):
                if not value:
                    return None
                return {**value, 'raw': value['raw'][:120]}
            summary = {name: {'status': value['status'],
                              'word': compact_copy(value.get('word_copy')),
                              'paragraph': compact_copy(value.get('paragraph_copy')),
                              'error': value.get('error'),
                              'visible_windows': value.get('visible_windows'),
                              'viewer_log_tail': value.get('viewer_log_tail', '')[-300:]}
                       for name, value in report['cases'][kind].items()}
            print(f'::warning::Interactive {kind}: ' + json.dumps(summary, ensure_ascii=False).replace('%', '%25'), flush=True)
    finally:
        manager.terminate()
        manager.wait(timeout=5)
    (args.out / 'interactive-report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    print('::warning::Interactive viewer versions: ' + json.dumps(info, ensure_ascii=False))
    # Research completion is not a pass, even if a clipboard value matches.


if __name__ == '__main__':
    main()
