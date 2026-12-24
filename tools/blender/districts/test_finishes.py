"""Check the projected finishes without starting Blender or a renderer."""

import unittest

import numpy as np

from finishes import PAINTS, PrintShop, surface_sheet


def swatch(sheet, region):
    x, y, w, h = np.rint(np.array(region) * sheet.shape[0]).astype(int)
    return sheet[y : y + h, x : x + w]


class Finishes(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        base, orm, cls.cells = surface_sheet(yard=True)
        cls.base, cls.orm = np.asarray(base), np.asarray(orm)

    def test_both_regions_have_margins_and_do_not_overlap(self):
        self.assertEqual(list(self.cells), list(PAINTS))
        painted = np.zeros(self.orm.shape[:2], dtype=bool)
        for wall, ledge in self.cells.values():
            for region in (wall, ledge):
                x, y, w, h = np.rint(np.array(region) * painted.shape[0]).astype(int)
                self.assertGreaterEqual(min(x, y, painted.shape[1] - x - w, painted.shape[0] - y - h), 6)
                buffered = painted[y - 6 : y + h + 6, x - 6 : x + w + 6]
                self.assertFalse(buffered.any())
                buffered[:] = True

    def test_dust_softens_reflections_and_preserves_metal(self):
        self.assertTrue((self.orm[:, :, 0] == 255).all())
        self.assertGreater(self.orm[:, :, 1].min(), 0.55 * 255)
        for name, (wall, ledge) in self.cells.items():
            with self.subTest(paint=name):
                _, r_wall, m_wall = swatch(self.orm, wall).mean((0, 1))
                _, r_top, m_top = swatch(self.orm, ledge).mean((0, 1))
                self.assertGreater(r_top, r_wall)
                self.assertLess(m_top, m_wall)
                if name in ("alloy", "steel", "iron", "bronze"):
                    self.assertGreater(m_wall, 0.4 * 255)
                else:
                    self.assertLess(m_wall, 0.2 * 255)

    def test_yard_is_subdued_and_city_has_no_dust_band(self):
        city, _, cells = surface_sheet(yard=False)
        self.assertEqual(list(self.cells), list(cells))
        for wall, ledge in cells.values():
            self.assertEqual(wall, ledge)
        weights = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
        yard_high = np.percentile(self.base @ weights, 99)
        self.assertLess(yard_high, 185)
        self.assertGreater(np.percentile(np.asarray(city) @ weights, 99), yard_high + 30)

    def test_backlit_labels_are_muted_and_unlit_ink_does_not_emit(self):
        labels = {"on": ("GRID", "", "ice", True), "off": ("GATE", "", "ivory")}
        city = PrintShop(labels, False)
        yard = PrintShop(labels, True)
        self.assertEqual(city.cells, yard.cells)
        for ink in (yard, city):
            emission = np.asarray(ink.emission)
            self.assertFalse(swatch(emission, ink.cells["off"]).any())
            self.assertTrue(swatch(emission, ink.cells["on"]).any())
        for key in ("on", "lamp_red"):
            here = swatch(np.asarray(yard.emission), yard.cells[key])
            there = swatch(np.asarray(city.emission), city.cells[key])
            self.assertLess(here.max(), there.max())


if __name__ == "__main__":
    unittest.main()
