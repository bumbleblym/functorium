"""Run the hosted WebKit timing phases without the functional workers."""
from pathlib import Path

from browser import performance


if __name__ == "__main__":
    performance("webkit", Path(__file__).parent)
