# Chapter 3 examples

Companion files for chapter 3, "Version Control and Integration with Git and GitHub". The book
explains Git, the GitHub flow and a first GitHub Actions workflow; this folder holds the files you
put into your own GitHub repository and a script for the steps that run locally. If something here
differs from the printed book, the repository is the newer state.

## Book section → example

| Book section | Here | Local script |
|---|---|---|
| Installing Git (`git version`) | – | `./doctor.sh` |
| Creating and cloning a Git repository | `git init` in `.work/Chapter_3`, then a local `git clone` of it | `./run.sh git` |
| A basic Git commit-status-push loop | `git status` / `add` / `commit` with a README | `./run.sh git` |
| GitHub flow: add commits (Dockerfile, requirements) | [`dockerfile`](dockerfile), [`requirements.txt`](requirements.txt) (the chapter 2 files) | – (GitHub UI, see below) |
| Integrating GitOps and GitHub (Actions) | [`.github/workflows/docker-image.yml`](.github/workflows/docker-image.yml) | `./run.sh workflow`, `./run.sh build` |

`app.py` is optional for the chapter: the workflow only builds the image, and the build works with
`dockerfile` and `requirements.txt` alone. Add `app.py` as well if you want the image to run.

## Run the local parts

Requires Git, Docker and curl; `actionlint` is optional. Run from this folder:

```bash
cd chapter03
./doctor.sh          # preflight; --json for agents
./run.sh             # git + workflow + build
./run.sh git         # git init, status, add, commit, clone in .work/ (your global Git config is not touched)
./run.sh workflow    # actionlint the workflow file
./run.sh build       # the workflow's `docker build` line, then docker run and curl on 127.0.0.1:18300
./run.sh clean       # remove .work/, the ch03-hello container and the ch03-image images
```

Expected output (abridged):

```text
==> git status / add / commit
?? README
A  README
3983b70 Add the README file.
==> lint .github/workflows/docker-image.yml
    ok actionlint: no findings
==> docker build . --file dockerfile --tag "ch03-image:$(date +%s)"   (the workflow's build step)
    GET /             -> Hello, World!
    GET /name/GitOps  -> Hello, GitOps
```

## The GitHub steps

These need a GitHub account, and you do them yourself in the web UI as the book shows. The
GitHub CLI equivalent, run inside a new empty repository of your own:

```bash
git switch -c features/docker-file-and-ci
cp <path-to>/chapter03/dockerfile <path-to>/chapter03/requirements.txt .   # app.py optional
git add . && git commit -m "Create dockerfile" && git push -u origin HEAD
gh pr create --base main --fill
gh pr merge --merge --delete-branch

git switch main && git pull
mkdir -p .github/workflows && cp <path-to>/chapter03/.github/workflows/docker-image.yml .github/workflows/
git add .github && git commit -m "Add Docker image CI" && git push
gh run watch                                 # the "Create Docker Image CI" run
```

GitHub runs workflows only from `.github/workflows/` at the root of a repository, so the
workflow in this folder never runs in the book's repository itself.

## Notes

- The workflow uses `actions/checkout@v7` (current major on 1 January 2027). Check the
  marketplace for newer majors from time to time.
- The image tag is quoted (`"my-image-name:$(date +%s)"`) so `actionlint`/shellcheck stay quiet.
- `dockerfile`, `requirements.txt` and `app.py` are copies of `../chapter02/Docker_Hello_World/`.
  `./doctor.sh` warns if they drift apart.

## Files

| File | Purpose |
|---|---|
| `dockerfile`, `requirements.txt` | the files the GitHub flow adds to your repository |
| `app.py` | the Flask app from chapter 2, so the built image also runs (optional) |
| `.github/workflows/docker-image.yml` | the GitHub Actions workflow from the chapter |
| `.dockerignore` | local builds copy only `app.py` and `requirements.txt` into the image |
| `run.sh`, `doctor.sh` | local steps, preflight |
| `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `llms.txt` | entry points for coding agents |

Tested on macOS (arm64) with Git 2.54, Docker 29 and actionlint 1.7 on 1 January 2027.
