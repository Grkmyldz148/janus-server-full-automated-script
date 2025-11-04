# Janus WebRTC Server - Automated Installation Script

Automated installation script for Janus WebRTC Gateway with PowerDNS, SSL certificates, and TURN server support.

**Repository:** https://github.com/Grkmyldz148/janus-server-full-automated-script

## Features

- Fully automated installation
- PowerDNS integration for DNS management
- Automatic Let's Encrypt SSL certificates
- Coturn TURN server configuration
- WebSocket and HTTP support
- Nginx reverse proxy
- Pre-configured demo pages
- Automatic firewall configuration

## Requirements

### Server
- Ubuntu 20.04 LTS or newer
- Minimum 2GB RAM (4GB recommended)
- 2+ CPU cores
- 10GB free disk space
- Public IPv4 address
- Root access

### Domain
- Registered domain name
- Access to domain registrar's DNS settings
- Ability to create NS records and Glue Records

## DNS Configuration

Before running the script, configure your domain's NS records at your registrar:

### Step 1: Create Glue Records
Create two Glue Records (also called Hostname Records):
```
ns1.yourdomain.com → YOUR_SERVER_IP
ns2.yourdomain.com → YOUR_SERVER_IP
```

### Step 2: Set Name Servers
Update your domain's name servers to:
```
ns1.yourdomain.com
ns2.yourdomain.com
```

**Note:** DNS propagation takes 15-30 minutes.

## Installation

```bash
# Download the script
wget https://raw.githubusercontent.com/Grkmyldz148/janus-server-full-automated-script/main/janus-auto-install.sh

# Make executable
chmod +x janus-auto-install.sh

# Run as root
sudo ./janus-auto-install.sh
```

The script will prompt you for:
1. Full domain name (e.g., janus.example.com)
2. Email address for Let's Encrypt
3. Confirmation that NS records are configured

Installation takes 15-30 minutes depending on DNS propagation.

## After Installation

### Access URLs

- **Web Interface:** `https://janus.yourdomain.com`
- **WebSocket API:** `wss://janus.yourdomain.com/ws`
- **HTTP API:** `https://janus.yourdomain.com/janus`
- **Admin API:** `https://janus.yourdomain.com/admin`

### Demo Pages

- Video Room: `https://janus.yourdomain.com/demos/demos/videoroom.html`
- Echo Test: `https://janus.yourdomain.com/demos/demos/echotest.html`
- Video Call: `https://janus.yourdomain.com/demos/demos/videocall.html`
- Audio Bridge: `https://janus.yourdomain.com/demos/demos/audiobridge.html`
- All Demos: `https://janus.yourdomain.com/demos/demos/`

### Server Information

All credentials are saved in `/root/janus_info.txt`

```bash
cat /root/janus_info.txt
```

## Configuration Files

- **Janus:** `/opt/janus/etc/janus/janus.jcfg`
- **Nginx:** `/etc/nginx/sites-available/janus`
- **Coturn:** `/etc/turnserver.conf`
- **PowerDNS:** `/etc/powerdns/pdns.conf`

## Ports Used

| Port | Protocol | Service |
|------|----------|---------|
| 22 | TCP | SSH |
| 53 | TCP/UDP | DNS |
| 80 | TCP | HTTP |
| 443 | TCP | HTTPS |
| 3478 | TCP/UDP | TURN/STUN |
| 8088 | TCP | Janus HTTP |
| 8188 | TCP | Janus WebSocket |
| 20000-40000 | UDP | RTP/RTCP |
| 49152-65535 | UDP | TURN Relay |

## Troubleshooting

### Check Services

```bash
systemctl status janus
systemctl status nginx
systemctl status coturn
systemctl status pdns
```

### View Logs

```bash
journalctl -u janus -f
journalctl -u nginx -f
journalctl -u coturn -f
journalctl -u pdns -f
```

### DNS Issues

```bash
# Check DNS resolution
dig @8.8.8.8 janus.yourdomain.com

# Check NS records
dig @8.8.8.8 NS yourdomain.com

# Verify PowerDNS zones
pdnsutil list-all-zones
```

### SSL Certificate Issues

```bash
# Check Let's Encrypt logs
tail -n 50 /var/log/letsencrypt/letsencrypt.log

# Test manual certificate request
certbot certonly --standalone -d janus.yourdomain.com
```

### Connection Issues

```bash
# Test Janus API
curl http://localhost:8088/janus/info

# Check firewall
ufw status

# Test WebSocket
curl -I https://janus.yourdomain.com/ws
```

## Security Notes

The script is configured for demo purposes with:
- SSL/TLS enabled
- Janus API authentication DISABLED (for easy testing)
- Admin API authentication ENABLED
- Firewall configured

### For Production Use

1. Enable API authentication in `/opt/janus/etc/janus/janus.transport.http.jcfg`
2. Update TURN credentials in `/etc/turnserver.conf`
3. Restrict Admin API access by IP in Nginx config
4. Set up SSL certificate auto-renewal
5. Implement rate limiting
6. Enable regular backups

## Uninstall

```bash
# Stop services
systemctl stop janus nginx coturn pdns

# Disable services
systemctl disable janus nginx coturn pdns

# Remove files
rm -rf /opt/janus /opt/janus-gateway
rm -rf /var/www/janus
rm -f /etc/nginx/sites-available/janus
rm -f /etc/nginx/sites-enabled/janus
rm -f /etc/turnserver.conf
rm -f /root/janus_info.txt

# Remove SSL certificate
certbot delete --cert-name janus.yourdomain.com
```

## Documentation

- Janus Gateway: https://janus.conf.meetecho.com/docs/
- PowerDNS: https://doc.powerdns.com/
- Coturn: https://github.com/coturn/coturn/wiki
- Nginx: https://nginx.org/en/docs/

## Contributing

Contributions are welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Test on Ubuntu 20.04/22.04
4. Submit a pull request

## License

MIT License - see LICENSE file for details

- Website: https://gorkemyildiz.com
- Email: grkmyldz58@gmail.com

## Credits

- [Janus Gateway](https://github.com/meetecho/janus-gateway) by Meetecho
- [PowerDNS](https://www.powerdns.com/)
- [Coturn](https://github.com/coturn/coturn)
- [Let's Encrypt](https://letsencrypt.org/)

## Version

**Current Version:** 4.6

**Tested On:** Ubuntu 20.04 LTS, Ubuntu 22.04 LTS

## Support

- Issues: https://github.com/Grkmyldz148/janus-server-full-automated-script/issues
- Discussions: https://github.com/Grkmyldz148/janus-server-full-automated-script/discussions
- Email: grkmyldz58@gmail.com
- Website: https://gorkemyildiz.com
