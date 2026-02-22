FROM alpine:3.19

RUN apk add --no-cache ca-certificates curl unzip nginx tini && \
    adduser -D -u 1001 xray && \
    mkdir -p /www /etc/xray /var/log/nginx /var/cache/nginx \
             /var/lib/nginx/tmp /var/lib/nginx/logs \
             /var/run/nginx /tmp/nginx && \
    chown -R xray:xray /www /etc/xray /var/log/nginx /var/cache/nginx \
                       /var/lib/nginx /var/run/nginx /tmp/nginx /tmp && \
    mkdir /tmp/xray && \
    curl -sSL -o /tmp/xray/xray.zip https://github.com/XTLS/Xray-core/releases/latest/download/Xray-linux-64.zip && \
    unzip -q /tmp/xray/xray.zip -d /tmp/xray && \
    mv /tmp/xray/xray /usr/local/bin/ai-core && \
    chmod +x /usr/local/bin/ai-core && \
    rm -rf /tmp/xray && \
    apk del unzip

COPY index.html /www/index.html
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

USER xray
EXPOSE 7860
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=2 \
    CMD wget -q --spider http://127.0.0.1:7860 || exit 1
ENTRYPOINT ["/sbin/tini", "--", "/entrypoint.sh"]
