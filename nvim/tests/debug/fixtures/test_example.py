import unittest
class Example(unittest.TestCase):
    def test_value(self):
        value = 41
        value += 1
        self.assertEqual(value, 42)
