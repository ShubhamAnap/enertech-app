FROM node:22-alpine AS dependencies
WORKDIR /app
COPY apps/admin/package.json apps/admin/package-lock.json ./
RUN npm ci

FROM node:22-alpine AS builder
WORKDIR /app
COPY --from=dependencies /app/node_modules ./node_modules
COPY apps/admin ./

ARG NEXT_PUBLIC_API_BASE_URL=http://localhost:8000/api/v1
ARG NEXT_PUBLIC_FIREBASE_API_KEY=AIzaSyAUbtbOGwZwjLLAacs5VZtJKwSZfyNAxW4
ARG NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN=enertech-ups.firebaseapp.com
ARG NEXT_PUBLIC_FIREBASE_PROJECT_ID=enertech-ups
ARG NEXT_PUBLIC_FIREBASE_APP_ID=1:423316048940:web:a7ea828ca35de54fea1589
ARG NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID=423316048940
ARG INTERNAL_API_URL=http://enertech-catalogue-api:8000
ENV INTERNAL_API_URL=$INTERNAL_API_URL

ENV NEXT_PUBLIC_API_BASE_URL=$NEXT_PUBLIC_API_BASE_URL \
    NEXT_PUBLIC_FIREBASE_API_KEY=$NEXT_PUBLIC_FIREBASE_API_KEY \
    NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN=$NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN \
    NEXT_PUBLIC_FIREBASE_PROJECT_ID=$NEXT_PUBLIC_FIREBASE_PROJECT_ID \
    NEXT_PUBLIC_FIREBASE_APP_ID=$NEXT_PUBLIC_FIREBASE_APP_ID \
    NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID=$NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID

RUN npm run build

FROM node:22-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production HOSTNAME=0.0.0.0 PORT=3000
RUN addgroup --system --gid 1001 nodejs && adduser --system --uid 1001 nextjs
COPY --from=builder --chown=nextjs:nodejs /app/public ./public
COPY --from=builder --chown=nextjs:nodejs /app/.next/standalone ./
COPY --from=builder --chown=nextjs:nodejs /app/.next/static ./.next/static
USER nextjs
EXPOSE 3000
CMD ["node", "server.js"]
