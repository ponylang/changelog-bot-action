FROM alpine:3.24
RUN apk add --no-cache git openssl python3
COPY tests/integration.py /integration.py
ENTRYPOINT ["sh", "-ec", "openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout /tmp/key -out /tmp/cert -subj /CN=api.github.com -addext subjectAltName=DNS:api.github.com,DNS:github.com -days 1 && exec python3 /integration.py"]
