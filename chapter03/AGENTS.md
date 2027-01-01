# Agent guide: chapter 3 examples (Git, GitHub flow, GitHub Actions)

You are a coding agent asked to run, explain or change the chapter 3 examples. Humans: see [README.md](README.md).

## What this is

- `dockerfile`, `requirements.txt`, `app.py`: copies of `../chapter02/Docker_Hello_World/` (the chapter reuses them).
- `.github/workflows/docker-image.yml`: the chapter's GitHub Actions workflow (builds the image on push/PR to `main`).
  It is a sample for the reader's own repository; it never runs here (not at the repository root).
- `run.sh`: the steps that run locally: a Git init/status/add/commit/clone loop in `.work/`, `actionlint` of the
  workflow, and the workflow's `docker build` line followed by `docker run` and `curl`.

## Run order

```bash
./doctor.sh          # FAIL blocks; WARN only matters for the part it names; --json available
./run.sh             # all parts, about 30 s with a cached base image
./run.sh git|workflow|build|clean
```

Expected: `Add the README file.` in the log, `actionlint: no findings`, `Hello, World!` and `Hello, GitOps`.

## Rules

- Needs a human: creating a GitHub repository, pull requests, merging and watching Actions runs (GitHub account).
  Don't create repositories or push anywhere on your own; the README lists the commands for the human.
- Never change the user's global Git config. `run.sh` passes the demo identity with `git -c`.
- Keep `dockerfile`, `requirements.txt`, `app.py` equal to `../chapter02/Docker_Hello_World/` (`./doctor.sh` checks it).
  Change them in chapter 2 and copy them here.
- `run.sh build` reads the `run: docker build ...` line from the workflow and only swaps the image name to `ch03-image`.
  Keep that line a single `docker build` command.
- Only remove containers and images named `ch03-*`. Port 18300 on 127.0.0.1 (`CH03_PORT` to change).
- Scripts must work with macOS Bash 3.2.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `port is already allocated` | Another process uses 18300: `CH03_PORT=18301 ./run.sh build` |
| `curl: (7) Failed to connect` | The container exited: `KEEP=1 ./run.sh build`, then `docker logs ch03-hello` |
| `python: can't open file '/usr/src/app/app.py'` when running an image built on GitHub | The reader's repository has only `dockerfile` and `requirements.txt` (as in the book). The build passes; add `app.py` to run it |
