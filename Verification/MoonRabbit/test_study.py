# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

import unittest

from study import HIDDEN, VISIBLE, verify


class StudyTest(unittest.TestCase):
    def test_requires_exactly_one_complete_ordered_result(self):
        for expected in (HIDDEN, VISIBLE):
            end = ["** TEST SUCCEEDED **"]
            lines = expected + end
            self.assertEqual(verify("\n".join(lines), expected), expected)
            for index in range(len(lines)):
                for replacement in ([], [lines[index]] * 2, [lines[index] + "x"]):
                    with self.assertRaises(ValueError):
                        verify("\n".join(lines[:index] + replacement + lines[index + 1:]), expected)
            for index, row in enumerate(expected):
                for offset, bit in enumerate(row):
                    if bit in "01-":
                        changed = lines.copy()
                        changed[index] = row[:offset] + ("1" if bit != "1" else "0") + row[offset + 1:]
                        with self.assertRaises(ValueError):
                            verify("\n".join(changed), expected)


if __name__ == "__main__":
    unittest.main()
