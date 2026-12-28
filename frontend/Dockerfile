FROM nginx:alpine
ENV API_URL=http://backend:5000
COPY nginx.conf.template /etc/nginx/templates/default.conf.template
COPY index.html style.css app.js /usr/share/nginx/html/
