#!/bin/bash

####################################################################
# Janus WebRTC - PowerDNS Automated Installation Script
# Version: 4.6
# - Improved error checking and messages
# - Automatic cleanup of old installations
# - Service startup verification
# - Fixed WebSocket configuration
# - Automatic web interface creation
# - Automatic installation and configuration of Janus demo pages
# - API secret disabled (open access for demos)
####################################################################

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Functions
log() { echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }
warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
success() { echo -e "${GREEN}✓${NC} $1"; }

# Root check
[[ $EUID -ne 0 ]] && error "Please run this script as root!"

clear
echo -e "${CYAN}"
cat << "EOF"
╔══════════════════════════════════════════════╗
║  JANUS WEBRTC - POWERDNS AUTOMATED INSTALL   ║
║        Just Redirect NS Records Only         ║
╚══════════════════════════════════════════════╝
EOF
echo -e "${NC}"

# SECTION 1: INPUTS AND INSTRUCTIONS
#-------------------------------------------------
echo -e "${YELLOW}Enter the full domain name for installation (e.g., janus.example.com):${NC}"
read -p "Full Domain Name: " FULL_DOMAIN
[[ -z "$FULL_DOMAIN" ]] && error "Domain name is required!"
[[ $(echo "$FULL_DOMAIN" | grep -o "\." | wc -l) -lt 2 ]] && error "Please enter a domain name in 'subdomain.domain.com' format."

echo -e "${YELLOW}Enter your email address for Let's Encrypt notifications:${NC}"
read -p "Email: " EMAIL
[[ -z "$EMAIL" ]] && EMAIL="admin@$FULL_DOMAIN"

# Split domain names
ROOT_DOMAIN=$(echo $FULL_DOMAIN | rev | cut -d. -f1,2 | rev)
SUBDOMAIN=$(echo $FULL_DOMAIN | cut -d. -f1)
NS1_RECORD="ns1.${ROOT_DOMAIN}"
NS2_RECORD="ns2.${ROOT_DOMAIN}"

# Detect IP address
SERVER_IP=$(curl -4 -s ifconfig.me || curl -4 -s icanhazip.com || hostname -I | awk '{print $1}')
[[ -z "$SERVER_IP" ]] && error "Could not obtain server IP address!"

clear
echo -e "${CYAN}═══════════════════════════════════════════════${NC}"
echo -e "${YELLOW}            IMPORTANT: NS SETTINGS            ${NC}"
echo -e "${CYAN}═══════════════════════════════════════════════${NC}"
echo -e "\nThis script will configure your server as a DNS server."
echo -e "Before continuing with the installation, you need to go to your domain registrar"
echo -e "and set the Name Server (NS) records for your domain (${GREEN}${ROOT_DOMAIN}${NC}).\n"
echo -e "${YELLOW}Please also create the following TWO 'Glue Record' (Hostname Record) entries:${NC}"
echo -e "  ${BLUE}1. Name Server:${NC}  ${NS1_RECORD}  ->  ${GREEN}${SERVER_IP}${NC}"
echo -e "  ${BLUE}2. Name Server:${NC}  ${NS2_RECORD}  ->  ${GREEN}${SERVER_IP}${NC}\n"
echo -e "Then, set your domain's NS records to ${GREEN}${NS1_RECORD}${NC} and ${GREEN}${NS2_RECORD}${NC}."
echo -e "\nYou can continue after completing this process."

read -p "Have you completed the NS record setup above? (y/n): " dns_response
if [[ ! "$dns_response" =~ ^[Yy]$ ]]; then
    echo -e "${RED}Installation canceled. Please run the script again after completing the NS settings.${NC}"
    exit 1
fi

# SECTION 2: SYSTEM AND POWERDNS INSTALLATION
#-------------------------------------------------
echo -e "\n${CYAN}Great! Server installation is starting while waiting for NS records to propagate...${NC}\n"

log "Updating system and installing dependencies..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq > /dev/null 2>&1 || error "apt-get update failed!"
apt-get install -y -qq \
    build-essential cmake pkg-config libtool automake autoconf git wget curl nano \
    net-tools dnsutils htop nginx certbot python3-certbot-nginx coturn sqlite3 \
    libmicrohttpd-dev libjansson-dev libssl-dev libsofia-sip-ua-dev libglib2.0-dev \
    libopus-dev libogg-dev libcurl4-openssl-dev liblua5.3-dev libconfig-dev \
    libsrtp2-dev libwebsockets-dev libnice-dev python3-pip meson ninja-build \
    pdns-server pdns-backend-sqlite3 > /dev/null 2>&1 || error "Package installation failed!"
success "System updated and dependencies installed."

log "Configuring PowerDNS..."
cat > /etc/powerdns/pdns.d/gsqlite3.conf << EOF
launch=gsqlite3
gsqlite3-database=/var/lib/powerdns/pdns.sqlite3
EOF
sed -i "s/# local-address=127.0.0.1/local-address=0.0.0.0/g" /etc/powerdns/pdns.conf
sed -i "s/local-address=127.0.0.1/local-address=0.0.0.0/g" /etc/powerdns/pdns.conf
systemctl restart pdns
systemctl enable pdns > /dev/null
success "PowerDNS configured."

log "Creating DNS Zone and records (including ns1, ns2)..."
pdnsutil delete-zone ${ROOT_DOMAIN} > /dev/null 2>&1 || true
pdnsutil create-zone ${ROOT_DOMAIN} > /dev/null 2>&1 || error "Failed to create DNS zone!"
pdnsutil add-record ${ROOT_DOMAIN} @ SOA "${NS1_RECORD}. hostmaster.${ROOT_DOMAIN}. 1 10800 3600 604800 3600" > /dev/null 2>&1
pdnsutil add-record ${ROOT_DOMAIN} @ NS "${NS1_RECORD}." > /dev/null 2>&1
pdnsutil add-record ${ROOT_DOMAIN} @ NS "${NS2_RECORD}." > /dev/null 2>&1
pdnsutil add-record ${ROOT_DOMAIN} "${NS1_RECORD}." A "${SERVER_IP}" > /dev/null 2>&1
pdnsutil add-record ${ROOT_DOMAIN} "${NS2_RECORD}." A "${SERVER_IP}" > /dev/null 2>&1
pdnsutil add-record ${ROOT_DOMAIN} @ A "${SERVER_IP}" > /dev/null 2>&1
pdnsutil add-record ${ROOT_DOMAIN} ${SUBDOMAIN} A "${SERVER_IP}" > /dev/null 2>&1
success "DNS Zone and records (${FULL_DOMAIN}) successfully created."

# SECTION 3: JANUS AND OTHER COMPONENTS
#-------------------------------------------------
JANUS_API_SECRET=$(openssl rand -hex 16)
ADMIN_API_SECRET=$(openssl rand -hex 16)
TURN_USER="turn-$(openssl rand -hex 4)"
TURN_PASSWORD=$(openssl rand -base64 12)

log "Installing Janus Gateway..."
cd /opt
if [ -d "janus-gateway" ]; then
    warning "Found old Janus installation, cleaning up..."
    rm -rf janus-gateway
    rm -rf /opt/janus
fi
git clone https://github.com/meetecho/janus-gateway.git > /dev/null 2>&1 || error "Failed to download Janus source code!"
cd janus-gateway
sh autogen.sh > /dev/null 2>&1 || error "autogen.sh failed!"
./configure --prefix=/opt/janus --enable-websockets --enable-rest > /dev/null 2>&1 || error "configure failed!"
make -j$(nproc) > /dev/null 2>&1 && make install > /dev/null 2>&1 && make configs > /dev/null 2>&1 || error "Janus compilation failed!"
success "Janus Gateway installed."

log "Configuring Janus, Nginx and Coturn..."
# Janus (API secret disabled - for demos)
cat > /opt/janus/etc/janus/janus.jcfg << EOF
general: { admin_secret = "${ADMIN_API_SECRET}" }
nat: { nat_1_1_mapping = "${SERVER_IP}", stun_server = "stun.l.google.com", stun_port = 19302 }
media: { rtp_port_range = "20000-40000" }
certificates: { cert_pem = "/etc/letsencrypt/live/${FULL_DOMAIN}/fullchain.pem", cert_key = "/etc/letsencrypt/live/${FULL_DOMAIN}/privkey.pem" }
EOF
cat > /opt/janus/etc/janus/janus.transport.http.jcfg << EOF
general: { base_path = "/janus", http = true, port = 8088 }
admin: { admin_base_path = "/admin", admin_http = true, admin_port = 7088 }
cors: { allow_origin = "*" }
EOF
cat > /opt/janus/etc/janus/janus.transport.websockets.jcfg << EOF
general: {
    ws = true
    ws_port = 8188
}
cors: {
    allow_origin = "*"
}
admin: {
    admin_ws = false
}
EOF

# Coturn
cat > /etc/turnserver.conf << EOF
listening-ip=0.0.0.0
external-ip=${SERVER_IP}
listening-port=3478
min-port=49152
max-port=65535
lt-cred-mech
user=${TURN_USER}:${TURN_PASSWORD}
realm=${ROOT_DOMAIN}
cert=/etc/letsencrypt/live/${FULL_DOMAIN}/fullchain.pem
pkey=/etc/letsencrypt/live/${FULL_DOMAIN}/privkey.pem
no-cli, log-file=/var/log/coturn.log, verbose, fingerprint
EOF
sed -i 's/#TURNSERVER_ENABLED=1/TURNSERVER_ENABLED=1/g' /etc/default/coturn

# Temporary SSL certificate for Nginx
mkdir -p /etc/letsencrypt/live/${FULL_DOMAIN}
openssl req -x509 -nodes -days 1 -newkey rsa:2048 \
    -keyout /etc/letsencrypt/live/${FULL_DOMAIN}/privkey.pem \
    -out /etc/letsencrypt/live/${FULL_DOMAIN}/fullchain.pem \
    -subj "/CN=${FULL_DOMAIN}" > /dev/null 2>&1

# Web directories
mkdir -p /var/www/certbot
mkdir -p /var/www/janus
cat > /etc/nginx/sites-available/janus << 'NGINX'
server {
    listen 80; server_name ${FULL_DOMAIN};
    location /.well-known/acme-challenge/ { root /var/www/certbot; }
    location / { return 301 https://$host$request_uri; }
}
server {
    listen 443 ssl http2; server_name ${FULL_DOMAIN};
    ssl_certificate /etc/letsencrypt/live/${FULL_DOMAIN}/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/${FULL_DOMAIN}/privkey.pem;

    root /var/www/janus;
    index index.html;

    location / {
        try_files $uri $uri/ =404;
    }

    location /janus { proxy_pass http://127.0.0.1:8088; }
    location /admin { proxy_pass http://127.0.0.1:7088; }
    location /ws {
        proxy_pass http://127.0.0.1:8188;
        proxy_http_version 1.1; proxy_set_header Upgrade $http_upgrade; proxy_set_header Connection "upgrade"; proxy_set_header Host $host;
    }
}
NGINX
sed -i "s/\${FULL_DOMAIN}/${FULL_DOMAIN}/g" /etc/nginx/sites-available/janus

# Create web interface
cat > /var/www/janus/index.html << 'HTML'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Janus WebRTC Server</title>
    <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body {
            font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
            background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
            color: #fff;
            min-height: 100vh;
            display: flex;
            align-items: center;
            justify-content: center;
            padding: 20px;
        }
        .container {
            max-width: 800px;
            background: rgba(255, 255, 255, 0.1);
            backdrop-filter: blur(10px);
            border-radius: 20px;
            padding: 40px;
            box-shadow: 0 8px 32px rgba(0, 0, 0, 0.3);
        }
        h1 { font-size: 2.5em; margin-bottom: 20px; text-align: center; }
        .status {
            background: rgba(46, 213, 115, 0.2);
            border-left: 4px solid #2ed573;
            padding: 15px;
            margin: 20px 0;
            border-radius: 5px;
        }
        .endpoints { margin: 30px 0; }
        .endpoint {
            background: rgba(255, 255, 255, 0.05);
            padding: 15px;
            margin: 10px 0;
            border-radius: 10px;
            border: 1px solid rgba(255, 255, 255, 0.1);
        }
        .endpoint-title { font-weight: bold; color: #ffd93d; margin-bottom: 5px; }
        .endpoint-url {
            font-family: 'Courier New', monospace;
            color: #6bcf7f;
            word-break: break-all;
        }
        .ssl-badge {
            display: inline-block;
            background: #2ed573;
            color: #fff;
            padding: 5px 15px;
            border-radius: 20px;
            font-size: 0.9em;
            margin: 10px 0;
        }
        .info {
            margin-top: 30px;
            padding-top: 20px;
            border-top: 1px solid rgba(255, 255, 255, 0.2);
            font-size: 0.9em;
            text-align: center;
            opacity: 0.8;
        }
    </style>
</head>
<body>
    <div class="container">
        <h1>Janus WebRTC Server</h1>
        <div class="status">
            <strong>Server Status:</strong> Running
            <div class="ssl-badge">SSL Enabled</div>
        </div>
        <div class="endpoints">
            <h2 style="margin-bottom: 15px;">API Endpoints:</h2>
            <div class="endpoint">
                <div class="endpoint-title">WebSocket</div>
                <div class="endpoint-url">wss://${FULL_DOMAIN}/ws</div>
            </div>
            <div class="endpoint">
                <div class="endpoint-title">HTTP API</div>
                <div class="endpoint-url">https://${FULL_DOMAIN}/janus</div>
            </div>
            <div class="endpoint">
                <div class="endpoint-title">Admin API</div>
                <div class="endpoint-url">https://${FULL_DOMAIN}/admin</div>
            </div>
            <div class="endpoint">
                <div class="endpoint-title">TURN Server</div>
                <div class="endpoint-url">turn:${FULL_DOMAIN}:3478</div>
            </div>
        </div>
        <div class="info">
            Powered by Janus Gateway | PowerDNS | Coturn | Nginx
        </div>
    </div>
</body>
</html>
HTML
sed -i "s/\${FULL_DOMAIN}/${FULL_DOMAIN}/g" /var/www/janus/index.html

# Copy Janus demo files
log "Copying Janus demo pages..."
if [ -d "/opt/janus/share/janus/html" ]; then
    cp -r /opt/janus/share/janus/html/* /var/www/janus/
    success "Demo pages copied."

    # Configure settings.js to use nginx proxy and WebSocket
    if [ -f "/var/www/janus/demos/settings.js" ]; then
        cat > /var/www/janus/demos/settings.js << 'SETTINGS'
/* eslint-disable no-unused-vars */

// Janus connection settings - via Nginx proxy
// WebSocket is prioritized, falls back to HTTP REST API if it fails
var server = [
        "wss://" + window.location.hostname + "/ws",
        "/janus"
];

// STUN/TURN server settings
// By default, Google's free STUN server is used
var iceServers = null;
SETTINGS
        success "Demo settings (settings.js) configured."
    fi
fi

ln -sf /etc/nginx/sites-available/janus /etc/nginx/sites-enabled/
success "All components configured."

log "Configuring services and firewall..."
cat > /etc/systemd/system/janus.service << EOF
[Unit]
Description=Janus WebRTC Gateway
After=network.target
[Service]
ExecStart=/opt/janus/bin/janus
Restart=always
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable janus nginx coturn pdns > /dev/null

ufw --force disable > /dev/null
ufw default deny incoming; ufw default allow outgoing
ufw allow 22/tcp; ufw allow 53/tcp; ufw allow 53/udp; ufw allow 80/tcp; ufw allow 443/tcp
ufw allow 3478/tcp; ufw allow 3478/udp; ufw allow 20000:40000/udp; ufw allow 49152:65535/udp
ufw --force enable > /dev/null
success "Services and firewall enabled."

# SECTION 4: AUTOMATIC DNS CHECK AND SSL SETUP
#-------------------------------------------------
echo -e "\n${CYAN}═══════════════════════════════════════════════${NC}"
echo -e "${YELLOW}       DNS CHECK AND SSL CERTIFICATE          ${NC}"
echo -e "${CYAN}═══════════════════════════════════════════════${NC}"
echo -e "\nWaiting for NS records to propagate to the internet and for your domain to resolve..."
echo -e "This process may take up to 15 minutes.\n"

TIMEOUT=900; INTERVAL=20; ELAPSED=0; DNS_READY=false
while [ $ELAPSED -lt $TIMEOUT ]; do
    AUTHORITATIVE_NS=$(dig +short NS ${ROOT_DOMAIN} @8.8.8.8 | grep "${NS1_RECORD}" || true)
    RESOLVED_IP=$(dig +short A ${FULL_DOMAIN} @8.8.8.8 | tail -n1)
    if [[ -n "$AUTHORITATIVE_NS" && "$RESOLVED_IP" == "$SERVER_IP" ]]; then
        echo -e "${GREEN}✓ DNS successfully resolved!${NC} (${FULL_DOMAIN} -> ${SERVER_IP})"
        DNS_READY=true
        break
    fi
    echo -e "${YELLOW}  - Not ready yet. Will retry in 20 seconds... (${ELAPSED}/${TIMEOUT}s)${NC}"
    sleep $INTERVAL
    ELAPSED=$((ELAPSED + INTERVAL))
done

if [ "$DNS_READY" = true ]; then
    log "Preparing for Let's Encrypt..."
    systemctl stop nginx || true
    rm -rf /etc/letsencrypt/live/${FULL_DOMAIN}
    rm -rf /etc/letsencrypt/archive/${FULL_DOMAIN}
    rm -f /etc/letsencrypt/renewal/${FULL_DOMAIN}.conf
    success "Preparation completed."

    log "Obtaining Let's Encrypt SSL certificate (--standalone mode)..."
    if certbot certonly --standalone --email ${EMAIL} --agree-tos --non-interactive -d ${FULL_DOMAIN} > /dev/null 2>&1; then
        success "SSL certificate successfully obtained!"
        log "Starting all services with new certificate..."
        systemctl restart nginx coturn janus pdns
        sleep 2
        # Verify that services have started
        for service in nginx coturn janus pdns; do
            if systemctl is-active --quiet $service; then
                success "$service service successfully started"
            else
                error "$service service failed to start! Check: systemctl status $service"
            fi
        done
        SSL_STATUS="Let's Encrypt (Valid)"
    else
        error "Failed to obtain Let's Encrypt SSL certificate! Log: tail -n 50 /var/log/letsencrypt/letsencrypt.log"
    fi
else
    echo -e "\n${RED}Timeout!${NC} DNS record could not be resolved within 15 minutes."
    echo -e "Please check your NS records at your domain registrar and run the script again."
    exit 1
fi

# SECTION 5: INSTALLATION SUMMARY
#-------------------------------------------------
cat > /root/janus_info.txt << EOF
========================================
JANUS WEBRTC SERVER INFORMATION
========================================
Date: $(date)
Domain Name: ${FULL_DOMAIN}
IP Address: ${SERVER_IP}
SSL Status: ${SSL_STATUS}
ACCESS ADDRESSES:
- Web Interface: https://${FULL_DOMAIN}
- WebSocket: wss://${FULL_DOMAIN}/ws
- HTTP API: https://${FULL_DOMAIN}/janus
- Admin API: https://${FULL_DOMAIN}/admin
DEMO PAGES:
- Video Room: https://${FULL_DOMAIN}/demos/demos/videoroom.html
- Echo Test: https://${FULL_DOMAIN}/demos/demos/echotest.html
- Video Call: https://${FULL_DOMAIN}/demos/demos/videocall.html
- Audio Bridge: https://${FULL_DOMAIN}/demos/demos/audiobridge.html
- All Demos: https://${FULL_DOMAIN}/demos/demos/
TURN SERVER:
- Server: turn:${FULL_DOMAIN}:3478
- Username: ${TURN_USER}
- Password: ${TURN_PASSWORD}
- Realm: ${ROOT_DOMAIN}
API SECRET KEYS:
- Janus API: DISABLED (Open access for demos)
- Admin API: ${ADMIN_API_SECRET}
DNS INFORMATION:
- This server is the authoritative DNS server for ${ROOT_DOMAIN}.
- Name Server 1: ${NS1_RECORD} (${SERVER_IP})
- Name Server 2: ${NS2_RECORD} (${SERVER_IP})
========================================
EOF

clear
echo -e "${GREEN}"
cat << "EOF"
╔══════════════════════════════════════════════╗
║      ✅ INSTALLATION COMPLETE! ✅            ║
╚══════════════════════════════════════════════╝
EOF
echo -e "${NC}"
echo -e "All server and DNS configuration automatically completed."
echo -e "\n${CYAN}══════════════ ACCESS INFORMATION ═══════════════${NC}"
echo -e "🌐 Web Interface: ${GREEN}https://${FULL_DOMAIN}${NC}"
echo -e "📡 WebSocket: ${GREEN}wss://${FULL_DOMAIN}/ws${NC}"
echo -e "\n${CYAN}═════════════════ DEMO PAGES ════════════════════${NC}"
echo -e "🎥 Video Room: ${GREEN}https://${FULL_DOMAIN}/demos/demos/videoroom.html${NC}"
echo -e "🔊 Echo Test: ${GREEN}https://${FULL_DOMAIN}/demos/demos/echotest.html${NC}"
echo -e "📺 All Demos: ${GREEN}https://${FULL_DOMAIN}/demos/demos/${NC}"
echo -e "\n${CYAN}════════════════ SERVICE INFO ═══════════════════${NC}"
echo -e "🔄 TURN Server: ${GREEN}turn:${FULL_DOMAIN}:3478${NC}"
echo -e "  - Username: ${GREEN}${TURN_USER}${NC}"
echo -e "  - Password: ${GREEN}${TURN_PASSWORD}${NC}"
echo -e "\n🔐 SSL Status: ${GREEN}${SSL_STATUS}${NC}"
echo -e "\n${YELLOW}📄 All this information and API keys have been saved to:${NC}"
echo -e "  ${GREEN}/root/janus_info.txt${NC}\n"