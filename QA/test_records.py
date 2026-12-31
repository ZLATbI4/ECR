"""Verify the report lifecycle against a disposable copy of the documentation."""
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from records import is_local

root = Path(__file__).resolve().parents[1]

with tempfile.TemporaryDirectory() as tmp:
    project = Path(tmp)/"fixture"
    project.mkdir()
    for path in root.iterdir():
        if path.name in (".agents", ".github", "QA", "docs"):
            shutil.copytree(path, project/path.name,
                            ignore=lambda folder, names: [n for n in names if is_local(Path(folder)/n)])
        elif path.name in ("Sources", "Tests", "Scripts", "Helper"):
            for item in (path, *path.rglob("*")):
                copy = project/item.relative_to(root)
                if item.is_dir():
                    copy.mkdir(exist_ok=True, parents=True)
                else:
                    copy.touch()
        elif path.name in (".gitignore","AGENTS.md","README.md","LICENSE","PRIVACY.md",
                            "Package.swift","build.sh","test.sh","qa.sh"):
            shutil.copy2(path, project/path.name)

    def run(*args, fails=""):
        proc = subprocess.run([sys.executable, "QA/records.py", *args], cwd=project,
                              text=True, capture_output=True)
        if (fails and (not proc.returncode or fails not in proc.stderr)) or (not fails and proc.returncode):
            sys.exit(f"Unexpected result for {args}: {proc.stdout} {proc.stderr}")
        return proc.stdout

    run("check")
    # Private files can exist on the author's Mac and be absent in a fresh clone.
    readme = project/"README.md"
    original = readme.read_text()
    notes = {"QA/Runs/session.md", "QA/Exploration/session.md", "docs/plan.md",
             "docs/local/task.md", ".agents/local/notes.md"}
    for name in sorted(notes):
        private = project/name
        private.parent.mkdir(parents=True, exist_ok=True)
        private.write_text("[Local draft](missing.md)\n")
        run("check")
        readme.write_text(original+f"\n[Private]({name})\n")
        run("check", fails="links to private evidence")
        readme.write_text(original)
    readme.write_text(original+'\n<img src=".build/inspection/local.png">\n')
    run("check", fails="links to private evidence")
    readme.write_text(original+'\n<a href="#missing-section">Missing</a>\n')
    run("check", fails="broken anchor")
    readme.write_text(original)

    # Exercise the repository's own ignore rules without reading personal Git excludes.
    subprocess.run(["git", "init", "-q", "--template="], cwd=project, check=True)
    selected = set(subprocess.check_output(
        ["git", "-c", "core.excludesFile=/dev/null", "ls-files", "--others", "--exclude-standard"],
        cwd=project, text=True).splitlines())
    required = {"AGENTS.md", ".agents/qa-project-context.md", "docs/requirements.md",
                "qa.sh", "QA/README.md", "QA/records.py", "QA/Templates/TC.md"}
    required.update(str(p.relative_to(project)) for p in (project/".agents/skills").glob("*/SKILL.md"))
    if notes & selected or required - selected:
        sys.exit(f"Unexpected Git selection: private {notes & selected}, missing {required - selected}")

    run("bug", "interactions", "Fixture", "--case", "TC-0000", fails="existing TC")
    draft = run("case", "interactions", "Temporary regression")
    case = project/re.search(r"Draft (.+?\.md)", draft)[1]
    case.write_text(case.read_text().replace("TODO link", "[Fixture](../../../docs/requirements.md#menu-actions)")
                    .replace("TODO", "Fixture"))
    run("check", fails="missing from requirements")
    with (project/"docs/requirements.md").open("a") as f:
        f.write(f"\n[{case.stem}](../{case.relative_to(project)})\n")
    draft = run("bug", "interactions", "Temporary issue", "--case", case.stem)
    bug = project/re.search(r"Draft (.+?\.md)", draft)[1]
    run("check", fails="incomplete draft")
    bug.write_text(bug.read_text().replace("TODO", "Fixture"))
    run("close", bug.stem, "--evidence", "Test run", fails="Retest")
    case.write_text(case.read_text().replace("Not run.", "Pass · test fixture."))
    run("close", bug.stem, "--evidence", "Test run")
    if bug.exists() or not (project/"QA/Closed/interactions"/bug.name).is_file():
        sys.exit("Issue was not archived")
    closed = (project/"QA/README.md").read_text().partition("## Closed regressions")[2]
    if not any(bug.stem in line and case.stem in line and "Temporary issue" in line
               for line in closed.splitlines()):
        sys.exit("Closed index must preserve the defect title and regression link")
    run("check")
    case.write_text(case.read_text()+"\n[Missing](missing.md)\n")
    run("check", fails="broken link")
    print("Report lifecycle and negative checks passed")
