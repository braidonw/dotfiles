#!/usr/bin/env python3
"""Open GitHub's prefilled new-PR page for each PR file, in the order given."""

import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import quote, urlencode

# GitHub rejects request lines much past 8 KB
MAX_URL_CHARS = 8000

REPO_DEFAULTS = {"supersimplesuper/code": {"assignees": "braidonw"}}


def parse(path):
    text = Path(path).read_text()
    if not text.startswith("---\n"):
        sys.exit(f"{path}: missing front matter")
    header, body = text[4:].split("\n---\n", 1)
    fields = dict(line.split(": ", 1) for line in header.splitlines() if line.strip())
    for key in ("branch", "base", "title"):
        if not fields.get(key):
            sys.exit(f"{path}: front matter needs {key}")
    return fields, body.strip() + "\n"


def repo_slug():
    url = subprocess.run(
        ["git", "remote", "get-url", "origin"], capture_output=True, text=True, check=True
    ).stdout.strip()
    slug = url.split("github.com", 1)[1].lstrip(":/")
    return slug.removesuffix(".git")


def main(paths):
    if not paths:
        sys.exit("usage: open_pr_tabs.py <pr-file>... (bottom of the stack first)")
    slug = repo_slug()
    base_url = f"https://github.com/{slug}/compare/"
    defaults = REPO_DEFAULTS.get(slug, {})
    prs = [parse(p) + (p,) for p in paths]
    for fields, body, path in prs:
        compare = f"{quote(fields['base'], safe='/')}...{quote(fields['branch'], safe='/')}"
        url = f"{base_url}{compare}?{urlencode({'quick_pull': 1, **defaults, 'title': fields['title'], 'body': body})}"
        if len(url) > MAX_URL_CHARS:
            url = f"{base_url}{compare}?{urlencode({'quick_pull': 1, **defaults, 'title': fields['title']})}"
            print(f"title only, body too long: {fields['branch']} <- {path}")
        else:
            print(f"opened: {fields['branch']} -> {fields['base']}")
        subprocess.run(["open", url], check=True)
        time.sleep(0.5)


if __name__ == "__main__":
    main(sys.argv[1:])
