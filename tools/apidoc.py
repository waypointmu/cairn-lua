#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Generates the API reference from the LDoc-style comments in src/*.lua.
#
# Writes docs/api/<module>.md for each module with public names, and docs/api/README.md.
# A doc block is a run of lines starting with `---` directly above a declaration. Public names
# are: module functions `function M.name(`, namespace members `function M.ns.name(`, public
# classes (`local Name = core.class(...)` that M re-exports as `M.Name = Name`) and their methods
# `function Name:method(`, property accessors `Name._getters.prop = function` and
# `Name._setters.prop = function`, and module values `M.NAME = <expression>`. A name starting
# with `_` is private and is left out. Tags it reads:
#   @param name text    one per parameter
#   @return text        what it returns
#   @raise text         the error codes it can raise
#   @usage              a usage example, the code lines that follow it
#   @degrades text      what it draws instead when the host lacks the native form
#   @field name text    a field of a value table
#   @internal           shared between modules, not public; left out of the reference
# Undocumented public names are reported and fail the run with --strict.
#
# Usage: python3 tools/apidoc.py [--strict]
import glob
import os
import re
import sys

SRC, OUT = "src", "docs/api"
TAG = re.compile(r"^@(\w+)\s?(.*)$")
FUNC_MODULE = re.compile(r"^function M\.(\w+)\s*\(")
FUNC_NS = re.compile(r"^function M\.(\w+)\.(\w+)\s*\(")
FUNC_METHOD = re.compile(r"^function (\w+):(\w+)\s*\(")
FUNC_NS_OTHER = re.compile(r"^function (\w+)\.(\w+)\s*\(")
CLASS = re.compile(r"^local (\w+) = core\.class\(")
ACCESSOR = re.compile(r"^(\w+)\._(getters|setters)\.(\w+) = ")
VALUE = re.compile(r"^(M|cairn)\.(\w+) = (.*)$")
ALIAS = re.compile(r"^[\w.]+$")


def parse(path):
    """Yields (kind, owner, name, doc, sig) for each declaration with its doc block (or None)."""
    lines = open(path).read().split("\n")
    pending = []
    out = []
    for raw in lines:
        line = raw.rstrip()
        if line.startswith("---"):
            pending.append(line[3:][1:] if line.startswith("--- ") else line[3:])
            continue
        doc = parse_doc(pending) if pending else None
        pending = []
        if not line or line.startswith("--") or line[0] in " \t":
            continue
        decl = None
        m = FUNC_NS.match(line)
        if m:
            decl = ("namespace", m.group(1), m.group(2))
        elif FUNC_MODULE.match(line):
            decl = ("function", "M", FUNC_MODULE.match(line).group(1))
        elif FUNC_METHOD.match(line):
            m = FUNC_METHOD.match(line)
            decl = ("method", m.group(1), m.group(2))
        elif FUNC_NS_OTHER.match(line):
            m = FUNC_NS_OTHER.match(line)
            decl = ("member", m.group(1), m.group(2))
        elif CLASS.match(line):
            decl = ("class", "M", CLASS.match(line).group(1))
        elif ACCESSOR.match(line):
            m = ACCESSOR.match(line)
            decl = ("property", m.group(1), m.group(3), m.group(2))
        elif VALUE.match(line):
            m = VALUE.match(line)
            if not ALIAS.match(m.group(3).strip()):
                decl = ("value", "M", m.group(2))
        if decl:
            out.append((decl, doc, line))
    return out


def parse_doc(block):
    summary, tags, cur = [], [], None
    for l in block:
        m = TAG.match(l)
        if m:
            cur = [m.group(1), m.group(2)]
            tags.append(cur)
        elif cur is not None:
            cur[1] += "\n" + l
        else:
            summary.append(l)
    return {"summary": "\n".join(summary).strip(), "tags": [(t, v.rstrip()) for t, v in tags]}


def render_tags(tags):
    out = []
    for name, value in tags:
        value = value.strip("\n")
        if name == "param":
            m = re.match(r"(\S+)\s*(.*)", value, re.S)
            if m:
                out.append(f"- `{m.group(1)}`: {m.group(2).strip()}")
        elif name == "field":
            m = re.match(r"(\S+)\s*(.*)", value, re.S)
            if m:
                out.append(f"- Field `{m.group(1)}`: {m.group(2).strip()}")
        elif name == "return":
            out.append(f"- Returns: {value.strip()}")
        elif name == "raise":
            out.append(f"- Raises: {value.strip()}")
        elif name == "degrades":
            out.append(f"- **Degrades:** {value.strip()}")
        elif name == "usage":
            out.append("```lua\n" + value.strip("\n") + "\n```")
        elif name == "internal":
            out.append("*Internal: not part of the public API.*")
    return out


def is_internal(doc):
    return doc is not None and any(t == "internal" for t, _ in doc["tags"])


def main():
    strict = "--strict" in sys.argv
    os.makedirs(OUT, exist_ok=True)
    index = ["# API reference", "", "Generated from the LDoc-style comments in `src/` by `tools/apidoc.py`.", ""]
    missing = []
    total_modules = 0
    for path in sorted(glob.glob(f"{SRC}/*.lua")):
        mod = os.path.splitext(os.path.basename(path))[0]
        if mod == "host":
            continue
        decls = parse(path)
        classes = {d[2] for d, _, _ in decls if d[0] == "class"}
        text = open(path).read()
        # Classes are public when M re-exports them under the same name.
        public_classes = {c for c in classes if re.search(rf"^M\.{c} = {c}$", text, re.M)}
        if mod == "init":
            public_classes = set()
        entries = []   # (name, kind, doc, sig, members)
        members_of = {}
        prop_docs = {}
        for decl, doc, sig in decls:
            kind = decl[0]
            if kind in ("function", "value", "class"):
                name = decl[2]
                if name.startswith("_"):
                    continue
                if kind == "class" and name not in public_classes:
                    continue
                if is_internal(doc):
                    continue
                if doc is None:
                    missing.append(f"{mod}.{name}")
                    continue
                if kind == "class":
                    entries.append((name, "class", doc, f"class {name}", []))
                else:
                    entries.append((name, kind, doc, sig, []))
            elif kind == "namespace":
                ns, name = decl[1], decl[2]
                if name.startswith("_") or is_internal(doc):
                    continue
                if doc is None:
                    missing.append(f"{mod}.{ns}.{name}")
                    continue
                members_of.setdefault(ns, []).append((name, "member", doc, sig))
            elif kind == "method" or kind == "member":
                owner, name = decl[1], decl[2]
                if name.startswith("_") or owner not in public_classes and kind == "method":
                    continue
                if kind == "member" and owner not in public_classes:
                    continue
                if is_internal(doc):
                    continue
                if doc is None:
                    missing.append(f"{mod}.{owner}.{name}")
                    continue
                members_of.setdefault(owner, []).append((name, "method", doc, sig))
            elif kind == "property":
                owner, name, which = decl[1], decl[2], decl[3]
                if name.startswith("_") or owner not in public_classes:
                    continue
                prop_docs.setdefault((owner, name), None)
                if doc is not None:
                    prop_docs[(owner, name)] = (doc, sig)
        for (owner, name), val in prop_docs.items():
            if val is None:
                missing.append(f"{mod}.{owner}.{name}")
                continue
            doc, sig = val
            if is_internal(doc):
                continue
            members_of.setdefault(owner, []).append((name, "property", doc, sig))
        if not entries and not members_of:
            continue
        total_modules += 1
        lines = [f"# {mod}", "", f"Source: `src/{mod}.lua`.", ""]
        for name, kind, doc, sig, _ in entries:
            lines += [f"## `{name}`", "", f"*{kind}*", ""]
            if doc["summary"]:
                lines += [doc["summary"], ""]
            lines += render_tags(doc["tags"]) + [""]
            lines += ["```lua", sig, "```", ""]
            for mname, mkind, mdoc, msig in members_of.get(name, []):
                lines += [f"### `{name}:{mname}`" if mkind == "method" else f"### `{name}.{mname}`", ""]
                if mdoc["summary"]:
                    lines += [mdoc["summary"], ""]
                lines += render_tags(mdoc["tags"]) + [""]
                lines += ["```lua", msig, "```", ""]
        for ns in sorted(members_of):
            if any(e[0] == ns for e in entries):
                continue
            lines += [f"## `{ns}`", "", "*namespace*", ""]
            for mname, mkind, mdoc, msig in members_of[ns]:
                lines += [f"### `{ns}.{mname}`", ""]
                if mdoc["summary"]:
                    lines += [mdoc["summary"], ""]
                lines += render_tags(mdoc["tags"]) + [""]
                lines += ["```lua", msig, "```", ""]
        open(f"{OUT}/{mod}.md", "w").write("\n".join(lines))
        index.append(f"- [{mod}]({mod}.md): {len(entries)} exported names")
    index += ["", f"Undocumented: {len(missing)}" + (" (run with --strict to fail)" if missing else "")]
    open(f"{OUT}/README.md", "w").write("\n".join(index) + "\n")
    print(f"api docs: {total_modules} modules; undocumented exports: {len(missing)}")
    for m in missing:
        print("  undocumented:", m)
    if strict and missing:
        sys.exit(1)


if __name__ == "__main__":
    main()
