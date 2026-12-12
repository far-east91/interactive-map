"""Tests for the collector's place matching and issue sorting: python3 -m unittest test_server"""
import json
import os
import unittest

import server as S

HERE = os.path.dirname(os.path.abspath(__file__))


class CollectorTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        data = json.load(open(os.path.join(HERE, '..', 'app', 'assets', 'data.json')))
        gaz = json.load(open(os.path.join(HERE, 'gazetteer.json')))
        cls.c = S.Collector(store=None, gazetteer=gaz, data=data)

    def m(self, text, query='banjir Melaka when:1y'):
        o = self.c.match(text, query)
        return o and (o['area'], o['name'])

    def test_specific_place_wins(self):
        self.assertEqual(self.m('Empat rumah terbakar di Pengkalan Rama Pantai, Melaka'), ('duyong', 'Pengkalan Rama'))
        self.assertEqual(self.m('Ladang ayam disyaki punca pencemaran di Tambak Paya'), ('molek', 'Tambak Paya'))

    def test_one_word_names_need_melaka(self):
        self.assertIsNone(self.m('Banjir kilat di Semabok'))  # from a general search, no "Melaka"
        self.assertEqual(self.m('Banjir kilat di Semabok, Melaka'), ('duyong', 'Semabok'))
        self.assertEqual(self.m('Banjir kilat di Semabok', '"Semabok" Melaka when:45d'), ('duyong', 'Semabok'))

    def test_not_the_other_duyong_or_an_animal_pen(self):
        self.assertIsNone(self.m('Banjir di Pulau Duyong, Kuala Terengganu', '"Duyong" Melaka when:45d'))
        self.assertIsNone(self.m('Penduduk loya bau busuk dari kandang babi', '"Kandang" Melaka when:45d'))

    def test_classify(self):
        cl = S.Collector.classify
        self.assertEqual(cl('Empat rumah terbakar di Pengkalan Rama Pantai'), 'help')
        self.assertEqual(cl('Banjir kilat landa Semabok'), 'flood')
        self.assertEqual(cl('Longkang tersumbat di Taman Duyong Permai'), 'drain')
        self.assertEqual(cl('Sinkhole di Jalan Semabok-Ayer Keroh'), 'road')
        self.assertEqual(cl('PRN Melaka: calon janji selesai banjir di Duyong'), 'politics')
        self.assertEqual(cl('Jom ke pasar malam Duyong'), 'mention')


if __name__ == '__main__':
    unittest.main()
