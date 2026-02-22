#!/bin/sh
set -e

if [ -z "$UUID" ]; then
  echo "ERROR: UUID env var is not set"
  exit 1
fi

WSPATH=${WSPATH:-/api/v1/chat/stream}
ED=${ED:-2048}

# ساخت config.js — UUID از اینجا به frontend تزریق می‌شود
cat > /www/config.js << JSEOF
window.__CFG={uuid:"${UUID}",path:"${WSPATH}",ed:${ED}};
JSEOF

cat > /etc/xray/config.json << EOF
{
  "log": {"loglevel": "none", "access": "none", "error": "none"},
  "policy": {
    "levels": {
      "0": {
        "handshake": 2,
        "connIdle": 120,
        "uplinkOnly": 1,
        "downlinkOnly": 1,
        "statsUserUplink": false,
        "statsUserDownlink": false,
        "bufferSize": 512
      }
    },
    "system": {
      "statsInboundUplink": false,
      "statsInboundDownlink": false,
      "statsOutboundUplink": false,
      "statsOutboundDownlink": false
    }
  },
  "inbounds": [{
    "port": 9000,
    "listen": "127.0.0.1",
    "protocol": "vless",
    "settings": {
      "clients": [{"id": "${UUID}", "level": 0}],
      "decryption": "none"
    },
    "streamSettings": {
      "network": "ws",
      "wsSettings": {
        "path": "${WSPATH}",
        "maxEarlyData": ${ED},
        "earlyDataHeaderName": "Sec-WebSocket-Protocol"
      }
    },
    "sniffing": {"enabled": false}
  }],
  "outbounds": [{
    "tag": "direct",
    "protocol": "freedom",
    "settings": {"domainStrategy": "UseIPv4"},
    "streamSettings": {
      "sockopt": {
        "tcpFastOpen": true,
        "tcpKeepAliveInterval": 15,
        "tcpKeepAliveIdle": 60,
        "tcpNoDelay": true,
        "tproxy": "off"
      }
    }
  }],
  "routing": {"domainStrategy": "AsIs", "rules": []}
}
EOF

cat > /tmp/nginx.conf << EOF
pid /tmp/nginx.pid;
worker_processes auto;
worker_rlimit_nofile 65535;
timer_resolution 100ms;

events {
    worker_connections 8192;
    use epoll;
    multi_accept on;
    accept_mutex off;
}

http {
    client_body_temp_path /tmp/nginx/client_body 1 2;
    proxy_temp_path       /tmp/nginx/proxy;
    fastcgi_temp_path     /tmp/nginx/fastcgi;
    uwsgi_temp_path       /tmp/nginx/uwsgi;
    scgi_temp_path        /tmp/nginx/scgi;

    sendfile            on;
    tcp_nopush          on;
    tcp_nodelay         on;
    keepalive_timeout   300;
    keepalive_requests  100000;
    reset_timedout_connection on;
    server_tokens       off;

    open_file_cache         max=200 inactive=20s;
    open_file_cache_valid   30s;
    open_file_cache_min_uses 1;

    gzip            on;
    gzip_types      text/plain text/css application/json application/javascript;
    gzip_min_length 512;
    gzip_comp_level 1;
    gzip_vary       on;

    upstream xray_backend {
        server 127.0.0.1:9000;
        keepalive 128;
        keepalive_requests 100000;
        keepalive_timeout 300s;
    }

    server {
        listen 7860 default_server reuseport backlog=8192;
        server_name _;

        access_log off;
        error_log  /dev/null crit;

        location = /config.js {
            root /www;
            expires -1;
            add_header Cache-Control "no-store, no-cache, must-revalidate";
            add_header Content-Type "application/javascript; charset=utf-8";
        }

        location / {
            root /www;
            index index.html;
            try_files \$uri \$uri/ =404;
            expires 1h;
            add_header Cache-Control "public";
        }

        location ${WSPATH} {
            proxy_pass http://xray_backend;
            proxy_http_version 1.1;
            proxy_set_header Upgrade \$http_upgrade;
            proxy_set_header Connection "upgrade";
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto \$scheme;

            proxy_connect_timeout    2s;
            proxy_read_timeout       86400s;
            proxy_send_timeout       86400s;

            proxy_buffering          off;
            proxy_request_buffering  off;
            proxy_buffer_size        4k;
            proxy_socket_keepalive   on;
            proxy_next_upstream      off;
        }
    }
}
EOF

ai-core run -config /etc/xray/config.json &
XRAY_PID=$!

sleep 1

if ! kill -0 $XRAY_PID 2>/dev/null; then
  echo "ERROR: xray failed to start"
  exit 1
fi

exec nginx -c /tmp/nginx.conf -g "daemon off;"
