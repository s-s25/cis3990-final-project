"""Build the Word consent form for eIRB from 05-consent-form.md and Penn's Social Behavioral template.

Keeps the template's title, page-one table, header, footer, styles, and signature lines, and replaces the
instructional text with the study's wording. Phone numbers are passed as arguments so they stay out of the
repository; any that are missing are left as a highlighted [PHONE].

Template: https://irb.upenn.edu/wp-content/uploads/2026/02/Informed-Consent-Form-Template-SBS-2026.02.docx

Usage (from the repository root):
    uv run --with python-docx docs/irb/build_consent_form.py <template.docx> <output.docx> \
        [--pi-phone ...] [--stephen-phone ...] [--andrew-phone ...] [--version-date "November 30, 2026"]

Write the output outside the repository (for example into data/irb/), since it carries phone numbers.
"""

import argparse
import copy
import re
from pathlib import Path

from docx import Document
from docx.enum.text import WD_COLOR_INDEX
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Pt

SOURCE = Path(__file__).resolve().parent / "05-consent-form.md"
INLINE = re.compile(r"(\*\*[^*]+\*\*|`[^`]+`|\[PHONE\])")


def add_runs(paragraph, text: str, phones: dict[str, str]) -> None:
    """Adds text with **bold**, `code` shown as plain text, and [PHONE] highlighted when still unknown."""
    text = text.replace("&nbsp;", " ").strip()
    for name, number in phones.items():
        if number:
            text = text.replace(f"{name}, [PHONE]", f"{name}, {number}")
    for part in INLINE.split(text):
        if not part:
            continue
        if part.startswith("**"):
            paragraph.add_run(part[2:-2]).bold = True
        elif part.startswith("`"):
            paragraph.add_run(part[1:-1])
        elif part == "[PHONE]":
            run = paragraph.add_run(part)
            run.font.highlight_color = WD_COLOR_INDEX.YELLOW
        else:
            paragraph.add_run(part)


def set_cell(cell, text: str, phones: dict[str, str], bold: bool = False) -> None:
    cell.text = ""
    paragraph = cell.paragraphs[0]
    add_runs(paragraph, f"**{text}**" if bold else text, phones)


def bullet(paragraph) -> None:
    properties = paragraph._p.get_or_add_pPr()
    numbering = OxmlElement("w:numPr")
    level, number = OxmlElement("w:ilvl"), OxmlElement("w:numId")
    level.set(qn("w:val"), "0")
    number.set(qn("w:val"), "1")  # a plain bullet list in the template's numbering
    numbering.extend([level, number])
    properties.append(numbering)


def grid_borders(table) -> None:
    properties = table._tbl.tblPr
    borders = OxmlElement("w:tblBorders")
    for side in ("top", "left", "bottom", "right", "insideH", "insideV"):
        border = OxmlElement(f"w:{side}")
        for key, value in (("val", "single"), ("sz", "4"), ("space", "0"), ("color", "808080")):
            border.set(qn(f"w:{key}"), value)
        borders.append(border)
    # Schema order puts the borders before the shading, layout, cell margins, and look settings.
    later = next((properties.find(qn(f"w:{tag}")) for tag in ("shd", "tblLayout", "tblCellMar", "tblLook")
                  if properties.find(qn(f"w:{tag}")) is not None), None)
    if later is not None:
        later.addprevious(borders)
    else:
        properties.append(borders)


def parse_source() -> tuple[dict[str, str], list[tuple[str, object]]]:
    """The page-one fields, and the body as blocks: heading, paragraph, bullet, table, or signature box."""
    lines = SOURCE.read_text().splitlines()
    fields = {}
    for line in lines:
        match = re.match(r"\| \*\*(.+?)\*\* \| (.+) \|$", line)
        if match:
            fields[match.group(1)] = match.group(2)
    start = next(i for i, line in enumerate(lines) if line.startswith("## "))
    end = next(i for i, line in enumerate(lines) if line.startswith("**Video recording"))
    blocks: list[tuple[str, object]] = []
    table: list[list[str]] = []
    for line in lines[start:end] + [""]:
        if line.startswith("|"):
            cells = [cell.strip() for cell in line.strip("|").split("|")]
            if not all(set(cell) <= {"-"} for cell in cells):
                table.append(cells)
            continue
        if table:
            blocks.append(("table", table))
            table = []
        if line.startswith("## "):
            blocks.append(("heading", line[3:]))
        elif line.startswith("- "):
            blocks.append(("bullet", line[2:]))
        elif line.startswith("When you sign this form"):
            blocks.append(("signature_box", line))
        elif line.startswith("A copy of this consent form"):
            continue  # the template's own paragraph follows the signature box
        elif line.strip():
            blocks.append(("paragraph", line))
    return fields, blocks


def replace_in_part(part_element, old: str, new: str) -> bool:
    for text in part_element.iter(qn("w:t")):
        if text.text and old in text.text:
            text.text = text.text.replace(old, new)
            return True
    return False


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("template", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--pi-phone", default="")
    parser.add_argument("--stephen-phone", default="")
    parser.add_argument("--andrew-phone", default="")
    parser.add_argument("--version-date", default="November 30, 2026")
    arguments = parser.parse_args()

    phones = {"mingminz@cis.upenn.edu": arguments.pi_phone,
              "schmidt9@engineering.upenn.edu": arguments.stephen_phone,
              "chelimo@engineering.upenn.edu": arguments.andrew_phone, "Stephen Schmidt": arguments.stephen_phone}
    fields, blocks = parse_source()
    document = Document(str(arguments.template))
    body = document.element.body
    elements = [child for child in body if child.tag != qn("w:sectPr")]
    tables = [child for child in elements if child.tag == qn("w:tbl")]
    info_table, signature_table = tables[0], tables[-1]
    texts = ["".join(t.text or "" for t in child.iter(qn("w:t"))) for child in elements]
    copy_line = next(e for e, t in zip(elements, texts) if t.strip() == "A copy of this consent form will be given to you.")
    participant_line = next(i for i, t in enumerate(texts) if t.startswith("Name of Participant"))
    obtaining_line = next(i for i, t in enumerate(texts) if t.startswith("Name of Person Obtaining"))
    signature_lines = [elements[participant_line - 1], elements[participant_line], OxmlElement("w:p")]
    signature_lines += elements[obtaining_line - 1: obtaining_line + 2]
    title = elements[:3]

    for child in elements:
        body.remove(child)
    sect = body.sectPr

    def keep(element) -> None:
        sect.addprevious(element)

    for element in title:
        keep(element)

    # Page-one table: title, PI, emergency contact, and the sponsor row reused for the student investigators.
    from docx.table import Table
    info = Table(info_table, document._body)
    rows = info.rows
    values = [("Protocol Title:", fields["Protocol Title"]), ("Principal Investigator:", fields["Principal Investigator"]),
              ("Emergency Contact:", fields["Emergency Contact"]), ("Student Investigators:", fields["Student Investigators"])]
    for row, (label, value) in zip(rows, values):
        set_cell(row.cells[0], label, phones, bold=True)
        set_cell(row.cells[1], value, phones)
    keep(info_table)
    document.add_paragraph()

    for kind, content in blocks:
        if kind == "heading":
            document.add_paragraph(str(content), style="Heading 1")
        elif kind == "paragraph":
            paragraph = document.add_paragraph()
            paragraph.paragraph_format.space_after = Pt(6)
            add_runs(paragraph, str(content), phones)
        elif kind == "bullet":
            paragraph = document.add_paragraph()
            bullet(paragraph)
            paragraph.paragraph_format.space_after = Pt(3)
            add_runs(paragraph, str(content), phones)
        elif kind == "table":
            rows_text = list(content)
            table = document.add_table(rows=len(rows_text), cols=len(rows_text[0]))
            grid_borders(table)
            for r, cells in enumerate(rows_text):
                for c, text in enumerate(cells):
                    set_cell(table.rows[r].cells[c], text, phones, bold=r == 0)
            document.add_paragraph()
        elif kind == "signature_box":
            box = Table(signature_table, document._body)
            set_cell(box.rows[0].cells[0], str(content), phones)
            keep(signature_table)
            document.add_paragraph()
            keep(copy_line)

    document.add_paragraph()
    choice = document.add_paragraph()
    add_runs(choice, "**Video recording (optional). Please initial one:**", phones)
    for option in ("______ Yes, you may record video of me during the session.",
                   "______ No, do not record video of me. Record body landmarks only."):
        paragraph = document.add_paragraph()
        paragraph.paragraph_format.space_before = Pt(6)
        add_runs(paragraph, option, phones)
    document.add_paragraph()
    for element in signature_lines:
        keep(copy.deepcopy(element))

    for section in document.sections:
        replace_in_part(section.header._element, "STUDY ", "")
        replace_in_part(section.header._element, "Title or acronym", "FormCoach: On-Device Exercise Form Feedback")
        footer = section.footer._element
        # The template marks its placeholder text in color; the filled-in header and footer are plain black.
        for part in (section.header._element, footer):
            for color in part.iter(qn("w:color")):
                color.set(qn("w:val"), "000000")
        replace_in_part(footer, "Version - Insert version date here", f"Version 1, {arguments.version_date}")
        for paragraph in footer.iter(qn("w:p")):
            if "Template Version" in "".join(t.text or "" for t in paragraph.iter(qn("w:t"))):
                for run in list(paragraph.iter(qn("w:r"))):
                    has_drawing = run.find(".//" + qn("w:drawing")) is not None or run.find(".//" + qn("w:pict")) is not None
                    if not has_drawing and run.find(qn("w:t")) is not None and run.getparent() is paragraph:
                        paragraph.remove(run)

    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    document.save(str(arguments.output))
    missing = sum(1 for p in document.paragraphs for r in p.runs if r.text == "[PHONE]")
    missing += sum(1 for t in document.tables for row in t.rows for c in row.cells for p in c.paragraphs
                   for r in p.runs if r.text == "[PHONE]")
    print(f"wrote {arguments.output}" + (f"; {missing} phone numbers still missing" if missing else ""))


if __name__ == "__main__":
    main()
