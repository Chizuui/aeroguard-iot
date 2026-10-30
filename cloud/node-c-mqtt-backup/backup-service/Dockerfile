FROM alpine:3.18
RUN apk add --no-cache postgresql15-client bash tzdata
COPY backup_cron.sh /backup_cron.sh
RUN chmod +x /backup_cron.sh
RUN echo "0 2 * * * /backup_cron.sh" > /etc/crontabs/root
CMD ["crond", "-f", "-d", "8"]
