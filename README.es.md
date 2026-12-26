# Chakana

*[Read in English](README.md)*

Gestor de archivos de dos paneles para macOS, pensado para el AirPort Time Capsule
en las versiones de macOS que ya no traen AFP (macOS 27 en adelante).

Chakana trae su propio cliente AFP. No instala nada en el Time Capsule.

## Seguridad

- Inicio de sesión **SRP**: la contraseña nunca viaja por la red, y el Time Capsule
  tiene que demostrar que también la conoce. Si el servidor no ofrece SRP, Chakana no entra.
- El contenido de los archivos viaja **sin cifrar** (AFP no cifra los datos).
  Úsalo solo en tu red local.
- **Nunca sobrescribe tus archivos y solo borra lo que tú eliges.** Borrar siempre pregunta
  antes: en esta Mac van a la Papelera; en el Time Capsule, que no tiene Papelera, el diálogo
  avisa que es para siempre, y Return nunca lo confirma. Las copias van primero a un nombre
  temporal y solo toman su nombre final cuando están completas (y verificadas, al subir).

## Estado

Paso 1 del plan: herramienta de línea de órdenes para probar la conexión.

```
swift build -c release
.build/release/chakana info 192.0.2.10
.build/release/chakana volumes 192.0.2.10
.build/release/chakana ls 192.0.2.10 Data
.build/release/chakana test 192.0.2.10 Data
.build/release/chakana cleanup 192.0.2.10 Data   # borra lo que dejó una copia o prueba interrumpida
.build/release/chakana rename 192.0.2.10 Data "Nombre viejo.txt" "Nombre nuevo.txt"   # nunca reemplaza nada
```

Requiere las Command Line Tools de Xcode (`xcode-select --install`).

`scripts/integration-test.sh` prueba Chakana contra un servidor Netatalk local en Docker, directo
y a través de un proxy que entrega las lecturas en trozos de 256 KB, como un Time Capsule real.

## Idiomas

Inglés estadounidense por defecto, y español cuando es tu idioma preferido
(o con `CHAKANA_LANG=es`).

## Contribuir

Lee [CONTRIBUTING.md](CONTRIBUTING.md), incluidas las reglas de privacidad: nunca publiques
direcciones reales, nombres de dispositivos ni otros datos personales.

## Licencia

Chakana es software libre bajo la [Licencia Apache 2.0](LICENSE).

## Créditos

El inicio de sesión SRP sigue la [especificación publicada por Netatalk](https://netatalk.io/spec/SRP_UAM).
