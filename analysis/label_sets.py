"""Label recorded FormCoach sets rep by rep, in the browser.

Serves a local page that loops each rep's video with the recorded skeleton drawn on it. Each labeler runs
their own copy and gets their own files, `<labels-directory>/<setId>.<labeler>.json`. The page never shows
the other labeler's work, the rules' verdicts, or the set's intended errors, so labels stay independent.

With `--pairs` (from `pair_sets.py`), sets filmed by two phones at once are labeled together: the list shows
each pair's side set, the page plays its front set alongside in step, and the labels are saved to the side
set. `pair_sets.py propagate` copies them to the front set afterwards.

Usage: .venv/bin/python label_sets.py <sets-directory> --labeler <name> [--labels <directory>] [--pairs pairs.csv]
                                      [--port 8000]
"""

import argparse
import csv
import json
import re
import threading
import webbrowser
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

SCHEMA_VERSION = 1
VERDICTS = {"present", "absent", "cant_tell"}
TAXONOMY_PATH = Path(__file__).resolve().parent.parent / "docs" / "error-taxonomy.md"
PAGE_PATH = Path(__file__).resolve().parent / "label_sets.html"
ROW = re.compile(r"^\|\s*(\d+)\s*\|\s*`(\w+)`\s*\|([^|]*)\|([^|]*)\|([^|]*)\|")


def load_taxonomy() -> dict[str, list[dict]]:
    """Reads the labeling criteria from the taxonomy doc, so the tool can't drift from it."""
    errors: dict[str, list[dict]] = {}
    for line in TAXONOMY_PATH.read_text().splitlines():
        match = ROW.match(line)
        if not match:
            continue
        priority, error_id, name, when, borderline = (part.strip() for part in match.groups())
        errors.setdefault(error_id.split("_", 1)[0], []).append(
            {"id": error_id, "priority": int(priority), "name": name, "when": when, "borderline": borderline}
        )
    for group in errors.values():
        group.sort(key=lambda error: error["priority"])
    return errors


def load_pairs(path: Path | None) -> dict[str, dict]:
    """Side set ID to its front partner and the clock offset between them, from `pair_sets.py`."""
    if path is None:
        return {}
    with open(path, newline="") as file:
        return {row["side_set"]: {"setId": row["front_set"], "offsetMs": float(row["offset_ms"])}
                for row in csv.DictReader(file)}


class Store:
    def __init__(self, sets: Path, labels: Path, labeler: str, pairs: dict[str, dict] | None = None):
        self.labels = labels
        self.labeler = labeler
        self.taxonomy = load_taxonomy()
        self.paths = {path.stem: path for path in sorted(sets.glob("*/*.json"))}
        self.pairs = {side: partner for side, partner in (pairs or {}).items()
                      if side in self.paths and partner["setId"] in self.paths}
        partners = {partner["setId"] for partner in self.pairs.values()}
        # Each set's exercise and rep indexes, kept so that saving labels doesn't parse the whole set file again.
        self.shapes: dict[str, tuple[str, set[int]]] = {}
        # The page can send two saves for one set at once, and they share a temporary file.
        self.write_lock = threading.Lock()
        # A pair's front set is labeled through its side set, so it isn't listed on its own.
        self.summaries = sorted((self.summarize(path) for set_id, path in self.paths.items() if set_id not in partners),
                                key=lambda s: s["startedAt"])

    def summarize(self, path: Path) -> dict:
        record = json.loads(path.read_text())
        self.shapes[path.stem] = (record["exercise"], {rep["index"] for rep in record["reps"]})
        keys = ("setId", "participantId", "exercise", "view", "intent", "startedAt", "hasVideo")
        partner = self.pairs.get(path.stem)
        return {key: record[key] for key in keys} | {"reps": len(record["reps"]), "partnerView": "front" if partner else None}

    def set_list(self) -> list[dict]:
        return [summary | {"labeled": self.labeled_count(summary["setId"])} for summary in self.summaries]

    def labeled_count(self, set_id: str) -> int:
        return sum(1 for rep in (self.read_labels(set_id) or {}).get("reps", []) if rep.get("done"))

    def set_detail(self, set_id: str, with_partner: bool = True) -> dict:
        record = json.loads(self.paths[set_id].read_text())
        frames = [
            [frame["ptsMs"], [[round(v, 4) for v in point[:4]] for point in frame["landmarks"]] if frame["landmarks"] else None]
            for frame in record["frames"]
        ]
        detail = {
            "setId": set_id,
            "exercise": record["exercise"],
            "view": record["view"],
            "hasVideo": record["hasVideo"] and self.video_path(set_id).exists(),
            "aspect": record["capture"]["width"] / record["capture"]["height"],
            "reps": record["reps"],
            "frames": frames,
        }
        partner = self.pairs.get(set_id) if with_partner else None
        if partner:
            # The front set's clock reads offsetMs more than the side set's at the same moment.
            detail["partner"] = self.set_detail(partner["setId"], with_partner=False) | {"offsetMs": partner["offsetMs"]}
            del detail["partner"]["reps"]
        return detail

    def video_path(self, set_id: str) -> Path:
        return self.paths[set_id].with_suffix(".mp4")

    def label_path(self, set_id: str) -> Path:
        return self.labels / f"{set_id}.{self.labeler}.json"

    def read_labels(self, set_id: str) -> dict | None:
        path = self.label_path(set_id)
        return json.loads(path.read_text()) if path.exists() else None

    def write_labels(self, set_id: str, body: dict) -> None:
        exercise, rep_indexes = self.shapes[set_id]
        allowed = {error["id"] for error in self.taxonomy[exercise]}
        reps = []
        for rep in body.get("reps", []):
            labels = rep.get("labels", {})
            if rep.get("repIndex") not in rep_indexes or not set(labels) <= allowed or not set(labels.values()) <= VERDICTS:
                raise ValueError("labels don't match this set")
            unusable = bool(rep.get("unusable"))
            reps.append({
                "repIndex": rep["repIndex"],
                "unusable": unusable,
                "unusableReason": str(rep.get("unusableReason", "")) if unusable else "",
                "labels": labels,
                # A rep is finished once it's marked unusable or every error has an answer.
                "done": unusable or set(labels) == allowed,
            })
        output = {
            "schemaVersion": SCHEMA_VERSION,
            "setId": set_id,
            "labeler": self.labeler,
            "updatedAt": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "boundaryProblem": str(body.get("boundaryProblem", "")),
            "reps": sorted(reps, key=lambda rep: rep["repIndex"]),
        }
        self.labels.mkdir(parents=True, exist_ok=True)
        temporary = self.label_path(set_id).with_suffix(".tmp")
        with self.write_lock:
            temporary.write_text(json.dumps(output, indent=1))
            temporary.replace(self.label_path(set_id))


class Handler(BaseHTTPRequestHandler):
    store: Store

    def log_message(self, *_):
        pass

    def send_json(self, value, status: int = 200) -> None:
        data = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def route(self) -> tuple[str, str | None]:
        """Splits the path into a route and, for routes that take one, a known set ID."""
        path = urlparse(self.path).path.strip("/")
        if path in ("", "api/sets"):
            return path, None
        kind, _, set_id = path.rpartition("/")
        if kind in ("api/set", "api/labels", "video") and set_id in self.store.paths:
            return kind, set_id
        return "missing", None

    def do_GET(self) -> None:
        kind, set_id = self.route()
        if kind == "":
            data = PAGE_PATH.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        elif kind == "api/sets":
            self.send_json({"labeler": self.store.labeler, "taxonomy": self.store.taxonomy, "sets": self.store.set_list()})
        elif kind == "api/set":
            self.send_json(self.store.set_detail(set_id))
        elif kind == "api/labels":
            self.send_json(self.store.read_labels(set_id))
        elif kind == "video":
            self.send_video(self.store.video_path(set_id))
        else:
            self.send_json({"error": "not found"}, 404)

    def do_PUT(self) -> None:
        kind, set_id = self.route()
        if kind != "api/labels":
            self.send_json({"error": "not found"}, 404)
            return
        try:
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            self.store.write_labels(set_id, body)
        except (ValueError, KeyError, TypeError, AttributeError) as error:
            self.send_json({"error": str(error)}, 400)
            return
        self.send_json({"labeled": self.store.labeled_count(set_id)})

    def send_video(self, path: Path) -> None:
        """Serves byte ranges, which browsers need in order to seek."""
        if not path.exists():
            self.send_json({"error": "no video"}, 404)
            return
        size = path.stat().st_size
        start, end = 0, size - 1
        match = re.match(r"bytes=(\d*)-(\d*)", self.headers.get("Range", ""))
        if match and (match.group(1) or match.group(2)):
            if match.group(1):
                start = int(match.group(1))
                end = min(int(match.group(2)), size - 1) if match.group(2) else size - 1
            else:
                start = max(0, size - int(match.group(2)))
            if start > end:
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{size}")
                self.end_headers()
                return
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        else:
            self.send_response(200)
        self.send_header("Content-Type", "video/mp4")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        self.end_headers()
        with path.open("rb") as file:
            file.seek(start)
            remaining = end - start + 1
            try:
                while remaining > 0:
                    chunk = file.read(min(1 << 16, remaining))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
            except (BrokenPipeError, ConnectionResetError):
                pass


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("sets", type=Path, help="directory with one folder per recorded set")
    parser.add_argument("--labeler", required=True, help="your name, used in the label file names")
    parser.add_argument("--labels", type=Path, help="where label files go (default: 'labels' next to the sets directory)")
    parser.add_argument("--pairs", type=Path, help="pairs.csv from pair_sets.py, to label front and side sets together")
    parser.add_argument("--port", type=int, default=8000)
    arguments = parser.parse_args()
    if not re.fullmatch(r"[a-z0-9_-]+", arguments.labeler):
        parser.error("--labeler must be lowercase letters, digits, '-' or '_'")

    sets_directory = arguments.sets.resolve()
    Handler.store = Store(sets_directory, arguments.labels or sets_directory.parent / "labels", arguments.labeler,
                          load_pairs(arguments.pairs))
    # Local only: the page serves participant video.
    server = ThreadingHTTPServer(("127.0.0.1", arguments.port), Handler)
    url = f"http://127.0.0.1:{arguments.port}/"
    paired = f", {len(Handler.store.pairs)} of them front and side pairs" if Handler.store.pairs else ""
    print(f"{len(Handler.store.summaries)} sets to label{paired}, labeling as {arguments.labeler}. Open {url} (Ctrl-C to stop)")
    webbrowser.open(url)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
