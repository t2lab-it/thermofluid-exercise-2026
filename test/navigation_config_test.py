"""Check the navigation Quarto reads against the pages it actually publishes."""
from html.parser import HTMLParser
import json
from pathlib import Path
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
PROJECT = json.loads(subprocess.check_output(['quarto', 'inspect', '.'], cwd=ROOT))
CONFIG = PROJECT['config']
SITE = CONFIG['website']
PAGES = PROJECT['fileInformation']
NAVBAR = SITE['navbar']['left']


def sidebar(name):
    result, = (item for item in SITE['sidebar'] if item['id'] == name)
    return result


class Loader(HTMLParser):
    def __init__(self):
        super().__init__()
        self.scripts = []
        self.text = []

    def handle_starttag(self, tag, attrs):
        if tag == 'script':
            self.scripts.append(dict(attrs))

    def handle_data(self, data):
        if data.strip():
            self.text.append(data)


class Navigation(unittest.TestCase):
    def hrefs(self, items):
        for item in items:
            self.assertTrue(item['text'].strip(), item)
            self.assertIn(item['href'], PAGES)
        return [item['href'] for item in items]

    def test_site(self):
        self.assertEqual(CONFIG['lang'], 'ja')
        self.assertTrue(SITE['title'].strip())
        self.assertIs(SITE['page-navigation'], True)
        self.assertTrue(all(item['text'].strip() for item in NAVBAR))
        showcase, = (item for item in NAVBAR if item.get('href') == 'projects/showcase/index.qmd')
        self.assertNotIn('menu', showcase)
        self.assertIn(showcase['href'], PAGES)

    def test_external_navigation_module(self):
        loader, = CONFIG['format']['html']['include-after-body']
        self.assertEqual(loader, 'assets/navigation-loader.html')
        markup = Loader()
        markup.feed((ROOT / loader).read_text())
        markup.close()
        script, = markup.scripts
        self.assertEqual(script['type'], 'module')
        self.assertEqual(script['src'].split('?')[0], '/assets/navigation.js')
        self.assertEqual(markup.text, [])

    def test_course(self):
        course = sidebar('course')
        self.assertEqual(course['collapse-level'], 2)
        home, preparation, schedule = course['contents']
        self.assertEqual(self.hrefs([home]), ['index.qmd'])
        self.assertCountEqual(self.hrefs(preparation['contents']), [
            'setup/index.qmd', 'setup/julia.qmd', 'setup/git-github.qmd',
            'setup/agents.qmd', 'guides/ai-usage.qmd', 'guides/workflow.qmd',
        ])
        lessons = sorted(p for p in PAGES if p.startswith('lessons/') and p != 'lessons/index.qmd')
        pairs = [p for lesson in lessons for p in (lesson, lesson.replace('lessons/', 'assignments/'))]
        entries = schedule['contents']
        self.assertTrue(all(item['text'].strip() for item in entries))
        hrefs = [item.get('href') for item in entries]
        self.assertEqual(hrefs, pairs + ['assignments/final-project.qmd'] * 4 + [None])
        page = 'assignments/F03.qmd'
        self.assertIn(PAGES[page]['metadata']['title'], entries[hrefs.index(page)]['text'])

    def test_menus(self):
        for section in ('guides', 'advanced'):
            with self.subTest(section=section):
                menu, = (item for item in NAVBAR
                         if f'split-navigation-{section}' in item.get('rel', '').split())
                self.assertIn('split-navigation', menu['rel'].split())
                self.assertNotIn('href', menu)
                pages = {p for p in PAGES if p.startswith(section + '/')}
                # These two common guides live in the course sidebar.
                pages -= {'guides/ai-usage.qmd', 'guides/workflow.qmd'}
                top = self.hrefs(menu['menu'])
                side = self.hrefs(sidebar(section)['contents'])
                self.assertCountEqual(top, pages - {f'{section}/index.qmd'})
                self.assertCountEqual(side, pages)
                if section == 'advanced':
                    self.assertEqual(side, ['advanced/index.qmd'] + top)
                    git = ['advanced/git-tips.qmd', 'advanced/git-stash.qmd', 'advanced/git-worktree.qmd']
                    self.assertEqual([p for p in top if p in git], git)
                    start = top.index(git[-1])
                    self.assertEqual(top[start+1:start+5], [
                        'advanced/pseudocode.qmd', 'advanced/test-design.qmd',
                        'advanced/refactoring-design.qmd', 'advanced/cairomakie.qmd',
                    ])
                    design = 'advanced/refactoring-design.qmd'
                    self.assertEqual(menu['menu'][top.index(design)]['text'], PAGES[design]['metadata']['title'])

    def test_topics(self):
        topics = sidebar('final-project-topics')
        self.assertTrue(topics['title'].strip())
        hub, *sections = topics['contents']
        self.assertEqual(self.hrefs([hub]), ['assignments/final-project.qmd'])
        self.assertEqual(PAGES[hub['href']]['metadata']['sidebar'], 'course')
        items = [item for section in sections for item in section['contents']]
        self.assertCountEqual(self.hrefs(items), [p for p in PAGES if p.startswith('projects/final-project-topics/')])


if __name__ == '__main__':
    # The Julia suite supplies the offline source auditor's page inventory.
    if len(sys.argv) > 1 and sys.argv[1] == '--pages':
        expected = sys.argv[2:]
        unittest.TestCase().assertCountEqual(PAGES, expected)
        del sys.argv[1:]
    unittest.main()
