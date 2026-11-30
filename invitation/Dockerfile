FROM alpine:3.24@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS python-base
RUN apk upgrade --no-cache && apk add --no-cache python3

FROM python-base AS dependencies
RUN apk add --no-cache py3-pip libstdc++
COPY requirements.txt .
RUN python3 -m pip install --disable-pip-version-check --no-cache-dir \
    --only-binary=:all: --target /runtime -r requirements.txt

FROM python-base AS runtime
# Pillow's musllinux wheel links against the system C++ runtime.
RUN apk add --no-cache libstdc++ \
    && addgroup -g 10001 invite \
    && adduser -D -H -u 10001 -G invite invite \
    && install -d -m 0700 -o invite -g invite /data
WORKDIR /app
COPY --from=dependencies /runtime /runtime
COPY app.py page.py guest.css guest.js cover.svg ./
ENV PYTHONPATH=/runtime PYTHONDONTWRITEBYTECODE=1 INVITATION_DB=/data/invitations.sqlite3
USER 10001:10001
ENTRYPOINT ["python3", "app.py"]
