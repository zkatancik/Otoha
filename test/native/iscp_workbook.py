"""Read the MAIN command matrices in the pinned Onkyo and Pioneer ISCP workbooks."""
import re
import xml.etree.ElementTree as ET
import zipfile


def main_commands(path, models):
    # Both pinned workbooks place CMND(MAIN) on sheet 5. The other sheets
    # describe different zones or commands forwarded to different components.
    with zipfile.ZipFile(path) as book:
        sheets = ET.fromstring(book.read("xl/workbook.xml")).findall(".//{*}sheet")
        assert sheets[4].get("name") == "CMND(MAIN)", path
        strings = ["".join(t.text or "" for t in item.iterfind(".//{*}t"))
                   for item in ET.fromstring(book.read("xl/sharedStrings.xml"))]
        rows = ET.fromstring(book.read("xl/worksheets/sheet5.xml")).findall(".//{*}row")

    def cells(row):
        values = {}
        for cell in row.iterfind("{*}c"):
            value = cell.findtext("{*}v")
            if value is not None:
                column = cell.get("r").rstrip("0123456789")
                values[column] = strings[int(value)] if cell.get("t") == "s" else value
        return values

    headers = cells(rows[1])
    assert headers.get("A") == "Code" and headers.get("B") == "Means", path
    # Match full model names. Shared columns name several receivers on separate lines.
    columns = {model: col for col, header in headers.items() for model in header.splitlines() if model in models}
    matrix = {model: {} for model in columns}
    prefix = None
    for row in rows[2:]:
        values = cells(row)
        code = values.get("A", "").replace("“", '"').replace("”", '"').strip()
        if "B" not in values:
            heading = re.match(r'^"(PWR|MVL|AMT|SLI)"\s*-', code)
            prefix = heading[1] if heading else None
            continue
        parameter = re.fullmatch(r'"([A-Z0-9]+)"', code)
        if prefix and parameter:
            for model, column in columns.items():
                if column in values:
                    matrix[model][prefix + parameter[1]] = values[column].strip()
    return matrix
