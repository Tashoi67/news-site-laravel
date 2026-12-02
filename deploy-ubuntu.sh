#!/usr/bin/env bash
# ============================================================
#  Автоматическая настройка новостного сайта на Ubuntu + nginx
#  Запускать от root (sudo):
#     sudo bash deploy-ubuntu.sh
#  Проект берётся из папки Windows (WSL) или из /root/news-site-laravel
# ============================================================
set -e

SRC="${SRC:-/mnt/c/Users/toppe/Desktop/news-site-nginx}"
APP="/var/www/news-site"
DB_NAME="Rusik"
DB_PASS="qwerty123"

export DEBIAN_FRONTEND=noninteractive
export COMPOSER_ALLOW_SUPERUSER=1

echo "=== 1. Устанавливаю nginx, PHP, PostgreSQL, Composer ==="
apt-get update
apt-get install -y nginx php-fpm php-pgsql php-mbstring php-xml php-curl php-zip php-intl unzip git composer postgresql rsync

echo "=== 2. Запускаю PostgreSQL и создаю базу $DB_NAME ==="
service postgresql start
su - postgres -c "psql -c \"ALTER USER postgres PASSWORD '$DB_PASS';\"" >/dev/null
su - postgres -c "psql -tAc \"SELECT 1 FROM pg_database WHERE datname='$DB_NAME'\"" | grep -q 1 \
  || su - postgres -c "createdb $DB_NAME"

echo "=== 3. Копирую проект в $APP ==="
mkdir -p "$APP"
rsync -a --exclude vendor --exclude .git --exclude node_modules "$SRC/" "$APP/"

echo "=== 4. Настраиваю .env ==="
cd "$APP"
[ -f .env ] || cp .env.example .env
sed -i 's/^DB_CONNECTION=.*/DB_CONNECTION=pgsql/'          .env || echo "DB_CONNECTION=pgsql" >> .env
sed -i 's/^DB_HOST=.*/DB_HOST=127.0.0.1/'                  .env || echo "DB_HOST=127.0.0.1" >> .env
sed -i 's/^DB_PORT=.*/DB_PORT=5432/'                        .env || echo "DB_PORT=5432" >> .env
sed -i "s/^DB_DATABASE=.*/DB_DATABASE=$DB_NAME/"            .env || echo "DB_DATABASE=$DB_NAME" >> .env
sed -i 's/^DB_USERNAME=.*/DB_USERNAME=postgres/'            .env || echo "DB_USERNAME=postgres" >> .env
sed -i "s/^DB_PASSWORD=.*/DB_PASSWORD=$DB_PASS/"            .env || echo "DB_PASSWORD=$DB_PASS" >> .env
sed -i 's/^APP_URL=.*/APP_URL=http:\/\/localhost/'           .env || true

echo "=== 5. Composer, ключ, миграции ==="
composer install --no-interaction --no-progress
php artisan key:generate --force
php artisan migrate:fresh --seed --force

chown -R www-data:www-data storage bootstrap/cache

echo "=== 6. Конфиг nginx ==="
PHP_SOCK=$(ls /run/php/php*-fpm.sock 2>/dev/null | head -1)
if [ -z "$PHP_SOCK" ]; then
  service php$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')-fpm start || true
  PHP_SOCK=$(ls /run/php/php*-fpm.sock 2>/dev/null | head -1)
fi

cat > /etc/nginx/sites-available/news-site <<EOF
server {
    listen 80;
    server_name localhost;
    root $APP/public;
    index index.php;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:$PHP_SOCK;
    }

    location ~ /\.ht {
        deny all;
    }
}
EOF

ln -sf /etc/nginx/sites-available/news-site /etc/nginx/sites-enabled/news-site
rm -f /etc/nginx/sites-enabled/default

nginx -t
service nginx restart
service php*-fpm restart 2>/dev/null || true
service postgresql restart

echo ""
echo "=============================================="
echo "  ГОТОВО! Сайт: http://localhost"
echo "  Админ создаётся сидером проекта."
echo "=============================================="
