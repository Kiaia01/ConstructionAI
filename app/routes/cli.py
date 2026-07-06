from __future__ import annotations

import argparse
from pathlib import Path

from app.config import load_settings
from app.services.storage_service import LocalStorageService
from app.services.window_validation_service import WindowValidationService


def analyze_command(args: argparse.Namespace) -> None:
    settings = load_settings()
    storage = LocalStorageService(settings)
    company = storage.default_company()
    project = storage.create_project(company, args.project_name or args.project_id or "Default Project")
    if args.project_id:
        project = type(project)(company_id=project.company_id, project_id=args.project_id, name=project.name)

    document = storage.store_upload(company, project, Path(args.pdf))
    run = storage.create_review_run(document, args.review_name or Path(args.pdf).stem, args.analysis_prompt or "")
    run_dir = storage.run_dir(run)

    report_path = WindowValidationService(settings).analyze(document, run, run_dir)
    print(f"Window validation report: {report_path}")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Construction AI POC")
    subparsers = parser.add_subparsers(dest="command", required=True)

    analyze = subparsers.add_parser("analyze", help="Analyze a blueprint PDF for Window Schedule Validation")
    analyze.add_argument("pdf", help="Path to the blueprint PDF")
    analyze.add_argument("--project-id", default="", help="Project ID to associate with this run")
    analyze.add_argument("--project-name", default="", help="Project name to associate with this run")
    analyze.add_argument("--review-name", default="", help="Human-friendly review run name")
    analyze.add_argument("--analysis-prompt", default="", help="Future guidance for AI plan analysis")
    analyze.set_defaults(func=analyze_command)
    return parser


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
