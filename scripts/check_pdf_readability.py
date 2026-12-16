from pathlib import Path
import fitz  # PyMuPDF


PDF_PATH = Path("sample_blueprint.pdf")


def check_pdf_text(pdf_path: Path) -> None:
    doc = fitz.open(pdf_path)

    for page_number, page in enumerate(doc, start=1):
        text = page.get_text("text").strip()
        word_count = len(text.split())

        print(f"Page {page_number}")
        print(f"  Characters found: {len(text)}")
        print(f"  Words found: {word_count}")

        if word_count > 25:
            print("  Result: Likely has readable embedded text")
        else:
            print("  Result: Likely needs OCR / image analysis")


if __name__ == "__main__":
    check_pdf_text(PDF_PATH)
