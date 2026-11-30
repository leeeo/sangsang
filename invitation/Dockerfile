FROM python:3.13-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --only-binary=:all: -r requirements.txt \
    && useradd --uid 10001 --no-create-home invite \
    && install -d -m 0700 -o invite /data
COPY app.py page.py guest.css guest.js cover.svg ./
ENV PYTHONDONTWRITEBYTECODE=1 INVITATION_DB=/data/invitations.sqlite3
USER 10001:10001
ENTRYPOINT ["python", "app.py"]
