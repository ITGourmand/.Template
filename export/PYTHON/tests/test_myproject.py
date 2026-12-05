import unittest

import myproject


class HelloWorldMessageTests(unittest.TestCase):
    def test_greets_the_world(self) -> None:
        self.assertEqual(myproject.hello_world_message(), "Hello, World!")


if __name__ == "__main__":
    unittest.main()
