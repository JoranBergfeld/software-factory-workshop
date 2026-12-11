# Packages the shop for the optional Azure walkthrough. It copies the files and
# runs the static server. There is no compile step.
FROM node:24-alpine
WORKDIR /shop
COPY app/ .
ENV SHOP_SNAPSHOT=0
ENV SHOP_PORT=8080
EXPOSE 8080
CMD ["node", "serve.mjs"]
