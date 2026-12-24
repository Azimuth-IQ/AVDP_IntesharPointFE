# The Flutter web build is produced on the CI runner (so Flutter isn't needed in
# the image); this stage just serves the static output with nginx + SPA fallback.
FROM nginx:alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY build/web /usr/share/nginx/html
# PROD-155: the icon fonts get an address that changes with their content, so a browser that kept an older copy
# downloads the new one instead of drawing blanks for the new icons (see tool/stamp_web_fonts.sh).
COPY tool/stamp_web_fonts.sh /tmp/stamp_web_fonts.sh
RUN sh /tmp/stamp_web_fonts.sh /usr/share/nginx/html/assets && rm /tmp/stamp_web_fonts.sh
# PROD-139: the address of Flutter's caching worker serves a worker whose only job is to remove itself from a
# browser that still has the old one (see web/remove_service_worker.js). The site itself registers no worker.
COPY web/remove_service_worker.js /usr/share/nginx/html/flutter_service_worker.js
EXPOSE 80
