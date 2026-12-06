"""Regression cases for METIS extraction; run with python3 tests/test_extract_bfs.py."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / 'modules/templates/extract_bfs.py'


class ExtractBfsTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.graph = self.root / 'input.graph'

    def extract(self, output, *args, check=True):
        return subprocess.run([sys.executable, str(SCRIPT), str(self.graph), '--output-dir',
                               str(self.root / output), *args], check=check, capture_output=True)

    def test_weighted_induced_graph_and_coordinates(self):
        # Triangle plus a tail; extracting the triangle must retain the non-tree edge.
        self.graph.write_text('% fixture\n4 4 111 2\n4 2 6 2 100 3 2\n4 3 7 1 100 3 6\n'
                              '5 4 8 1 2 2 6 4 1\n6 2 7 3 1\n')
        coords = self.root / 'coords'
        coords.write_text('a\nb\nc\nd\n')
        for target in ('3', '9'):
            self.extract(target, '--center', '1', '--coordinates', str(coords), '--target-weight', target)
        small = self.root / '3'
        large = self.root / '9'
        self.assertIn(json.loads((small / 'summary.json').read_text())['achieved_weight'], (5, 6))
        self.assertTrue(set((small / 'original-ids.txt').read_text().split()) <
                        set((large / 'original-ids.txt').read_text().split()))
        self.assertEqual((large / 'graph.metis').read_text(),
                         '3 3 111 2\n4 2 6 2 100 3 2\n4 3 7 1 100 3 6\n5 4 8 1 2 2 6\n')
        self.assertEqual((large / 'coordinates.txt').read_text(), 'a\nb\nc\n')
        summary = json.loads((large / 'summary.json').read_text())
        self.assertEqual((summary['radius_hops'], summary['boundary_vertices'], summary['boundary_edges']),
                         (1, 1, 1))

    def test_seed_replay_and_neighbor_order(self):
        self.graph.write_text('4 3\n2 3 4\n1\n1\n1\n')
        self.extract('random', '--seed', '18', '--target-weight', '3')
        first = self.root / 'random'
        center = json.loads((first / 'summary.json').read_text())['center']
        self.graph.write_text('4 3\n4 2 3\n1\n1\n1\n')
        self.extract('replay', '--seed', '18', '--center', str(center), '--target-weight', '3')
        self.assertEqual((first / 'original-ids.txt').read_bytes(),
                         (self.root / 'replay/original-ids.txt').read_bytes())

    def test_unreachable_target_leaves_no_partial_extract(self):
        self.graph.write_text('3 1\n2\n1\n\n')
        result = self.extract('out', '--center', '3', '--target-weight', '2', check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b'component weight 1', result.stderr)
        self.assertFalse((self.root / 'out').exists())


if __name__ == '__main__':
    unittest.main()
