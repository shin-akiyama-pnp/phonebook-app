FROM python:3.12-slim

WORKDIR /app

# 1) ca-certificates を入れて公式CAを最新化
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# 2) 会社のCAを追加
COPY gw1.pnp.co.jp.crt /usr/local/share/ca-certificates/gw1.pnp.co.jp.crt
RUN update-ca-certificates

# 3) pip/requests が参照する証明書パスを明示
ENV SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
ENV REQUESTS_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt

# 依存インストール
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# アプリ本体
COPY . .
EXPOSE 8000
ENV PYTHONUNBUFFERED=1
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
