# One image for all five services: gateway, orders, customers, catalog, inventory.
# The APP_SERVICE environment variable (set in each Kubernetes Deployment) picks which one runs.
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8080 \
    DB_SSLROOTCERT=/etc/ssl/rds/global-bundle.pem

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Amazon RDS certificate bundle, so the services can check the database's certificate (sslmode=verify-full)
ADD https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem /etc/ssl/rds/global-bundle.pem
RUN chmod 0644 /etc/ssl/rds/global-bundle.pem

COPY bankapp ./bankapp

# Run as an unprivileged user
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app
USER 10001
EXPOSE 8080
CMD ["python", "-m", "bankapp.server"]
