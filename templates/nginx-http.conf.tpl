server {
    listen 80;
    server_name @@DOMAIN@@;

    location /.well-known/acme-challenge/ { root /var/www/@@DOMAIN@@; }
    location / { return 404; }
}
