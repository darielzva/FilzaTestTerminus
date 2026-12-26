# FilzaTest

Arnés mínimo de prueba: una app iOS que ejecuta el escape de sandbox de
**Terminus** (el que usa [34306/FilzaJailed27](https://github.com/34306/FilzaJailed27))
y, si consigue los tokens, abre un explorador de archivos de solo lectura.

Sirve para diagnosticar en un dispositivo real si la ruta Terminus
(iOS 27.0–27.2.1) funciona en ese equipo/build concreto, mostrando el estado
completo (`terminus_last_status()`) en pantalla.

## Uso

1. Instala el IPA (`FilzaTest-unsigned`) con tu método habitual de firma.
2. Abre la app: muestra modelo, iOS y build.
3. **Ejecutar escape**: corre `terminus_sandbox_escape()` en segundo plano.
4. Si devuelve 0, el explorador lista `/` y carpetas (solo lectura).
   Si falla, el texto de estado queda en pantalla para copiarlo.
5. **Tokens cacheados**: reaplica los tokens del mismo arranque
   (`terminus_consume_cached_tokens()`), sin volver a explotar.

## Código de terceros

- Terminus y puente: de `34306/FilzaJailed27` (GPL-3.0, ver `LICENSE` y
  `Sources/terminus/LICENSE.txt`). Incluye libgrabkernel2 y partial
  (ver sus `LICENSE` en `Sources/terminus/third_party/…`).
- Este arnés es solo una app de prueba mínima alrededor de ese código,
  sin relación con Filza.

## Compilación

GitHub Actions (`.github/workflows/build.yml`): XcodeGen + xcodebuild
sin firmar; el artefacto `FilzaTest-unsigned` contiene el IPA.
