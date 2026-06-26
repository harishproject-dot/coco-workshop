"""Parse PRD/business-requirements XLSX files into structured JSON for skill consumption."""

import argparse
import json
import sys

try:
    from openpyxl import load_workbook
except ImportError:
    sys.exit("openpyxl is required. Run via: uv run --with openpyxl python <this script>")


def parse_xlsx(path: str) -> dict:
    wb = load_workbook(path, read_only=True, data_only=True)
    sheets = []
    for ws in wb.worksheets:
        rows = []
        headers = None
        for i, row in enumerate(ws.iter_rows(values_only=True)):
            # Skip fully empty rows
            if all(cell is None or str(cell).strip() == "" for cell in row):
                continue
            values = [str(cell).strip() if cell is not None else "" for cell in row]
            if headers is None:
                headers = values
            else:
                rows.append(dict(zip(headers, values)))
        sheets.append({"name": ws.title, "headers": headers or [], "rows": rows})
    wb.close()
    return {"file": path, "sheets": sheets}


def main():
    parser = argparse.ArgumentParser(description="Parse XLSX PRD into JSON")
    parser.add_argument("--file", required=True, help="Path to the XLSX file")
    args = parser.parse_args()

    try:
        result = parse_xlsx(args.file)
    except FileNotFoundError:
        sys.exit(f"File not found: {args.file}")
    except Exception as e:
        sys.exit(f"Error reading XLSX: {e}")

    json.dump(result, sys.stdout, indent=2, default=str)


if __name__ == "__main__":
    main()
