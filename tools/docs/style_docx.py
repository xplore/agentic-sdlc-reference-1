"""Applies the house style to a pandoc-generated .docx.

US Letter, 0.8in margins, Calibri body, navy headings, bordered tables with a
shaded header row, and every image scaled to fit the page.
Usage: python3 style_docx.py file.docx
"""

import sys

from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Emu, Inches, Pt, RGBColor

NAVY = RGBColor(0x1E, 0x3A, 0x8A)
HEADER_FILL = "1E3A8A"
STRIPE_FILL = "F1F5F9"
BORDER = "94A3B8"
MAX_W, MAX_H = Inches(6.9), Inches(8.6)
LAND_W, LAND_H = Inches(9.4), Inches(5.6)


def set_cell_fill(cell, hex_fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:val"), "clear")
    shd.set(qn("w:color"), "auto")
    shd.set(qn("w:fill"), hex_fill)
    tc_pr.append(shd)


def set_table_borders(table):
    tbl_pr = table._tbl.tblPr
    borders = OxmlElement("w:tblBorders")
    for edge in ("top", "left", "bottom", "right", "insideH", "insideV"):
        el = OxmlElement(f"w:{edge}")
        el.set(qn("w:val"), "single")
        el.set(qn("w:sz"), "4")
        el.set(qn("w:color"), BORDER)
        borders.append(el)
    tbl_pr.append(borders)


def repeat_header(row):
    tr_pr = row._tr.get_or_add_trPr()
    el = OxmlElement("w:tblHeader")
    el.set(qn("w:val"), "true")
    tr_pr.append(el)


def full_width(table):
    tbl_pr = table._tbl.tblPr
    for old in tbl_pr.findall(qn("w:tblW")):
        tbl_pr.remove(old)
    tbl_w = OxmlElement("w:tblW")
    tbl_w.set(qn("w:type"), "pct")
    tbl_w.set(qn("w:w"), "5000")
    tbl_pr.append(tbl_w)


def fit_columns(table):
    """Gives columns with more text more width; none gets less than its longest word needs."""
    cols = len(table.columns)
    if cols < 2 or any(len(row.cells) != cols for row in table.rows):
        return
    text = [[row.cells[c].text for row in table.rows] for c in range(cols)]
    floor = [min(max((len(w) for t in col for w in t.split()), default=1), 16) + 2 for col in text]
    want = [sum(len(t) for t in col) ** 0.6 for col in text]
    total = 105  # characters that fit across a portrait page at the table font size
    spare = max(total - sum(floor), 0)
    chars = [f + spare * w / (sum(want) or 1) for f, w in zip(floor, want)]
    widths = [int(MAX_W * c / sum(chars)) for c in chars]
    table.autofit = False
    for column, width in zip(table.columns, widths):
        column.width = width
        for cell in column.cells:
            cell.width = width


def drop_empty_header(table):
    first = table.rows[0]
    if all(not c.text.strip() for c in first.cells) and len(table.rows) > 1:
        first._tr.getparent().remove(first._tr)


def section_break(paragraph, landscape):
    """Ends a section at this paragraph; the section takes the given orientation."""
    p_pr = paragraph._p.get_or_add_pPr()
    sect = OxmlElement("w:sectPr")
    size = OxmlElement("w:pgSz")
    w, h = (15840, 12240) if landscape else (12240, 15840)
    size.set(qn("w:w"), str(w))
    size.set(qn("w:h"), str(h))
    if landscape:
        size.set(qn("w:orient"), "landscape")
    sect.append(size)
    mar = OxmlElement("w:pgMar")
    for side in ("top", "right", "bottom", "left"):
        mar.set(qn(f"w:{side}"), "1152")
    for side in ("header", "footer", "gutter"):
        mar.set(qn(f"w:{side}"), "0" if side == "gutter" else "720")
    sect.append(mar)
    p_pr.append(sect)


def landscape_wide_images(doc):
    """Puts diagrams tagged "landscape" (alt text) on landscape pages with their heading."""
    paras = doc.paragraphs
    blocks = []
    for i, para in enumerate(paras):
        inline = para._p.find(".//" + qn("wp:inline"))
        if inline is None or "landscape" not in (inline.find(qn("wp:docPr")).get("descr") or ""):
            continue
        ext = inline.find(qn("wp:extent"))
        w, h = int(ext.get("cx")), int(ext.get("cy"))
        scale = min(LAND_W / w, LAND_H / h)
        for e in [ext, *para._p.findall(".//" + qn("a:ext"))]:
            e.set("cx", str(int(w * scale)))
            e.set("cy", str(int(h * scale)))
        start = i - 1 if i > 0 and paras[i - 1].style.name.startswith("Heading") else i
        end = i + 1 if i + 1 < len(paras) and paras[i + 1].text.startswith("Source") else i
        if blocks and start == blocks[-1][1] + 1:
            blocks[-1][1] = end  # adjacent landscape diagrams share one landscape section
        else:
            blocks.append([start, end])
    for start, end in blocks:
        if start > 0:
            section_break(paras[start - 1], landscape=False)
        section_break(paras[end], landscape=True)


def main(path):
    doc = Document(path)

    for section in doc.sections:
        section.page_width, section.page_height = Inches(8.5), Inches(11)
        for side in ("left_margin", "right_margin", "top_margin", "bottom_margin"):
            setattr(section, side, Inches(0.8))

    styles = doc.styles
    normal = styles["Normal"]
    normal.font.name = "Calibri"
    normal.font.size = Pt(11)
    for name, size in (("Title", 26), ("Heading 1", 18), ("Heading 2", 14), ("Heading 3", 12)):
        if name in styles:
            st = styles[name]
            st.font.name = "Calibri"
            st.font.size = Pt(size)
            st.font.bold = True
            st.font.color.rgb = NAVY
            st.paragraph_format.space_before = Pt(14 if name != "Heading 3" else 10)
            st.paragraph_format.space_after = Pt(6)
            st.paragraph_format.keep_with_next = True
    for name in ("Source Code", "Verbatim Char"):
        if name in styles:
            styles[name].font.name = "Consolas"
            styles[name].font.size = Pt(9)

    for table in doc.tables:
        drop_empty_header(table)
        full_width(table)
        fit_columns(table)
        table.alignment = WD_TABLE_ALIGNMENT.CENTER
        set_table_borders(table)
        for r, row in enumerate(table.rows):
            for cell in row.cells:
                if r == 0:
                    set_cell_fill(cell, HEADER_FILL)
                elif r % 2 == 0:
                    set_cell_fill(cell, STRIPE_FILL)
                for para in cell.paragraphs:
                    para.paragraph_format.space_after = Pt(2)
                    for run in para.runs:
                        run.font.size = Pt(9.5)
                        if r == 0:
                            run.font.bold = True
                            run.font.color.rgb = RGBColor(0xFF, 0xFF, 0xFF)
        repeat_header(table.rows[0])

    for shape in doc.inline_shapes:
        w, h = shape.width, shape.height
        scale = min(1.0, MAX_W / w, MAX_H / h)
        shape.width, shape.height = Emu(int(w * scale)), Emu(int(h * scale))

    landscape_wide_images(doc)
    doc.save(path)


if __name__ == "__main__":
    main(sys.argv[1])
