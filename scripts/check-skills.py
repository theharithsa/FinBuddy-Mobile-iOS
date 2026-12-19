"""Compare the proposed merge tree with its base without running PR code."""
import json
import re
import subprocess
import sys
from pathlib import PurePosixPath


def read(rev, path):
    spec = f"{rev}:{path}"
    entry = subprocess.check_output(["git", "ls-tree", rev, "--", path])
    if not entry.startswith((b"100644 blob ", b"100755 blob ")):
        raise ValueError(f"Missing regular file: {path}")
    return subprocess.check_output(["git", "show", spec]).decode("utf-8")


def content(text):
    # Ignore front matter, whitespace, comments and Markdown formatting.
    text = re.sub(r"\A---\r?\n.*?\r?\n---\r?\n", "", text, flags=re.S)
    text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
    return re.sub(r"[\W_]+", "", text.casefold())


def documents(rev):
    catalog = json.loads(read(rev, "skills/catalog.json"))
    skills = {item["id"]: item for item in catalog["skills"]}
    if len(skills) != len(catalog["skills"]) or "service-ios" not in skills:
        raise ValueError("Missing service-ios or duplicate skill ID")
    docs = {}
    for key, item in skills.items():
        if not re.fullmatch(r"[a-z0-9-]+", key) or item["path"] != f"skills/{key}/SKILL.md":
            raise ValueError("Invalid skill path")
        text = read(rev, item["path"])
        header, sep, body = text.replace("\r\n", "\n").partition("\n---\n")
        if not sep or not header.startswith("---\n") or f"name: {key}" not in header.splitlines():
            raise ValueError("Invalid skill name or front matter")
        if not item["description"].strip() or f'description: {item["description"]}' not in header.splitlines():
            raise ValueError("Keep description and catalog in sync")
        docs[item["path"]] = content(body)
    services = {item["id"]: item for item in catalog["services"]}
    if services["ios"]["skillId"] != "service-ios":
        raise ValueError("Missing iOS skill binding")
    for service in services.values():
        key = service["skillId"]
        path = service["continuation"]
        if key not in skills or PurePosixPath(path).parent != PurePosixPath("skills", key) or not path.endswith(".md"):
            raise ValueError("Invalid handoff path")
        docs[path] = content(read(rev, path))
    if not all(docs.values()):
        raise ValueError("Empty skill or handoff")
    return docs


if __name__ == "__main__":
    base, proposed = sys.argv[1:]
    before, after = documents(base), documents(proposed)
    if not any(after.get(path) and after[path] != old for path, old in before.items()):
        sys.exit("Update skills/service-ios/SKILL.md or continuation.md with the changed behavior or verification.")
    print("Skill documentation changed and the catalog is consistent.")
