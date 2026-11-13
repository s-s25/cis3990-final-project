"""Measure agreement between two labelers: Cohen's kappa per error, from before any discussion.

Compares reps both labelers finished. "Can't tell" counts as its own category, since the viewpoint study
depends on labelers agreeing about what a view shows. A rep either labeler marked unusable is left out
of the kappa and counted separately.

Usage: .venv/bin/python agreement.py <labels-directory> <labeler-a> <labeler-b>
"""

import json
import sys
from collections import defaultdict
from pathlib import Path

from sklearn.metrics import cohen_kappa_score

CATEGORIES = ["present", "absent", "cant_tell"]


def load(directory: Path, labeler: str) -> dict[tuple[str, int], dict]:
    reps = {}
    for path in sorted(directory.glob(f"*.{labeler}.json")):
        record = json.loads(path.read_text())
        for rep in record["reps"]:
            if rep["done"]:
                reps[(record["setId"], rep["repIndex"])] = rep
    return reps


def compare(first: dict, second: dict) -> tuple[dict[str, tuple[list, list]], int, int]:
    pairs: dict[str, tuple[list, list]] = defaultdict(lambda: ([], []))
    shared = sorted(set(first) & set(second))
    unusable_by_either = unusable_by_both = 0
    for key in shared:
        a, b = first[key], second[key]
        if a["unusable"] or b["unusable"]:
            unusable_by_either += 1
            unusable_by_both += a["unusable"] and b["unusable"]
            continue
        for error, verdict in a["labels"].items():
            pairs[error][0].append(verdict)
            pairs[error][1].append(b["labels"][error])
    return pairs, unusable_by_either, unusable_by_both


def kappa(a: list[str], b: list[str]) -> float | None:
    """None when both labelers gave every rep the same single answer, where kappa is undefined."""
    if len(set(a) | set(b)) < 2:
        return None
    return cohen_kappa_score(a, b, labels=CATEGORIES)


if __name__ == "__main__":
    directory, name_a, name_b = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
    first, second = load(directory, name_a), load(directory, name_b)
    pairs, either, both = compare(first, second)
    print(f"{name_a}: {len(first)} reps   {name_b}: {len(second)} reps   both: {len(set(first) & set(second))}")
    print(f"unusable according to either: {either}, according to both: {both}\n")
    print(f'{"error":28} {"reps":>5} {"agree":>6} {"kappa":>6}   present ({name_a}/{name_b})')
    for error in sorted(pairs):
        a, b = pairs[error]
        agreement = sum(x == y for x, y in zip(a, b)) / len(a)
        value = kappa(a, b)
        shown = "   n/a" if value is None else f"{value:6.2f}"
        flag = "  <- below 0.6, tighten the definition" if value is not None and value < 0.6 else ""
        print(f'{error:28} {len(a):5d} {agreement:6.0%} {shown}   {a.count("present")}/{b.count("present")}{flag}')
