"""Turn the recruitment message and session script into Word files for upload to eIRB.

Handles the Markdown these two files use: headings, paragraphs, bullets, numbered steps, quotes, tables,
**bold**, and `code`. The consent form has its own builder, `build_consent_form.py`, because it must use
Penn's template.

Usage (from the repository root):
    uv run --with python-docx docs/irb/build_upload_docs.py <output-directory>
"""

import re
import sys
from pathlib import Path

from docx import Document
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Pt

HERE = Path(__file__).resolve().parent
FILES = {"06-recruitment-message.md": "FormCoach-recruitment-message.docx",
         "07-session-script.md": "FormCoach-session-script.docx"}
INLINE = re.compile(r"(\*\*[^*]+\*\*|`[^`]+`|\[[^\]]+\]\([^)]+\))")


def add_runs(paragraph, text: str, italic: bool = False) -> None:
    for part in INLINE.split(text.strip()):
        if not part:
            continue
        if part.startswith("**"):
            run = paragraph.add_run(part[2:-2])
            run.bold = True
        elif part.startswith("`"):
            run = paragraph.add_run(part[1:-1])
        elif part.startswith("["):
            run = paragraph.add_run(re.match(r"\[([^\]]+)\]", part).group(1).strip("`"))
        else:
            run = paragraph.add_run(part)
        run.italic = italic


def borders(table) -> None:
    properties = table._tbl.tblPr
    element = OxmlElement("w:tblBorders")
    for side in ("top", "left", "bottom", "right", "insideH", "insideV"):
        border = OxmlElement(f"w:{side}")
        for key, value in (("val", "single"), ("sz", "4"), ("space", "0"), ("color", "808080")):
            border.set(qn(f"w:{key}"), value)
        element.append(border)
    look = properties.find(qn("w:tblLook"))
    look.addprevious(element) if look is not None else properties.append(element)


def convert(source: Path, output: Path) -> None:
    document = Document()
    style = document.styles["Normal"]
    style.font.name, style.font.size = "Arial", Pt(11)
    for section in document.sections:
        section.page_width, section.page_height = 12240 * 635, 15840 * 635  # US Letter, in EMU
    table_rows: list[list[str]] = []

    def flush_table() -> None:
        if not table_rows:
            return
        table = document.add_table(rows=len(table_rows), cols=len(table_rows[0]))
        borders(table)
        for r, cells in enumerate(table_rows):
            for c, text in enumerate(cells):
                cell = table.rows[r].cells[c]
                cell.text = ""
                add_runs(cell.paragraphs[0], f"**{text}**" if r == 0 and text else text)
        document.add_paragraph()
        table_rows.clear()

    for line in source.read_text().splitlines():
        if line.startswith("|"):
            cells = [cell.strip() for cell in line.strip("|").split("|")]
            if not all(set(cell) <= {"-"} for cell in cells):
                table_rows.append(cells)
            continue
        flush_table()
        stripped = line.strip()
        if not stripped or stripped == "---":
            continue
        if line.startswith("# "):
            document.add_heading(line[2:], level=1)
        elif line.startswith("## "):
            document.add_heading(line[3:], level=2)
        elif re.match(r"\s*- ", line):
            add_runs(document.add_paragraph(style="List Bullet"), stripped[2:])
        elif re.match(r"\d+\. ", stripped):
            add_runs(document.add_paragraph(style="List Number"), stripped.split(" ", 1)[1])
        elif stripped.startswith("> "):
            paragraph = document.add_paragraph()
            paragraph.paragraph_format.left_indent = Pt(24)
            add_runs(paragraph, stripped[2:], italic=True)
        else:
            add_runs(document.add_paragraph(), stripped)
    flush_table()
    document.save(str(output))


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    directory = Path(sys.argv[1])
    directory.mkdir(parents=True, exist_ok=True)
    for name, output in FILES.items():
        convert(HERE / name, directory / output)
        print(f"wrote {directory / output}")
