# Osaid File cloud server — Docker
# البناء من جذر الريبو:  docker build -f server/Dockerfile -t osaid-cloud .
# التشغيل:          docker run -p 8765:8765 -e OSAID_API_KEY=... osaid-cloud
FROM python:3.12-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY server/requirements.txt ./requirements.txt
RUN pip install --no-cache-dir -r requirements.txt
COPY server/server.py ./server.py

ENV HOST=0.0.0.0
ENV PORT=8765
EXPOSE 8765

CMD ["python", "server.py"]
