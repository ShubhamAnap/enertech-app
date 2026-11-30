# Security and privacy

## Implemented

- PostgreSQL, Firebase Admin, WooCommerce, and chat widget credentials are API-server environment values. CMS and mobile clients do not receive database or server credentials.
- Firebase ID tokens are verified on protected routes with revocation checks. CMS roles are active server-side records or bootstrap super-admin UIDs; there is no public CMS signup.
- Admin account provisioning is super-admin-only. Customer profile/request directory access is admin/super-admin-only; customer request reads are scoped by Firebase UID.
- Customer onboarding and service/quote submissions require verified Firebase email. The submitted profile email must match the token identity.
- Contact enquiries require a verified Firebase identity; the server stores the verified token email and caps each account at five submissions per hour. Admin status and note changes are audited.
- Product, category, FAQ, and app content changes are audited. User-facing app configuration is published-only.
- WooCommerce records are pulled with server-only read-only credentials. WooCommerce-owned products/categories cannot be edited or unpublished from CMS; update them in WordPress and sync.
- Chat is published only when the app URL and widget script use HTTPS hosts in `CHAT_ALLOWED_HOSTS`. The WebView navigates only to those allowlisted hosts. Only a provider-designated public embed key may be configured as `CHAT_WIDGET_PUBLIC_KEY`; clients can read it when chat is enabled and published.
- CMS asset uploads validate image, PDF, and video signatures and write to a persistent server volume. The public file route only serves files from that volume and rejects paths outside it.

## Production work still required

- Configure production Firebase, API/CMS origins, authorized admin UID, and Coolify secrets.
- Configure WooCommerce read-only credentials and verify source routes, media relationships, and product mappings before syncing production data.
- Confirm customer privacy notice, retention/deletion, account lifecycle, service/quote status policy, and staff assignment policy.
- Add malware scanning and private file storage/authorized download flows before allowing customer uploads or private manuals. Current media links are public by design; WordPress product image/PDF sources remain external.
- Add rate limits, abuse controls, secure response headers, monitoring, dependency/secret scanning, offsite backup, and restore/rollback evidence.
- Complete staging acceptance and release review before publishing a production domain or signed APK.
- Rotate/revoke previously committed browser/database credentials and the former chat-widget key. Source removal does not revoke credentials or erase Git history and already-built client artifacts.
