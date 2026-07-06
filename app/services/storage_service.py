from __future__ import annotations

import json
import shutil
from pathlib import Path

from app.config import Settings
from app.models.core import Company, Document, Project, ReviewRun
from app.utils.ids import make_id, slugify


class LocalStorageService:
    """Local file storage organized by company, project, document, and run."""

    def __init__(self, settings: Settings) -> None:
        self.settings = settings
        self.settings.uploads_dir.mkdir(parents=True, exist_ok=True)
        self.settings.reports_dir.mkdir(parents=True, exist_ok=True)
        self.settings.temp_dir.mkdir(parents=True, exist_ok=True)

    def default_company(self) -> Company:
        return Company(company_id=self.settings.default_company_id, name=self.settings.default_company_name)

    def create_project(self, company: Company, project_name: str) -> Project:
        return Project(company_id=company.company_id, project_id=slugify(project_name), name=project_name)

    def store_upload(self, company: Company, project: Project, pdf_path: Path) -> Document:
        document_id = make_id("doc")
        document_dir = self.document_dir(company.company_id, project.project_id, document_id)
        document_dir.mkdir(parents=True, exist_ok=True)
        stored_pdf = document_dir / "original.pdf"
        shutil.copy2(pdf_path, stored_pdf)
        document = Document(
            company_id=company.company_id,
            project_id=project.project_id,
            document_id=document_id,
            original_filename=pdf_path.name,
            stored_pdf_path=stored_pdf,
        )
        self.write_json(document_dir / "document.json", document.__dict__)
        return document

    def create_review_run(self, document: Document, name: str, analysis_prompt: str = "") -> ReviewRun:
        run = ReviewRun(
            company_id=document.company_id,
            project_id=document.project_id,
            document_id=document.document_id,
            run_id=make_id("run"),
            name=name,
            analysis_prompt=analysis_prompt,
        )
        self.run_dir(run).mkdir(parents=True, exist_ok=True)
        self.write_json(self.run_dir(run) / "run.json", run.__dict__)
        return run

    def document_dir(self, company_id: str, project_id: str, document_id: str) -> Path:
        return self.settings.uploads_dir / company_id / project_id / document_id

    def run_dir(self, run: ReviewRun) -> Path:
        return self.settings.reports_dir / run.company_id / run.project_id / run.document_id / run.run_id

    @staticmethod
    def write_json(path: Path, data: dict[str, object]) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(data, indent=2, default=str), encoding="utf-8")
