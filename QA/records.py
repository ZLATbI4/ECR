"""Allocate stable IDs and validate ECR's Markdown QA records. Python 3.9+."""
import argparse
from datetime import date
from pathlib import Path
import re
import sys
from urllib.parse import unquote

QA = Path(__file__).resolve().parent
ROOT = QA.parent
CATEGORIES = ("functional", "interactions", "accessibility", "performance", "integrations")
TYPES = {"TC":"TestCases", "BUG":"Bugs"}
HEADERS = {
    "TC": ("Preconditions", "Steps and expected results", "Verification"),
    "BUG": ("Environment", "Severity", "Reproduction", "Expected", "Observed", "Evidence", "Regression")
}
STATUS = ("Pass", "Fail", "Blocked", "Not run")
LOCAL_PATHS = (QA/"Runs", QA/"Exploration", ROOT/"docs/plan.md", ROOT/"docs/local",
               ROOT/"docs/research", ROOT/".agents/local", ROOT/".build", ROOT/".codex",
               ROOT/"research", ROOT/"logs", ROOT/"captures", ROOT/"Behavior.md")


def is_local(path):
    return any(path == local or local in path.parents for local in LOCAL_PATHS)


def fail(message):
    sys.exit(str(message))


def entries():
    records = {}
    for folder,kind in (("TestCases","TC"), ("Bugs","BUG"), ("Closed","BUG")):
        for p in sorted((QA/folder).rglob("*.md")):
            if p == QA/folder/"README.md":
                continue
            if p.parent.parent != QA/folder or p.parent.name not in CATEGORIES:
                fail(f"Unexpected record location {p}")
            if not re.fullmatch(kind + r"-\d{4}",p.stem) or p.stem in records:
                fail(f"Invalid or duplicate ID {p}")
            records[p.stem] = p
    return records


def next_id(kind, records):
    return max([0]+[int(k[-4:]) for k in records if k.startswith(kind+"-")])+1


def section(text, title):
    match = re.search(r"^## "+re.escape(title)+r"\n(.*?)(?=^## |\Z)",text,re.M|re.S)
    return match[1].strip() if match else ""


def prepend_entry(text, heading, entry):
    before, marker, after = text.partition(f"## {heading}\n")
    if not marker:
        fail(f"Missing index heading {heading}")
    return before + marker + "\n" + entry + "\n" + after.lstrip("\n")


def check():
    records = entries()
    index = (QA/"README.md").read_text()
    requirements = (ROOT/"docs/requirements.md").read_text()
    for kind in TYPES:
        n = next_id(kind,records)
        if f"Next available {kind} is {kind}-{n:04d}." not in index:
            fail(f"Stale {kind} counter, expected {n:04d}")
        for i in range(1,n):
            if f"{kind}-{i:04d}" not in records:
                fail(f"Missing allocated {kind}-{i:04d}")
    for name,p in records.items():
        body = p.read_text()
        kind = name.split("-")[0]
        if not body.startswith("# "+name+" ") or "TODO" in body:
            fail(f"Wrong heading or incomplete draft in {p}")
        for h in HEADERS[kind]:
            if not section(body,h):
                fail(f"Missing {h} in {p}")
        if kind=="TC":
            if not re.search(r"^Requirement .*docs/requirements.md#[\w-]+",body,re.M):
                fail(f"Missing requirement in {p}")
            if str(p.relative_to(ROOT)) not in requirements:
                fail(f"Case missing from requirements map {name}")
            if not re.match(r"^(Pass|Fail|Blocked|Not run)\b",section(body,"Verification")):
                fail(f"Unknown verification state in {p}")
        else:
            case = re.search(r"\[(TC-\d{4})\]\(([^)]+)\)",section(body,"Regression"))
            if not case or (p.parent/case[2]).resolve() != records.get(case[1]):
                fail(f"Invalid regression link in {p}")
            if p.parent.parent.name=="Closed":
                if not section(body,"Fix verification").startswith("Pass") or name not in section(index,"Closed regressions"):
                    fail(f"Closed issue without passing evidence or index entry {name}")
            elif name not in section(index,"Open defects"):
                fail(f"Unlisted open issue {name}")

    docs = [p for p in ROOT.glob("*.md") if not is_local(p)]
    for folder in (QA, ROOT/"docs", ROOT/".agents"):
        docs.extend(p for p in folder.rglob("*.md") if not is_local(p))
    for p in docs:
        body = p.read_text()
        links = re.findall(r"\]\(([^)]+)\)", body)
        links.extend(re.findall(r"""<(?:a|img)\b[^>]*?\b(?:href|src)=["']([^"']+)["']""", body, re.I))
        for link in links:
            if '://' in link or link.startswith("mailto:"):
                continue
            file,_,anchor = unquote(link).partition("#")
            dest=(p.parent/file).resolve() if file else p
            if is_local(dest):
                fail(f"{p} links to private evidence {link}")
            if ROOT not in dest.parents or not dest.exists():
                fail(f"{p} broken link {link}")
            if anchor:
                headings = re.findall(r"^#+ (.+)$",dest.read_text(),re.M)
                if anchor not in [re.sub(r"[^\w -]","",h.lower()).replace(" ","-") for h in headings]:
                    fail(f"{p} broken anchor {link}")
    context=(ROOT/".agents/qa-project-context.md").read_text()
    for title in ("Product","Tech Stack","Test Stack","CI/CD","Environments","Quality Goals","Risk Areas","Team","Conventions"):
        if not section(context,title):
            fail(f"Missing context section {title}")
    for skill in (ROOT/".agents/skills").glob("*/SKILL.md"):
        if not skill.read_text().startswith("---\nname: "+skill.parent.name+"\ndescription: "):
            fail(f"Invalid skill metadata {skill}")
    print(f"Records valid · {next_id('TC',records)-1} cases · {next_id('BUG',records)-1} defects including closed · {len(docs)} documents")


def create(args):
    records=entries()
    kind="TC" if args.command=="case" else "BUG"
    n=next_id(kind,records)
    if n>9999 or not args.title.strip() or "\n" in args.title:
        fail("Invalid title or exhausted IDs")
    name=f"{kind}-{n:04d}"
    target=QA/TYPES[kind]/args.category/(name+".md")
    index=QA/"README.md"
    text=index.read_text()
    counter=f"Next available {kind} is {name}."
    if text.count(counter)!=1:
        fail("Counter mismatch. Check records first.")
    template=(QA/"Templates"/(kind+".md")).read_text().replace("ID TITLE",name+" "+args.title)
    if kind=="BUG":
        case=records.get(args.case)
        if not case or not args.case.startswith("TC-"):
            fail("Supply an existing TC-XXXX with --case")
        template=template.replace("CASE_LINK",f"[{args.case}](../../{case.relative_to(QA)})")
        text=prepend_entry(text, "Open defects", f"- [{name}]({target.relative_to(QA)}) {args.title}")
    target.parent.mkdir(parents=True,exist_ok=True)
    with target.open("x") as f:
        f.write(template)
    index.write_text(text.replace(counter,f"Next available {kind} is {kind}-{n+1:04d}."))
    print(f"Draft {target.relative_to(ROOT)}. Complete TODO fields and update docs/requirements.md before checking.")


def close(args):
    check()
    records=entries()
    p=records.get(args.bug)
    if not p or p.parent.parent!=QA/"Bugs":
        fail("Expected an open BUG-XXXX")
    body=p.read_text()
    case=records[re.search(r"TC-\d{4}",section(body,"Regression"))[0]]
    if not section(case.read_text(),"Verification").startswith("Pass"):
        fail("Retest the regression and put its latest Pass first")
    if not args.evidence.strip() or "\n" in args.evidence:
        fail("Provide the matching build, environment and evidence")
    target=QA/"Closed"/p.parent.name/p.name
    index=QA/"README.md"
    text=index.read_text()
    line=f"- [{p.stem}]({p.relative_to(QA)}) "
    if text.count(line)!=1 or target.exists():
        fail("Expected exactly one open entry and no existing archive")
    text="\n".join(t for t in text.split("\n") if not t.startswith(line))
    title=body.splitlines()[0].removeprefix(f"# {p.stem} ")
    text=prepend_entry(text, "Closed regressions",
                       f"- [{p.stem}]({target.relative_to(QA)}) · [{case.stem}]({case.relative_to(QA)}) · {title}")
    target.parent.mkdir(parents=True,exist_ok=True)
    p.rename(target)
    target.write_text(body.rstrip()+"\n\n## Fix verification\n\nPass · "+str(date.today())+" · "+args.evidence+"\n")
    index.write_text(text)
    check()


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    commands=parser.add_subparsers(dest="command",required=True)
    commands.add_parser("check")
    for command in ("case","bug"):
        sub=commands.add_parser(command)
        sub.add_argument("category",choices=CATEGORIES)
        sub.add_argument("title")
        if command=="bug":
            sub.add_argument("--case",required=True)
    sub=commands.add_parser("close")
    sub.add_argument("bug")
    sub.add_argument("--evidence",required=True)
    args=parser.parse_args()
    if args.command=="check": check()
    elif args.command=="close": close(args)
    else: create(args)
