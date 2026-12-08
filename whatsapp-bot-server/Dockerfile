FROM node:20-slim
# ffmpeg for media, yt-dlp for TikTok / Instagram / Facebook downloads
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg python3 python3-pip ca-certificates \
 && pip3 install --no-cache-dir --break-system-packages yt-dlp \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev
COPY . .
ENV PORT=3000 SESSIONS_DIR=/data/sessions TG_DIR=/data/tg-sessions PLANS_FILE=/data/plans.json
VOLUME /data
EXPOSE 3000
CMD ["node", "server.js"]
