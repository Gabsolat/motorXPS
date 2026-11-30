FROM swipl:9.2.9
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-pip && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt .
RUN pip3 install --no-cache-dir --break-system-packages -r requirements.txt
COPY . .
CMD ["sh","-c","gunicorn -b 0.0.0.0:${PORT:-10000} app:app --timeout 120 --workers 2"]
