# simple-webapp (lab image)

A tiny web page for the chapter 5 examples: it shows its version, a background colour and the
subscription tier. `00-lab/up.sh` builds it and pushes it to the lab registry `ch05-registry`, so the
examples do not depend on any external image account.

| Setting | Source |
|---|---|
| Version | build argument `VERSION` (the image tag) |
| Background colour | `UI_X_COLOR`, fallback `APP_COLOR`, default `white` |
| Subscription tier | `SUBSCRIPTION_TIER` |
| Port | `PORT`, default 8080. `/` is the page, `/api` returns JSON, `/healthz` returns `ok` |

Tags built by the lab (`SIMPLE_WEBAPP_TAGS` in `../versions.env`): `1.0.1-stable`, `1.1.5-new-ui`,
`1.1.4-feature-login`. They are the same code with a different version string, like the release tags
in the book.

Build it yourself:

```bash
docker build --build-arg VERSION=1.0.1-stable -t localhost:18550/simple-webapp:1.0.1-stable .
docker run --rm -p 127.0.0.1:8080:8080 -e UI_X_COLOR=aqua localhost:18550/simple-webapp:1.0.1-stable
```

The image runs as user 1000 and needs no writable file system.
