from pathlib import Path
import fitz  # PyMuPDF


PDF_PATH = Path("sample_blueprint.pdf")
OUTPUT_DIR = Path("converted_pages")
DPI = 300


def convert_pdf_to_png(pdf_path: Path, output_dir: Path, dpi: int = 300) -> None:
    output_dir.mkdir(parents=True, exist_ok=True)

    doc = fitz.open(pdf_path)

    for page_number, page in enumerate(doc, start=1):
        pix = page.get_pixmap(dpi=dpi)
        output_path = output_dir / f"page_{page_number}.png"
        pix.save(output_path)
        print(f"Saved: {output_path}")


if __name__ == "__main__":
    convert_pdf_to_png(PDF_PATH, OUTPUT_DIR, DPI)