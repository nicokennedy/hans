# Dominios propios de HANS

| Dirección | Qué muestra |
|---|---|
| https://hanspasteleria.com.ar | Tienda minorista pública. La raíz **es** la tienda (no redirige). `/tienda` vuelve a `/` con 301. |
| https://www.hanspasteleria.com.ar | 301 a `https://hanspasteleria.com.ar` (conserva ruta y parámetros). |
| https://gestion.hanspasteleria.com.ar | Sistema interno: admin, portal mayorista, producción y repartidores (`/reparto`). Igual que la URL de Heroku. |
| https://hans-8b4032ed3135.herokuapp.com | Sin cambios: todas las rutas y accesos de siempre. |

## Cómo está hecho

- `lib/middleware/hans_domains.rb`
  - `HansDomains`: nombres de los hosts (se pueden cambiar con `PUBLIC_STORE_HOST` y `MANAGEMENT_HOST`).
  - `HansDomains::Router` (middleware, después de `force_ssl`):
    - `www.` → 301 al dominio principal.
    - En el dominio público solo pasan `/`, `/tienda/...`, `/rails/active_storage/...` (fotos, proxy a R2) y `/assets/...`.
      Cualquier otra ruta GET/HEAD (admin, login, portal, `/reparto`, `/cable`...) → 302 a `gestion.` con la misma ruta;
      POST/PATCH/DELETE → 404. Los archivos de `public/` (favicon, íconos) los sirve antes `ActionDispatch::Static`.
    - Los demás hosts no se tocan.
- `config/routes.rb`: en el dominio público `/` → `store/catalog#index` y `/tienda` → 301 a `/`.
- `Store::BaseController#store_home_path`: el inicio de la tienda es `/` en el dominio público y `/tienda` en los demás.
  Usarlo en lugar de `store_root_path` dentro de la tienda.
- `config/environments/production.rb`:
  - `config.hosts`: los tres dominios + `hans-8b4032ed3135.herokuapp.com`. Para sumar otro host sin tocar el
    código: `EXTRA_ALLOWED_HOSTS="otro.ejemplo.com"`.
  - `config.x.public_store_url`: la dirección que muestra Tienda Minorista → Tienda online.
- Tests: `test/integration/custom_domains_test.rb`.

## Qué no cambia (revisado)

- **Sesiones y cookies**: la cookie de sesión sigue siendo del host (sin `domain:`). Las sesiones abiertas en la URL
  de Heroku siguen valiendo; en `gestion.` hay que iniciar sesión una vez. El carrito de la tienda vive en la
  sesión del dominio público.
- **`force_ssl`**: sin bucles. Heroku manda `X-Forwarded-Proto`; el orden es http→https (SSL) y después www→apex.
  HSTS es el de Rails por defecto (2 años, con `includeSubDomains`): por eso cualquier subdominio que se agregue
  en el futuro tiene que tener HTTPS (en Heroku, ACM lo resuelve solo).
- **Devise y permisos**: iguales; el login solo existe en `gestion.` y en la URL de Heroku.
- **Checkout y WhatsApp**: el mensaje a `wa.me` no lleva enlaces al sitio; la página del pedido es
  `/tienda/pedido/<token>` en el mismo dominio.
- **Fotos (R2)**: se sirven por el proxy de Active Storage con rutas relativas, en el mismo dominio.
- **PWA / accesos en celulares**: `manifest.json` usa rutas relativas (`start_url: "/"`). Los íconos ya instalados
  apuntan a la URL de Heroku y siguen funcionando. Para pasar a `gestion.` hay que instalar el acceso de nuevo.
- **Notificaciones push**: las suscripciones son por origen. Las de la URL de Heroku siguen llegando (las URL del
  aviso son relativas). Quien use `gestion.` tiene que activar las notificaciones otra vez ahí (menú Notificaciones del admin).
  Las claves VAPID no cambian.
- **Mailers**: producción no envía mails (no hay SMTP); no hace falta `default_url_options`.

## DNS (Cloudflare) y certificados

Registros en Cloudflare, todos en **DNS only** (nube gris), TTL Auto. Los destinos son los que asignó Heroku
(`heroku domains -a hans`):

| Tipo | Nombre | Destino |
|---|---|---|
| CNAME (flattening en el apex) | `@` | `floating-vulcanodon-vvvlmoxnuvke9ypi0v1ij0zh.herokudns.com` |
| CNAME | `www` | `octagonal-beipiaosaurus-lnnm7u06972kmke0e7s9oqjz.herokudns.com` |
| CNAME | `gestion` | `avian-shrew-i2w9tcszvv5zocllp6kzt7vj.herokudns.com` |

Certificados: ACM activado (`heroku certs:auto -a hans`). Pasan a «Cert issued» cuando el DNS resuelve.

## Despliegue

Desplegar **solo** cuando `heroku certs:auto -a hans` muestre los tres dominios con certificado emitido.
Antes de eso el código no hace daño (solo actúa sobre los hosts nuevos), pero no tiene sentido probarlo.
