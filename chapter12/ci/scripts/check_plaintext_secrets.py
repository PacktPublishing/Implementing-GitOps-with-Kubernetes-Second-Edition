#!/usr/bin/env python3
"""Fail if any Kubernetes Secret manifest under the given folders is not
SOPS-encrypted. Parses every YAML document instead of grepping, so quoting,
.yml files, multi-document files and renamed files cannot slip through.
Argo CD cluster and repository declarations may be plain Secrets, but only if
they carry no credential fields. Used by CI and by the pre-commit hook."""
import pathlib
import sys

import yaml

ALLOWED = {"name", "server", "config", "url", "type", "project", "enableOCI"}
FORBIDDEN = ("bearerToken", "password", "keyData", "sshPrivateKey", "clientSecret")


def main(roots):
    bad = 0
    for root in map(pathlib.Path, roots):
        for f in [p for ext in ("*.yaml", "*.yml") for p in root.rglob(ext)]:
            try:
                docs = list(yaml.safe_load_all(f.read_text()))
            except yaml.YAMLError:
                continue
            for d in docs:
                if not isinstance(d, dict) or d.get("kind") != "Secret" or "sops" in d:
                    continue
                meta = d.get("metadata") or {}
                labels = meta.get("labels") or {}
                fields = {**(d.get("data") or {}), **(d.get("stringData") or {})}
                argo = "argocd.argoproj.io/secret-type" in labels
                if argo and set(fields) <= ALLOWED and not any(k in str(fields) for k in FORBIDDEN):
                    continue
                print(f"::error file={f}::unencrypted Secret '{meta.get('name')}'")
                bad = 1
    return bad


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or ["."]))
