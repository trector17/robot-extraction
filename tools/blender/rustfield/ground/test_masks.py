"""Run beside bake_apron.py under ordinary Python with Pillow and NumPy."""
import unittest
import numpy as np

from bake_apron import texture, transform


class ApronTests(unittest.TestCase):
    def test_mask(self):
        a = np.asarray(texture(512))
        self.assertEqual(a.shape, (512,512,4))
        self.assertTrue(np.array_equal(a,np.asarray(texture(512))))
        self.assertEqual(int(a[[0,-1]].max()), 0)
        self.assertEqual(int(a[:,[0,-1]].max()), 0)
        self.assertTrue(all(a[...,i].max() > 45 for i in range(4)))
        # Recover the yellow loading stripes even where the rust channel is empty.
        self.assertTrue(((a[...,1] > 100) & (a[...,3] == 0)).any())

    def test_axes(self):
        self.assertTrue(np.allclose(transform(3,7,90)(2,5), (8,5)))
        with self.assertRaises(ValueError):
            texture(8)


if __name__ == "__main__":
    unittest.main()
