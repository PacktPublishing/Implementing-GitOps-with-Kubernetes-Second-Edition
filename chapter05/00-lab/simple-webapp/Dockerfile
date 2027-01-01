# simple-webapp for the chapter 5 lab. Pure Python, no packages to install, so it
# builds on any architecture the base image supports (amd64, arm64, ...).
ARG BASE_IMAGE=python:3.13-slim
FROM ${BASE_IMAGE}
ARG VERSION=dev
ENV APP_VERSION=${VERSION} PYTHONUNBUFFERED=1
WORKDIR /app
COPY app.py .
# A numeric user, so Pod Security "restricted" (runAsNonRoot) accepts the image.
USER 1000:1000
EXPOSE 8080
CMD ["python", "/app/app.py"]
