#!/bin/bash

# ================================================
# WordPress Push to Live Script
# Author: Reuben Noronha
# Website: https://reuben.findingcities.in
# ================================================

# Configuration - Update these values
REMOTE_USER="root"
REMOTE_HOST="100.64.0.1"             # VPS Tailscale IP
REMOTE_CONTAINER="wordpress_blog"     # VPS WordPress container name
LOCAL_CONTAINER="wordpress_local"     # Pi WordPress container name
LOCAL_PI_IP="100.64.0.2"             # Pi Tailscale IP
LOCAL_PORT="5555"                     # Pi WordPress port
BACKUP_DIR=~/wordpress-backups
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
DB_USER='db_user'
DB_PASS='db_password'
DB_NAME='wordpress_db'
LIVE_URL='https://yourdomain.com/blogs'

# Create local backup directory
mkdir -p $BACKUP_DIR

echo "================================================"
echo "🚀 WordPress Push to Live - $TIMESTAMP"
echo "================================================"

# -----------------------------------------------
# STEP 1 - Backup live wp-content on VPS
# -----------------------------------------------
echo ""
echo "📦 Step 1 - Backing up live wp-content on VPS..."
ssh $REMOTE_USER@$REMOTE_HOST "docker exec $REMOTE_CONTAINER tar -czf /restore/wp-content-backup-$TIMESTAMP.tar.gz -C /var/www/html wp-content && echo 'Backup created'"

if [ $? -ne 0 ]; then
    echo "❌ Failed to backup live wp-content. Aborting."
    exit 1
fi
echo "✅ Live wp-content backed up to /restore/wp-content-backup-$TIMESTAMP.tar.gz"

# -----------------------------------------------
# STEP 2 - Backup live database on VPS
# -----------------------------------------------
echo ""
echo "💾 Step 2 - Backing up live database on VPS..."
ssh $REMOTE_USER@$REMOTE_HOST "docker exec $REMOTE_CONTAINER wp db export /restore/db-backup-$TIMESTAMP.sql --allow-root && echo 'DB backup created'"

if [ $? -ne 0 ]; then
    echo "❌ Failed to backup live database. Aborting."
    exit 1
fi
echo "✅ Live database backed up to /restore/db-backup-$TIMESTAMP.sql"

# -----------------------------------------------
# STEP 3 - Export database from Pi
# -----------------------------------------------
echo ""
echo "📤 Step 3 - Exporting local database from Pi..."
docker exec $LOCAL_CONTAINER mysqldump --ssl=0 --no-tablespaces -h db-local -u "$DB_USER" -p"$DB_PASS" "$DB_NAME" > $BACKUP_DIR/push-$TIMESTAMP.sql

if [ $? -ne 0 ]; then
    echo "❌ Failed to export local database. Aborting."
    exit 1
fi
echo "✅ Local database exported ($(wc -l < $BACKUP_DIR/push-$TIMESTAMP.sql) lines)"

# -----------------------------------------------
# STEP 4 - Search replace Pi URL with live URL
# -----------------------------------------------
echo ""
echo "🔄 Step 4 - Search replacing URLs..."
sed -i "s|http://$LOCAL_PI_IP:$LOCAL_PORT|$LIVE_URL|g" $BACKUP_DIR/push-$TIMESTAMP.sql

REMAINING=$(grep -c "$LOCAL_PI_IP" $BACKUP_DIR/push-$TIMESTAMP.sql || true)
if [ "$REMAINING" -gt 0 ]; then
    echo "⚠️  Warning: $REMAINING Pi URLs still found in database!"
else
    echo "✅ URLs replaced successfully"
fi

# -----------------------------------------------
# STEP 5 - Upload database to VPS
# -----------------------------------------------
echo ""
echo "📡 Step 5 - Uploading database to VPS..."
scp $BACKUP_DIR/push-$TIMESTAMP.sql $REMOTE_USER@$REMOTE_HOST:/root/restore/push-$TIMESTAMP.sql

if [ $? -ne 0 ]; then
    echo "❌ Failed to upload database. Aborting."
    exit 1
fi
echo "✅ Database uploaded to VPS"

# -----------------------------------------------
# STEP 6 - Package wp-content from Pi
# -----------------------------------------------
echo ""
echo "📁 Step 6 - Packaging wp-content from Pi..."
docker exec $LOCAL_CONTAINER tar -czf /tmp/wp-content-$TIMESTAMP.tar.gz -C /var/www/html wp-content
docker cp $LOCAL_CONTAINER:/tmp/wp-content-$TIMESTAMP.tar.gz $BACKUP_DIR/wp-content-$TIMESTAMP.tar.gz

if [ $? -ne 0 ]; then
    echo "❌ Failed to package wp-content. Aborting."
    exit 1
fi
echo "✅ wp-content packaged"

# -----------------------------------------------
# STEP 7 - Upload wp-content to VPS
# -----------------------------------------------
echo ""
echo "📡 Step 7 - Uploading wp-content to VPS..."
scp $BACKUP_DIR/wp-content-$TIMESTAMP.tar.gz $REMOTE_USER@$REMOTE_HOST:/root/restore/wp-content-$TIMESTAMP.tar.gz

if [ $? -ne 0 ]; then
    echo "❌ Failed to upload wp-content. Aborting."
    exit 1
fi
echo "✅ wp-content uploaded to VPS"

# -----------------------------------------------
# STEP 8 - Import database on VPS
# -----------------------------------------------
echo ""
echo "💾 Step 8 - Importing database on VPS..."
ssh $REMOTE_USER@$REMOTE_HOST "docker exec $REMOTE_CONTAINER wp db import /restore/push-$TIMESTAMP.sql --allow-root && echo 'DB imported'"

if [ $? -ne 0 ]; then
    echo "❌ Failed to import database. Aborting."
    exit 1
fi
echo "✅ Database imported on VPS"

# -----------------------------------------------
# STEP 9 - Extract wp-content on VPS
# -----------------------------------------------
echo ""
echo "📂 Step 9 - Extracting wp-content on VPS..."
ssh $REMOTE_USER@$REMOTE_HOST "docker exec $REMOTE_CONTAINER tar -xzf /restore/wp-content-$TIMESTAMP.tar.gz -C /var/www/html && echo 'wp-content extracted'"

if [ $? -ne 0 ]; then
    echo "❌ Failed to extract wp-content. Aborting."
    exit 1
fi
echo "✅ wp-content extracted on VPS"

# -----------------------------------------------
# STEP 10 - Fix permissions on VPS
# -----------------------------------------------
echo ""
echo "🔧 Step 10 - Fixing file permissions on VPS..."
ssh $REMOTE_USER@$REMOTE_HOST "docker exec $REMOTE_CONTAINER chown -R www-data:www-data /var/www/html/wp-content && echo 'Permissions fixed'"
echo "✅ Permissions fixed"

# -----------------------------------------------
# STEP 11 - Clean up temp files on VPS
# -----------------------------------------------
echo ""
echo "🧹 Step 11 - Cleaning up temp files on VPS..."
ssh $REMOTE_USER@$REMOTE_HOST "rm /root/restore/push-$TIMESTAMP.sql /root/restore/wp-content-$TIMESTAMP.tar.gz"
echo "✅ Temp files cleaned"

echo ""
echo "================================================"
echo "✅ Push complete! Live site updated at:"
echo "   $LIVE_URL"
echo ""
echo "📦 Backups stored on VPS at /root/restore:"
echo "   wp-content-backup-$TIMESTAMP.tar.gz"
echo "   db-backup-$TIMESTAMP.sql"
echo ""
echo "📦 Local backups stored at:"
echo "   $BACKUP_DIR"
echo "================================================"
