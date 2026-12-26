FROM node:22-alpine

WORKDIR /app
COPY package.json ./
COPY server.mjs ./
COPY src ./src

ENV PORT=8080
ENV WORKER_DATA_DIR=/data
VOLUME ["/data"]
EXPOSE 8080

CMD ["node", "server.mjs"]
